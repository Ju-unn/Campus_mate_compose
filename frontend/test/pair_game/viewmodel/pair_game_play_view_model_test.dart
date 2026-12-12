import 'dart:async';

import 'package:campus_mate/chat/model/repository/chat_repository_provider.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_question.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';
import 'package:campus_mate/pair_game/viewmodel/pair_game_play_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../chat/model/repository/fake_chat_repository.dart';

const _questions = [
  PairGameQuestion(id: 101, topic: 'date', optionA: '밥', optionB: '카페'),
  PairGameQuestion(id: 201, topic: 'food', optionA: '짜장면', optionB: '짬뽕'),
  PairGameQuestion(id: 301, topic: 'rest', optionA: '바다', optionB: '산'),
  PairGameQuestion(id: 401, topic: 'habit', optionA: '아침형', optionB: '저녁형'),
  PairGameQuestion(id: 501, topic: 'love', optionA: '먼저 연락', optionB: '기다리기'),
];

void main() {
  late FakeChatRepository repository;

  setUp(() {
    repository = FakeChatRepository()
      ..pairGameQuestions = const Success(_questions)
      ..pairGameSubmitResult = Success(PairGameState(
        status: PairGameStatus.waitingPartner,
        startedByMe: true,
        expiresAt: DateTime.utc(2026, 12, 15),
      ));
  });

  ProviderContainer containerFor() {
    final container = ProviderContainer(overrides: [chatRepositoryProvider.overrideWithValue(repository)]);
    addTearDown(container.dispose);
    container.listen(pairGamePlayViewModelProvider('m1'), (_, _) {});
    return container;
  }

  PairGamePlayViewModel viewModel(ProviderContainer container) =>
      container.read(pairGamePlayViewModelProvider('m1').notifier);

  PairGamePlayState stateOf(ProviderContainer container) => container.read(pairGamePlayViewModelProvider('m1'));

  Future<void> chooseAll(ProviderContainer container, List<String> picks) async {
    await viewModel(container).load();
    for (final pick in picks) {
      viewModel(container)
        ..choose(pick)
        ..next();
    }
  }

  test('질문 5개를 읽는다', () async {
    final container = containerFor();

    await viewModel(container).load();

    expect(stateOf(container).questions, _questions);
    expect(stateOf(container).index, 0);
  });

  test('질문을 못 읽으면 실패를 들고 있다', () async {
    repository.pairGameQuestions = const FailureResult(NetworkFailure());
    final container = containerFor();

    await viewModel(container).load();

    expect(stateOf(container).failure, isA<NetworkFailure>());
    expect(stateOf(container).weeklyLimit, isFalse);
  });

  test('이번 주 시작 3번을 다 썼으면 실패를 띄우지 않고 「이번 주 다 씀」 으로 끝낸다', () async {
    repository.pairGameQuestions =
        const FailureResult(ServerRejectedFailure('이번 주에는 3번 모두 시작했어요. 상대가 시작한 게임은 함께할 수 있어요'));
    final container = containerFor();

    await viewModel(container).load();

    expect(stateOf(container).weeklyLimit, isTrue);
    expect(stateOf(container).failure, isNull);
    expect(stateOf(container).questions, isEmpty);
  });

  test('고르기 전에는 다음으로 못 간다', () async {
    final container = containerFor();
    await viewModel(container).load();

    viewModel(container).next();

    expect(stateOf(container).index, 0);
    expect(stateOf(container).canNext, isFalse);
  });

  test('고르면 다음으로 가고, 마지막 문제에서는 더 넘어가지 않는다', () async {
    final container = containerFor();

    await chooseAll(container, ['a', 'b', 'a', 'b', 'a']);

    expect(stateOf(container).index, 4);
    expect(stateOf(container).isLast, isTrue);
    expect(stateOf(container).choices, {101: 'a', 201: 'b', 301: 'a', 401: 'b', 501: 'a'});
  });

  test('5개를 다 고른 뒤 submit 은 질문 순서대로 한 번 보낸다', () async {
    final container = containerFor();
    await chooseAll(container, ['a', 'b', 'a', 'b', 'a']);

    await viewModel(container).submit();

    final sent = repository.pairGameSubmits.single;
    expect(sent.questionIds, [101, 201, 301, 401, 501]);
    expect(sent.choices, ['a', 'b', 'a', 'b', 'a']);
    expect(stateOf(container).done!.status, PairGameStatus.waitingPartner);
    expect(stateOf(container).submitting, isFalse);
  });

  test('보내는 중에 다시 눌러도 한 번만 보낸다', () async {
    final container = containerFor();
    await chooseAll(container, ['a', 'a', 'a', 'a', 'a']);
    repository.holdPairGameSubmit = Completer<void>();

    final first = viewModel(container).submit();
    expect(stateOf(container).submitting, isTrue);
    await viewModel(container).submit();
    repository.holdPairGameSubmit!.complete();
    await first;

    expect(repository.pairGameSubmits, hasLength(1));
  });

  test('다 고르기 전에는 보내지 않는다', () async {
    final container = containerFor();
    await chooseAll(container, ['a', 'a', 'a']);

    await viewModel(container).submit();

    expect(repository.pairGameSubmits, isEmpty);
  });

  test('보내기에 실패하면 실패를 들고 다시 보낼 수 있다', () async {
    repository.pairGameSubmitResult = const FailureResult(NetworkFailure());
    final container = containerFor();
    await chooseAll(container, ['a', 'a', 'a', 'a', 'a']);

    await viewModel(container).submit();

    expect(stateOf(container).failure, isA<NetworkFailure>());
    expect(stateOf(container).submitting, isFalse);
    expect(stateOf(container).done, isNull);

    await viewModel(container).submit();

    expect(repository.pairGameSubmits, hasLength(2));
  });

  test('거의 동시에 상대가 먼저 시작했으면 실패를 띄우지 않고 「상대가 시작함」 으로 끝낸다', () async {
    repository.pairGameSubmitResult = const FailureResult(ServerRejectedFailure('상대가 먼저 시작했어요'));
    final container = containerFor();
    await chooseAll(container, ['a', 'a', 'a', 'a', 'a']);

    await viewModel(container).submit();

    expect(stateOf(container).partnerStarted, isTrue);
    expect(stateOf(container).failure, isNull);
    expect(stateOf(container).submitting, isFalse);
    expect(stateOf(container).done, isNull);
  });

  // 만료 전에 연 방에서 만료 뒤 「나도 하기」 → 다 골라 보냄. 문제 화면에 갇히지 않고 방을 다시 읽어 닫힌 카드로 간다.
  test('보냈더니 시간이 지나 사라진 게임(409)이면 실패를 띄우지 않고 방으로 돌아간다', () async {
    repository.pairGameSubmitResult = const FailureResult(ServerRejectedFailure('시간이 지나 사라진 게임이에요'));
    final container = containerFor();
    await chooseAll(container, ['a', 'a', 'a', 'a', 'a']);

    await viewModel(container).submit();

    expect(stateOf(container).partnerStarted, isTrue);
    expect(stateOf(container).failure, isNull);
    expect(stateOf(container).submitting, isFalse);
  });

  // 다른 기기 · 재시도로 이미 보냈다. 방을 다시 읽으면 기다림 · 결과 카드가 맞게 선다.
  test('보냈더니 이미 답을 골랐어요(409)면 실패를 띄우지 않고 방으로 돌아간다', () async {
    repository.pairGameSubmitResult = const FailureResult(ServerRejectedFailure('이미 답을 골랐어요'));
    final container = containerFor();
    await chooseAll(container, ['a', 'a', 'a', 'a', 'a']);

    await viewModel(container).submit();

    expect(stateOf(container).partnerStarted, isTrue);
    expect(stateOf(container).failure, isNull);
    expect(stateOf(container).submitting, isFalse);
  });

  test('화면을 닫은 뒤 늦게 온 응답은 버린다', () async {
    final container = ProviderContainer(overrides: [chatRepositoryProvider.overrideWithValue(repository)]);
    container.listen(pairGamePlayViewModelProvider('m1'), (_, _) {});
    await chooseAll(container, ['a', 'a', 'a', 'a', 'a']);
    repository.holdPairGameSubmit = Completer<void>();
    final pending = viewModel(container).submit();

    container.dispose();
    repository.holdPairGameSubmit!.complete();

    await expectLater(pending, completes);
  });
}

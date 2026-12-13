import 'dart:async';

import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/fortune/model/repository/fortune_repository_provider.dart';
import 'package:campus_mate/fortune/viewmodel/fortune_view_model.dart';
import 'package:campus_mate/me/model/repository/me_repository_provider.dart';
import 'package:campus_mate/me/viewmodel/my_profile_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../me/model/repository/fake_me_repository.dart';
import '../model/repository/fake_fortune_repository.dart';

void main() {
  late FakeFortuneRepository repository;
  late ProviderContainer container;

  setUp(() {
    repository = FakeFortuneRepository();
    container = ProviderContainer(overrides: [fortuneRepositoryProvider.overrideWithValue(repository)]);
    addTearDown(container.dispose);
    container.listen(fortuneViewModelProvider, (_, _) {});
  });

  FortuneViewModel viewModel() => container.read(fortuneViewModelProvider.notifier);
  FortuneState state() => container.read(fortuneViewModelProvider);

  test('load 성공이면 오늘을 채운다', () async {
    await viewModel().load();

    expect(state().today!.opened, isFalse);
    expect(state().failure, isNull);
  });

  test('load 실패면 failure 를 채우고 오늘은 비어 있다', () async {
    repository.todayResult = const FailureResult(NetworkFailure());

    await viewModel().load();

    expect(state().today, isNull);
    expect(state().failure, isA<NetworkFailure>());
  });

  test('open 을 연달아 불러도 저장소 open 은 한 번', () async {
    await viewModel().load();
    repository.holdOpen = Completer<void>();

    final first = viewModel().open();
    expect(state().opening, isTrue);
    unawaited(viewModel().open());
    repository.holdOpen!.complete();
    await first;

    expect(repository.openCalls, 1);
    expect(state().opening, isFalse);
    expect(state().today!.note, sampleNote);
    expect(state().today!.heartsGranted, 1);
  });

  test('open 실패면 failure 를 채우고 오늘은 그대로', () async {
    await viewModel().load();
    repository.openResult = const FailureResult(ServerUnavailableFailure());

    await viewModel().open();

    expect(state().failure, isA<ServerUnavailableFailure>());
    expect(state().today!.opened, isFalse);
    expect(state().opening, isFalse);
  });

  group('깬 뒤 하트 칩 잔액', () {
    late FakeMeRepository me;

    /// 홈 하트 칩이 이미 잔액을 한 번 읽은 상태에서 시작한다.
    Future<ProviderContainer> startWithProfile() async {
      me = FakeMeRepository(const Success(savedOnboardingProfile));
      final c = ProviderContainer(
        overrides: [fortuneRepositoryProvider.overrideWithValue(repository), meRepositoryProvider.overrideWithValue(me)],
      );
      addTearDown(c.dispose);
      c.listen(fortuneViewModelProvider, (_, _) {});
      await c.read(myProfileProvider.future);
      await c.read(fortuneViewModelProvider.notifier).load();
      return c;
    }

    Future<int> openThenProfileCalls() async {
      final c = await startWithProfile();
      await c.read(fortuneViewModelProvider.notifier).open();
      await c.read(myProfileProvider.future);
      return me.calls;
    }

    test('하트를 받은 open 뒤에는 내 프로필을 다시 읽는다 — 홈 칩 잔액이 바로 맞는다', () async {
      expect(await openThenProfileCalls(), 2, reason: '하트가 들어왔으니 GET /me/profile 을 한 번 더 부른다');
    });

    test('하트를 안 받은 open(오늘 이미 받음)은 다시 읽지 않는다', () async {
      repository.openResult = Success(openedToday(heartsGranted: 0));
      expect(await openThenProfileCalls(), 1);
    });

    test('open 실패면 다시 읽지 않는다', () async {
      repository.openResult = const FailureResult(ServerUnavailableFailure());
      expect(await openThenProfileCalls(), 1);
    });
  });
}

import 'dart:async';

import 'package:campus_mate/account/model/data/withdrawal_reason.dart';
import 'package:campus_mate/account/model/repository/account_repository.dart';
import 'package:campus_mate/account/model/repository/apple_withdrawal_code.dart';
import 'package:campus_mate/account/viewmodel/withdraw_view_model.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/core/auth/account_status_listenable.dart';
import 'package:campus_mate/core/draft/draft_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/draft/fake_draft_store.dart';
import '../model/repository/fake_account_repository.dart';
import '../model/repository/fake_apple_withdrawal_code.dart';

/// 전부 지우기가 던진다 — 디스크 오류 같은 경우. 문구에 값이 들어 있다고 치고 로그에 새지 않는지 본다.
class _BrokenDraftStore extends FakeDraftStore {
  @override
  Future<void> clearAll() async => throw StateError('disk broke: 010-1234-5678');
}

void main() {
  late FakeAccountRepository repository;
  late FakeDraftStore drafts;
  late FakeAppleWithdrawalCode apple;
  late ProviderContainer container;

  setUp(() {
    repository = FakeAccountRepository();
    drafts = FakeDraftStore()..saved['account-a/basic_info'] = '{"nickname":"가나다"}';
    apple = FakeAppleWithdrawalCode();
    container = ProviderContainer(
      overrides: [
        accountRepositoryProvider.overrideWithValue(repository),
        draftStoreProvider.overrideWithValue(drafts),
        appleWithdrawalCodeProvider.overrideWithValue(apple),
      ],
    );
    addTearDown(container.dispose);
    // 시트가 떠 있는 동안처럼 붙잡아 둔다(autoDispose).
    container.listen(withdrawViewModelProvider, (_, _) {});
  });

  WithdrawViewModel viewModel() => container.read(withdrawViewModelProvider.notifier);
  AccountStatus status() => container.read(accountStatusListenableProvider).value;

  test('success marks the account withdrawn', () async {
    await viewModel().withdraw();

    expect(status(), AccountStatus.withdrawn);
    expect(container.read(withdrawViewModelProvider).error, isNull);
  });

  test('고른 탈퇴 사유를 그대로 탈퇴 요청에 싣는다', () async {
    const reason = WithdrawalReason.chosen(LeaveReason.foundPartner);

    await viewModel().withdraw(reason: reason);

    expect(repository.withdrawReasons, [reason]);
  });

  test('사유 없이 부르면(정지 중 탈퇴) 사유 칸 없이 보낸다', () async {
    await viewModel().withdraw();

    expect(repository.withdrawReasons, [null]);
  });

  test('애플 사용자는 애플 창이 준 코드를 탈퇴 요청에 싣는다', () async {
    apple.code = 'apple-one-time-code';

    await viewModel().withdraw();

    expect(apple.obtainCalls, 1);
    expect(repository.withdrawAppleCodes, ['apple-one-time-code']);
    expect(status(), AccountStatus.withdrawn);
  });

  test('코드가 없어도(카카오 · 구글, 애플 창을 닫거나 실패) 그대로 탈퇴한다', () async {
    await viewModel().withdraw();

    expect(repository.withdrawAppleCodes, [null]);
    expect(status(), AccountStatus.withdrawn);
  });

  test('애플 창이 떠 있는 동안 다시 눌러도 창도 서버 요청도 한 번이다', () async {
    apple.hold = Completer<void>();

    final first = viewModel().withdraw();
    expect(container.read(withdrawViewModelProvider).isSubmitting, isTrue);
    await viewModel().withdraw();
    apple.hold!.complete();
    await first;

    expect(apple.obtainCalls, 1);
    expect(repository.withdrawCalls, 1);
  });

  test('애플 창이 떠 있는 동안 시트가 닫혀 ViewModel 이 버려져도 탈퇴는 끝까지 간다', () async {
    apple.hold = Completer<void>();
    final scoped = ProviderContainer(
      overrides: [
        accountRepositoryProvider.overrideWithValue(repository),
        draftStoreProvider.overrideWithValue(drafts),
        appleWithdrawalCodeProvider.overrideWithValue(apple),
      ],
    );
    addTearDown(scoped.dispose);
    final subscription = scoped.listen(withdrawViewModelProvider, (_, _) {});
    final pending = scoped.read(withdrawViewModelProvider.notifier).withdraw();

    subscription.close(); // 시트가 닫혔다(autoDispose)
    await Future<void>.delayed(Duration.zero);
    apple.hold!.complete();
    await pending;

    expect(repository.withdrawCalls, 1);
    expect(scoped.read(accountStatusListenableProvider).value, AccountStatus.withdrawn);
  });

  test('withdrawn 401 on retry counts as success', () async {
    // 첫 응답이 끊겨 다시 눌렀더니 이미 탈퇴된 계정이다 — 원하던 결과가 이미 났다.
    repository.withdrawResult = const FailureResult(WithdrawnFailure());

    await viewModel().withdraw();

    expect(container.read(withdrawViewModelProvider).error, isNull);
    expect(status(), AccountStatus.withdrawn);
  });

  test('other failure shows its message and stays active', () async {
    repository.withdrawResult = const FailureResult(NetworkFailure());

    await viewModel().withdraw();

    final state = container.read(withdrawViewModelProvider);
    expect(state.error, isA<NetworkFailure>());
    expect(state.isSubmitting, isFalse);
    expect(status(), AccountStatus.active);
  });

  test('보내는 중에 한 번 더 불러도 서버에는 한 번만 간다', () async {
    repository.holdWithdraw = Completer<void>();

    final first = viewModel().withdraw();
    expect(container.read(withdrawViewModelProvider).isSubmitting, isTrue);
    await viewModel().withdraw();
    repository.holdWithdraw!.complete();
    await first;

    expect(repository.withdrawCalls, 1);
  });

  test('성공 뒤에도 버튼은 꺼 둔 채다 — 로그아웃이 화면을 바꿀 때까지 다시 누르지 못한다', () async {
    await viewModel().withdraw();

    expect(container.read(withdrawViewModelProvider).isSubmitting, isTrue);
  });

  test('탈퇴에 성공하면 온보딩 임시 저장 값을 전부 지운다', () async {
    await viewModel().withdraw();

    expect(drafts.clearAllCalls, 1);
    expect(drafts.saved, isEmpty);
  });

  test('다시 눌러 이미 탈퇴된 계정(401 withdrawn)이어도 성공과 같이 지운다', () async {
    repository.withdrawResult = const FailureResult(WithdrawnFailure());

    await viewModel().withdraw();

    expect(drafts.saved, isEmpty);
  });

  test('탈퇴가 실패하면 임시 저장 값은 그대로 둔다', () async {
    repository.withdrawResult = const FailureResult(NetworkFailure());

    await viewModel().withdraw();

    expect(drafts.clearAllCalls, 0);
    expect(drafts.saved, isNotEmpty);
  });

  test('임시 저장 값 지우기가 던져도 탈퇴는 끝나고, 처리 안 된 오류도 · 로그의 값도 남지 않는다', () async {
    // 로그아웃이 한 번 더 지우므로 결과에는 영향이 없다 — 여기서는 삼킨다.
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    addTearDown(() => debugPrint = original);
    final broken = ProviderContainer(
      overrides: [
        accountRepositoryProvider.overrideWithValue(repository),
        draftStoreProvider.overrideWithValue(_BrokenDraftStore()),
        appleWithdrawalCodeProvider.overrideWithValue(apple),
      ],
    );
    addTearDown(broken.dispose);
    broken.listen(withdrawViewModelProvider, (_, _) {});

    await broken.read(withdrawViewModelProvider.notifier).withdraw();
    await Future<void>.delayed(Duration.zero); // 기다리지 않은 지우기가 끝나도록 한 바퀴 돌린다.

    expect(broken.read(accountStatusListenableProvider).value, AccountStatus.withdrawn);
    expect(logs.join('\n'), isNot(contains('010-1234-5678')));
  });
}

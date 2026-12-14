import 'dart:async';

import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:campus_mate_admin/gate/gate_controller.dart';
import 'package:campus_mate_admin/leave_reasons/leave_reason_item.dart';
import 'package:campus_mate_admin/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 기간 칩. 화면에 들어올 때마다 처음 값(최근 30일 — pen 켜진 칩)으로 돌아온다.
final leavePeriodProvider = NotifierProvider.autoDispose<LeavePeriodController, LeavePeriod>(LeavePeriodController.new);

class LeavePeriodController extends Notifier<LeavePeriod> {
  @override
  LeavePeriod build() => LeavePeriod.days30;

  void select(LeavePeriod period) => state = period;
}

/// 고른 기간의 집계. 기간이 바뀌면 새로 받는다(받는 동안은 받는 중).
final leaveReasonsProvider = NotifierProvider.autoDispose<LeaveReasonsController, AsyncValue<LeaveReasonSummary>>(LeaveReasonsController.new);

class LeaveReasonsController extends Notifier<AsyncValue<LeaveReasonSummary>> {
  late AdminApi _api;
  late LeavePeriod _period;
  int _request = 0;

  @override
  AsyncValue<LeaveReasonSummary> build() {
    _api = ref.watch(adminApiProvider);
    _period = ref.watch(leavePeriodProvider);
    unawaited(_load());
    return const AsyncLoading();
  }

  void retry() {
    state = const AsyncLoading();
    unawaited(_load());
  }

  Future<void> _load() async {
    final request = ++_request;
    final LeaveReasonSummary summary;
    try {
      summary = await _api.leaveReasons(days: _period.days);
    } on AdminApiFailure catch (failure) {
      if (!ref.mounted || request != _request) return;
      state = AsyncError(failure, StackTrace.current);
      if (failure.isGateProblem) ref.read(gateProvider.notifier).retry();
      return;
    }
    if (ref.mounted && request == _request) state = AsyncData(summary);
  }
}

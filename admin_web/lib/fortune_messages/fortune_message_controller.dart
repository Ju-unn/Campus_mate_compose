import 'dart:async';

import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:campus_mate_admin/fortune_messages/fortune_message_item.dart';
import 'package:campus_mate_admin/gate/gate_controller.dart';
import 'package:campus_mate_admin/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 쪽지 목록의 화면 상태. [toggling] 은 켜기/끄기를 보내는 중인 번호(그동안 다른 [끄기] · [켜기]도 잠긴다),
/// [toggleFailure] 는 마지막 켜기/끄기 실패 이유(받아 둔 줄은 그대로 두고 머리 줄에 오류 줄, 없으면 null).
class FortuneMessageListState {
  const FortuneMessageListState({this.items = const [], this.loading = true, this.failed = false, this.toggling, this.toggleFailure});

  final List<FortuneMessage> items;

  /// 처음 받는 중(또는 못 받음 뒤 [다시 시도])
  final bool loading;
  final bool failed;
  final int? toggling;
  final FortuneFailure? toggleFailure;

  int get activeCount => items.where((message) => message.active).length;

  FortuneMessageListState withToggle({int? toggling, FortuneFailure? failure}) {
    return FortuneMessageListState(items: items, loading: loading, failed: failed, toggling: toggling, toggleFailure: failure);
  }
}

/// 쪽지 목록 — 화면에 들어올 때마다 전부 받는다(쪽 나누기 없음). 넣기 · 켜기/끄기 뒤에는 받아 둔 줄을 둔 채 다시 받는다
/// (긴 표가 맨 위로 튀지 않게). 늦게 온 응답(다시 받기를 시작한 뒤)은 버린다. 401 · 403 은 관문이 다시 판정한다(공지와 같다).
final fortuneMessageListProvider = NotifierProvider.autoDispose<FortuneMessageListController, FortuneMessageListState>(
  FortuneMessageListController.new,
);

class FortuneMessageListController extends Notifier<FortuneMessageListState> {
  late AdminApi _api;
  int _request = 0;

  @override
  FortuneMessageListState build() {
    _api = ref.watch(adminApiProvider);
    unawaited(_fetch());
    return const FortuneMessageListState();
  }

  /// 못 받음 뒤 [다시 시도] — 처음처럼 받는 중부터
  void reload() {
    state = const FortuneMessageListState();
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    final request = ++_request;
    final List<FortuneMessage> items;
    try {
      items = await _api.listFortuneMessages();
    } on AdminApiFailure catch (failure) {
      if (!ref.mounted || request != _request) return;
      state = const FortuneMessageListState(loading: false, failed: true);
      _regateIf(failure);
      return;
    }
    if (!ref.mounted || request != _request) return;
    state = FortuneMessageListState(items: items, loading: false, toggling: state.toggling, toggleFailure: state.toggleFailure);
  }

  /// 넣기. 성공하면 null(켜기/끄기 실패 줄을 지우고 목록을 다시 받는다), 실패면 그 이유 — 대화상자가 이유에 맞는 실패 줄을 남긴다.
  Future<FortuneFailure?> create({required FortuneTopic topic, required String headline, required String body}) async {
    try {
      await _api.createFortuneMessage(topic: topic, headline: headline, body: body);
    } on AdminApiFailure catch (failure) {
      _regateIf(failure);
      return _failureOf(failure);
    }
    if (ref.mounted) {
      state = state.withToggle(toggling: state.toggling); // 앞서 남은 켜기/끄기 실패 줄은 지운다
      unawaited(_fetch());
    }
    return null;
  }

  /// 켜기 · 끄기 — 되돌릴 수 있는 일이라 확인 없이 바로 보낸다. 성공하면 null(목록을 다시 받는다), 실패면 줄은 그대로 두고
  /// 그 이유(머리 줄 오류 줄에도 남긴다).
  Future<FortuneFailure?> setActive(FortuneMessage message, {required bool active}) async {
    state = state.withToggle(toggling: message.id);
    try {
      await _api.setFortuneMessageActive(message.id, active: active);
    } on AdminApiFailure catch (failure) {
      final reason = _failureOf(failure);
      if (ref.mounted) state = state.withToggle(failure: reason);
      _regateIf(failure);
      return reason;
    }
    if (ref.mounted) {
      state = state.withToggle();
      unawaited(_fetch());
    }
    return null;
  }

  static FortuneFailure _failureOf(AdminApiFailure failure) {
    if (failure.statusCode != 409) return FortuneFailure.other;
    return switch (failure.reason) {
      'topic_full' => FortuneFailure.topicFull,
      'too_few_active' => FortuneFailure.tooFewActive,
      _ => FortuneFailure.other,
    };
  }

  void _regateIf(AdminApiFailure failure) {
    if (ref.mounted && failure.isGateProblem) ref.read(gateProvider.notifier).retry();
  }
}

import 'dart:async';

import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:campus_mate_admin/gate/gate_controller.dart';
import 'package:campus_mate_admin/pair_game_questions/pair_game_question_item.dart';
import 'package:campus_mate_admin/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 질문 목록의 화면 상태(쪽 나눔 없이 한 번에 — 최대 495줄).
class PairGameQuestionListState {
  const PairGameQuestionListState({this.items = const [], this.loading = true, this.failed = false});

  final List<PairGameQuestion> items;
  final bool loading;
  final bool failed;
}

/// 질문 목록 — 화면에 들어올 때마다 새로 받는다. 늦게 온 응답(다시 받기를 시작한 뒤)은 버린다.
/// 401 · 403 은 관문이 다시 판정한다(공지 목록과 같다).
final pairGameQuestionListProvider =
    NotifierProvider.autoDispose<PairGameQuestionListController, PairGameQuestionListState>(PairGameQuestionListController.new);

class PairGameQuestionListController extends Notifier<PairGameQuestionListState> {
  late AdminApi _api;
  int _request = 0;

  @override
  PairGameQuestionListState build() {
    _api = ref.watch(adminApiProvider);
    unawaited(_fetch());
    return const PairGameQuestionListState();
  }

  /// 처음부터 다시(못 받음 뒤 [다시 시도] · 넣기 뒤 · 끄려던 질문이 없을 때)
  void reload() {
    state = const PairGameQuestionListState();
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    final request = ++_request;
    final List<PairGameQuestion> items;
    try {
      items = await _api.listPairGameQuestions();
    } on AdminApiFailure catch (failure) {
      if (!ref.mounted || request != _request) return;
      state = const PairGameQuestionListState(loading: false, failed: true);
      _regateIf(failure);
      return;
    }
    if (!ref.mounted || request != _request) return;
    state = PairGameQuestionListState(items: items, loading: false);
  }

  /// 넣기. 성공이면 null(목록을 새로 받는다 — 새 번호는 서버가 정한다), 실패면 그 실패 — 대화상자가 [pairGameCreateErrorText] 로 글자를 고른다.
  Future<AdminApiFailure?> create({required PairGameTopic topic, required String optionA, required String optionB}) async {
    try {
      await _api.createPairGameQuestion(topic: topic.code, optionA: optionA, optionB: optionB);
    } on AdminApiFailure catch (failure) {
      _regateIf(failure);
      return failure;
    }
    if (ref.mounted) reload();
    return null;
  }

  /// 끄기 · 켜기. 성공하면 그 줄만 바꾼다(긴 표가 맨 위로 튀지 않게). 이미 그 상태여도 서버는 그대로 200 이다.
  /// 없음(404)은 실패 글자는 그대로 두고 목록을 새로 받는다.
  Future<AdminApiFailure?> setActive(PairGameQuestion question, {required bool active}) async {
    try {
      await _api.setPairGameQuestionActive(question.id, active: active);
    } on AdminApiFailure catch (failure) {
      _regateIf(failure);
      if (ref.mounted && failure.statusCode == 404) reload();
      return failure;
    }
    if (!ref.mounted) return null;
    final current = state;
    if (!current.loading) {
      state = PairGameQuestionListState(
        items: [for (final item in current.items) item.id == question.id ? item.withActive(active) : item],
        loading: false,
        failed: current.failed,
      );
    }
    return null;
  }

  void _regateIf(AdminApiFailure failure) {
    if (ref.mounted && failure.isGateProblem) ref.read(gateProvider.notifier).retry();
  }
}

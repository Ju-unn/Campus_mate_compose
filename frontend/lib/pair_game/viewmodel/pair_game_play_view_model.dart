import 'package:campus_mate/chat/model/data/chat_errors.dart';
import 'package:campus_mate/chat/model/repository/chat_repository_provider.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/me/viewmodel/my_profile_provider.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_question.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 문제 화면 하나당 하나. 뒤로 가면 버려지고 고른 답도 같이 사라진다 — 서버에는 아무것도 안 남는다.
final pairGamePlayViewModelProvider =
    NotifierProvider.autoDispose.family<PairGamePlayViewModel, PairGamePlayState, String>(
  PairGamePlayViewModel.new,
);

class PairGamePlayState {
  const PairGamePlayState({
    this.questions = const [],
    this.index = 0,
    this.choices = const {},
    this.submitting = false,
    this.failure,
    this.done,
    this.partnerStarted = false,
    this.weeklyLimit = false,
  });

  final List<PairGameQuestion> questions;

  /// 지금 보는 문제.
  final int index;

  /// 질문 id → `'a'` · `'b'`.
  final Map<int, String> choices;
  final bool submitting;
  final Failure? failure;

  /// 보내기가 끝난 뒤의 게임 상태. 화면은 이 값이 오면 채팅방으로 돌아간다.
  final PairGameState? done;

  /// 보낸 답이 방 상태와 어긋났다(409) — 거의 동시에 상대가 먼저 시작함 · 그새 만료 · 이미 보냄 · 방에 더 쓸 수 없음(닫힘 · 나감). 화면은 채팅방으로 돌아가고,
  /// 방은 머리말을 다시 읽어 맞는 카드(「나도 하기」 · 닫힘 · 기다림 · 결과)를 띄운다.
  final bool partnerStarted;

  /// 「시작하기」 로 질문을 받으려는데 이번 주 시작 3번을 다 썼다(서버 409). 질문은 없다 — 화면은 시트 위에 알림을 한 번 띄운다.
  final bool weeklyLimit;

  PairGameQuestion? get current => index < questions.length ? questions[index] : null;
  bool get canNext => choices.containsKey(current?.id);
  bool get isLast => questions.isNotEmpty && index == questions.length - 1;
  bool get allChosen => questions.isNotEmpty && questions.every((q) => choices.containsKey(q.id));

  /// [failure] 는 넘기지 않으면 지운다 — 다시 누르면 지난 실패가 사라져야 한다.
  PairGamePlayState copyWith({
    int? index,
    Map<int, String>? choices,
    bool? submitting,
    Failure? failure,
    PairGameState? done,
    bool? partnerStarted,
  }) =>
      PairGamePlayState(
        questions: questions,
        index: index ?? this.index,
        choices: choices ?? this.choices,
        submitting: submitting ?? this.submitting,
        failure: failure,
        done: done ?? this.done,
        partnerStarted: partnerStarted ?? this.partnerStarted,
        weeklyLimit: weeklyLimit,
      );
}

/// 우리 통할까? 문제 화면(pen `Tg3Yz`). 한 화면 한 문제, 다 고른 순간 한 번만 보낸다.
class PairGamePlayViewModel extends Notifier<PairGamePlayState> {
  PairGamePlayViewModel(this._matchId);

  final String _matchId;

  @override
  PairGamePlayState build() => const PairGamePlayState();

  Future<void> load() async {
    final result = await ref.read(chatRepositoryProvider).fetchPairGameQuestions(_matchId);
    if (!ref.mounted) {
      return;
    }
    state = result.when(
      onSuccess: (questions) => PairGamePlayState(questions: questions),
      onFailure: (failure) =>
          isPairGameWeeklyLimit(failure) ? const PairGamePlayState(weeklyLimit: true) : state.copyWith(failure: failure),
    );
  }

  void choose(String aOrB) {
    final current = state.current;
    if (current == null || state.submitting) {
      return;
    }
    state = state.copyWith(choices: {...state.choices, current.id: aOrB});
  }

  void next() {
    if (state.canNext && !state.isLast) {
      state = state.copyWith(index: state.index + 1);
    }
  }

  /// 보내는 중에 다시 부르면 무시한다 — 두 번 가면 두 번째는 「이미 답을 골랐어요」 409 다.
  Future<void> submit() async {
    if (state.submitting || !state.allChosen) {
      return;
    }
    final questions = state.questions;
    final choices = [for (final q in questions) state.choices[q.id]!];
    state = state.copyWith(submitting: true);
    final result = await ref
        .read(chatRepositoryProvider)
        .submitPairGameAnswers(_matchId, [for (final q in questions) q.id], choices);
    if (!ref.mounted) {
      return;
    }
    state = result.when(
      onSuccess: (done) {
        // 내 답으로 판이 끝나 하트가 들어왔다 — 홈 칩 · 하트 스토어 · 설정이 읽는 잔액(내 프로필)을 다시 읽게 한다. 0개면 부르지 않는다.
        if ((done.result?.myHearts ?? 0) > 0) ref.invalidate(myProfileProvider);
        return state.copyWith(submitting: false, done: done);
      },
      onFailure: (failure) => isPairGameStarted(failure) ||
              isPairGameClosed(failure) ||
              isPairGameAlreadyAnswered(failure) ||
              isChatUnwritable(failure)
          ? state.copyWith(submitting: false, partnerStarted: true)
          : state.copyWith(submitting: false, failure: failure),
    );
  }
}

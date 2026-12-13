import 'dart:async';

import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/app_toast.dart';
import 'package:campus_mate/common/widgets/edit_app_bar.dart';
import 'package:campus_mate/common/widgets/retry_notice.dart';
import 'package:campus_mate/core/l10n/error_text.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_question.dart';
import 'package:campus_mate/pair_game/view/pair_game_card_frame.dart';
import 'package:campus_mate/pair_game/viewmodel/pair_game_play_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 우리 통할까? 문제 화면(pen `Tg3Yz` 29-C ③, 마지막 문제와 실패 토스트는 31-③ `DFFm3`). 채팅방 위 전체 화면.
/// 한 화면 한 문제, 내 답 하나를 고르면 「다음」이 켜진다. 다 보내면(또는 상대가 먼저 시작했으면) true 로 닫혀
/// 채팅방이 방을 다시 읽는다. 중간에 뒤로 가면 아무것도 저장되지 않는다(뷰모델이 버려진다).
class PairGamePlayScreen extends ConsumerStatefulWidget {
  const PairGamePlayScreen({required this.matchId, required this.partnerNickname, super.key});

  final String matchId;
  final String partnerNickname;

  @override
  ConsumerState<PairGamePlayScreen> createState() => _PairGamePlayScreenState();
}

class _PairGamePlayScreenState extends ConsumerState<PairGamePlayScreen> {
  static const Duration _toastDuration = Duration(seconds: 3);

  /// 질문을 한 번이라도 읽어 봤는가. 시트가 이미 받아 둔 질문이 있으면 다시 읽지 않는다.
  bool _loaded = false;
  String? _toast;
  Timer? _toastTimer;

  PairGamePlayViewModel get _viewModel => ref.read(pairGamePlayViewModelProvider(widget.matchId).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (ref.read(pairGamePlayViewModelProvider(widget.matchId)).questions.isEmpty) {
        unawaited(_load());
      } else {
        setState(() => _loaded = true);
      }
    });
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loaded = false);
    await _viewModel.load();
    if (mounted) {
      setState(() => _loaded = true);
    }
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toast = message);
    _toastTimer = Timer(_toastDuration, () {
      if (mounted) {
        setState(() => _toast = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = pairGamePlayViewModelProvider(widget.matchId);
    final state = ref.watch(provider);
    ref.listen(provider, (previous, next) {
      final finished = next.done != null && previous?.done == null;
      final overtaken = next.partnerStarted && previous?.partnerStarted != true;
      if (finished || overtaken) {
        Navigator.of(context).pop(true);
        return;
      }
      // 질문을 받은 뒤의 실패 = 「다 골랐어요」 실패(31-③). 질문을 못 받은 실패는 아래 다시 시도 화면이 맡는다.
      final failure = next.failure;
      if (failure != null && !identical(failure, previous?.failure) && next.questions.isNotEmpty) {
        _showToast(context.errorText(failure));
      }
    });

    final l10n = context.l10n;
    final current = state.current;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      // pen `gGFXs` (KH1hX)
      appBar: EditAppBar(title: l10n.pairGameTitle),
      body: SafeArea(
        child: current == null
            ? (_loaded
                ? RetryNotice(
                    message: state.weeklyLimit
                        ? l10n.pairGameWeeklyLimit
                        : context.errorText(state.failure ?? const UnknownFailure()),
                    onRetry: _load,
                  )
                : const Center(child: CircularProgressIndicator()))
            // pen `NfMCH`: 안쪽 [8,16,24,16], 줄 사이 20, 버튼은 맨 아래.
            : Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 20,
                          children: [
                            _Meta(index: state.index, total: state.questions.length),
                            _QuestionCard(number: state.index + 1, question: current),
                            _AnswerArea(
                              question: current,
                              choice: state.choices[current.id],
                              onChoose: _viewModel.choose,
                            ),
                            // pen `q85u7g` 12 / 1.5 muted 가운데
                            Text(
                              l10n.pairGamePlayHint(nickname: widget.partnerNickname),
                              textAlign: TextAlign.center,
                              style: AppTypography.caption.copyWith(height: 1.5, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // pen `sU7ce` 「다음」, 마지막 문제는 31-③ `ckDQz` 「다 골랐어요」.
                        AppButton(
                          label: state.isLast ? l10n.pairGameDone : l10n.commonNext,
                          onPressed: !state.canNext ? null : (state.isLast ? _viewModel.submit : _viewModel.next),
                          isLoading: state.submitting,
                        ),
                        // 31-③ Toast 래퍼 `y8ewUg`: 버튼 위 15, 가로 가운데.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 52 + 15,
                          child: ToastPresence(
                            child: _toast == null
                                ? null
                                : AppToast(
                                    leading: const Icon(AppIcons.alertTriangle, size: 16, color: AppColors.onInk),
                                    label: _toast!,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// pen `V5R7Vk`: 진행 점 + 12 + 「n / 5」, 가운데.
class _Meta extends StatelessWidget {
  const _Meta({required this.index, required this.total});

  final int index;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: AppSpacing.sm,
      children: [
        PairGameDots(index: index, total: total),
        // pen `L7HfoY` 13 / 600 → 짝수 14(대장 결정 1). 줄높이 속성 없음, 렌더 18/13.
        Text(
          context.l10n.pairGameProgress(current: index + 1, total: total),
          style: AppTypography.labelSmall.copyWith(color: AppColors.muted, height: 18 / 13),
        ),
      ],
    );
  }
}

/// 진행 점(pen `V510YW`): 8 짜리 동그라미 사이 8. 지금 문제까지 primary, 남은 것은 hairline(pen 화면이 점마다 덮어씀).
/// 공용 ProgressDots 는 지금 점 하나만 켜서 쓰지 않는다.
class PairGameDots extends StatelessWidget {
  const PairGameDots({required this.index, required this.total, super.key});

  final int index;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xs,
      children: [
        for (var dot = 0; dot < total; dot++)
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: dot <= index ? AppColors.primary : AppColors.hairline,
              shape: BoxShape.circle,
            ),
          ),
      ],
    );
  }
}

/// pen `Anhq1`: primary-wash, 모서리 24, 안쪽 20, 줄 사이 6.
class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.number, required this.question});

  final int number;
  final PairGameQuestion question;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final topic = _topicLabel(l10n, question.topic);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: AppColors.primaryWash, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          // pen `YNTkG` 12 / 700 primary-text, 렌더 16
          Text(
            topic == null
                ? l10n.pairGameQuestionNumber(number: number)
                : l10n.pairGameQuestionEyebrow(number: number, topic: topic),
            style: pairGameSmallText.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryText),
          ),
          // pen `Vzrre` 24 / 800 ink, 줄높이 속성 없음 · 렌더 33. 굵기는 700(DESIGN.md 굵기 400~700, 게임1 결정).
          Text(
            l10n.pairGameQuestion(optionA: question.optionA, optionB: question.optionB),
            style: AppTypography.headline.copyWith(
              fontWeight: FontWeight.w700,
              height: 33 / 24,
              letterSpacing: 0,
              color: AppColors.ink,
            ),
          ),
          // pen `w9UTj` 14 muted, 렌더 19
          Text(
            l10n.pairGameQuestionSubtitle,
            style: AppTypography.bodySmall.copyWith(height: 19 / 14, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  /// 서버 주제(DB check 5개). 모르는 주제가 오면 번호만 적는다 — 새 주제가 생겨도 옛 앱이 깨지지 않게.
  static String? _topicLabel(AppLocalizations l10n, String topic) => switch (topic) {
        'date' => l10n.pairGameTopicDate,
        'food' => l10n.pairGameTopicFood,
        'rest' => l10n.pairGameTopicRest,
        'habit' => l10n.pairGameTopicHabit,
        'love' => l10n.pairGameTopicLove,
        _ => null,
      };
}

/// pen `l4J1J`: 「내 답은?」 + 10 + 선택지 두 개(사이 8).
class _AnswerArea extends StatelessWidget {
  const _AnswerArea({required this.question, required this.choice, required this.onChoose});

  final PairGameQuestion question;
  final String? choice;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        // pen `f7jhsw` 16 / 700 ink, 렌더 22
        Text(
          context.l10n.pairGameMyAnswer,
          style: AppTypography.bodyStrong.copyWith(
            fontWeight: FontWeight.w700,
            height: 22 / 16,
            letterSpacing: 0,
            color: AppColors.ink,
          ),
        ),
        // pen `JaFmF`: 160 두 개가 328 을 꼭 채운다 — 좁은 화면에서도 반씩 나누게 Expanded.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.xs,
          children: [
            Expanded(
              child: _Option(label: question.optionA, selected: choice == 'a', onTap: () => onChoose('a')),
            ),
            Expanded(
              child: _Option(label: question.optionB, selected: choice == 'b', onTap: () => onChoose('b')),
            ),
          ],
        ),
      ],
    );
  }
}

/// 선택지(pen QuizOption 꺼짐 `gKF8S` · 켜짐 `x1YaFP`): 56, 안쪽 [0,12], 모서리 14.
class _Option extends StatelessWidget {
  const _Option({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      // 눌림 효과가 선택지 모양을 따르게 자기 Material 이 칠한다(COMMON §4-2).
      child: Material(
        color: selected ? AppColors.primaryWash : AppColors.canvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: selected ? const BorderSide(color: AppColors.primary, width: 2) : const BorderSide(color: AppColors.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  if (selected) const Icon(AppIcons.check, size: 16, color: AppColors.primary),
                  // 16 / 600 ink(켜짐 700 primary-text), 줄높이 속성 없음 · 렌더 22.
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyStrong.copyWith(
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                        height: 22 / 16,
                        letterSpacing: 0,
                        color: selected ? AppColors.primaryText : AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';
import 'package:campus_mate/pair_game/view/pair_game_card_frame.dart';
import 'package:flutter/material.dart';

/// 한 판 질문 수. 결과 제목 「5개 중 N개」 · 「다른 답 N개」 가 쓴다(서버도 5개 고정).
const int pairGameQuestionCount = 5;

/// 결과 카드(pen `SKUHJ`, 같은 답 0개는 31-① `krv2v`). 둘이 같은 답만 보여 주고 다른 답은 개수만 적는다.
/// Body 는 가운데 정렬(대장 결정 11) — 같은 답 줄만 248 을 꽉 채운다.
class PairGameResultCard extends StatelessWidget {
  const PairGameResultCard({required this.result, super.key});

  final PairGameResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final others = pairGameQuestionCount - result.sameCount;
    return PairGameCardFrame(
      children: [
        // pen `A1DmO`: 그림 `dipJg` · 머리 `ARpwM` · 제목 `PGIrh`
        PairGameCardHero(
          art: pairGameResultArt,
          eyebrow: pairGameEyebrow(l10n.pairGameResultEyebrow, AppColors.primaryText),
          title: l10n.pairGameResultTitle(total: pairGameQuestionCount, same: result.sameCount),
        ),
        // pen `CQDBT`
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            spacing: AppSpacing.xs,
            children: [
              // pen `tx6sV` 13 → 짝수 14(대장 결정 1). 줄높이 속성 없음, 렌더 18/13.
              Text(
                result.sameCount == 0 ? l10n.pairGameResultNoneSubtitle : l10n.pairGameResultSubtitle,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(height: 18 / 13, color: AppColors.body),
              ),
              for (final same in result.same) PairGameSameRow(same: same),
              // pen `H2zA7s`. 5개 다 같으면 「다른 답 0개」 는 뜻이 없어 그리지 않는다(pen 에 없는 경우).
              if (others > 0)
                Text(
                  l10n.pairGameResultOthers(count: others),
                  textAlign: TextAlign.center,
                  style: pairGameSmallText.copyWith(color: AppColors.muted),
                ),
              // pen `BG7P1` 보상 알약. 이번 판에 내가 하트를 못 받았으면(한 주 상한) 줄이 없다.
              if (result.myHearts > 0) _RewardPill(hearts: result.myHearts),
            ],
          ),
        ),
      ],
    );
  }
}

/// 같은 답 한 줄(pen `SVukl` · `pYpZE` · `v9vaY`): surface-soft, 모서리 14, 안쪽 [10,12], 하트 20 + 10 + 글자 두 줄(간격 2).
class PairGameSameRow extends StatelessWidget {
  const PairGameSameRow({required this.same, super.key});

  final PairGameSame same;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 10),
      decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Row(
        spacing: 10,
        children: [
          const Icon3d(AppIcon3d.heart, size: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                // pen `e37vtM` 12 muted
                Text(
                  l10n.pairGameQuestion(optionA: same.optionA, optionB: same.optionB),
                  style: pairGameSmallText.copyWith(color: AppColors.muted),
                ),
                // pen `vJta9` 15 / 700 → 짝수 16(대장 결정 1). 줄높이 속성 없음, 렌더 20/15.
                Text(
                  l10n.pairGameResultAnswer(answer: same.choice == 'a' ? same.optionA : same.optionB),
                  style: AppTypography.bodyStrong.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 20 / 15,
                    letterSpacing: 0,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 보상 알약(pen `BG7P1`): primary-wash, 알약, 안쪽 [6,10], 하트 14 + 6 + 12/700 primary-text.
class _RewardPill extends StatelessWidget {
  const _RewardPill({required this.hearts});

  final int hearts;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: AppColors.primaryWash, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          const Icon3d(AppIcon3d.heart, size: 14),
          Flexible(
            child: Text(
              context.l10n.pairGameResultHearts(count: hearts),
              style: pairGameSmallText.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryText),
            ),
          ),
        ],
      ),
    );
  }
}

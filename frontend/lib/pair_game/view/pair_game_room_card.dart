import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/pair_game/view/pair_game_card_frame.dart';
import 'package:flutter/material.dart';

/// 내가 다 고르고 상대를 기다리는 카드(pen `q8RHiG`, 화면 29-C ④ `lsAZu`).
class PairGameWaitingCard extends StatelessWidget {
  const PairGameWaitingCard({required this.partnerNickname, super.key});

  final String partnerNickname;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PairGameCardFrame(
      children: [
        // pen `HUbAe`
        PairGameCardHero(art: pairGameCardArt, eyebrow: const _SparkleEyebrow(), title: l10n.pairGameWaitingTitle),
        // pen `AhDUX`
        _CardBody(
          children: [
            // pen `ZxnqY`: `P4DZC` 나 완료 · `eBkBP` 상대 고르는 중
            _ChipRow(
              children: [
                PairGameChip(icon: AppIcon3d.badgeCheck, label: l10n.pairGameChipMeDone, done: true),
                PairGameChip(
                  icon: AppIcon3d.clock,
                  label: l10n.pairGameChipPartnerChoosing(nickname: partnerNickname),
                  done: false,
                ),
              ],
            ),
            // pen `P4Vu5R`
            _BodyText(l10n.pairGameWaitingBody(nickname: partnerNickname)),
            // pen `tqsio`
            _Footnote(icon: AppIcon3d.clock, text: l10n.pairGameExpiryNote),
          ],
        ),
      ],
    );
  }
}

/// 상대가 다 고르고 내 차례인 카드(pen `ZVO6F`, 화면 29-C ⑤ `RNtFr`).
class PairGameJoinCard extends StatelessWidget {
  const PairGameJoinCard({required this.partnerNickname, required this.onJoin, super.key});

  final String partnerNickname;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PairGameCardFrame(
      children: [
        // pen `BKIlX`
        PairGameCardHero(
          art: pairGameCardArt,
          eyebrow: const _SparkleEyebrow(),
          title: l10n.pairGameJoinTitle(nickname: partnerNickname),
        ),
        // pen `B65sN`
        _CardBody(
          children: [
            // pen `VbxRD`: `swM4T` 상대 완료 · `awEdM` 나 아직
            _ChipRow(
              children: [
                PairGameChip(
                  icon: AppIcon3d.badgeCheck,
                  label: l10n.pairGameChipPartnerDone(nickname: partnerNickname),
                  done: true,
                ),
                PairGameChip(icon: AppIcon3d.clock, label: l10n.pairGameChipMeNotYet, done: false),
              ],
            ),
            // pen `LwOEP`
            _BodyText(l10n.pairGameJoinBody),
            // pen `sxTfs`
            AppButton(label: l10n.pairGameJoin, onPressed: onJoin),
            // pen `UVz1L`
            _Footnote(icon: AppIcon3d.heart, text: l10n.pairGameHeartsRule),
          ],
        ),
      ],
    );
  }
}

/// 3일 안에 둘 다 고르지 않아 닫힌 카드(pen `p8Zft`). 다른 카드와 달리 가로 한 줄 · surface-soft.
class PairGameClosedCard extends StatelessWidget {
  const PairGameClosedCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      width: 280,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(AppRadius.lg)),
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        spacing: AppSpacing.sm,
        children: [
          // pen `YyFAe`
          const Icon3d(AppIcon3d.clock, size: 36),
          // pen `LSXKs`
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                // pen `P3NvN`
                pairGameEyebrow(l10n.pairGameTitle, AppColors.muted),
                // pen `JWboU` 15 / 700 / 1.3 → 짝수 16(대장 결정 1).
                Text(
                  l10n.pairGameClosedTitle,
                  style: AppTypography.bodyStrong.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    letterSpacing: 0,
                    color: AppColors.body,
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

/// Hero 머리 줄(pen `X8WFfG` · `msfle`): 반짝임 16 + 4 + 「우리 통할까?」.
class _SparkleEyebrow extends StatelessWidget {
  const _SparkleEyebrow();

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: AppSpacing.xxs,
      children: [
        const Icon3d(AppIcon3d.sparkles, size: 16),
        Flexible(child: pairGameEyebrow(context.l10n.pairGameTitle, AppColors.primaryText)),
      ],
    );
  }
}

/// 카드 아랫부분: 안쪽 16, 줄 사이 12.
class _CardBody extends StatelessWidget {
  const _CardBody({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpacing.sm, children: children),
    );
  }
}

/// 칩 두 개 사이 8. 닉네임이 길면 다음 줄로 넘긴다.
class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: AppSpacing.xs, runSpacing: AppSpacing.xs, children: children);
  }
}

/// 보조 글: pen 13 / 1.4 / body → 짝수 14(대장 결정 1).
class _BodyText extends StatelessWidget {
  const _BodyText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: AppTypography.bodySmall.copyWith(height: 1.4, color: AppColors.body));
  }
}

/// 안내 줄: 3D 14 + 6 + 12 muted.
class _Footnote extends StatelessWidget {
  const _Footnote({required this.icon, required this.text});

  final AppIcon3d icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 6,
      children: [
        Icon3d(icon, size: 14),
        Flexible(child: Text(text, style: pairGameSmallText.copyWith(color: AppColors.muted))),
      ],
    );
  }
}

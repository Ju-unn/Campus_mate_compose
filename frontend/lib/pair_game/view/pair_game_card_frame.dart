import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:flutter/material.dart';

/// 시트 · 기다리는 중 · 나도 하기 카드 그림(pen 시트 `Y9urLr` · 카드 `uAtCD` · `iS0oy`, 코랄 투표함 — 사용자가 고른 새 그림).
/// 그림은 이 상수 한 곳에서만 읽는다(대장 결정 7).
const AppIcon3d pairGameCardArt = AppIcon3d.voteCoral;

/// 결과 카드 그림(pen `dipJg`, 코랄 반짝임 — 사용자가 고른 새 그림). 대장 결정 7 — 이 상수 한 곳에서만 읽는다.
const AppIcon3d pairGameResultArt = AppIcon3d.sparklesCoral;

/// 방 안 카드 이름표 · 칩 · 안내 줄 글자(pen 12 / 렌더 16). 굵기만 곳마다 다르다.
final TextStyle pairGameSmallText = AppTypography.caption.copyWith(height: 16 / 12);

/// 방 안 카드 껍데기(pen `q8RHiG` · `ZVO6F` · `SKUHJ` 공통): 너비 280, 세로, 모서리 24, 흰 바탕, hairline 1, 안을 자른다.
class PairGameCardFrame extends StatelessWidget {
  const PairGameCardFrame({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 280,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: AppColors.canvas, borderRadius: BorderRadius.circular(AppRadius.lg)),
      // 테두리를 위에 그린다 — Hero 의 분홍 바탕이 테두리를 덮지 않고 280 을 다 채운다.
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// 카드 윗부분(pen `HUbAe` · `BKIlX` · `A1DmO`): primary-wash, 안쪽 [16,16,14,16], 그림 52 + 12 + 글자 묶음(간격 4).
class PairGameCardHero extends StatelessWidget {
  const PairGameCardHero({required this.art, required this.eyebrow, required this.title, super.key});

  final AppIcon3d art;
  final Widget eyebrow;
  final String title;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.primaryWash,
      child: Padding(
        // pen 아래만 14.
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 14),
        child: Row(
          children: [
            Icon3d(art, size: 52),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xxs,
                children: [
                  eyebrow,
                  // pen 17 / 800 / 1.3 → 짝수 18(대장 결정 1) · 700(DESIGN.md 굵기 400~700, 게임1 결정).
                  Text(
                    title,
                    style: AppTypography.subNavTitle.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 카드 상태 칩(pen `P4DZC` · `eBkBP` · `swM4T` · `awEdM`): 알약, 안쪽 [6,10], 3D 16 + 6 + 12/700.
class PairGameChip extends StatelessWidget {
  const PairGameChip({required this.icon, required this.label, required this.done, super.key});

  final AppIcon3d icon;
  final String label;

  /// 끝낸 쪽 = primary-wash · primary-text, 아직 = surface-soft · muted.
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: done ? AppColors.primaryWash : AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon3d(icon, size: 16),
          Flexible(
            child: Text(
              label,
              style: pairGameSmallText.copyWith(
                fontWeight: FontWeight.w700,
                color: done ? AppColors.primaryText : AppColors.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 카드 머리 줄 글자(pen `p1jlV` · `ARpwM` · `P3NvN`): 12 / 700.
Text pairGameEyebrow(String text, Color color) =>
    Text(text, style: pairGameSmallText.copyWith(fontWeight: FontWeight.w700, color: color));

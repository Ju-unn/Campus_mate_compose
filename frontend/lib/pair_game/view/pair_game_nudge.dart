import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:flutter/material.dart';

/// 새 방 입력창 위 안내 줄(pen `Pa9KQ` 틀 [0,16,8,16] → `FCIAd` ChatGameNudge). 누르면 게임 버튼과 같다.
class PairGameNudge extends StatelessWidget {
  const PairGameNudge({required this.onTap, super.key});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
      child: Center(
        // 알약을 자기 Material 이 칠해야 눌림 효과가 알약 모양으로 함께 움직인다(COMMON §4-2).
        child: Material(
          color: AppColors.primaryWash,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              // pen 높이 40. 글자가 두 줄이 되면(좁은 화면 · 큰 글자) 알약이 같이 늘어난다.
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    // pen `BgMMN`
                    const Icon(AppIcons.game, size: 16, color: AppColors.primary),
                    // pen `ofABR` 13 / 600 → 짝수 14(대장 결정 1). 줄높이 속성 없음, 렌더 18/13.
                    // 두 줄까지 — 큰 글자(2.0 배율)에서 세 줄이 되면 빈 방 목록 자리가 54 로 줄어 첫 입장 카드를 못 누른다.
                    Flexible(
                      child: Text(
                        context.l10n.pairGameNudge,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSmall.copyWith(color: AppColors.primaryText, height: 18 / 13),
                      ),
                    ),
                    // pen `J5Gq0l`
                    const Icon(AppIcons.chevronRight, size: 14, color: AppColors.primaryText),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

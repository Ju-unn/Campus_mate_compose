import 'package:campus_mate/common/widgets/pressable.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/router/app_routes.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/fortune/view/fortune_images.dart';
import 'package:campus_mate/fortune/viewmodel/fortune_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 홈 포춘쿠키 카드 — 시험이 크기 · 자리를 재는 표식.
const Key fortuneHomeCardKey = ValueKey('fortune-home-card');

/// 홈 포춘쿠키 한 줄 카드(설계서 §6.1, pen `MFVjq` · `Qbm6d`). ① 깨기 전 · ② 깬 뒤 두 상태가 같은 모양 · 같은 높이(78)이고,
/// 카드 어디를 눌러도 포춘쿠키 화면으로 간다 — 알약(높이 34)은 44 에 못 미쳐 카드 전체가 누름 칸이다.
/// 오늘을 못 읽었거나 읽는 중이면 그리지 않는다(홈 다른 블록은 그대로). 글자 13 은 짝수 기준(DESIGN §3.2)으로 14 다.
class FortuneHomeCard extends ConsumerWidget {
  const FortuneHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(fortuneViewModelProvider).today;
    if (today == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final opened = today.opened;
    return Pressable(
      onTap: () => context.push(AppRoutes.fortune),
      child: Container(
        key: fortuneHomeCardKey,
        // pen 안쪽 [14,16] — Flutter 는 선(1)을 안쪽 여백에 더하므로 1 씩 뺀다(높이 78 = 50 + 14 × 2).
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 15),
        decoration: BoxDecoration(
          color: AppColors.canvas,
          border: Border.all(color: AppColors.hairline),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Row(
          children: [
            // 64×50 칸 — 닫힌 쿠키 pen `x1BrWE` 64×50, 열린 쿠키 pen `qYGk7` 64×34 는 칸 `r7hsl` 가운데(0,8).
            SizedBox(
              width: 64,
              height: 50,
              child: Center(
                child: Image.asset(
                  opened ? fortuneCookieOpenAsset : fortuneCookieClosedAsset,
                  width: 64,
                  height: opened ? 34 : 50,
                  excludeFromSemantics: true,
                ),
              ),
            ),
            const SizedBox(width: 14),
            // 글자가 커지면(시스템 글꼴 확대) 두 줄을 함께 줄여 한 줄 · 높이 78 을 지킨다.
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                // pen `BjugN` 세로 · 사이 2.
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    // pen `sRjG5` · `lDeRa` 16/700 ink.
                    Text(
                      opened ? l10n.fortuneHomeDoneTitle : l10n.fortuneHomeTitle,
                      style: AppTypography.button.copyWith(color: AppColors.ink),
                    ),
                    // pen `XHRsk` · `tR7Wz` 13/400 muted.
                    Text(
                      opened ? l10n.fortuneHomeDoneSub : l10n.fortuneHomeSub,
                      style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            // pen `Yiz3u` · `CrM6l` 52×34 · 좌우 14 · 알약, 글 `OzLD9` · `MceDb` 13/700.
            Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: opened ? AppColors.primaryWash : AppColors.primary,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Text(
                opened ? l10n.fortuneHomeView : l10n.fortuneHomeBreak,
                style: AppTypography.labelSmall.copyWith(
                  fontWeight: FontWeight.w700,
                  color: opened ? AppColors.primaryText : AppColors.onPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

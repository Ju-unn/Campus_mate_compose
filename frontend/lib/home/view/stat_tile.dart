import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_elevation.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:flutter/material.dart';

/// 그림 칸 44 안에 3D 그림 40(pen `sXonR` · `QShQ4`).
const double _artSlot = 44;
const double _artSize = 40;

/// 그림 칸 · 숫자 · 라벨 사이(pen `BeClX` gap 2)
const double _gap = 2;

/// 타일 최소 높이(pen `BeClX` 112) — 글자를 키우면 늘어난다.
const double _minHeight = 112;

/// 홈 통계 줄 `X5WJO` 의 한 칸 — pen 타일 마스터 `BeClX`(HomeStatsTile v2, 28-A). 누르지 않는다.
/// canvas · 모서리 14 · 테두리 없음 · 바깥 그림자 [AppElevation.homeTileLow] · 좌우 4 · 세로 가운데 gap 2:
/// 그림 칸 44(3D 그림 40, [zoom] 배 크기로 그려 40 사각형에서 자른다) → 숫자 24/700 primaryText → 라벨 12/600 muted lh1.4.
class StatTile extends StatelessWidget {
  const StatTile({required this.icon, required this.value, required this.label, this.zoom = 1, super.key});

  final AppIcon3d icon;
  final String value;
  final String label;

  /// pen 그림 채움 transform 의 배율(가운데 기준) — 그림 파일 둘레 여백이 달라 그림마다 다르다(보냄 1.25 · 가입 1.16 · 대화 1).
  final double zoom;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: _minHeight),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(AppRadius.md),
        boxShadow: AppElevation.homeTileLow,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox.square(
            dimension: _artSlot,
            // pen 처럼 그림 사각형 40 에서 자른다. 키운 그림은 늘리지 않고 그 크기로 그려 Icon3d 가 그 크기로 풀어 둔다(흐림 없음).
            child: Center(
              child: ClipRect(
                child: SizedBox.square(
                  dimension: _artSize,
                  child: OverflowBox(
                    maxWidth: _artSize * zoom,
                    maxHeight: _artSize * zoom,
                    child: Icon3d(icon, size: _artSize * zoom),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: _gap),
          // 숫자가 길어져도 줄을 바꾸지 않고 칸 안에서 줄인다. softWrap 을 꺼야 IntrinsicHeight 가 두 줄로 세지 않는다.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, softWrap: false, style: AppTypography.headline.copyWith(color: AppColors.primaryText)),
          ),
          const SizedBox(height: _gap),
          Text(
            label,
            textAlign: TextAlign.center,
            style: AppTypography.caption.copyWith(fontWeight: FontWeight.w600, height: 1.4, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

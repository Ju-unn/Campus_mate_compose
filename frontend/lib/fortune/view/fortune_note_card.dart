import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/fortune/model/data/fortune_today.dart';
import 'package:flutter/material.dart';

/// 결과 화면 쪽지 카드(pen `fYmQn`, 설계서 §6.3). 「오늘의 쪽지」 → 한마디 → 설명 → 「행운」 칩 2개(장소 · 시간)
/// → 「재미로 보는 운세예요」, 안쪽 20 · 사이 12. 글자 13 은 짝수 기준(DESIGN §3.2)으로 14 다.
class FortuneNoteCard extends StatelessWidget {
  const FortuneNoteCard({required this.note, super.key});

  final FortuneNote note;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      width: double.infinity,
      // pen 안쪽 20 — Flutter 는 선(1)을 안쪽 여백에 더하므로 1 을 뺀다(글 폭 288 = 328 − 20 × 2).
      padding: const EdgeInsets.all(AppSpacing.card - 1),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        border: Border.all(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          // pen `iJ1sF` 13/700 primary-text.
          Text(
            l10n.fortuneNoteEyebrow,
            style: AppTypography.labelSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryText),
          ),
          // pen `FYXuX` 20/800/1.35 ink — 굵기는 DESIGN 규칙(400~700)으로 700.
          Text(
            note.headline,
            style: AppTypography.navTitle.copyWith(height: 1.35, color: AppColors.ink),
          ),
          // pen `BJ04S` 14/400/1.6 body.
          Text(note.body, style: AppTypography.bodySmall.copyWith(height: 1.6, color: AppColors.body)),
          // pen `kuIGK` 세로 가운데 · 사이 8. 큰 글씨에서 한 줄에 안 들어가면 칩이 다음 줄로 내려간다.
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // pen `LVmnP` 13/600 muted.
              Text(l10n.fortuneLucky, style: AppTypography.labelSmall.copyWith(color: AppColors.muted)),
              _LuckyChip(AppIcons.mapPin, note.place), // pen `GjQJq`
              _LuckyChip(AppIcons.alarmClock, note.timeLabel), // pen `o81sZ`
            ],
          ),
          // pen `DBTME` 12/400 muted.
          Text(l10n.fortuneDisclaimer, style: AppTypography.caption.copyWith(color: AppColors.muted)),
        ],
      ),
    );
  }
}

/// 행운 칩(pen 마스터 `WzXvK`) — #F7F7F7 채움 · 알약 · [8,12] · 아이콘 14 primary → 6 → 14/600/1.2 ink.
/// 마스터의 채움을 그대로 쓴다(분홍은 깨기 화면 연속 칩만 덮어썼다).
class _LuckyChip extends StatelessWidget {
  const _LuckyChip(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.primary),
          const SizedBox(width: 6),
          Flexible(child: Text(label, style: AppTypography.labelSmall.copyWith(color: AppColors.ink))),
        ],
      ),
    );
  }
}

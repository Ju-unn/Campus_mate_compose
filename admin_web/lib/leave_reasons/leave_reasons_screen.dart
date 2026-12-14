import 'package:campus_mate_admin/leave_reasons/leave_reason_item.dart';
import 'package:campus_mate_admin/leave_reasons/leave_reasons_controller.dart';
import 'package:campus_mate_admin/theme/admin_colors.dart';
import 'package:campus_mate_admin/theme/admin_spacing.dart';
import 'package:campus_mate_admin/theme/admin_typography.dart';
import 'package:campus_mate_admin/widgets/admin_chip.dart';
import 'package:campus_mate_admin/widgets/admin_table.dart';
import 'package:campus_mate_admin/widgets/load_states.dart';
import 'package:campus_mate_admin/widgets/stat_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A12 탈퇴 사유(pen 28-E U3iOiI · 1440×1214, 내용이 길어 세로로 스크롤). 읽기 전용 — 사람을 가리키는 칸이 없다.
/// 내용 32 안쪽 · 세로 24: 기간 칩 줄(IJ7MA) → 요약 카드 2장(JFcGI, 사이 16) → 「사유별 집계 · 많은 순」 → 표(oAAf8) → 반올림 안내
/// → 「「기타」 직접 쓴 글」 → 표(PwpDc) → 맨 아래 안내(wCPDH). 받는 중 · 못 받음 · 빈 목록은 다른 화면과 같은 공용 블록.
class LeaveReasonsScreen extends ConsumerWidget {
  const LeaveReasonsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(leavePeriodProvider);
    final summary = ref.watch(leaveReasonsProvider);
    final data = summary.value;
    final children = <Widget>[
      _Periods(selected: period, onSelect: ref.read(leavePeriodProvider.notifier).select),
      if (summary.hasError)
        ErrorBlock('탈퇴 사유를 불러오지 못했어요', onRetry: ref.read(leaveReasonsProvider.notifier).retry)
      else if (summary.isLoading || data == null)
        const LoadingBlock('탈퇴 사유를 불러오고 있어요')
      else ...[
        _SummaryRow(summary: data, period: period),
        _title('사유별 집계 · 많은 순'),
        _ReasonTable(summary: data),
        _note('비율은 반올림이라 합이 100% 와 조금 다를 수 있어요'),
        _title('「기타」 직접 쓴 글'),
        if (data.others.isEmpty)
          const EmptyBlock('직접 쓴 글이 없어요')
        else ...[
          AdminTable(
            key: const ValueKey('leave-others-table'),
            columns: const [160, 0],
            fillLast: true,
            heads: const ['날짜', '글'],
            rows: [
              for (final other in data.others)
                AdminTableRow(cells: [AdminCellText(other.withdrawnOn), AdminCellText(other.text)]),
            ],
          ),
          _note('최신순 · 최대 50건 · 날짜만 저장해요 (익명이라 몇 시에 썼는지, 누가 썼는지 남기지 않아요)'),
        ],
      ],
    ];
    return Padding(
      padding: const EdgeInsets.all(AdminSpacing.xl),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, child) in children.indexed) ...[if (i > 0) const SizedBox(height: AdminSpacing.lg), child],
          ],
        ),
      ),
    );
  }

  static Widget _title(String text) {
    return Semantics(
      header: true,
      child: Text(text, style: AdminTypography.md.copyWith(fontWeight: FontWeight.w700, height: AdminTypography.mdBox, color: AdminColors.ink)),
    );
  }

  static Widget _note(String text) => Text(text, style: AdminTypography.xs.copyWith(height: AdminTypography.xsBox, color: AdminColors.muted));
}

/// 기간 칩 줄(IJ7MA): 최근 30일 · 최근 90일 · 전체, 사이 8
class _Periods extends StatelessWidget {
  const _Periods({required this.selected, required this.onSelect});

  final LeavePeriod selected;
  final ValueChanged<LeavePeriod> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, period) in LeavePeriod.values.indexed) ...[
          if (i > 0) const SizedBox(width: AdminSpacing.xs),
          AdminChip(label: period.label, selected: period == selected, onTap: () => onSelect(period)),
        ],
      ],
    );
  }
}

/// 요약 카드 2장(Web/StatCard): 탈퇴 수 + 직전 같은 기간(전체면 줄 없음) · 사유를 고른 비율 + "N명이 고름 · M명 건너뜀".
/// 링크줄은 web-muted(pen override).
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.summary, required this.period});

  final LeaveReasonSummary summary;
  final LeavePeriod period;

  @override
  Widget build(BuildContext context) {
    final previous = summary.previousTotal;
    final days = period.days;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch, // 글자가 커져 한 카드가 길어지면 둘이 같은 높이로
        children: [
          StatCard(
            label: '탈퇴 수 (${period.label})',
            value: '${summary.total}명',
            footer: previous == null || days == null ? null : _footer('직전 $days일 $previous명'),
          ),
          const SizedBox(width: AdminSpacing.md),
          StatCard(
            label: '사유를 고른 비율',
            value: summary.chosenRate,
            footer: _footer('${summary.chosen}명이 고름 · ${summary.skipped}명 건너뜀'),
          ),
        ],
      ),
    );
  }

  static Widget _footer(String text) => Text(text, style: AdminTypography.smStrong.copyWith(height: AdminTypography.smBox, color: AdminColors.muted));
}

/// 사유별 집계 표(oAAf8): 사유 300 · 수 100 · 비율 100 · 비중(남는 폭). 줄은 많은 순.
class _ReasonTable extends StatelessWidget {
  const _ReasonTable({required this.summary});

  final LeaveReasonSummary summary;

  @override
  Widget build(BuildContext context) {
    return AdminTable(
      key: const ValueKey('leave-table'),
      columns: const [300, 100, 100, 0],
      fillLast: true,
      heads: const ['사유', '수', '비율', '비중'],
      rows: [
        for (final row in summary.ranked)
          AdminTableRow(cells: [
            AdminCellText(row.label),
            AdminCellText('${row.count}명'),
            AdminCellText(summary.ratioOf(row.count)),
            _Bar(name: row.reason ?? 'skip', fraction: summary.barOf(row.count), skip: row.isSkip),
          ]),
      ],
    );
  }
}

/// 막대 칸(oC2Lx): 트랙 폭 가득 · 높이 10 · web-primary-wash · 모서리 5, 막대 = 트랙 × [fraction] · web-primary(건너뜀만 web-disabled)
class _Bar extends StatelessWidget {
  const _Bar({required this.name, required this.fraction, required this.skip});

  final String name;
  final double fraction;
  final bool skip;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(5); // pen 막대 모서리 5 — 높이 10 의 반
    return LayoutBuilder(
      builder: (context, constraints) => Container(
        key: ValueKey('leave-track-$name'),
        width: constraints.maxWidth,
        height: 10,
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(color: AdminColors.primaryWash, borderRadius: shape),
        child: Container(
          key: ValueKey('leave-bar-$name'),
          width: constraints.maxWidth * fraction,
          height: 10,
          decoration: BoxDecoration(color: skip ? AdminColors.disabled : AdminColors.primary, borderRadius: shape),
        ),
      ),
    );
  }
}

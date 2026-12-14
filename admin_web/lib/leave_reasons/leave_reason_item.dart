/// 탈퇴 사유 집계(A12, pen 28-E) 데이터. 서버 모양은 backend/app/admin/leave_reasons.py(PR #845) — 숫자 · 날짜 · 기타 글만,
/// 사람을 가리키는 칸은 없다. 사유 글은 앱 탈퇴 사유 시트(pen 28-B ReasonSheet)와 같은 글자.
library;

import 'package:campus_mate_admin/reports/report_item.dart' show missingValue;

/// 기간 칩(pen IJ7MA). [days] 는 서버 쿼리 값, 전체는 null(쿼리 없음).
enum LeavePeriod {
  days30('최근 30일', 30),
  days90('최근 90일', 90),
  all('전체', null);

  const LeavePeriod(this.label, this.days);

  final String label;
  final int? days;
}

/// 사유 코드 → 글(앱 28-B 사유 7개 + 건너뜀은 28-E 값표). 모르는 코드는 그대로.
String leaveReasonLabel(String? code) {
  return switch (code) {
    'not_met' => '원하는 사람을 못 만났어요',
    'poor_matching' => '매칭이 잘 안 돼요',
    'found_partner' => '연인이 생겼어요',
    'hard_to_use' => '앱 쓰기가 불편해요',
    'cost' => '하트(결제)가 부담돼요',
    'privacy' => '개인정보가 걱정돼요',
    'other' => '기타 (직접 쓰기)',
    null => '건너뜀 (고르지 않음)',
    _ => code,
  };
}

/// 사유 한 줄. [reason] 이 null 이면 건너뜀(고르지 않음).
class LeaveReasonCount {
  const LeaveReasonCount({required this.reason, required this.count});

  final String? reason;
  final int count;

  bool get isSkip => reason == null;
  String get label => leaveReasonLabel(reason);
}

/// 「기타」에 직접 쓴 글 한 줄 — 날짜만 있다(서버가 시각 · 사람을 저장하지 않는다).
class LeaveReasonOther {
  const LeaveReasonOther({required this.withdrawnOn, required this.text});

  /// 한국 날짜 "2026-12-10" 그대로
  final String withdrawnOn;
  final String text;
}

class LeaveReasonSummary {
  const LeaveReasonSummary({required this.total, required this.chosen, required this.reasons, required this.others, required this.previousTotal});

  final int total;
  final int chosen;

  /// 서버 순서(앱 순서 7개 → 건너뜀), 0 건도 있다
  final List<LeaveReasonCount> reasons;

  /// 최신 순 최대 50(서버)
  final List<LeaveReasonOther> others;

  /// 바로 앞 같은 길이 기간의 수. 전체를 고르면 null.
  final int? previousTotal;

  int get skipped => total - chosen;

  /// 많은 순. 같으면 서버 순서 그대로(앱 순서, 건너뜀은 맨 뒤) — List.sort 는 안정 정렬이 아니라 차례 번호로 가른다.
  List<LeaveReasonCount> get ranked {
    final indexed = reasons.indexed.toList()..sort((a, b) => b.$2.count != a.$2.count ? b.$2.count.compareTo(a.$2.count) : a.$1.compareTo(b.$1));
    return [for (final (_, row) in indexed) row];
  }

  /// 합계 대비 비율, 반올림 "26%". 합계 0 이면 "—".
  String ratioOf(int count) => total == 0 ? missingValue : '${(count * 100 / total).round()}%';

  /// "사유를 고른 비율"
  String get chosenRate => ratioOf(chosen);

  /// 막대 길이(0~1) — 가장 많은 사유가 꽉 찬다(pen 폭 = 트랙 × 수 / 최댓값)
  double barOf(int count) {
    final most = reasons.fold(0, (m, r) => r.count > m ? r.count : m);
    return most == 0 ? 0 : count / most;
  }

  static LeaveReasonSummary fromJson(Object? json) {
    if (json case {
      'total': final int total,
      'chosen': final int chosen,
      'reasons': final List<Object?> reasons,
      'others': final List<Object?> others,
      'previous_total': final int? previousTotal,
    }) {
      return LeaveReasonSummary(
        total: total,
        chosen: chosen,
        reasons: [
          for (final row in reasons)
            if (row case {'reason': final String? reason, 'count': final int count})
              LeaveReasonCount(reason: reason, count: count)
            else
              throw const FormatException('탈퇴 사유 한 줄의 모양이 아니에요'),
        ],
        others: [
          for (final row in others)
            if (row case {'withdrawn_on': final String on, 'text': final String text})
              LeaveReasonOther(withdrawnOn: on, text: text)
            else
              throw const FormatException('기타 글 한 줄의 모양이 아니에요'),
        ],
        previousTotal: previousTotal,
      );
    }
    throw const FormatException('탈퇴 사유 집계의 모양이 아니에요');
  }
}

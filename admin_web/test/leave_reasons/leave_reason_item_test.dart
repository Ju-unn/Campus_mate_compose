import 'package:campus_mate_admin/leave_reasons/leave_reason_item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/leave_reason_fakes.dart';

/// 서버 모양(PR #845 backend/app/admin/leave_reasons.py)을 읽고, 화면 글자(pen 28-E · 사유 글은 28-B)를 만든다.
void main() {
  LeaveReasonSummary read(Map<String, Object?> json) => LeaveReasonSummary.fromJson(json);

  test('사유 코드 → 앱 탈퇴 사유 시트(28-B)와 같은 글, 건너뜀(null)은 "건너뜀 (고르지 않음)", 모르는 코드는 그대로', () {
    expect(
      leaveCodes.map(leaveReasonLabel),
      ['원하는 사람을 못 만났어요', '매칭이 잘 안 돼요', '연인이 생겼어요', '앱 쓰기가 불편해요', '하트(결제)가 부담돼요', '개인정보가 걱정돼요', '기타 (직접 쓰기)', '건너뜀 (고르지 않음)'],
    );
    expect(leaveReasonLabel('new_code'), 'new_code');
  });

  test('합계 · 고른 수 · 직전 기간 수 · 기타 글(날짜 글자 그대로)을 읽는다', () {
    final summary = read(leaveReasonsJson());

    expect((summary.total, summary.chosen, summary.skipped, summary.previousTotal), (23, 22, 1, 19));
    expect(summary.others.first.withdrawnOn, '2026-12-10');
    expect(summary.others.first.text, '다른 학교 사람이 너무 적어서 아쉬웠어요');
    expect(read(leaveReasonsJson(previousTotal: null)).previousTotal, isNull);
  });

  test('집계 줄은 많은 순, 같으면 앱 순서(서버 순서), 건너뜀은 같을 때 마지막 — pen 28-E 8줄', () {
    final ranked = read(leaveReasonsJson()).ranked;

    expect(ranked.map((r) => (r.label, r.count)), [
      ('연인이 생겼어요', 6),
      ('원하는 사람을 못 만났어요', 5),
      ('매칭이 잘 안 돼요', 3),
      ('앱 쓰기가 불편해요', 3),
      ('기타 (직접 쓰기)', 3),
      ('하트(결제)가 부담돼요', 1),
      ('개인정보가 걱정돼요', 1),
      ('건너뜀 (고르지 않음)', 1),
    ]);
    expect(ranked.last.isSkip, isTrue);
  });

  test('비율은 합계 대비 반올림 "26%", 고른 비율 22/23 → "96%", 합계 0 이면 둘 다 "—"', () {
    final summary = read(leaveReasonsJson());
    expect(summary.ratioOf(6), '26%');
    expect(summary.ratioOf(1), '4%');
    expect(summary.chosenRate, '96%');

    final empty = read(leaveReasonsJson(counts: const [0, 0, 0, 0, 0, 0, 0, 0], others: const []));
    expect(empty.ratioOf(0), '—');
    expect(empty.chosenRate, '—');
  });

  test('막대 길이 비율 = 수 / 가장 많은 수(가장 많은 사유가 꽉 참), 모두 0 이면 0', () {
    final summary = read(leaveReasonsJson());
    expect(summary.barOf(6), 1.0);
    expect(summary.barOf(3), 0.5);
    expect(read(leaveReasonsJson(counts: const [0, 0, 0, 0, 0, 0, 0, 0])).barOf(0), 0.0);
  });

  test('모양이 틀리면 FormatException', () {
    expect(() => read({'total': 1}), throwsFormatException);
    expect(() => read({...leaveReasonsJson(), 'reasons': [{'reason': 'cost'}]}), throwsFormatException);
  });

  test('기간 칩: 최근 30일 · 최근 90일 · 전체 — 서버 days 값', () {
    expect(LeavePeriod.values.map((p) => (p.label, p.days)), [('최근 30일', 30), ('최근 90일', 90), ('전체', null)]);
  });
}

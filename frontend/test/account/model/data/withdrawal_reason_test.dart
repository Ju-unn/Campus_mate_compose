import 'package:campus_mate/account/model/data/withdrawal_reason.dart';
import 'package:flutter_test/flutter_test.dart';

/// 서버 계약(`backend/app/account/leave_reason.py`): reason 은 7개 코드 또는 null(건너뜀), other_text 는 other 일 때만 ·
/// 앞뒤 공백을 뺀 1~200자(코드포인트). 어기면 서버가 422 로 탈퇴를 막으므로 앱이 늘 맞는 모양만 만든다.
void main() {
  test('사유 코드 7개는 서버 순서 · 글자 그대로다', () {
    expect(LeaveReason.values.map((reason) => reason.code), [
      'not_met',
      'poor_matching',
      'found_partner',
      'hard_to_use',
      'cost',
      'privacy',
      'other',
    ]);
  });

  test('건너뜀은 reason null · other_text null 한 줄이다', () {
    expect(const WithdrawalReason.skipped().toJson(), {'reason': null, 'other_text': null});
  });

  test('고른 사유는 코드만 보내고 글은 null 이다', () {
    expect(const WithdrawalReason.chosen(LeaveReason.poorMatching).toJson(), {'reason': 'poor_matching', 'other_text': null});
  });

  test('기타가 아니면 써 둔 글이 있어도 보내지 않는다(서버 422 방지)', () {
    expect(
      const WithdrawalReason.chosen(LeaveReason.cost, otherText: '남은 글').toJson(),
      {'reason': 'cost', 'other_text': null},
    );
  });

  test('기타 글은 앞뒤 공백을 걷어 보낸다', () {
    expect(
      const WithdrawalReason.chosen(LeaveReason.other, otherText: '  앱이 느려요 \n').toJson(),
      {'reason': 'other', 'other_text': '앱이 느려요'},
    );
  });

  test('기타 글이 비거나 공백뿐이면 null 이다', () {
    for (final text in ['', '   ', '\n']) {
      expect(
        WithdrawalReason.chosen(LeaveReason.other, otherText: text).toJson(),
        {'reason': 'other', 'other_text': null},
        reason: '"$text"',
      );
    }
  });

  test('기타 글은 200 코드포인트까지만 보낸다 — 이모지도 서버 len() 과 같게 센다', () {
    final long = '😀' * 201;

    final sent = WithdrawalReason.chosen(LeaveReason.other, otherText: long).toJson()['other_text']! as String;

    expect(sent.runes.length, 200);
    expect(sent, '😀' * 200);
  });
}

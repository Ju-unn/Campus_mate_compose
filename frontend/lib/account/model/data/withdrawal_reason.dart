/// 17 탈퇴 사유 보기 7개(pen 28-B, 화면 순서). [code] 는 서버 `backend/app/account/leave_reason.py` `LEAVE_REASONS` 와 글자까지 같다.
enum LeaveReason {
  notMet('not_met'),
  poorMatching('poor_matching'),
  foundPartner('found_partner'),
  hardToUse('hard_to_use'),
  cost('cost'),
  privacy('privacy'),
  other('other');

  const LeaveReason(this.code);

  final String code;
}

/// 탈퇴 요청 본문 `withdrawal_reason` 한 칸. 건너뜀(「건너뛰기」 · 아무것도 안 고르고 「다음」)은 reason null 이고 서버가 "건너뜀" 한 줄로 센다.
/// 서버는 틀린 모양에 422 로 탈퇴를 막는다 — 그래서 [toJson] 이 늘 맞는 모양만 만든다: 글은 기타일 때만, 앞뒤 공백을 걷고, 비면 null,
/// 200 코드포인트까지(서버 len() 이 코드포인트로 센다).
class WithdrawalReason {
  const WithdrawalReason.skipped()
      : _reason = null,
        _otherText = '';

  const WithdrawalReason.chosen(LeaveReason this._reason, {this._otherText = ''});

  /// 기타 글 상한(서버 `OTHER_TEXT_MAX`).
  static const int otherTextMax = 200;

  final LeaveReason? _reason;
  final String _otherText;

  Map<String, Object?> toJson() => {'reason': _reason?.code, 'other_text': _cleanText()};

  String? _cleanText() {
    final text = _otherText.trim();
    if (_reason != LeaveReason.other || text.isEmpty) {
      return null;
    }
    return String.fromCharCodes(text.runes.take(otherTextMax));
  }
}

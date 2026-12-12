"""탈퇴 사유(12-12 사용자 결정, pen 28-B). 누가 썼는지 없이 익명으로 계속 보관한다 — 30일 정리 배치와 상관없다.

표 withdrawal_reasons 에는 사유 코드 · 기타 글 · 한국 날짜만 있다. 정확한 시각을 두지 않는 까닭은 profiles.withdrawn_at 과
맞춰 보면 누군지 알 수 있어서다. 기타 글은 로그에 쓰지 않는다.
"""
from pydantic import BaseModel

# 앱 문구 순서. 관리자 집계도 이 순서로 내고, 건너뜀(None)은 맨 뒤다.
LEAVE_REASONS = ("not_met", "poor_matching", "found_partner", "hard_to_use", "cost", "privacy", "other")
OTHER_TEXT_MAX = 200


class LeaveReason(BaseModel):
    # 제약 없이 받고 clean 이 검사한다 — 기본 422 가 기타 글을 응답에 되돌리지 않게.
    reason: str | None = None
    other_text: str | None = None


def clean(choice: LeaveReason) -> tuple[str | None, str | None] | None:
    """(사유, 기타 글) — 글은 앞뒤 공백을 걷고 비면 None. 틀린 코드 · 기타가 아닌데 글 · 200자 초과는 None(부르는 쪽이 422)."""
    text = (choice.other_text or "").strip() or None
    if choice.reason is not None and choice.reason not in LEAVE_REASONS:
        return None
    if text is not None and (choice.reason != "other" or len(text) > OTHER_TEXT_MAX):
        return None
    return choice.reason, text

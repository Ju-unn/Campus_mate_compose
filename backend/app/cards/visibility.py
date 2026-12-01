"""상대가 카드 화면에서 사라져야 하는가(조각 6). 카드 라우터와 유료 카드 제안(paid_offer) · 저녁 카드 광고(reminder)가 같은 판정을 쓴다 —
router 에 두면 paid_offer 가 router 를 import 해야 해서(router 도 paid_offer 를 부른다) 여기로 옮겼다.
아래 async 함수의 repo 는 CardRepository 다(fetch_block_partner_ids · fetch_contact_block_partner_ids ·
fetch_match_partner_ids · fetch_card_profile)."""


def is_active(profile: dict) -> bool:
    """정지 · 탈퇴 · 가입 중이 아닌가. 14c 상대 프로필(safety)도 같은 판정을 쓴다.
    status 칸이 없는 행은 active 로 읽는다 — 로그인 관문이 status 없는 행을 통과시키는 것과 같은 규칙이다."""
    return profile.get("status", "active") == "active"


def hidden_from_cards(other_id: str, profile: dict, blocked: set[str]) -> bool:
    """상대가 내 카드 화면에서 사라져야 하는가(조각 6) — 차단 · 지인 차단(어느 방향이든) · 정지 · 탈퇴 · 자동 가림.

    후보 SQL(PR 1)은 새 카드가 나가는 것을 막고, 여기는 **이미 나간 카드와 받은 수락**을 막는다 —
    차단한 상대의 수락을 눌러 매칭이 생기면 안 된다. 오늘 카드 · 카드 상세 · 결정 · 수락함 · 수락 응답 ·
    유료 카드 제안이 같이 쓴다."""
    return other_id in blocked or not is_active(profile) or bool(profile.get("auto_hidden_at"))


async def blocked_partners(repo, owner_id: str, others: list[str]) -> set[str]:
    """hidden_from_cards 의 `blocked` — 차단한 · 차단당한 사람 전부와, others 중 지인 차단으로 이어진 사람(결정 8 ②:
    나중에 지인 차단해도 이미 받은 카드 · 수락이 양쪽에서 바로 사라진다). 요청마다 한 번 읽는다.
    지인 차단은 카드 · 수락에만 건다 — 이미 매칭된 방 · 14c · 지인 리뷰는 일반 차단만 본다."""
    return await repo.fetch_block_partner_ids(owner_id) | await repo.fetch_contact_block_partner_ids(owner_id, others)


async def hidden_partners(repo, owner_id: str, others: list[str]) -> set[str]:
    """내 카드(오늘 목록 · 상세 · 결정)에서 숨길 사람 — 차단 · 지인 차단에 이미 매칭된 상대를 더한다.
    07:00 지급 뒤 다른 경로(받은 신청 수락)로 매칭되면 그 카드는 더 볼 것도 답할 것도 없다."""
    return await blocked_partners(repo, owner_id, others) | await repo.fetch_match_partner_ids(owner_id)


async def shown_cards(repo, cards: list[dict], hidden: set[str]) -> list[tuple[dict, dict]]:
    """오늘 탭에 실제로 보일 카드와 그 상대의 카드 앞면 프로필(카드 순서 그대로). 오늘 탭과 저녁 카드 광고(cards/reminder.py)가
    같이 쓴다 — 광고가 "볼 카드가 없는" 사람에게 가지 않게.
    ponytail: 카드마다 프로필을 읽는 N+1 이다(조각 4 부터). 살아 있는 카드는 몇 장뿐이라 이대로 두고,
    수십 장이 되면 target_id in (...) 한 번으로 접는다."""
    shown = []
    for card in cards:
        profile = await repo.fetch_card_profile(card["target_id"])
        if not hidden_from_cards(card["target_id"], profile, hidden):
            shown.append((card, profile))
    return shown

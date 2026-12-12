import logging
from datetime import datetime

from app.cards.push import notify
from app.cards.visibility import hidden_partners, shown_cards
from app.core.logs import show_info
from app.core.time import SEOUL

logger = logging.getLogger(__name__)
# 배치 요약(INFO)이 Cloud Run 로그에 보이게 한다 — core/logs.py.
show_info(logger)

# 사용자가 고른 글자 그대로(2026-12-01). 광고 표시 · 수신 거부 방법을 담는다(정보통신망법 제50조).
TITLE = "(광고) 도착한 카드가 있어요"
BODY = "지금 확인해 보세요 · 수신 거부: 설정 → 알림"
# notify 가 보내기 직전에 이 이름의 스위치(notification_settings.marketing)를 한 번 더 본다.
# 설정에 없는 이름이면 켜진 것으로 읽혀 동의하지 않은 사람에게도 간다 — 바꾸지 않는다.
KIND = "marketing"
# 정보통신망법: 21시 ~ 다음날 8시에는 따로 동의받지 않은 광고를 보내지 않는다.
_AD_BLOCK_START_HOUR = 21
_AD_BLOCK_END_HOUR = 8


def _ads_forbidden(now: datetime) -> bool:
    hour = now.astimezone(SEOUL).hour
    return hour >= _AD_BLOCK_START_HOUR or hour < _AD_BLOCK_END_HOUR


async def send_card_reminders(card_repo, sender, now: datetime) -> dict:
    """매일 18:00 Asia/Seoul(Cloud Scheduler). 오늘 탭에 볼 카드가 있는 마케팅 동의자에게 광고 푸시 한 건씩.
    알림함에는 남기지 않고(push._INBOX_KINDS 에 없다) 조용한 시간 보관함에도 넣지 않는다(push._DEFERRED 에 없다).

    대상(마케팅 동의 ∩ 결정 안 한 카드가 있는 사람)만 사람마다 오늘 탭과 같은 판정(visibility.hidden_partners · shown_cards)으로
    보일 카드가 한 장이라도 있는지 본다 — 상대가 차단 · 매칭 · 정지 · 탈퇴 · 자동 가림인 카드만 남은 사람에게는 보내지 않는다.

    shortcut: "오늘 보냈다" 기록이 없어 같은 날 두 번 돌면 두 번 간다 — 스케줄러 재시도 0 · 손으로 다시 돌리지 않기로 막는다
    (DEPLOY.md). 재시도 0 이어도 Cloud Scheduler 가 아주 드물게 같은 실행을 두 번 보낼 수 있고 그때는 두 번 간다.
    막아야 할 일이 생기면 (profile_id, 날짜) 유일 표에 먼저 넣고 넣은 사람에게만 보내도록 바꾼다(DB 변경)."""
    counts = {"targets": 0, "sent": 0, "skipped": 0, "failed": 0, "no_visible_card": 0, "outside_ad_hours": 0}
    if _ads_forbidden(now):
        counts["outside_ad_hours"] = 1
        logger.info("저녁 카드 광고 배치 광고 금지 시각이라 접음 시각=%s", now.astimezone(SEOUL).strftime("%H:%M"))
        return counts

    cards_by_owner = await card_repo.fetch_undecided_cards_by_owner(now)
    targets = sorted(cards_by_owner.keys() & await card_repo.fetch_marketing_recipients())
    counts["targets"] = len(targets)
    for profile_id in targets:
        cards = cards_by_owner[profile_id]
        try:
            hidden = await hidden_partners(card_repo, profile_id, [card["target_id"] for card in cards])
            if not await shown_cards(card_repo, cards, hidden):
                counts["no_visible_card"] += 1
                continue
            # notify 는 DB 오류를 스스로 삼키고 0 을 돌려준다 — 그 사람은 아래에서 skipped 로 센다.
            delivered = await notify(card_repo, sender, profile_id, KIND, TITLE, BODY, {"route": "daily_card"}, now=now)
        except Exception:
            # 한 사람 때문에 뒷사람 알림까지 멈추지 않는다.
            logger.exception("카드 광고 알림 실패 profile=%s", profile_id)
            counts["failed"] += 1
            continue
        # 기기가 없거나 · 그새 스위치를 껐거나 · 정지됐거나 · notify 준비 중 DB 오류면 0 이 돌아온다.
        counts["sent" if delivered else "skipped"] += 1

    logger.info("저녁 카드 광고 배치 남은카드주인=%s 대상=%s 보일카드없음=%s 보냄=%s 건너뜀=%s 실패=%s",
                len(cards_by_owner), counts["targets"], counts["no_visible_card"], counts["sent"], counts["skipped"],
                counts["failed"])
    return counts

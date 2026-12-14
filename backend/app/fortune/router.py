"""포춘쿠키(설계서 §5): 오늘 쪽지 보기 · 깨기. 하루 = 한국 날짜(서버 시계). 하트 1개는 DB 함수가 기록과 한 트랜잭션에서 준다."""
import logging
import random
from datetime import date, datetime

import httpx
from fastapi import APIRouter, Depends, HTTPException

from app.core import errors
from app.core.deps import Caller, get_now, get_verified_caller
from app.core.time import SEOUL
from app.fortune.content import PLACES, TIMES
from app.fortune.picker import pick_message, streak_days
from app.fortune.repository import FortuneRepository

logger = logging.getLogger(__name__)

router = APIRouter()

# shortcut: 연속 일수는 최근 366줄로만 센다(1년 넘게 하루도 안 빠지면 366 에서 멈춘다), 그런 사람이 생기면 DB 에서 센다.
STREAK_ROWS = 366

_rng = random.Random()


def _repo(caller: Caller) -> FortuneRepository:
    return FortuneRepository(caller.settings.postgrest_url, caller.settings.supabase_service_role_key, caller.client)


def _today(now: datetime) -> date:
    return now.astimezone(SEOUL).date()


def _days(rows: list[dict]) -> list[date]:
    return [date.fromisoformat(row["day"]) for row in rows]


async def _note(repo: FortuneRepository, row: dict) -> dict:
    message = await repo.fetch_message(row["message_id"])
    return {"headline": message["headline"], "body": message["body"],
            "place": row["place"], "time_label": row["time_label"]}


def _unavailable(exc: httpx.HTTPError) -> HTTPException:
    logger.warning("포춘쿠키 DB 호출 실패 → 503 %s", type(exc).__name__)
    return HTTPException(status_code=503, detail=errors.AUTH_UNAVAILABLE)


@router.get("/fortune/today")
async def fortune_today(caller: Caller = Depends(get_verified_caller), now: datetime = Depends(get_now)) -> dict:
    today = _today(now)
    repo = _repo(caller)
    try:
        recent = await repo.fetch_recent(caller.profile_id, STREAK_ROWS)
        opened = bool(recent) and recent[0]["day"] == today.isoformat()
        note = await _note(repo, recent[0]) if opened else None
    except httpx.HTTPError as exc:
        raise _unavailable(exc) from None
    return {"day": today.isoformat(), "opened": opened, "streak_days": streak_days(_days(recent), today), "note": note}


@router.post("/fortune/today/open")
async def open_fortune(caller: Caller = Depends(get_verified_caller), now: datetime = Depends(get_now)) -> dict:
    today = _today(now)
    repo = _repo(caller)
    try:
        active = await repo.fetch_active_ids()
        recent = await repo.fetch_recent(caller.profile_id, max(len(active), STREAK_ROWS))
        if recent and recent[0]["day"] == today.isoformat():
            row, granted = recent[0], False
        else:
            message_id = pick_message(active, [r["message_id"] for r in recent], _rng)
            row = await repo.open(caller.profile_id, today, message_id, _rng.choice(PLACES), _rng.choice(TIMES))
            granted = row["granted"]
        note = await _note(repo, row)
    except httpx.HTTPError as exc:
        raise _unavailable(exc) from None
    return {"day": today.isoformat(), "note": note, "hearts_granted": 1 if granted else 0,
            "streak_days": streak_days([*_days(recent), today], today)}

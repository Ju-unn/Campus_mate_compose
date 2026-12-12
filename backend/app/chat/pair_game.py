"""우리 통할까? — 채팅방 둘이서 하는 게임(설계 docs/superpowers/specs/2026-12-12-pair-game-design.md).

질문 고르기 · 방 상태 · 결과 모으기는 순수 함수라 시험이 시계와 난수를 직접 넘긴다.
"""
import logging
import random
from datetime import datetime, timedelta

from app.cards.push import notify
from app.chat import gate
from app.core.time import SEOUL

logger = logging.getLogger(__name__)

# 질문 5개 = 이 순서대로 주제마다 하나(설계 §3-2).
TOPICS = ("date", "food", "rest", "habit", "love")
# 한 사람 한 주 시작 횟수(규칙 7). DB start_pair_game 의 pair_game_weekly_limit 과 같은 값이다.
WEEKLY_STARTS = 3
# 상대가 이만큼 안 고르면 알림 한 번(설계 §3-8). 닫힘(3일)은 DB 의 expires_at 이다.
REMIND_AFTER = timedelta(hours=24)
PUSH_TITLE = "우리 통할까?"
# 시작 · 끝 · 기다림 푸시(설계 §3-4 · 5 · 8, 글자는 12-12 사용자 확정). 새 메시지와 같은 kind(new_message)라 앱 스위치 · 누르면 방으로 가기가 그대로 된다.
STARTED_BODY = "{nickname} 님이 우리 통할까? 답을 다 골랐어요"
FINISHED_BODY = "{nickname} 님도 다 골랐어요. 결과를 확인해 보세요"
WAITING_BODY = "{nickname} 님이 우리 통할까? 답을 기다리고 있어요"
# 재촉 알림만 한국 시간 낮 12:00 ~ 밤 22:00 에 보낸다(12-12 사용자 결정). 그 밖이면 배치가 건너뛰고 낮 12시 배치가 보낸다.
# 시작 · 끝 푸시는 new_message 그대로 바로 간다.
_REMIND_HOURS = range(12, 22)


def week_start(now: datetime) -> datetime:
    """한국 시간 이번 주 월요일 0시 — DB start_pair_game 의 date_trunc('week', p_now at time zone 'Asia/Seoul') 과 같다."""
    local = now.astimezone(SEOUL)
    return (local - timedelta(days=local.weekday())).replace(hour=0, minute=0, second=0, microsecond=0)


def pick_questions(by_topic: dict[str, list[int]], seen: dict[int, datetime],
                   rng: random.Random) -> list[int]:
    """주제마다 두 사람 모두 안 본 질문 중 무작위 하나. 다 봤으면 가장 오래전에 본 것.

    `seen` = 질문 id → 둘 중 누군가 마지막으로 본 시각."""
    picked = []
    for topic in TOPICS:
        ids = by_topic[topic]
        unseen = [q for q in ids if q not in seen]
        picked.append(rng.choice(unseen) if unseen else min(ids, key=seen.__getitem__))
    return picked


def game_state(game: dict | None, my_answers: int, partner_answers: int, match: dict,
               mine: dict, partner: dict, now: datetime, me: str) -> dict | None:
    """방 응답의 `pair_game`(설계 §5). `result` 는 끝난 판에서 부르는 쪽이 채운다.

    끝난 판은 그 뒤 만료 · 나감이 와도 finished 로 남는다 — 둘 다 이미 본 결과가 방에서 사라지지 않게."""
    if game is None:
        return None
    if my_answers and partner_answers:
        status = "finished"
    elif (datetime.fromisoformat(game["expires_at"]) <= now or match["chat_closed_at"]
          or mine["left_at"] or gate.is_gone(partner)):
        status = "closed"
    else:
        status = "waiting_partner" if my_answers else "my_turn"
    return {"status": status, "started_by_me": game["started_by"] == me,
            "expires_at": game["expires_at"], "result": None}


def build_result(question_rows: list[dict], my_choices: dict[int, str],
                 partner_choices: dict[int, str], my_hearts: int) -> dict:
    """같은 답만 싣는다. 다른 답의 질문 · 상대 답은 응답에 넣지 않는다(설계 §5)."""
    same = [
        {"question_id": q["id"], "option_a": q["option_a"], "option_b": q["option_b"],
         "choice": my_choices[q["id"]]}
        for q in question_rows
        if my_choices.get(q["id"]) is not None and my_choices.get(q["id"]) == partner_choices.get(q["id"])
    ]
    return {"same_count": len(same), "same": same, "my_hearts": my_hearts}


async def room_state(repo, match: dict, mine: dict, partner: dict, now: datetime, me: str) -> dict | None:
    """방 응답 · 답 낸 뒤 응답의 `pair_game`. 끝난 판이면 같은 답만 모은 결과와 내 하트를 싣는다."""
    game = await repo.fetch_pair_game(match["id"])
    if game is None:
        return None
    answers = await repo.fetch_pair_game_answers(game["id"])
    my_choices = {a["question_id"]: a["choice"] for a in answers if a["profile_id"] == me}
    partner_choices = {a["question_id"]: a["choice"] for a in answers if a["profile_id"] != me}
    state = game_state(game, len(my_choices), len(partner_choices), match, mine, partner, now, me)
    if state["status"] == "finished":
        rows = await repo.fetch_pair_game_questions(game["question_ids"])
        rows.sort(key=lambda row: game["question_ids"].index(row["id"]))
        state["result"] = build_result(rows, my_choices, partner_choices,
                                       await repo.fetch_pair_game_hearts(game["id"], me))
    return state


async def run_pair_game_reminders(repo, push_repo, sender, now: datetime) -> None:
    """매시 채팅 배치에 붙는다(새 스케줄러 없음). 시작 24시간 뒤에도 안 고른 상대에게 알림 한 번.

    reminded_at 을 먼저 찍고 보낸다 — 배치가 겹쳐 돌아도 두 번 가지 않는다(대신 보내다 실패하면 그 한 번은 없다)."""
    if now.astimezone(SEOUL).hour not in _REMIND_HOURS:
        return
    for game in await repo.fetch_pair_games_to_remind(now - REMIND_AFTER, now):
        room = game["matches"]
        participants = room["match_participants"]
        # 나감 · 차단 · 정지 · 대화 닫힘이면 이미 닫힌 판이다(game_state 와 같은 판단).
        if room["chat_closed_at"] or any(gate.is_gone(p) for p in participants):
            continue
        waiting = next(p["profile_id"] for p in participants if p["profile_id"] != game["started_by"])
        try:
            if not await repo.mark_pair_game_reminded(game["id"], now):
                continue
            nickname = await repo.fetch_nickname(game["started_by"])
            await notify(push_repo, sender, waiting, "new_message", PUSH_TITLE,
                         WAITING_BODY.format(nickname=nickname),
                         {"route": "chat", "match_id": str(game["match_id"])}, now=now)
        except Exception:
            # 한 판 때문에 다음 판 알림까지 멈추지 않는다.
            logger.exception("우리 통할까? 알림 실패 game=%s", game["id"])

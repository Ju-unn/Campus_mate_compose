import logging
from datetime import datetime
from uuid import UUID

import httpx
from fastapi import HTTPException

from app.chat.realtime import Broadcaster
from app.core import errors
from app.core.http import error_code, raise_for_status
from app.core.postgrest import PostgrestRepository, read_all_pages

logger = logging.getLogger(__name__)

# 방을 열 때 한 번에 가져오는 메시지 수(결정 9). 위로 올리면 같은 수만큼 더 가져온다.
MESSAGE_PAGE_SIZE = 50
# 메시지 길이 상한(결정 8). DB 체크 제약(messages_body_length)과 같은 값이다.
MESSAGE_MAX_LENGTH = 1000
# 안 읽은 수는 뱃지에만 쓴다. 이보다 많으면 화면이 "99+" 로 보여 주므로 더 셀 이유가 없다.
UNREAD_COUNT_CAP = 100
# PostgREST db-max-rows 에 조용히 잘리지 않게 상한을 우리가 정한다(조각 4 리뷰 권고 2번과 같은 이유).
_CONVERSATION_LIMIT = 200
_OPEN_MATCH_WARN = 5000

_MATCH_COLUMNS = "id,profile_a,profile_b,created_at,trust_passed_at,chat_closed_at"
# profiles(status): 정지는 left_at 을 찍지 않고 조회 시점에 가른다(조각 6, chat/gate.is_gone).
_PARTICIPANT_COLUMNS = "profile_id,trust_response,left_at,last_read_at,profiles(status)"
_MESSAGE_COLUMNS = "id,sender_id,kind,body,created_at"
# 우리 통할까? 함수가 raise 하는 P0001 메시지 → 문구(설계 §5). 둘 다 409 다.
_PAIR_GAME_REFUSALS = {
    "pair_game_weekly_limit": errors.PAIR_GAME_WEEKLY_LIMIT,
    "pair_game_closed": errors.PAIR_GAME_CLOSED,
}


def _raise_for_pair_game(response: httpx.Response, conflict_detail: str) -> None:
    """P0001 은 메시지로 가르고, 23505(이미 있음 · 이미 답함)는 부르는 쪽 문구로 409."""
    if error_code(response) == "P0001" and (detail := _PAIR_GAME_REFUSALS.get(response.json().get("message"))):
        raise HTTPException(status_code=409, detail=detail)
    raise_for_status(response, conflict_detail=conflict_detail)


class ChatRepository(PostgrestRepository):
    """채팅이 건드리는 세 테이블(messages · match_participants · matches)의 유일한 출입구.

    `broadcaster` 를 넘기면 메시지 · 읽음 · 닫기 직후 방에 남은 사람에게 실시간 이벤트를 쏜다(설계안 A).
    쓰기 길목이 여기 한 곳이라 보내기 · 나가기 · 차단 · 수락 줄이 빠짐없이 따라온다. 쏠 일이 없는 곳은 넘기지 않는다."""

    def __init__(self, postgrest_url: str, service_role_key: str, client: httpx.AsyncClient,
                 encryption_key: str | None = None, broadcaster: Broadcaster | None = None):
        super().__init__(postgrest_url, service_role_key, client, encryption_key)
        self._broadcaster = broadcaster

    async def _announce(self, match_id: UUID | str, event: str, payload: dict,
                        skip: UUID | str | None = None) -> None:
        """방에 남은 사람(left_at 없음)에게 쏜다. 나간 · 차단한 사람은 채널이 열려 있어도 받지 않는다 —
        채널 권한은 입장할 때 한 번만 계산되니 여기서 막는다. 실패는 삼킨다 — 쓰기는 이미 끝났다."""
        if self._broadcaster is None:
            return
        try:
            rows = await self._rows("match_participants", {
                "match_id": f"eq.{match_id}", "left_at": "is.null", "select": "profile_id",
            })
        except Exception as exc:
            logger.warning("실시간 받는 사람 조회 실패 event=%s %s", event, type(exc).__name__)
            return
        recipients = [row["profile_id"] for row in rows if row["profile_id"] != str(skip)]
        await self._broadcaster.send(recipients, event, payload)

    async def _rows(self, path: str, params: dict) -> list[dict]:
        response = await self._get(path, params=params)
        raise_for_status(response)
        return response.json()

    async def _rows_post(self, path: str, json: dict | list, prefer: str = "return=representation",
                         params: dict | None = None) -> list[dict]:
        response = await self._post(path, json=json, params=params, prefer=prefer)
        raise_for_status(response)
        return response.json() if response.content else []

    async def _rows_patch(self, path: str, params: dict, json: dict) -> list[dict]:
        """고친 행을 돌려받는다. 조건을 같이 걸면 "이번에 내가 고쳤나" 를 행 수로 알 수 있다."""
        response = await self._patch(path, params=params, json=json, prefer="return=representation")
        raise_for_status(response)
        return response.json() if response.content else []

    # 대화 목록 · 방 --------------------------------------------------------
    async def fetch_conversations(self, profile_id: UUID | str) -> list[dict]:
        """대화 목록(화면 13 "대화 중")의 내 참가자 행 + 매칭.

        빼는 것은 둘뿐이다 — 닫힌 방(결정 3: 지우지 않고 숨기기만 한다)과 내가 나간 방(결정 7).
        **상대가 나간 방은 그대로 남는다.** 그래서 상대 쪽 left_at 은 조건에 넣지 않는다."""
        return await self._rows("match_participants", {
            "profile_id": f"eq.{profile_id}",
            "left_at": "is.null",
            "select": f"match_id,last_read_at,trust_response,matches!inner({_MATCH_COLUMNS})",
            "matches.chat_closed_at": "is.null",
            "limit": _CONVERSATION_LIMIT,
        })

    async def fetch_match(self, match_id: UUID | str, profile_id: UUID | str) -> dict | None:
        """방 하나 + 참가자 두 행. 당사자가 아니면 None — 라우터가 404 로 바꾼다."""
        rows = await self._rows("matches", {
            "id": f"eq.{match_id}",
            "select": f"{_MATCH_COLUMNS},match_participants({_PARTICIPANT_COLUMNS})",
        })
        if not rows:
            return None
        match = rows[0]
        if not any(p["profile_id"] == str(profile_id) for p in match["match_participants"]):
            return None
        return match

    async def fetch_match_between(self, profile_id: UUID | str, other_id: UUID | str) -> dict | None:
        """두 사람 사이의 매칭(지금이든 과거든) + 참가자 두 행. 없으면 None.
        한 쌍에 매칭은 하나뿐이고(matches_pair_unique) profile_a < profile_b 로 저장된다 —
        cards `create_match` 와 같은 정렬로 찾는다."""
        first, second = sorted([str(profile_id), str(other_id)])
        rows = await self._rows("matches", {
            "profile_a": f"eq.{first}", "profile_b": f"eq.{second}",
            "select": f"{_MATCH_COLUMNS},match_participants({_PARTICIPANT_COLUMNS})",
        })
        return rows[0] if rows else None

    async def fetch_partner_profile(self, profile_id: UUID | str) -> dict:
        """상대의 닉네임·아바타. 실명·연락처는 한 글자도 가져오지 않는다(설계 §7.1)."""
        rows = await self._rows("profiles", {
            "id": f"eq.{profile_id}",
            "select": "id,nickname,profile_avatars(storage_path,status,created_at)",
        })
        return rows[0] if rows else {}

    async def fetch_nickname(self, profile_id: UUID | str) -> str:
        """시스템 줄 문장에 들어갈 이름. 채팅에서 보이는 이름은 늘 닉네임이다(DESIGN §8.7)."""
        rows = await self._rows("profiles", {"id": f"eq.{profile_id}", "select": "nickname"})
        return rows[0]["nickname"] if rows else ""

    # 메시지 ----------------------------------------------------------------
    async def fetch_messages(self, match_id: UUID | str, before: datetime | None = None,
                             before_id: UUID | str | None = None,
                             limit: int = MESSAGE_PAGE_SIZE) -> list[dict]:
        """최근 것부터 limit 건. 커서(`before`·`before_id`)가 있으면 그보다 오래된 것만 준다.

        **커서가 시각 하나가 아니라 (시각, id) 쌍인 이유**: 같은 트랜잭션에서 들어간 두 줄은
        created_at 이 정확히 같을 수 있다. 시각만으로 `lt` 를 걸면 그 둘 중 하나가 페이지 경계에서
        영영 건너뛰어진다. id 를 두 번째 열쇠로 써서 순서를 완전히 정한다."""
        params = {
            "match_id": f"eq.{match_id}",
            "select": _MESSAGE_COLUMNS,
            "order": "created_at.desc,id.desc",
            "limit": limit,
        }
        if before is not None:
            cursor = before.isoformat()
            if before_id:
                # 필터 문법 안에 들어가는 값이라 쉼표·괄호가 섞이면 조건이 바뀐다 — uuid 가 아니면 ValueError.
                cursor_id = UUID(str(before_id))
                params["or"] = (
                    f"(created_at.lt.{cursor},and(created_at.eq.{cursor},id.lt.{cursor_id}))"
                )
            else:
                # id 가 없으면 고를 것이 하나뿐이라 or 로 감쌀 이유가 없다.
                params["created_at"] = f"lt.{cursor}"
        return await self._rows("messages", params)

    async def fetch_message(self, message_id: UUID | str) -> dict | None:
        """말풍선 한 줄(신고 대상 확인용). 없으면 None."""
        rows = await self._rows("messages", {
            "id": f"eq.{message_id}", "select": f"match_id,{_MESSAGE_COLUMNS}",
        })
        return rows[0] if rows else None

    async def fetch_last_message(self, match_id: UUID | str) -> dict | None:
        """목록 한 줄의 미리보기. 시스템 줄도 똑같이 마지막 줄이 된다(결정 7·10)."""
        rows = await self.fetch_messages(match_id, limit=1)
        return rows[0] if rows else None

    async def insert_message(self, match_id: UUID | str, sender_id: UUID | str,
                             body: str, kind: str = "text",
                             client_id: UUID | None = None) -> tuple[dict, bool]:
        """`(저장된 줄, 이번에 새로 들어갔나)`. kind 는 'text'(사람이 쓴 말풍선) · 'left' · 'trust_accept'.
        시스템 줄도 같은 문으로 들어간다 — 그래서 목록의 마지막 줄 · 안 읽은 수 · Realtime 구독 · 푸시가 전부 그대로 따라온다.

        client_id(1.0.7 #8)는 앱이 말풍선마다 붙이는 id 다. 있으면 on conflict do nothing 으로 넣어
        재전송이 두 줄이 되지 않는다 — 빈 응답이 곧 "이미 있었다" 라 그 줄을 되읽고 실시간 이벤트는 다시 쏘지 않는다.
        없으면(시스템 줄 left · trust_accept) 평범한 insert 다. 사람이 쓴 말풍선은 라우터가 client_id 를 필수로 받는다."""
        row = {"match_id": str(match_id), "sender_id": str(sender_id), "kind": kind, "body": body}
        if client_id is None:
            rows = await self._rows_post("messages", row)
        else:
            rows = await self._rows_post(
                "messages", {**row, "client_id": str(client_id)},
                prefer="resolution=ignore-duplicates,return=representation",
                params={"on_conflict": "match_id,sender_id,client_id"},
            )
            if not rows:
                return await self._fetch_sent(match_id, sender_id, client_id), False
        # 보낸 사람도 받는다(다른 기기 목록). 행 전체가 아니라 목록 · 안 읽은 수에 쓰는 칸만 싣는다.
        message = {column: rows[0].get(column) for column in _MESSAGE_COLUMNS.split(",")}
        await self._announce(match_id, "message", {"match_id": str(match_id), "message": message})
        return rows[0], True

    async def find_sent(self, match_id: UUID | str, sender_id: UUID | str, client_id: UUID) -> dict | None:
        """내가 이 client_id 로 이미 남긴 줄, 없으면 None. sender_id 조건이 있어야 상대 줄을 client_id 로 읽어 오는 길이 없다."""
        rows = await self._rows("messages", {
            "match_id": f"eq.{match_id}", "sender_id": f"eq.{sender_id}",
            "client_id": f"eq.{client_id}", "select": "*",
        })
        return rows[0] if rows else None

    async def _fetch_sent(self, match_id: UUID | str, sender_id: UUID | str, client_id: UUID) -> dict:
        """겹친 재전송의 원래 줄. insert 가 겹쳤다는 건 그 줄이 있다는 뜻이라 빈 결과는 없다
        (메시지는 지우지 않는다) — 비면 이름 있는 오류로 500."""
        sent = await self.find_sent(match_id, sender_id, client_id)
        if sent is None:
            raise RuntimeError(f"client_id 재전송 줄 없음 match={match_id} sender={sender_id}")
        return sent

    async def count_unread(self, match_id: UUID | str, profile_id: UUID | str,
                           last_read_at: str | None) -> int:
        """안 읽은 수는 내 last_read_at 기준이고 내가 보낸 것은 세지 않는다(ERD §4).
        이 값은 내 화면의 뱃지에만 쓴다(상대 읽음은 방 머리말·메시지 목록의 partner_last_read_at)."""
        params = {
            "match_id": f"eq.{match_id}",
            "sender_id": f"neq.{profile_id}",
            "select": "id",
            "limit": UNREAD_COUNT_CAP,
        }
        if last_read_at:
            params["created_at"] = f"gt.{last_read_at}"
        return len(await self._rows("messages", params))

    async def touch_read(self, match_id: UUID | str, profile_id: UUID | str, now: datetime) -> None:
        """방에 들어올 때와 나갈 때 한 번씩 부른다(ERD §4). 메시지마다 갱신하지 않는다."""
        response = await self._patch("match_participants", params={
            "match_id": f"eq.{match_id}", "profile_id": f"eq.{profile_id}",
        }, json={"last_read_at": now.isoformat()})
        raise_for_status(response)
        # 상대 화면의 읽음 '1' 을 지운다. 읽은 시각은 상대 한 명에게만 간다(match_participants RLS 는 그대로).
        await self._announce(match_id, "read", {
            "match_id": str(match_id), "reader_id": str(profile_id), "last_read_at": now.isoformat(),
        }, skip=profile_id)

    # 나가기 · 게이트 --------------------------------------------------------
    async def leave(self, match_id: UUID | str, profile_id: UUID | str, now: datetime) -> bool:
        """left_at 을 찍는다. 이미 찍혀 있으면 False — 시스템 줄을 두 번 넣지 않는다.
        게이트 거절도 여기로 온다(결정 11) — 서버는 나가기와 거절을 구분하지 않는다."""
        rows = await self._rows_patch("match_participants", {
            "match_id": f"eq.{match_id}", "profile_id": f"eq.{profile_id}", "left_at": "is.null",
        }, {"left_at": now.isoformat()})
        return bool(rows)

    async def leave_and_announce(self, match_id: UUID | str, profile_id: UUID | str,
                                 now: datetime) -> bool:
        """나가기 한 번. `/leave` 와 차단(조각 6)이 같이 쓴다 — 상대에게 둘이 글자까지 같아야
        차단 사실이 새지 않는다(설계 §7.2). 이번에 나갔으면 True.

        left_at 을 먼저 찍고 시스템 줄을 나중에 넣는다. 반대로 하면 줄만 남고 나가기가 실패할 수 있다.
        푸시는 보내지 않는다 — 나갔다는 소식으로 알림을 울릴 일은 아니다. 다음에 방을 열면 보인다."""
        if not await self.leave(match_id, profile_id, now):
            return False
        nickname = await self.fetch_nickname(profile_id)
        await self.insert_message(match_id, profile_id, f"{nickname}님이 채팅방을 나갔어요", kind="left")
        return True

    async def save_trust_accept(self, match_id: UUID | str, profile_id: UUID | str,
                                now: datetime) -> bool:
        """아직 응답하지 않았을 때만 'accept' 를 쓴다. 이미 있으면 False.
        거절을 쓰는 메서드는 없다 — 거절은 leave() 다(결정 11)."""
        rows = await self._rows_patch("match_participants", {
            "match_id": f"eq.{match_id}", "profile_id": f"eq.{profile_id}",
            "trust_response": "is.null",
        }, {"trust_response": "accept", "responded_at": now.isoformat()})
        return bool(rows)

    async def pass_trust_gate(self, match_id: UUID | str, now: datetime) -> bool:
        """trust_passed_at 을 지금으로 찍는다. 이미 찍혀 있으면 False — 푸시를 두 번 보내지 않는다."""
        rows = await self._rows_patch("matches", {
            "id": f"eq.{match_id}", "trust_passed_at": "is.null",
        }, {"trust_passed_at": now.isoformat()})
        return bool(rows)

    async def close_chat(self, match_id: UUID | str, now: datetime) -> bool:
        """chat_closed_at 을 찍는다. 이미 찍혀 있으면 False.
        메시지는 지우지 않는다(결정 3·4) — 목록에서 빠질 뿐이다."""
        rows = await self._rows_patch("matches", {
            "id": f"eq.{match_id}", "chat_closed_at": "is.null",
        }, {"chat_closed_at": now.isoformat()})
        if rows:
            # 닫힌 방은 목록에서 빠진다 — 앱은 이 신호로 목록을 한 번 다시 읽는다.
            await self._announce(match_id, "room_changed", {"match_id": str(match_id), "reason": "closed"})
        return bool(rows)

    async def fetch_open_matches(self, warn_at: int = _OPEN_MATCH_WARN) -> list[dict]:
        """아직 통과도 종료도 하지 않은 매칭 + 참가자 두 행(매시 배치용). 전부 읽는다.

        한쪽이 나간 방은 배치가 닫지 않아(결정 7·11) 열린 채로 쌓인다. 한 번에 읽으면 PostgREST 가 1000줄에서 말없이 잘라,
        나간 방이 1000개를 넘으면 그 뒤의 새 방이 마감도 리마인드도 못 받았다(최종 점검 11-13 ⑪) — id 순으로 쪽을 넘긴다.
        오래된 방을 조회에서 빼지는 않는다: 배치가 한동안 멈췄다 돌아오면 마감이 한참 지난 정상 방도 닫아야 한다."""
        rows = await read_all_pages(lambda page: self._rows("matches", {
            "trust_passed_at": "is.null",
            "chat_closed_at": "is.null",
            "select": f"{_MATCH_COLUMNS},match_participants({_PARTICIPANT_COLUMNS})",
            **page,
        }), "id")
        if len(rows) >= warn_at:
            # 잘리지는 않지만 매시 읽는 양이 이만큼이다 — 나간 방이 쌓인 것이다. 조회를 나누거나 정리할 때가 됐다.
            logger.warning("열린 매칭이 상한 %s 에 닿았다(%s개) — 배치를 나눌 때가 됐다", warn_at, len(rows))
        return rows

    # 우리 통할까? -----------------------------------------------------------
    # 세 표(pair_games · pair_game_answers · pair_game_questions)는 서버만 읽는다(RLS 정책 없음, 설계 §4).
    async def fetch_pair_game(self, match_id: UUID | str) -> dict | None:
        """이 방의 한 판(한 방 한 판 — match_id 유일). 없으면 None."""
        rows = await self._rows("pair_games", {
            "match_id": f"eq.{match_id}",
            "select": "id,match_id,started_by,question_ids,created_at,expires_at,finished_at",
        })
        return rows[0] if rows else None

    async def count_pair_game_starts(self, profile_id: UUID | str, since: datetime, cap: int) -> int:
        """since 뒤 이 사람이 시작한 판 수(cap 까지만 센다). DB start_pair_game 처럼 방 · 상태와 상관없이 started_by 로 센다.
        위 경계(다음 주 월요일)는 두지 않는다 — 판의 created_at 은 시작한 순간의 서버 시각이라 지금보다 뒤인 판이 없다."""
        return len(await self._rows("pair_games", {
            "started_by": f"eq.{profile_id}", "created_at": f"gte.{since.isoformat()}",
            "select": "id", "limit": str(cap),
        }))

    async def fetch_pair_game_answers(self, game_id: UUID | str) -> list[dict]:
        return await self._rows("pair_game_answers", {
            "game_id": f"eq.{game_id}", "select": "profile_id,question_id,choice",
        })

    async def fetch_pair_game_questions(self, ids: list[int] | None = None) -> list[dict]:
        """ids 의 질문(순서는 부르는 쪽이 맞춘다). ids 가 없으면 지금 쓰는(active) 질문 전부 — 100줄이라 한 번에 읽는다."""
        params = {"select": "id,topic,option_a,option_b,active"}
        params.update({"id": f"in.({','.join(map(str, ids))})"} if ids else {"active": "is.true"})
        return await self._rows("pair_game_questions", params)

    async def fetch_pair_game_seen(self, profile_ids: list[str]) -> dict[int, datetime]:
        """질문 id → 두 사람 중 누군가 마지막으로 답한 시각. 시작한 사람은 시작할 때 답하므로 "본 질문" 이 곧 "답한 질문" 이다.

        shortcut: PostgREST 한 번 읽기(최대 1000줄 = 두 사람 합쳐 200판)에서 잘리면 가장 오래된 것부터 빠진다 —
        빠진 질문은 "안 본 것" 으로 보여 다시 나올 수 있다. 그만큼 하는 사람이 생기면 질문별 max 를 DB 에서 묶는다."""
        rows = await self._rows("pair_game_answers", {
            "profile_id": f"in.({','.join(profile_ids)})",
            "select": "question_id,created_at", "order": "created_at.desc",
        })
        seen: dict[int, datetime] = {}
        for row in rows:
            seen.setdefault(row["question_id"], datetime.fromisoformat(row["created_at"]))
        return seen

    async def fetch_pair_game_hearts(self, game_id: UUID | str, profile_id: UUID | str) -> int:
        """이 판으로 이 사람이 받은 하트(주간 한도에 걸렸으면 0). 결과 카드의 하트 줄이 이 값이다."""
        rows = await self._rows("heart_transactions", {
            "profile_id": f"eq.{profile_id}", "reason": "eq.pair_game", "ref_id": f"eq.{game_id}",
            "select": "amount",
        })
        return sum(row["amount"] for row in rows)

    async def start_pair_game(self, match_id: UUID | str, profile_id: UUID | str, question_ids: list[int],
                              choices: list[str], now: datetime) -> None:
        """게임 + 내 답 5줄 + 시작 줄을 DB 한 트랜잭션에서. 이 방에 이미 판이 있으면(둘이 거의 동시에 시작) 409."""
        response = await self._post("rpc/start_pair_game", json={
            "p_match_id": str(match_id), "p_profile_id": str(profile_id), "p_question_ids": question_ids,
            "p_choices": choices, "p_now": now.isoformat(),
        })
        _raise_for_pair_game(response, conflict_detail=errors.PAIR_GAME_STARTED)

    async def finish_pair_game(self, game_id: UUID | str, profile_id: UUID | str, choices: list[str],
                               now: datetime) -> None:
        """내 답 5줄 + 끝 표시 + 결과 줄 + 하트(주간 한도 안이면)를 한 트랜잭션에서. 이미 답했으면 409."""
        response = await self._post("rpc/finish_pair_game", json={
            "p_game_id": str(game_id), "p_profile_id": str(profile_id), "p_choices": choices,
            "p_now": now.isoformat(),
        })
        _raise_for_pair_game(response, conflict_detail=errors.PAIR_GAME_ALREADY_ANSWERED)

    async def fetch_pair_games_to_remind(self, started_before: datetime, now: datetime) -> list[dict]:
        """시작한 지 24시간이 지났고 아직 안 끝났고 알림도 안 간 판 + 방 상태(매시 배치용)."""
        return await self._rows("pair_games", {
            "reminded_at": "is.null", "finished_at": "is.null",
            "created_at": f"lte.{started_before.isoformat()}", "expires_at": f"gt.{now.isoformat()}",
            "select": "id,match_id,started_by,"
                      "matches(chat_closed_at,match_participants(profile_id,left_at,profiles(status)))",
        })

    async def mark_pair_game_reminded(self, game_id: UUID | str, now: datetime) -> bool:
        """reminded_at 을 찍는다. 이미 찍혀 있으면 False — 같은 판에 알림이 두 번 가지 않는다."""
        return bool(await self._rows_patch("pair_games", {
            "id": f"eq.{game_id}", "reminded_at": "is.null",
        }, {"reminded_at": now.isoformat()}))

    # 게이트를 통과한 뒤에만 부르는 것 ------------------------------------------
    async def fetch_kakao_id(self, profile_id: UUID | str) -> str | None:
        """앱에는 FastAPI 가 내려준다 — profile_private 는 authenticated 에게 열려 있지 않다(ERD §11-20)."""
        return (await self._read_private(profile_id, ("kakao_id",)))["kakao_id"]

    async def fetch_photo_paths(self, profile_id: UUID | str) -> list[str]:
        """실사진 경로(대표 사진이 0번). 비공개 버킷이라 라우터가 서명 URL 로 바꿔 내려보낸다."""
        rows = await self._rows("profile_photos", {
            "profile_id": f"eq.{profile_id}", "select": "storage_path,position", "order": "position.asc",
        })
        return [row["storage_path"] for row in rows]

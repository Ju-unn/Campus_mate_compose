import random
from datetime import datetime, timedelta
from typing import Annotated, Literal
from uuid import UUID

import httpx
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field, field_validator

from app.cards.push import FcmSender, notify
from app.cards.repository import CardRepository
from app.chat import gate, pair_game
from app.chat.realtime import Broadcaster
from app.chat.repository import MESSAGE_MAX_LENGTH, MESSAGE_PAGE_SIZE, ChatRepository
from app.core import errors
from app.core.deps import Caller, get_client, get_now, get_settings, get_verified_caller
from app.core.text import SafeText, visible
from app.profile_onboarding.storage import ProfilePhotoStorage
from app.settings import Settings

router = APIRouter()

# 상대가 그 방을 보고 있으면 메시지 푸시를 보내지 않는다(결정 5). "보고 있다" 는 판정은
# 상대의 last_read_at 이 방금인지로 한다 — 방에 들어올 때 갱신되므로 추가 상태가 필요 없다.
# ponytail: 30초는 눈대중이다. 정확히 하려면 presence 가 필요하다(백로그).
IN_ROOM_WINDOW = timedelta(seconds=30)
# 푸시 본문에 싣는 메시지 앞부분. 잠금화면에 대화 내용이 통째로 뜨지 않게 자른다.
PUSH_PREVIEW_LENGTH = 40
# 실사진 서명 URL 의 유효 시간. 화면을 열어 둔 동안만 살아 있으면 된다.
PHOTO_URL_TTL_SECONDS = 3600


class MessageRequest(BaseModel):
    # SafeText = 널 문자 · 제어 문자(줄바꿈 · 탭 빼고) · 글 방향 문자 거절(core/text.py). 내용 검사는 하지 않는다("ㅋㅋㅋ" 통과).
    body: SafeText = Field(min_length=1, max_length=MESSAGE_MAX_LENGTH)
    # 1.0.7 #8: 앱이 말풍선마다 붙이는 id(필수). 같은 id 로 다시 보내면 한 번만 저장된다.
    client_id: UUID

    @field_validator("body")
    @classmethod
    def _not_blank(cls, value: str) -> str:
        stripped = value.strip()
        if not visible(stripped):  # 0폭 문자만이어도 빈 메시지다. 저장 값은 그대로다.
            raise ValueError("빈 메시지는 보낼 수 없다")
        return stripped


class _Wiring:
    """공통 배선(core/deps 의 Caller) 위에 채팅 저장소·푸시 발송기·사진 보관소를 얹은 것.

    `push_repo` 가 따로 있는 이유: `notify()` 는 알림 스위치와 기기 토큰만 읽는데 그 두 테이블은
    조각 4 의 `CardRepository` 가 이미 들고 있다. 같은 메서드를 채팅 저장소에 한 벌 더 만드는 것보다
    그대로 넘기는 편이 짧다."""

    def __init__(self, settings: Settings, profile_id: str, repo: ChatRepository,
                 push_repo: CardRepository, sender: FcmSender, photos: ProfilePhotoStorage,
                 now: datetime):
        self.settings = settings
        self.profile_id = profile_id
        self.repo = repo
        self.push_repo = push_repo
        self.sender = sender
        self.photos = photos
        # 이 요청의 "지금". 한 요청 안에서 두 번 읽으면 자정을 사이에 두고 갈릴 수 있다.
        self.now = now


def get_sender(
    settings: Settings = Depends(get_settings), client: httpx.AsyncClient = Depends(get_client)
) -> FcmSender:
    """푸시 발송기. 테스트는 이 자리에 목 자격증명을 쓰는 발송기를 끼운다."""
    return FcmSender(settings.google_cloud_project, client)


async def _wire(
    caller: Caller = Depends(get_verified_caller), sender: FcmSender = Depends(get_sender),
    now: datetime = Depends(get_now),
) -> _Wiring:
    settings, client, profile_id = caller
    key = settings.supabase_service_role_key
    repo = ChatRepository(settings.postgrest_url, key, client, encryption_key=settings.phone_encryption_key,
                          broadcaster=Broadcaster(settings.supabase_url, key, client))
    push_repo = CardRepository(settings.postgrest_url, key, client)
    photos = ProfilePhotoStorage(settings.storage_url, key, client)
    # profile_id 는 PostgREST 에서 문자열로 오니 비교가 되게 str 로 맞춘다.
    return _Wiring(settings, str(profile_id), repo, push_repo, sender, photos, now)


def latest_avatar_path(profile: dict) -> str | None:
    """ready 아바타 중 최신의 storage 경로(없으면 None). 신고 스냅샷은 URL 이 아니라 이 경로를 남긴다."""
    avatars = [a for a in profile.get("profile_avatars", []) if a["status"] == "ready"]
    latest = max(avatars, key=lambda a: a["created_at"], default=None)
    return latest["storage_path"] if latest else None


def avatar_url(profile: dict, supabase_url: str) -> str | None:
    """공개 아바타 URL. 차단 목록(safety)도 같은 규칙을 쓴다."""
    path = latest_avatar_path(profile)
    return f"{supabase_url}/storage/v1/object/public/avatars/{path}" if path else None


def _sides(match: dict, profile_id: str) -> tuple[dict, dict]:
    """(내 참가자 행, 상대 참가자 행). 매칭은 항상 두 행이라 한쪽이 없으면 데이터가 깨진 것이다."""
    mine = next((p for p in match["match_participants"] if p["profile_id"] == profile_id), None)
    partner = next((p for p in match["match_participants"] if p["profile_id"] != profile_id), None)
    if mine is None or partner is None:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)
    return mine, partner


def _guard_writable(match: dict, mine: dict, partner: dict) -> None:
    """글을 남길 수 있는 방인지. 보내기와 게이트 수락이 같은 문을 쓴다."""
    if match["chat_closed_at"]:
        raise HTTPException(status_code=409, detail=errors.CHAT_CLOSED)
    if mine["left_at"]:
        raise HTTPException(status_code=409, detail=errors.CHAT_LEFT)
    if gate.is_gone(partner):
        # 결정 7: 상대가 나가면 입력창이 잠긴다. 대화는 읽을 수 있지만 더 쓰지는 못한다.
        # 상대가 정지돼도 같은 응답이다(조각 6) — 정지 사실을 알리지 않는다.
        raise HTTPException(status_code=409, detail=errors.CHAT_PARTNER_LEFT)


def _gate_state(match: dict, mine: dict, partner: dict, now: datetime) -> dict:
    """화면 14f 시트·14g·14h 배너·미리 수락 배너가 고를 재료. 시각은 서버가 계산해 내려보낸다."""
    created_at = datetime.fromisoformat(match["created_at"])
    return {
        "my_response": mine["trust_response"],
        "passed": bool(match["trust_passed_at"]),
        # 앱이 통과 카드를 대화 중 통과 시각 자리에 놓는다(백로그 20). DB 원문 그대로, 통과 전에는 null.
        "passed_at": match["trust_passed_at"],
        # 정지된 상대도 나간 것처럼 보인다(조각 6, 계획서 B7). left_at 은 찍지 않는다.
        "partner_left": gate.is_gone(partner),
        "deadline_at": gate.deadline_at(created_at).isoformat(),
        # 14f 시트가 뜨기 시작하는 시각(마감 24시간 전). 푸시(gate.reminder_at)와 달리 조용한 시간 보정이 없다.
        "prompt_at": (created_at + gate.GATE_REMINDER_AFTER).isoformat(),
        "remaining_seconds": max(0, int(gate.remaining(created_at, now).total_seconds())),
    }


async def _notify_message(wiring: _Wiring, partner: dict, title: str, body: str,
                          match_id: str, now: datetime) -> None:
    """새 메시지 알림(결정 5). 상대가 그 방을 보고 있으면 보내지 않는다."""
    last_read_at = partner["last_read_at"]
    if last_read_at and datetime.fromisoformat(last_read_at) > now - IN_ROOM_WINDOW:
        return
    await notify(wiring.push_repo, wiring.sender, partner["profile_id"], "new_message", title, body,
                 {"route": "chat", "match_id": str(match_id)}, now=now)


@router.get("/chat/conversations")
async def get_conversations(wiring: _Wiring = Depends(_wire)) -> dict:
    """대화 중 목록(화면 13). 최근 이야기한 방이 위로 온다.

    ponytail: 방마다 상대 프로필·마지막 줄·안 읽은 수를 따로 읽는 N+1 이다. 한 사람의 대화가
    수십 개를 넘지 않는 동안은 이게 제일 단순하고, 수백 개가 되면 RPC 하나로 접는다(백로그)."""
    now = wiring.now

    conversations = []
    for row in await wiring.repo.fetch_conversations(wiring.profile_id):
        match = row["matches"]
        partner_id = match["profile_b"] if match["profile_a"] == wiring.profile_id else match["profile_a"]
        profile = await wiring.repo.fetch_partner_profile(partner_id)
        last = await wiring.repo.fetch_last_message(match["id"])
        created_at = datetime.fromisoformat(match["created_at"])
        conversations.append({
            "match_id": match["id"],
            "partner": {
                "profile_id": partner_id,
                "nickname": profile.get("nickname"),
                "avatar_url": avatar_url(profile, wiring.settings.supabase_url),
            },
            "last_message": last["body"] if last else None,
            "last_message_kind": last["kind"] if last else None,
            "last_message_at": last["created_at"] if last else match["created_at"],
            "unread_count": await wiring.repo.count_unread(
                match["id"], wiring.profile_id, row["last_read_at"]
            ),
            "trust_passed": bool(match["trust_passed_at"]),
            "my_trust_response": row["trust_response"],
            "remaining_seconds": max(0, int(gate.remaining(created_at, now).total_seconds())),
        })

    conversations.sort(key=lambda c: c["last_message_at"], reverse=True)
    return {"conversations": conversations}


@router.get("/chat/matches/{match_id}")
async def get_chat_room(match_id: str, wiring: _Wiring = Depends(_wire)) -> dict:
    """방 머리말(화면 14). 게이트를 통과한 뒤에만 카카오톡 아이디와 실사진이 응답에 담긴다."""
    now = wiring.now

    match = await wiring.repo.fetch_match(match_id, wiring.profile_id)
    if match is None:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)
    mine, partner = _sides(match, wiring.profile_id)
    if mine["left_at"]:
        # 나간 사람에게는 방이 없는 것과 같다(RLS 도 같은 판단을 한다).
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)

    profile = await wiring.repo.fetch_partner_profile(partner["profile_id"])
    room = {
        "match_id": match["id"],
        "created_at": match["created_at"],
        "chat_closed_at": match["chat_closed_at"],
        "my_last_read_at": mine["last_read_at"],
        # 카톡식 읽음 '1' 용(사용자 결정 2026-10-13, 옛 "상대에게 보이는 읽음 표시 없음" 을 뒤집음).
        "partner_last_read_at": partner["last_read_at"],
        "partner": {
            "profile_id": partner["profile_id"],
            "nickname": profile.get("nickname"),
            "avatar_url": avatar_url(profile, wiring.settings.supabase_url),
        },
        "gate": _gate_state(match, mine, partner, now),
        # 내 아이디는 게이트와 상관없이 내려간다 — 14f 시트가 "이 아이디를 공유합니다" 로 보여준다.
        # 앱은 profile_private 를 직접 읽을 수 없어 본인 것도 FastAPI 를 거친다(ERD §11-20).
        "my_kakao_id": await wiring.repo.fetch_kakao_id(wiring.profile_id),
    }
    # 사용자 결정 2026-09-27: 게이트 뒤 나가기·차단이면 연락처·실사진 닫힘(14c 404 와 일관).
    # 차단은 차단한 쪽의 left_at 이라 나가기와 같은 판정(is_gone)을 탄다 — 응답으로 둘이 갈리지 않는다(설계 §7.2).
    if match["trust_passed_at"] and not gate.is_gone(partner):
        room.update(await revealed_contact(wiring.repo, wiring.photos, partner["profile_id"]))
    # 우리 통할까?(설계 2026-12-12 §5). 판이 없으면 null.
    room["pair_game"] = await pair_game.room_state(wiring.repo, match, mine, partner, now, wiring.profile_id)
    return room


async def revealed_contact(repo: ChatRepository, photos: ProfilePhotoStorage, partner_id: str) -> dict:
    """게이트를 통과한 뒤에만 나가는 두 키(설계 §2.5). 방 머리말과 14c 상대 프로필(safety)이 같이 쓴다 —
    부르는 쪽이 trust_passed_at 을 확인한다. 통과 전에는 키 자체가 응답에 없어야 한다."""
    return {
        "kakao_id": await repo.fetch_kakao_id(partner_id),
        "photo_urls": [
            await photos.create_signed_url(path, PHOTO_URL_TTL_SECONDS)
            for path in await repo.fetch_photo_paths(partner_id)
        ],
    }


@router.get("/chat/matches/{match_id}/messages")
async def get_messages(match_id: str, before: datetime | None = None,
                       # PostgREST `or=(…)` 문법 안에 들어간다 — uuid 가 아니면 문 앞에서 422.
                       before_id: UUID | None = None,
                       # 0 이나 음수를 그대로 PostgREST 에 넘기면 빈 페이지가 돌아와
                       # 앱이 "더 없음" 으로 읽는다. 문 앞에서 막는다.
                       limit: int = Query(default=MESSAGE_PAGE_SIZE, ge=1),
                       wiring: _Wiring = Depends(_wire)) -> dict:
    """최근 50건. 위로 올리면 **화면에 있는 가장 오래된 줄의 `created_at` 과 `id` 를 그대로**
    `before` · `before_id` 로 보내 50건씩 더 가져간다(결정 9).

    시각만 보내도 동작하지만, 같은 시각에 들어간 두 줄이 있으면 경계에서 한 줄이 빠진다 —
    앱은 둘 다 보낸다."""
    match = await wiring.repo.fetch_match(match_id, wiring.profile_id)
    if match is None:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)
    mine, partner = _sides(match, wiring.profile_id)
    if mine["left_at"]:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)

    page_size = min(limit, MESSAGE_PAGE_SIZE)
    messages = await wiring.repo.fetch_messages(
        match_id, before=before, before_id=before_id, limit=page_size
    )
    # 앱이 limit=1 로 가볍게 불러 상대 읽음 변화를 알아챈다 — 그 호출에도 키가 와야 한다.
    return {"messages": messages, "has_more": len(messages) == page_size,
            "partner_last_read_at": partner["last_read_at"]}


@router.post("/chat/matches/{match_id}/messages", status_code=201)
async def send_message(match_id: str, body: MessageRequest,
                       wiring: _Wiring = Depends(_wire)) -> dict:
    """보내기. 저장이 먼저고 푸시가 나중이다 — 푸시가 실패해도 메시지는 남는다."""
    now = wiring.now

    match = await wiring.repo.fetch_match(match_id, wiring.profile_id)
    if match is None:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)
    mine, partner = _sides(match, wiring.profile_id)
    try:
        _guard_writable(match, mine, partner)
    except HTTPException as exc:
        # 대장 A안: 첫 전송은 저장됐는데 응답을 못 받은 사이 방이 닫혔거나 나갔다 — 같은 client_id 면 같은 201 + 처음 줄.
        # 방송 · 푸시는 첫 요청이 이미 했다. 열린 방은 아래 on_conflict 가 같은 일을 해 미리 조회하지 않는다.
        # 409(닫힘 · 나감)만 — 나중에 다른 거절(403 등)이 더해져도 재전송이 그것을 넘지 않게.
        if exc.status_code != 409:
            raise
        sent = await wiring.repo.find_sent(match_id, wiring.profile_id, body.client_id)
        if sent:
            return {"message": sent}
        raise

    # 푸시 제목에 쓸 내 닉네임은 저장 **앞에서** 읽는다 — 저장 뒤에 읽다 실패하면 메시지는 남았는데 500 이 나가 앱이 다시 보내 두 줄이 된다.
    nickname = await wiring.repo.fetch_nickname(wiring.profile_id)
    message, created = await wiring.repo.insert_message(
        match_id, wiring.profile_id, body.body, client_id=body.client_id)
    if created:
        # 겹친 재전송(같은 client_id)은 첫 요청이 이미 알렸다 — 알림이 두 번 울리지 않는다.
        preview = body.body.replace("\n", " ")[:PUSH_PREVIEW_LENGTH]
        await _notify_message(wiring, partner, nickname, preview, match_id, now)
    return {"message": message}


@router.patch("/chat/matches/{match_id}/read")
async def mark_read(match_id: str, wiring: _Wiring = Depends(_wire)) -> dict:
    """방에 들어올 때와 나갈 때 한 번씩 부른다(ERD §4). 상대 화면의 읽음 '1' 이 이 시각으로 사라진다."""
    match = await wiring.repo.fetch_match(match_id, wiring.profile_id)
    if match is None:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)
    mine, _ = _sides(match, wiring.profile_id)
    if mine["left_at"]:
        # 나간 사람에게는 방이 없는 것과 같다(방 머리말 · 메시지 읽기와 같은 판단) — 읽음 시각도 더 움직이지 않는다.
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)

    await wiring.repo.touch_read(match_id, wiring.profile_id, wiring.now)
    return {"ok": True}


@router.post("/chat/matches/{match_id}/leave")
async def leave_chat(match_id: str, wiring: _Wiring = Depends(_wire)) -> dict:
    """채팅방 나가기. 게이트 거절도 여기로 온다(결정 11) — 서버는 둘을 구분하지 않는다.

    되돌릴 수 없고 상대에게 시스템 줄로 보인다(결정 7)."""
    match = await wiring.repo.fetch_match(match_id, wiring.profile_id)
    if match is None:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)

    # 차단(safety)도 이 한 함수로 나간다 — 문장·kind 가 둘로 갈리면 상대가 차단을 알아챈다.
    if not await wiring.repo.leave_and_announce(match_id, wiring.profile_id, wiring.now):
        raise HTTPException(status_code=409, detail=errors.CHAT_LEFT)
    return {"ok": True}


@router.post("/chat/matches/{match_id}/trust")
async def accept_trust_gate(match_id: str, wiring: _Wiring = Depends(_wire)) -> dict:
    """신뢰 확인 수락(화면 14f). **수락 전용이다** — 거절은 /leave 로 간다(결정 11).

    매칭 순간부터 부를 수 있고, 양쪽이 수락하면 마감(매칭 72시간 뒤)을 기다리지 않고 그 자리에서 공개된다(결정 10)."""
    now = wiring.now

    match = await wiring.repo.fetch_match(match_id, wiring.profile_id)
    if match is None:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)
    mine, partner = _sides(match, wiring.profile_id)
    _guard_writable(match, mine, partner)
    if gate.remaining(datetime.fromisoformat(match["created_at"]), now).total_seconds() <= 0:
        raise HTTPException(status_code=409, detail=errors.TRUST_DEADLINE_PASSED)
    if not await wiring.repo.save_trust_accept(match_id, wiring.profile_id, now):
        raise HTTPException(status_code=409, detail=errors.TRUST_ALREADY_ANSWERED)

    # **통과 도장이 수락 바로 다음이다.** 사이에 시스템 줄이나 푸시를 끼우면, 그 한 번이 끊겼을 때
    # trust_response=accept 인데 trust_passed_at 은 비어 있는 방이 남는다. 다시 눌러도 409 고
    # 마감 배치가 그 방을 닫아 버려 되살릴 길이 없다.
    # 상대 값은 **저장한 뒤에 다시 읽는다.** 맨 처음 읽은 partner 를 쓰면, 수락이 수십 ms 안에 겹친 두 요청이
    # 서로 저장 전 값을 읽고 둘 다 "상대 미응답" 이라 판정해 도장이 안 찍힌다(E-CHAT-44). 나중에 저장한 쪽은
    # 반드시 상대의 수락을 보므로, 두 요청 중 적어도 하나는 통과를 알아챈다.
    _, partner = _sides(await wiring.repo.fetch_match(match_id, wiring.profile_id) or match, wiring.profile_id)
    passed = gate.is_passed(["accept", partner["trust_response"]])
    # False 면 같은 순간에 양쪽이 눌러 상대가 먼저 찍은 것이다 — 알림은 찍은 쪽이 보냈다.
    stamped = passed and await wiring.repo.pass_trust_gate(match_id, now)

    nickname = await wiring.repo.fetch_nickname(wiring.profile_id)
    # 수락은 상대에게 보인다(결정 10). 거절만 보이지 않는데, 그 거절은 이제 나가기다(결정 11).
    await wiring.repo.insert_message(
        match_id, wiring.profile_id,
        f"{nickname}님이 카카오톡 아이디·실사진 공개를 수락했어요", kind="trust_accept",
    )
    await _notify_message(wiring, partner, nickname,
                          "카카오톡 아이디·실사진 공개를 수락했어요", match_id, now)

    if not passed:
        return {"passed": False}
    if not stamped:
        return {"passed": True}

    partner_nickname = (await wiring.repo.fetch_partner_profile(partner["profile_id"])).get("nickname")
    # 내 쪽은 응답으로 카톡 아이디를 방금 봤다 — 밤이면 아침에 다시 알리지 않고 버린다(대장 10-03).
    for target, other, defer in ((partner["profile_id"], nickname, True),
                                 (wiring.profile_id, partner_nickname, False)):
        await notify(wiring.push_repo, wiring.sender, target, "match_made",
                     "카카오톡 아이디를 주고받았어요", f"{other} 님의 프로필이 공개됐어요",
                     {"route": "chat", "match_id": str(match_id)}, now=now, defer=defer)
    return {"passed": True, "kakao_id": await wiring.repo.fetch_kakao_id(partner["profile_id"])}


class PairGameAnswers(BaseModel):
    """질문 5개와 고른 답 5개(같은 순서). 질문은 GET …/pair-game/questions 가 준 그대로다."""
    # 질문 id 는 smallint(주제 × 100 + 순번) — 밖의 수가 DB 에 닿으면 500 이라 문 앞에서 막는다.
    question_ids: list[Annotated[int, Field(ge=1, le=32767)]] = Field(min_length=5, max_length=5)
    choices: list[Literal["a", "b"]] = Field(min_length=5, max_length=5)


async def _writable_room(wiring: _Wiring, match_id: str) -> tuple[dict, dict, dict]:
    """(방, 내 행, 상대 행). 글을 남길 수 없는 방이면 보내기와 같은 404 · 409 로 막는다."""
    match = await wiring.repo.fetch_match(match_id, wiring.profile_id)
    if match is None:
        raise HTTPException(status_code=404, detail=errors.CHAT_NOT_FOUND)
    mine, partner = _sides(match, wiring.profile_id)
    _guard_writable(match, mine, partner)
    return match, mine, partner


@router.get("/chat/matches/{match_id}/pair-game/questions")
async def get_pair_game_questions(match_id: str, wiring: _Wiring = Depends(_wire)) -> dict:
    """시작 전이면 이번 판 질문 5개를 고른다 — **아무것도 저장하지 않는다**(고르다 나가면 게임은 생기지 않는다, 규칙 3).
    이미 판이 있으면 그 판의 5개.

    새로 시작할 때만 이번 주 시작 3번을 먼저 본다 — 5개를 다 고른 뒤에야 막히지 않게(12-12 사용자 결정).
    판이 있으면(「나도 하기」) 막지 않는다. 두 방 동시 시작은 POST 의 DB 검사가 한 번 더 막는다."""
    _, _, partner = await _writable_room(wiring, match_id)
    game = await wiring.repo.fetch_pair_game(match_id)
    if game:
        ids = game["question_ids"]
        rows = await wiring.repo.fetch_pair_game_questions(ids)
    else:
        starts = await wiring.repo.count_pair_game_starts(wiring.profile_id, pair_game.week_start(wiring.now),
                                                          pair_game.WEEKLY_STARTS)
        if starts >= pair_game.WEEKLY_STARTS:
            raise HTTPException(status_code=409, detail=errors.PAIR_GAME_WEEKLY_LIMIT)
        rows = await wiring.repo.fetch_pair_game_questions()
        by_topic = {topic: [row["id"] for row in rows if row["topic"] == topic] for topic in pair_game.TOPICS}
        seen = await wiring.repo.fetch_pair_game_seen([wiring.profile_id, partner["profile_id"]])
        ids = pair_game.pick_questions(by_topic, seen, random.Random())
    by_id = {row["id"]: row for row in rows}
    return {"questions": [{key: by_id[q][key] for key in ("id", "topic", "option_a", "option_b")} for q in ids]}


@router.post("/chat/matches/{match_id}/pair-game/answers")
async def answer_pair_game(match_id: str, body: PairGameAnswers, wiring: _Wiring = Depends(_wire)) -> dict:
    """판이 없으면 시작(규칙 3 · 4 · 7), 있으면 끝내기(규칙 5 · 6). 답한 뒤의 `pair_game` 을 돌려준다.

    한 방 한 판 · 이미 답함 · 주간 한도 · 3일 닫힘은 DB 함수가 판단해 409 로 온다. 저장이 먼저고 푸시가 나중이다."""
    match, mine, partner = await _writable_room(wiring, match_id)
    game = await wiring.repo.fetch_pair_game(match_id)
    # 푸시 글자의 내 닉네임은 저장 앞에서 읽는다(send_message 와 같은 이유 — 저장 뒤 실패면 앱이 다시 보낸다).
    nickname = await wiring.repo.fetch_nickname(wiring.profile_id)
    if game is None:
        # 서버가 다시 고르지 않고 받은 5개를 쓰되, 주제마다 하나 · 지금 쓰는 질문인지는 본다.
        rows = await wiring.repo.fetch_pair_game_questions(body.question_ids)
        topics = {row["id"]: row["topic"] for row in rows if row["active"]}
        if [topics.get(q) for q in body.question_ids] != list(pair_game.TOPICS):
            raise HTTPException(status_code=422, detail=errors.INVALID_INPUT)
        await wiring.repo.start_pair_game(match_id, wiring.profile_id, body.question_ids, body.choices, wiring.now)
        push = pair_game.STARTED_BODY
    else:
        if body.question_ids != game["question_ids"]:
            # 상대 판에 다른 질문 = 내가 고르는 사이 상대가 먼저 시작했다(거의 동시 시작과 같은 409 — 앱은 방을 다시 읽어 「나도 하기」로).
            if game["started_by"] != wiring.profile_id:
                raise HTTPException(status_code=409, detail=errors.PAIR_GAME_STARTED)
            raise HTTPException(status_code=422, detail=errors.INVALID_INPUT)
        await wiring.repo.finish_pair_game(game["id"], wiring.profile_id, body.choices, wiring.now)
        push = pair_game.FINISHED_BODY
    # 받는 사람은 늘 상대다 — 시작이면 아직 안 고른 사람, 끝이면 먼저 끝낸 사람. 방을 보고 있으면 보내지 않는다.
    await _notify_message(wiring, partner, pair_game.PUSH_TITLE, push.format(nickname=nickname),
                          match_id, wiring.now)
    return {"pair_game": await pair_game.room_state(wiring.repo, match, mine, partner, wiring.now,
                                                    wiring.profile_id)}

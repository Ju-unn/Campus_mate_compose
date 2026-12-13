"""관리자 「포춘쿠키 쪽지」(12-12 사용자 결정: 넣기 + 끄기/켜기만, 지우기 · 글 고치기 없음).

바꾸기와 작업 기록은 DB 함수 하나(한 트랜잭션)가 한다 — 마이그레이션 20261212130200_admin_fortune_messages.
번호는 DB 가 주제 칸(대화 1xx · 마음 2xx · 만남 3xx · 나 4xx)에서 정한다. 앱 깨기(app/fortune)는 요청마다 표를 읽어 바로 반영된다.
"""
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Path, Request
from pydantic import AfterValidator, BaseModel, StringConstraints

from app.admin.caller import AdminCaller, get_admin_caller
from app.admin.repository import AdminRepository
from app.admin.request_ip import request_ip
from app.core.text import SAFE_LINE, require_visible

router = APIRouter()

# 관리자 웹이 읽는 기계용 이유 코드(409). DB 함수의 CM409 message 'topic full' · 'too few active' 에서 바꾼다.
TOPIC_FULL = "topic_full"
TOO_FEW_ACTIVE = "too_few_active"
_CONFLICTS = {"topic full": TOPIC_FULL, "too few active": TOO_FEW_ACTIVE}

# DB fortune_messages check(20261212130100)와 같은 값이다.
HEADLINE_MAX_LENGTH = 40
BODY_MAX_LENGTH = 60


def _line(max_length: int):
    """한 줄 칸: 앞뒤 공백을 떼고 1~max_length 자, 줄바꿈 · 제어 · 글 방향 문자 거절, 0폭 문자 · 공백만이면 빈 글."""
    return Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=max_length), SAFE_LINE,
                     AfterValidator(require_visible)]


class NewMessage(BaseModel):
    topic: Literal["talk", "heart", "meet", "me"]
    headline: _line(HEADLINE_MAX_LENGTH)
    body: _line(BODY_MAX_LENGTH)


class ActiveBody(BaseModel):
    active: bool


class FortuneMessageRepository(AdminRepository):

    async def list_all(self) -> list[dict]:
        """꺼진 것 포함 번호 순 전부. 주제 넷 × 99 = 최대 396줄이라 쪽 나누기가 없다(PostgREST 상한 1000 안)."""
        return await self._rows("fortune_messages", {"select": "id,topic,headline,body,active,created_at", "order": "id.asc"})

    async def create(self, admin_user_id, topic: str, headline: str, body: str, ip: str | None) -> dict:
        return await self._rpc("admin_create_fortune_message", {
            "p_admin": str(admin_user_id), "p_topic": topic, "p_headline": headline, "p_body": body, "p_ip": ip,
        }, conflicts=_CONFLICTS)

    async def set_active(self, admin_user_id, message_id: int, active: bool, ip: str | None) -> dict:
        return await self._rpc("admin_set_fortune_message_active", {
            "p_admin": str(admin_user_id), "p_id": message_id, "p_active": active, "p_ip": ip,
        }, conflicts=_CONFLICTS)


def _repo(caller: AdminCaller) -> FortuneMessageRepository:
    return FortuneMessageRepository(caller.settings.postgrest_url, caller.settings.supabase_service_role_key, caller.client)


@router.get("/fortune-messages")
async def list_fortune_messages(caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """쪽지 전부(꺼진 것 포함), 번호 오름차순."""
    return {"items": await _repo(caller).list_all()}


@router.post("/fortune-messages", status_code=201)
async def create_fortune_message(body: NewMessage, request: Request,
                                 caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """쪽지 넣기(켜진 채로). 번호는 DB 가 정한다. 주제 칸이 꽉 차면 409 topic_full."""
    created = await _repo(caller).create(caller.admin_user_id, body.topic, body.headline, body.body, request_ip(request))
    return {"id": created["id"]}


@router.patch("/fortune-messages/{message_id}")
async def set_fortune_message_active(body: ActiveBody, request: Request,
                                     message_id: Annotated[int, Path(ge=1, le=32767)],
                                     caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """끄기 · 켜기. 이미 그 상태면 그대로 200. 켜진 쪽지가 30개 이하일 때 끄면 409 too_few_active, 없는 번호는 404 not_found."""
    return await _repo(caller).set_active(caller.admin_user_id, message_id, body.active, request_ip(request))

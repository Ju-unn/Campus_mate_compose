"""관리자 「우리 통할까?」 질문 관리(12-12 사용자 결정): 목록 · 넣기 · 끄기/켜기만 — 지우기 · 글 고치기 없음.

바꾸기와 작업 기록은 DB 함수 하나(한 트랜잭션)가 한다 — 마이그레이션 20261212140200_admin_pair_game_questions.
질문 번호(주제 번호 × 100 + 순번)와 주제마다 남길 켜진 질문 수(5)도 DB 함수가 정하고, 주제 단위로 줄 세운다.
"""
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Path, Request
from pydantic import AfterValidator, BaseModel, ConfigDict, StrictBool, StringConstraints, model_validator

from app.admin.caller import AdminCaller, get_admin_caller
from app.admin.repository import AdminRepository
from app.admin.request_ip import request_ip
from app.chat.pair_game import TOPICS
from app.core.text import SAFE_LINE, require_visible, visible

router = APIRouter(prefix="/pair-game-questions")

# 관리자 웹이 읽는 기계용 이유 코드(409). DB 함수의 CM409 message 'topic full' · 'too few active' 에서 바꾼다.
TOPIC_FULL = "topic_full"
TOO_FEW_ACTIVE = "too_few_active"
_CONFLICTS = {"topic full": TOPIC_FULL, "too few active": TOO_FEW_ACTIVE}
# DB check(option_a · option_b 1~20자)와 같은 값이다.
OPTION_MAX_LENGTH = 20
SELECT = "id,topic,option_a,option_b,active"

Option = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=OPTION_MAX_LENGTH), SAFE_LINE,
                   AfterValidator(require_visible)]


class QuestionCreate(BaseModel):
    topic: Literal[TOPICS]
    option_a: Option
    option_b: Option

    @model_validator(mode="after")
    def _two_different_options(self) -> "QuestionCreate":
        if visible(self.option_a) == visible(self.option_b):
            raise ValueError("option_a and option_b must differ")
        return self


class QuestionToggle(BaseModel):
    model_config = ConfigDict(extra="forbid")  # 글 고치기 없음 — active 밖의 칸은 받지 않는다

    active: StrictBool


class QuestionRepository(AdminRepository):

    async def list_questions(self) -> list[dict]:
        return await self._rows("pair_game_questions", {"select": SELECT, "order": "id.asc"})

    async def create(self, admin_user_id, body: QuestionCreate, ip: str | None) -> dict:
        return await self._rpc("admin_create_pair_game_question", {
            "p_admin": str(admin_user_id), "p_topic": body.topic, "p_option_a": body.option_a,
            "p_option_b": body.option_b, "p_ip": ip,
        }, conflicts=_CONFLICTS)

    async def set_active(self, admin_user_id, question_id: int, active: bool, ip: str | None) -> dict:
        return await self._rpc("admin_set_pair_game_question_active", {
            "p_admin": str(admin_user_id), "p_id": question_id, "p_active": active, "p_ip": ip,
        }, conflicts=_CONFLICTS)


def _repo(caller: AdminCaller) -> QuestionRepository:
    return QuestionRepository(caller.settings.postgrest_url, caller.settings.supabase_service_role_key, caller.client)


@router.get("")
async def list_questions(caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """모든 질문(꺼진 것 포함), 번호 순. 주제 5 × 최대 99 = 495줄이라 PostgREST 한 번 읽기(1000줄)에 다 들어온다."""
    return {"items": await _repo(caller).list_questions()}


@router.post("", status_code=201)
async def create_question(body: QuestionCreate, request: Request, caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """그 주제의 다음 번호로 넣는다(꺼진 질문 번호도 다시 쓰지 않는다 — DB 가 정한다). 99번까지 차면 409 topic_full."""
    return await _repo(caller).create(caller.admin_user_id, body, request_ip(request))


@router.patch("/{question_id}")
async def toggle_question(
    question_id: Annotated[int, Path(ge=1, le=32767)], body: QuestionToggle, request: Request,
    caller: AdminCaller = Depends(get_admin_caller),
) -> dict:
    """끄기 · 켜기. 이미 그 상태면 그대로 200(기록 없음). 없으면 404 not_found,
    주제의 켜진 질문이 5개 이하일 때 끄면 409 too_few_active."""
    return await _repo(caller).set_active(caller.admin_user_id, question_id, body.active, request_ip(request))

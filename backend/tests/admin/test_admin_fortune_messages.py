"""관리자 「포춘쿠키 쪽지」 길(12-12 사용자 결정: 넣기 + 끄기/켜기만, 지우기 · 글 고치기 없음).

관리자 가짜(admin_world)는 그대로 두고, 이 파일에서만 fortune_messages 읽기 · 두 DB 함수를 앞에서 받는다.
"""
import json

import httpx
import pytest

from admin_world import ADMIN, STRANGER, bearer
from app.core import errors

ADMIN_HEADERS = bearer(sub=ADMIN, aal="aal2")
CREATE = "admin_create_fortune_message"
SET_ACTIVE = "admin_set_fortune_message_active"


class FortuneSide:
    """쪽지 길이 부르는 곳의 가짜. 모르는 요청은 관리자 가짜(world.handle)로 넘긴다."""

    def __init__(self, fallback):
        self.fallback = fallback
        self.rpcs: list[tuple[str, dict]] = []
        self.rpc_error: dict | None = None
        self.rows: list[dict] = []
        self.list_requests: list[httpx.Request] = []

    def handle(self, request: httpx.Request) -> httpx.Response:
        path = request.url.path
        if path in (f"/rest/v1/rpc/{CREATE}", f"/rest/v1/rpc/{SET_ACTIVE}"):
            name, body = path.rsplit("/", 1)[-1], json.loads(request.content)
            self.rpcs.append((name, body))
            if self.rpc_error is not None:
                return httpx.Response(400, json=self.rpc_error)
            if name == CREATE:
                return httpx.Response(200, json={"id": 131})
            return httpx.Response(200, json={"id": body["p_id"], "active": body["p_active"]})
        if path == "/rest/v1/fortune_messages" and request.method == "GET":
            self.list_requests.append(request)
            return httpx.Response(200, json=self.rows)
        return self.fallback(request)


@pytest.fixture(autouse=True)
def side(world) -> FortuneSide:
    # conftest 의 client 가 world.handle 로 전송기를 만들기 전에 바꿔 끼운다(autouse 가 먼저 돈다).
    fortune_side = FortuneSide(world.handle)
    world.handle = fortune_side.handle
    return fortune_side


def _create(client, *, headers=ADMIN_HEADERS, **overrides):
    body = {"topic": "talk", "headline": "먼저 웃는 날", "body": "가벼운 농담 하나로 시작해 보세요.", **overrides}
    return client.post("/admin/fortune-messages", json=body, headers=headers)


def _toggle(client, message_id=101, active=False, headers=ADMIN_HEADERS):
    return client.patch(f"/admin/fortune-messages/{message_id}", json={"active": active}, headers=headers)


# 관문 ----------------------------------------------------------------------------

def _call(client, method: str, headers: dict):
    if method == "GET":
        return client.get("/admin/fortune-messages", headers=headers)
    if method == "POST":
        return _create(client, headers=headers)
    return _toggle(client, headers=headers)


@pytest.mark.parametrize("method", ["GET", "POST", "PATCH"])
def test_no_token_is_401(client, side, method):
    response = _call(client, method, {})

    assert response.status_code == 401
    assert response.json()["detail"] == errors.LOGIN_REQUIRED
    assert (side.rpcs, side.list_requests) == ([], [])


@pytest.mark.parametrize("method", ["GET", "POST", "PATCH"])
def test_without_the_second_factor_is_403_mfa_required(client, side, method):
    response = _call(client, method, bearer(sub=ADMIN, aal="aal1"))

    assert (response.status_code, response.json()["detail"]) == (403, "mfa_required")
    assert (side.rpcs, side.list_requests) == ([], [])


@pytest.mark.parametrize("method", ["GET", "POST", "PATCH"])
def test_a_plain_user_is_403_not_admin(client, world, side, method):
    world.caller = STRANGER

    response = _call(client, method, bearer(sub=STRANGER, aal="aal2"))

    assert (response.status_code, response.json()["detail"]) == (403, "not_admin")
    assert (side.rpcs, side.list_requests) == ([], [])


# 목록 ----------------------------------------------------------------------------

def _row(message_id: int, **overrides) -> dict:
    return {"id": message_id, "topic": "talk", "headline": "한마디", "body": "설명", "active": True,
            "created_at": "2026-12-12T05:00:00+00:00", **overrides}


def test_list_reads_every_message_including_disabled_ones_in_id_order(client, side):
    side.rows = [_row(101), _row(102, active=False), _row(431, topic="me")]

    response = client.get("/admin/fortune-messages", headers=ADMIN_HEADERS)

    assert response.status_code == 200
    assert response.json() == {"items": side.rows}
    (request,) = side.list_requests
    params = request.url.params
    assert params["order"] == "id.asc"
    assert set(params["select"].split(",")) == {"id", "topic", "headline", "body", "active", "created_at"}
    # 꺼진 것도 본다 — active 로 거르지 않고, 쪽 나누기도 없다(최대 396줄).
    assert "active" not in params
    assert "limit" not in params and "offset" not in params


# 넣기 ----------------------------------------------------------------------------

def test_create_sends_the_trimmed_text_to_the_db_function_and_returns_the_new_id(client, side):
    response = _create(client, topic="heart", headline="  설레는 날  ", body="\t작은 연락 하나에 두근거려요. ")

    assert (response.status_code, response.json()) == (201, {"id": 131})
    (rpc,) = side.rpcs
    assert rpc == (CREATE, {
        "p_admin": ADMIN, "p_topic": "heart", "p_headline": "설레는 날", "p_body": "작은 연락 하나에 두근거려요.",
        # 시험 클라이언트 주소("testclient")는 IP 가 아니라 기록에 싣지 않는다(request_ip).
        "p_ip": None,
    })


def test_the_web_cannot_choose_the_number(client, side):
    response = _create(client, id=999)

    assert response.status_code == 201
    assert "p_id" not in side.rpcs[0][1]


def test_headline_40_and_body_60_are_allowed(client, side):
    response = _create(client, headline="가" * 40, body="나" * 60)

    assert response.status_code == 201


@pytest.mark.parametrize("overrides", [
    {"headline": ""},
    {"headline": "   "},
    {"headline": "​"},
    {"headline": "가" * 41},
    {"headline": "두\n줄"},
    {"headline": "방향‮글"},
    {"body": ""},
    {"body": "  "},
    {"body": "나" * 61},
    {"body": "두\n줄"},
    {"body": "탭\t글"},
    {"topic": "love"},
    {"topic": None},
], ids=["한마디 빈", "한마디 공백", "한마디 0폭", "한마디 41자", "한마디 줄바꿈", "한마디 글 방향", "설명 빈", "설명 공백",
        "설명 61자", "설명 줄바꿈", "설명 탭", "모르는 주제", "주제 null"])
def test_a_bad_field_is_422_before_the_db_is_called(client, side, overrides):
    response = _create(client, **overrides)

    assert response.status_code == 422
    assert side.rpcs == []


@pytest.mark.parametrize("missing", ["topic", "headline", "body"])
def test_a_missing_field_is_422_before_the_db_is_called(client, side, missing):
    body = {"topic": "talk", "headline": "한마디", "body": "설명"}
    del body[missing]

    response = client.post("/admin/fortune-messages", json=body, headers=ADMIN_HEADERS)

    assert response.status_code == 422
    assert side.rpcs == []


def test_a_full_topic_is_409_topic_full(client, side):
    side.rpc_error = {"code": "CM409", "message": "topic full"}

    response = _create(client)

    assert (response.status_code, response.json()["detail"]) == (409, "topic_full")


def test_create_by_an_admin_removed_from_the_list_is_403_not_admin(client, side):
    side.rpc_error = {"code": "42501", "message": "not admin"}

    response = _create(client)

    assert (response.status_code, response.json()["detail"]) == (403, "not_admin")


# 끄기 · 켜기 -----------------------------------------------------------------------

@pytest.mark.parametrize("active", [False, True])
def test_toggle_sends_the_id_and_state_to_the_db_function(client, side, active):
    response = _toggle(client, 205, active)

    assert (response.status_code, response.json()) == (200, {"id": 205, "active": active})
    (rpc,) = side.rpcs
    assert rpc == (SET_ACTIVE, {"p_admin": ADMIN, "p_id": 205, "p_active": active, "p_ip": None})


def test_toggle_of_a_missing_number_is_404_not_found(client, side):
    side.rpc_error = {"code": "CM404", "message": "not found"}

    response = _toggle(client, 499)

    assert (response.status_code, response.json()["detail"]) == (404, "not_found")


def test_disabling_below_the_floor_is_409_too_few_active(client, side):
    side.rpc_error = {"code": "CM409", "message": "too few active"}

    response = _toggle(client)

    assert (response.status_code, response.json()["detail"]) == (409, "too_few_active")


def test_toggle_by_an_admin_removed_from_the_list_is_403_not_admin(client, side):
    side.rpc_error = {"code": "42501", "message": "not admin"}

    response = _toggle(client)

    assert (response.status_code, response.json()["detail"]) == (403, "not_admin")


@pytest.mark.parametrize("message_id", ["0", "32768", "abc"])
def test_a_number_outside_smallint_is_422(client, side, message_id):
    response = client.patch(f"/admin/fortune-messages/{message_id}", json={"active": False}, headers=ADMIN_HEADERS)

    assert response.status_code == 422
    assert side.rpcs == []


@pytest.mark.parametrize("body", [{}, {"active": None}], ids=["빠짐", "null"])
def test_toggle_without_a_state_is_422(client, side, body):
    response = client.patch("/admin/fortune-messages/101", json=body, headers=ADMIN_HEADERS)

    assert response.status_code == 422
    assert side.rpcs == []

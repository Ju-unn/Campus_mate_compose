"""관리자 「우리 통할까?」 질문 관리(12-12 사용자 결정: 목록 · 넣기 · 끄기/켜기, 지우기 · 글 고치기 없음).

관리자 가짜(admin_world)는 그대로 두고, 이 파일에서만 pair_game_questions 읽기 · 두 DB 함수를 앞에서 받는다.
번호 고르기 · 켜진 질문 바닥 5 · 작업 기록 값 · 기록 실패 때 되돌리기는 DB 함수 몫이라
supabase/tests/admin_pair_game_questions_test.sql 이 본다. 여기서는 서버가 보내는 값과 DB 오류 → HTTP 를 본다.
"""
import json

import httpx
import pytest

from admin_world import ADMIN, STRANGER, bearer
from app.core import errors

ADMIN_HEADERS = bearer(sub=ADMIN, aal="aal2")
PATH = "/admin/pair-game-questions"
CREATE = "admin_create_pair_game_question"
SET_ACTIVE = "admin_set_pair_game_question_active"


def _question(qid: int, topic: str, *, active: bool = True) -> dict:
    return {"id": qid, "topic": topic, "option_a": f"A{qid}", "option_b": f"B{qid}", "active": active}


class QuestionSide:
    """질문 길이 부르는 곳의 가짜. 모르는 요청은 관리자 가짜(world.handle)로 넘긴다."""

    def __init__(self, fallback):
        self.fallback = fallback
        self.rows: list[dict] = []
        self.list_requests: list[httpx.Request] = []
        self.rpcs: list[tuple[str, dict]] = []
        # DB 함수가 낸 오류(상태, 본문). PostgREST 는 raise exception 을 400 + {code, message} 로 싣는다.
        self.rpc_error: tuple[int, dict] | None = None

    def handle(self, request: httpx.Request) -> httpx.Response:
        path = request.url.path
        if path in (f"/rest/v1/rpc/{CREATE}", f"/rest/v1/rpc/{SET_ACTIVE}"):
            name, body = path.rsplit("/", 1)[-1], json.loads(request.content)
            self.rpcs.append((name, body))
            if self.rpc_error is not None:
                return httpx.Response(self.rpc_error[0], json=self.rpc_error[1])
            if name == CREATE:
                return httpx.Response(200, json={"id": 104, "topic": body["p_topic"], "option_a": body["p_option_a"],
                                                 "option_b": body["p_option_b"], "active": True})
            return httpx.Response(200, json=_question(body["p_id"], "date", active=body["p_active"]))
        if path == "/rest/v1/pair_game_questions" and request.method == "GET":
            self.list_requests.append(request)
            return httpx.Response(200, json=self.rows)
        return self.fallback(request)


def _db_error(code: str, message: str) -> tuple[int, dict]:
    return 400, {"code": code, "message": message}


@pytest.fixture(autouse=True)
def side(world) -> QuestionSide:
    # conftest 의 client 가 world.handle 로 전송기를 만들기 전에 바꿔 끼운다(autouse 가 먼저 돈다).
    question_side = QuestionSide(world.handle)
    world.handle = question_side.handle
    return question_side


def _create(client, *, topic="date", option_a="산책", option_b="영화", headers=ADMIN_HEADERS):
    return client.post(PATH, json={"topic": topic, "option_a": option_a, "option_b": option_b}, headers=headers)


def _toggle(client, qid: int, active: bool, headers=ADMIN_HEADERS):
    return client.patch(f"{PATH}/{qid}", json={"active": active}, headers=headers)


# 관문 --------------------------------------------------------------------------------

def _call(client, method: str, headers: dict):
    if method == "GET":
        return client.get(PATH, headers=headers)
    if method == "POST":
        return _create(client, headers=headers)
    return _toggle(client, 101, False, headers=headers)


@pytest.mark.parametrize("method", ["GET", "POST", "PATCH"])
def test_no_token_is_401(client, side, method):
    response = _call(client, method, {})

    assert (response.status_code, response.json()["detail"]) == (401, errors.LOGIN_REQUIRED)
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
    assert (side.rpcs, side.list_requests, world.actions) == ([], [], [])


# 목록 --------------------------------------------------------------------------------

def test_list_has_every_question_including_off_ones_in_number_order(client, side):
    side.rows = [_question(101, "date"), _question(102, "date"), _question(103, "date", active=False),
                 _question(201, "food")]

    response = client.get(PATH, headers=ADMIN_HEADERS)

    assert response.status_code == 200
    assert response.json() == {"items": side.rows}
    (request,) = side.list_requests
    params = request.url.params
    assert params["order"] == "id.asc"
    assert set(params["select"].split(",")) == {"id", "topic", "option_a", "option_b", "active"}
    # 꺼진 것도 본다 — active 로 거르지 않고, 쪽 나누기도 없다(주제 5 × 최대 99 = 495줄).
    assert "active" not in params
    assert "limit" not in params and "offset" not in params


# 넣기 --------------------------------------------------------------------------------

def test_create_sends_the_trimmed_text_to_the_db_function_and_returns_its_row(client, world, side):
    response = _create(client, topic="date", option_a="  산책  ", option_b="영화\t")

    assert response.status_code == 201
    assert response.json() == {"id": 104, "topic": "date", "option_a": "산책", "option_b": "영화", "active": True}
    (rpc,) = side.rpcs
    assert rpc == (CREATE, {
        "p_admin": ADMIN, "p_topic": "date", "p_option_a": "산책", "p_option_b": "영화",
        # 시험 클라이언트 주소("testclient")는 IP 가 아니라 기록에 싣지 않는다(request_ip).
        "p_ip": None,
    })
    # 작업 기록은 DB 함수가 같은 트랜잭션에서 남긴다 — 서버가 따로 쓰지 않는다.
    assert world.actions == []


def test_the_web_cannot_choose_the_number(client, side):
    response = client.post(PATH, json={"id": 999, "topic": "date", "option_a": "산책", "option_b": "영화"},
                           headers=ADMIN_HEADERS)

    assert response.status_code == 201
    assert "p_id" not in side.rpcs[0][1]


def test_a_full_topic_is_409_topic_full(client, side):
    side.rpc_error = _db_error("CM409", "topic full")

    response = _create(client, topic="date")

    assert (response.status_code, response.json()["detail"]) == (409, "topic_full")


@pytest.mark.parametrize(("body", "why"), [
    ({"topic": "date", "option_a": "", "option_b": "영화"}, "빈 A"),
    ({"topic": "date", "option_a": "   ", "option_b": "영화"}, "공백만"),
    ({"topic": "date", "option_a": "​", "option_b": "영화"}, "0폭 문자만"),
    ({"topic": "date", "option_a": "가" * 21, "option_b": "영화"}, "21자"),
    ({"topic": "date", "option_a": "산책\n하기", "option_b": "영화"}, "줄바꿈"),
    ({"topic": "date", "option_a": "영화", "option_b": " 영화 "}, "A = B"),
    ({"topic": "sports", "option_a": "산책", "option_b": "영화"}, "모르는 주제"),
    ({"topic": "date", "option_a": "산책"}, "B 없음"),
])
def test_bad_input_is_422_before_anything_runs(client, world, side, body, why):
    response = client.post(PATH, json=body, headers=ADMIN_HEADERS)

    assert response.status_code == 422, why
    assert (side.rpcs, world.actions) == ([], []), why


def test_twenty_characters_is_fine(client, side):
    assert _create(client, option_a="가" * 20).status_code == 201


def test_when_the_db_function_fails_it_is_500(client, side):
    """기록 줄을 못 넣는 등 DB 함수가 실패하면 넣기도 함께 되돌려진다(한 트랜잭션 — pgTAP 이 본다). 서버는 500."""
    side.rpc_error = (500, {})

    assert _create(client).status_code == 500


def test_create_by_an_admin_removed_from_the_list_is_403_not_admin(client, side):
    side.rpc_error = _db_error("42501", "not admin")

    response = _create(client)

    assert (response.status_code, response.json()["detail"]) == (403, "not_admin")


# 끄기 · 켜기 ----------------------------------------------------------------------------

@pytest.mark.parametrize("active", [False, True])
def test_toggle_sends_the_id_and_state_to_the_db_function_and_returns_its_row(client, world, side, active):
    response = _toggle(client, 101, active)

    assert (response.status_code, response.json()) == (200, _question(101, "date", active=active))
    (rpc,) = side.rpcs
    assert rpc == (SET_ACTIVE, {"p_admin": ADMIN, "p_id": 101, "p_active": active, "p_ip": None})
    assert world.actions == []


def test_turning_off_at_the_floor_of_five_is_409_too_few_active(client, side):
    """게임은 주제마다 켜진 질문 하나를 고른다(chat/pair_game.pick_questions) — 주제에 켜진 질문을 5개 아래로 내리지 않는다(DB 함수)."""
    side.rpc_error = _db_error("CM409", "too few active")

    response = _toggle(client, 201, False)

    assert (response.status_code, response.json()["detail"]) == (409, "too_few_active")


def test_the_same_state_again_is_200_with_the_row_as_it_is(client, side):
    """이미 켜진 101 을 또 켜기(12-12 대장 결정, 게임1 과 같다) — 서버가 미리 읽어 409 로 막지 않고 DB 함수 답을 그대로 준다.
    바꾸지도 기록하지도 않는 건 DB 함수 몫(pgTAP)."""
    response = _toggle(client, 101, True)

    assert (response.status_code, response.json()) == (200, _question(101, "date", active=True))
    assert [name for name, _ in side.rpcs] == [SET_ACTIVE]


def test_an_unknown_question_is_404(client, side):
    side.rpc_error = _db_error("CM404", "not found")

    response = _toggle(client, 999, False)

    assert (response.status_code, response.json()["detail"]) == (404, "not_found")


def test_toggle_by_an_admin_removed_from_the_list_is_403_not_admin(client, side):
    side.rpc_error = _db_error("42501", "not admin")

    response = _toggle(client, 101, False)

    assert (response.status_code, response.json()["detail"]) == (403, "not_admin")


@pytest.mark.parametrize("qid", ["0", "32768", "abc"])
def test_a_number_outside_smallint_is_422(client, side, qid):
    response = client.patch(f"{PATH}/{qid}", json={"active": False}, headers=ADMIN_HEADERS)

    assert response.status_code == 422
    assert side.rpcs == []


def test_only_active_can_be_changed(client, side):
    """글 고치기는 없다(사용자 결정) — active 밖의 칸은 받지 않는다."""
    response = client.patch(f"{PATH}/101", json={"active": False, "option_a": "바꿈"}, headers=ADMIN_HEADERS)

    assert response.status_code == 422
    assert side.rpcs == []

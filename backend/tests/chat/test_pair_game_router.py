"""우리 통할까? 경로 시험. test_chat_router.py 와 같은 덮기 방식(목 트랜스포트 하나에 PostgREST · FCM 을 다 받는다)."""
import json
from datetime import datetime, timedelta

import httpx
import pytest
from fastapi.testclient import TestClient

import app.chat.router as router_module
from app.cards.push import FcmSender
from app.core import errors
from app.core.deps import get_client, get_now, get_settings
from app.core.time import SEOUL
from app.main import app
from app.settings import Settings
from private_columns import plaintext_gone

ME = "11111111-1111-1111-1111-111111111111"
PARTNER = "22222222-2222-2222-2222-222222222222"
MATCH_ID = "33333333-3333-3333-3333-333333333333"
GAME_ID = "44444444-4444-4444-4444-444444444444"
AUTH_HEADERS = {"Authorization": "Bearer valid-token"}
NOW = datetime(2026, 12, 14, 14, 0, tzinfo=SEOUL)
NICKNAMES = {ME: "나비", PARTNER: "여우비"}

# 주제마다 두 개씩. 게임은 x01 다섯 개로 한다.
QUESTIONS = {
    q: {"id": q, "topic": topic, "option_a": f"A{q}", "option_b": f"B{q}", "active": True}
    for base, topic in ((100, "date"), (200, "food"), (300, "rest"), (400, "habit"), (500, "love"))
    for q in (base + 1, base + 2)
}
GAME_QUESTIONS = [101, 201, 301, 401, 501]


class _FakeCredentials:
    valid = True
    token = "ya29.test"


@pytest.fixture(autouse=True)
def overrides():
    app.dependency_overrides[get_settings] = lambda: Settings(
        supabase_url="https://x.supabase.co", supabase_service_role_key="service-key",
        auth_hook_signing_secret="whsec_test", discord_webhook_url="https://discord.com/api/webhooks/t",
        google_cloud_project="campus-mate-test", openai_api_key="sk-test",
        phone_encryption_key="phone-key-test", identity_hmac_key="identity-key-test",
    )
    app.dependency_overrides[get_now] = lambda: NOW
    yield
    app.dependency_overrides.clear()


def _participant(profile_id: str, **overrides) -> dict:
    return {"profile_id": profile_id, "trust_response": None, "left_at": None, "last_read_at": None,
            "profiles": {"status": "active"}, **overrides}


def _game(started_by: str = PARTNER, **overrides) -> dict:
    return {"id": GAME_ID, "match_id": MATCH_ID, "started_by": started_by, "question_ids": GAME_QUESTIONS,
            "created_at": (NOW - timedelta(hours=1)).isoformat(),
            "expires_at": (NOW + timedelta(days=2)).isoformat(), "finished_at": None, "reminded_at": None,
            **overrides}


def _answers(profile_id: str, choices: str) -> list[dict]:
    return [{"game_id": GAME_ID, "profile_id": profile_id, "question_id": q, "choice": c,
             "created_at": (NOW - timedelta(hours=1)).isoformat()}
            for q, c in zip(GAME_QUESTIONS, choices)]


class _Db:
    """목 PostgREST 한 벌. rpc 는 성공하면 표에 반영해서, 답한 뒤 다시 읽는 상태까지 실제처럼 보인다."""

    def __init__(self, *, game: dict | None = None, answers: list[dict] | None = None,
                 partner: dict | None = None, starts: list[datetime] | None = None) -> None:
        self.match = {
            "id": MATCH_ID, "profile_a": ME, "profile_b": PARTNER, "created_at": "2126-09-22T10:00:00+09:00",
            "trust_passed_at": None, "chat_closed_at": None,
            "match_participants": [_participant(ME), partner or _participant(PARTNER)],
        }
        self.game = game
        self.answers = answers or []
        # 내가(ME) 판을 시작한 시각들 — 한 주 시작 수 조회가 읽는다.
        self.starts = starts or []
        self.hearts: dict[str, int] = {}
        self.rpcs: list[tuple[str, dict]] = []
        self.writes: list[str] = []
        self.pushes: list[dict] = []
        # 다음 rpc 응답을 바꿔 끼운다(오류 시험).
        self.rpc_error: tuple[int, dict] | None = None

    def _rpc(self, name: str, payload: dict) -> httpx.Response:
        self.rpcs.append((name, payload))
        if self.rpc_error:
            return httpx.Response(self.rpc_error[0], json=self.rpc_error[1])
        if name == "start_pair_game":
            self.game = _game(started_by=payload["p_profile_id"], question_ids=payload["p_question_ids"])
            self.answers += _answers(payload["p_profile_id"], "".join(payload["p_choices"]))
            return httpx.Response(200, json=GAME_ID)
        self.answers += _answers(payload["p_profile_id"], "".join(payload["p_choices"]))
        self.game = {**self.game, "finished_at": NOW.isoformat()}
        self.hearts = {ME: 5, PARTNER: 5}
        return httpx.Response(200, json=[{"same_count": 0, "hearts_a": 5, "hearts_b": 5}])

    def handler(self, request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        params = request.url.params
        if "fcm.googleapis.com" in url:
            self.pushes.append(json.loads(request.content)["message"])
            return httpx.Response(200, json={"name": "projects/x/messages/1"})
        if request.url.path == "/realtime/v1/api/broadcast":
            return httpx.Response(202)
        name = request.url.path.rsplit("/", 1)[-1]
        if name in ("start_pair_game", "finish_pair_game"):
            return self._rpc(name, json.loads(request.content))
        if "/rest/v1/rpc/" in url:
            return httpx.Response(200, json=[])  # 카카오 아이디 복호화 등 — 이 시험과 상관없다
        if "/rest/v1/" in url and request.method != "GET":
            self.writes.append(url)
        if "/rest/v1/matches" in url:
            return httpx.Response(200, json=[self.match])
        if "/rest/v1/pair_games" in url and "started_by" in params:
            # 한 주 시작 수 — 서버가 넘긴 주 시작(gte) 이후 내가 시작한 판만 돌려준다.
            since = datetime.fromisoformat(params["created_at"].removeprefix("gte."))
            mine = params["started_by"] == f"eq.{ME}"
            return httpx.Response(200, json=[{"id": str(at)} for at in self.starts if mine and at >= since])
        if "/rest/v1/pair_games" in url:
            return httpx.Response(200, json=[self.game] if self.game else [])
        if "/rest/v1/pair_game_answers" in url:
            who = params.get("profile_id", "")
            return httpx.Response(200, json=[a for a in self.answers if not who or a["profile_id"] in who])
        if "/rest/v1/pair_game_questions" in url:
            ids = params.get("id", "")
            if any(int(q) > 32767 for q in ids.strip("in.()").split(",") if q):
                return httpx.Response(400, json={"code": "22003", "message": "value out of range for type smallint"})
            rows = [q for q in QUESTIONS.values() if not ids or str(q["id"]) in ids.strip("in.()").split(",")]
            return httpx.Response(200, json=rows)
        if "/rest/v1/heart_transactions" in url:
            who = params["profile_id"].removeprefix("eq.")
            return httpx.Response(200, json=[{"amount": self.hearts[who]}] if self.hearts.get(who) else [])
        if "/rest/v1/profiles" in url:
            who = params["id"].removeprefix("eq.")
            return httpx.Response(200, json=[{"id": who, "nickname": NICKNAMES[who], "profile_avatars": []}])
        if "/rest/v1/push_tokens" in url:
            return httpx.Response(200, json=[{"token": "tok"}])
        return httpx.Response(200, json=[])


def _client(db: _Db, me: str = ME) -> TestClient:
    def wrapped(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if "/auth/v1/user" in url:
            return httpx.Response(200, json={"id": me})
        if "student_verification" in url and request.method == "GET":
            return httpx.Response(200, json=[{"student_verification": "verified", "department": "컴공", "school_email_verified_at": "2026-10-01T00:00:00+00:00"}])
        return plaintext_gone(request) or db.handler(request)

    client = httpx.AsyncClient(transport=httpx.MockTransport(wrapped))
    app.dependency_overrides[get_client] = lambda: client
    app.dependency_overrides[router_module.get_sender] = lambda: FcmSender(
        "campus-mate-test", client, credentials=_FakeCredentials())
    return TestClient(app)


def _answer(db: _Db, question_ids=GAME_QUESTIONS, choices=("a", "a", "a", "a", "a"), me: str = ME):
    return _client(db, me).post(f"/chat/matches/{MATCH_ID}/pair-game/answers", headers=AUTH_HEADERS,
                                json={"question_ids": list(question_ids), "choices": list(choices)})


# 질문 ----------------------------------------------------------------------

def test_questions_before_start_saves_nothing():
    db = _Db()

    response = _client(db).get(f"/chat/matches/{MATCH_ID}/pair-game/questions", headers=AUTH_HEADERS)

    assert response.status_code == 200
    questions = response.json()["questions"]
    assert [q["topic"] for q in questions] == ["date", "food", "rest", "habit", "love"]
    assert set(questions[0]) == {"id", "topic", "option_a", "option_b"}
    assert db.writes == [] and db.rpcs == []


def test_questions_skip_ones_either_of_us_answered():
    seen = [{**a, "profile_id": PARTNER} for a in _answers(PARTNER, "aaaaa")]
    db = _Db(answers=seen)

    questions = _client(db).get(f"/chat/matches/{MATCH_ID}/pair-game/questions", headers=AUTH_HEADERS).json()

    assert [q["id"] for q in questions["questions"]] == [102, 202, 302, 402, 502]


def test_questions_of_a_started_game_are_that_game():
    db = _Db(game=_game(question_ids=[102, 201, 302, 401, 502]), answers=_answers(PARTNER, "abab"))

    questions = _client(db).get(f"/chat/matches/{MATCH_ID}/pair-game/questions", headers=AUTH_HEADERS).json()

    assert [q["id"] for q in questions["questions"]] == [102, 201, 302, 401, 502]


# 한 주 시작 3번(12-12 사용자 결정: 다 쓴 사람은 「시작하기」 때부터 막는다) ---------

# NOW(12-14 월 14:00) 가 든 주의 시작 = 한국 시간 월요일 0시.
WEEK_START = datetime(2026, 12, 14, 0, 0, tzinfo=SEOUL)


def _questions(db: _Db):
    return _client(db).get(f"/chat/matches/{MATCH_ID}/pair-game/questions", headers=AUTH_HEADERS)


def test_three_starts_this_week_cannot_start_a_new_game():
    db = _Db(starts=[WEEK_START + timedelta(hours=h) for h in (1, 2, 3)])

    response = _questions(db)

    assert response.status_code == 409
    assert response.json() == {"detail": errors.PAIR_GAME_WEEKLY_LIMIT}
    assert db.writes == [] and db.rpcs == []


def test_three_starts_this_week_can_still_join_partner_game():
    """「나도 하기」는 절대 막지 않는다(§8-1)."""
    db = _Db(game=_game(), answers=_answers(PARTNER, "aaaaa"),
             starts=[WEEK_START + timedelta(hours=h) for h in (1, 2, 3)])

    response = _questions(db)

    assert response.status_code == 200
    assert [q["id"] for q in response.json()["questions"]] == GAME_QUESTIONS


def test_two_starts_this_week_can_start():
    db = _Db(starts=[WEEK_START + timedelta(hours=h) for h in (1, 2)])

    response = _questions(db)

    assert response.status_code == 200
    assert len(response.json()["questions"]) == 5


@pytest.mark.parametrize(("third_start", "status"), [
    (WEEK_START - timedelta(minutes=1), 200),  # 지난주 일요일 23:59 — 세지 않는다
    (WEEK_START, 409),                          # 월요일 0:00 — 센다
])
def test_week_begins_monday_midnight_seoul(third_start, status):
    db = _Db(starts=[WEEK_START + timedelta(hours=1), WEEK_START + timedelta(hours=2), third_start])

    assert _questions(db).status_code == status


# 시작 ----------------------------------------------------------------------

def test_first_answers_start_game_and_push_partner():
    db = _Db()

    response = _answer(db, choices=("a", "b", "a", "b", "a"))

    assert response.status_code == 200
    assert db.rpcs == [("start_pair_game", {
        "p_match_id": MATCH_ID, "p_profile_id": ME, "p_question_ids": GAME_QUESTIONS,
        "p_choices": ["a", "b", "a", "b", "a"], "p_now": NOW.isoformat(),
    })]
    push = db.pushes[0]
    assert len(db.pushes) == 1
    assert push["notification"]["body"] == "나비 님이 우리 통할까? 답을 다 골랐어요"
    assert push["data"]["route"] == "chat"
    assert push["data"]["match_id"] == MATCH_ID
    assert response.json()["pair_game"]["status"] == "waiting_partner"
    assert response.json()["pair_game"]["started_by_me"] is True


def test_partner_in_room_no_push():
    db = _Db(partner=_participant(PARTNER, last_read_at=(NOW - timedelta(seconds=10)).isoformat()))

    assert _answer(db).status_code == 200
    assert db.pushes == []


def test_start_needs_one_active_question_per_topic():
    two_dates = [101, 102, 301, 401, 501]
    assert _answer(_Db(), question_ids=two_dates).json() == {"detail": errors.INVALID_INPUT}

    db = _Db()
    QUESTIONS[101]["active"] = False
    try:
        assert _answer(db).status_code == 422
    finally:
        QUESTIONS[101]["active"] = True
    assert db.rpcs == []


@pytest.mark.parametrize("body", [
    {"question_ids": GAME_QUESTIONS, "choices": ["a", "a", "a", "a", "c"]},
    {"question_ids": GAME_QUESTIONS[:4], "choices": ["a", "a", "a", "a"]},
    {"question_ids": GAME_QUESTIONS, "choices": ["a", "a", "a", "a"]},
    # smallint 밖 — DB 에 닿으면 500 이 된다.
    {"question_ids": [101, 201, 301, 401, 99999], "choices": ["a", "a", "a", "a", "a"]},
])
def test_a_malformed_body_is_refused_before_anything_runs(body):
    db = _Db()

    response = _client(db).post(f"/chat/matches/{MATCH_ID}/pair-game/answers", headers=AUTH_HEADERS, json=body)

    assert response.status_code == 422
    assert db.rpcs == []


# 끝내기 --------------------------------------------------------------------

def test_second_answers_finish_and_push_first():
    db = _Db(game=_game(), answers=_answers(PARTNER, "aabba"))

    response = _answer(db, choices=("a", "a", "a", "a", "a"))

    assert response.status_code == 200
    assert [name for name, _ in db.rpcs] == ["finish_pair_game"]
    assert db.rpcs[0][1] == {"p_game_id": GAME_ID, "p_profile_id": ME,
                             "p_choices": ["a", "a", "a", "a", "a"], "p_now": NOW.isoformat()}
    assert [p["notification"]["body"] for p in db.pushes] == ["나비 님도 다 골랐어요. 결과를 확인해 보세요"]
    state = response.json()["pair_game"]
    assert state["status"] == "finished"
    assert state["result"]["my_hearts"] == 5
    assert state["result"]["same_count"] == 3


def test_answers_to_other_questions_after_partner_started_is_started_409():
    """문제를 푸는 사이 상대가 먼저 시작했다 — 거의 동시 시작과 같은 상황이라 같은 409(앱은 방을 다시 읽어 「나도 하기」로)."""
    db = _Db(game=_game(), answers=_answers(PARTNER, "aaaaa"))

    response = _answer(db, question_ids=[102, 202, 302, 402, 502])

    assert response.status_code == 409
    assert response.json() == {"detail": errors.PAIR_GAME_STARTED}
    assert db.rpcs == [] and db.pushes == []


def test_answers_must_match_my_own_game_questions():
    db = _Db(game=_game(started_by=ME), answers=_answers(ME, "aaaaa"))

    response = _answer(db, question_ids=[102, 202, 302, 402, 502])

    assert response.status_code == 422
    assert response.json() == {"detail": errors.INVALID_INPUT}
    assert db.rpcs == []


def test_finish_after_partner_left_is_409():
    db = _Db(game=_game(), answers=_answers(PARTNER, "aaaaa"),
             partner=_participant(PARTNER, left_at=NOW.isoformat()))

    response = _answer(db)

    assert response.status_code == 409
    assert response.json() == {"detail": errors.CHAT_PARTNER_LEFT}
    assert db.rpcs == []


def test_someone_outside_the_room_gets_404_and_nothing_runs():
    stranger = "55555555-5555-5555-5555-555555555555"
    db = _Db(game=_game(), answers=_answers(PARTNER, "aaaaa"))

    questions = _client(db, stranger).get(f"/chat/matches/{MATCH_ID}/pair-game/questions", headers=AUTH_HEADERS)
    answers = _answer(db, me=stranger)

    assert (questions.status_code, questions.json()) == (404, {"detail": errors.CHAT_NOT_FOUND})
    assert (answers.status_code, answers.json()) == (404, {"detail": errors.CHAT_NOT_FOUND})
    assert db.rpcs == [] and db.pushes == [] and db.writes == []


@pytest.mark.parametrize(("game", "status", "body", "detail"), [
    # 둘이 거의 동시에 시작 — 늦은 쪽은 방을 다시 읽어 「나도 하기」로 간다.
    (None, 409, {"code": "23505", "message": "duplicate key"}, errors.PAIR_GAME_STARTED),
    (None, 400, {"code": "P0001", "message": "pair_game_weekly_limit"}, errors.PAIR_GAME_WEEKLY_LIMIT),
    (_game(), 409, {"code": "23505", "message": "duplicate key"}, errors.PAIR_GAME_ALREADY_ANSWERED),
    (_game(), 400, {"code": "P0001", "message": "pair_game_closed"}, errors.PAIR_GAME_CLOSED),
])
def test_rpc_refusals_are_409_with_their_own_words(game, status, body, detail):
    db = _Db(game=game, answers=_answers(PARTNER, "aaaaa") if game else None)
    db.rpc_error = (status, body)

    response = _answer(db)

    assert response.status_code == 409
    assert response.json() == {"detail": detail}
    assert db.pushes == []


# 방 응답 --------------------------------------------------------------------

def _room(db: _Db, me: str = ME) -> dict:
    response = _client(db, me).get(f"/chat/matches/{MATCH_ID}", headers=AUTH_HEADERS)
    assert response.status_code == 200
    return response.json()


def test_room_without_a_game_has_null_pair_game():
    assert _room(_Db())["pair_game"] is None


def test_room_shows_my_turn_when_partner_started():
    state = _room(_Db(game=_game(), answers=_answers(PARTNER, "aaaaa")))["pair_game"]

    assert state == {"status": "my_turn", "started_by_me": False,
                     "expires_at": _game()["expires_at"], "result": None}


def _finished(hearts: dict[str, int]) -> _Db:
    # 같은 답 2개(101 · 401), 다른 답 3개.
    db = _Db(game=_game(finished_at=NOW.isoformat()),
             answers=_answers(PARTNER, "abbba") + _answers(ME, "aaabb"))
    db.hearts = hearts
    return db


def test_room_result_never_leaks_other_answers():
    db = _finished({ME: 5, PARTNER: 5})

    room = _room(db)

    result = room["pair_game"]["result"]
    assert [row["question_id"] for row in result["same"]] == [101, 401]
    text = json.dumps(room)
    for different in (201, 301, 501):
        assert f"A{different}" not in text and f"B{different}" not in text


def test_result_my_hearts_per_viewer():
    db = _finished({ME: 5})

    assert _room(db, ME)["pair_game"]["result"]["my_hearts"] == 5
    assert _room(db, PARTNER)["pair_game"]["result"]["my_hearts"] == 0

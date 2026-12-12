import json
from datetime import UTC, datetime

import httpx
import pytest
from fastapi.testclient import TestClient

from app.core import errors
from app.core.deps import get_client, get_now, get_settings
from app.fortune.content import PLACES, TIMES
from app.main import app
from app.settings import Settings

PROFILE_ID = "11111111-1111-1111-1111-111111111111"
AUTH_HEADERS = {"Authorization": "Bearer valid-token"}
# 한국 2026-12-13 오전 9시.
NOW = datetime(2026, 12, 13, 0, 0, tzinfo=UTC)
MESSAGES = {
    101: {"headline": "먼저 웃어 주는 사람이 이기는 날", "body": "오늘은 가벼운 농담 하나로 시작해 보세요."},
    202: {"headline": "작은 용기가 큰 변화를 만드는 날", "body": "망설이던 말 한마디를 꺼내 보세요."},
    303: {"headline": "대화 신청 버튼에 좋은 기운이 있어요", "body": "오늘은 신청하기 좋은 날이에요."},
}


def _opening(day: str, message_id: int = 101, place: str = "도서관", time_label: str = "오전 10시 10분") -> dict:
    return {"day": day, "message_id": message_id, "place": place, "time_label": time_label}


class FakeDb:
    """PostgREST 대신 답한다. rpc 가 받은 몸통은 rpc_calls 에 남는다."""

    def __init__(self, recent: list[dict] | None = None, active: list[int] | None = None,
                 rpc: dict | None = None, fail: bool = False):
        self.recent = recent or []
        self.active = active if active is not None else sorted(MESSAGES)
        self.rpc = rpc
        self.fail = fail
        self.rpc_calls: list[dict] = []

    def __call__(self, request: httpx.Request) -> httpx.Response:
        if self.fail:
            return httpx.Response(500, json={"message": "db down"})
        path, params = request.url.path, request.url.params
        if request.method == "POST" and path.endswith("/rpc/open_fortune_cookie"):
            body = json.loads(request.content)
            self.rpc_calls.append(body)
            row = self.rpc or {"message_id": body["p_message_id"], "place": body["p_place"],
                               "time_label": body["p_time_label"], "granted": True}
            return httpx.Response(200, json=[row])
        if request.method == "GET" and path.endswith("/fortune_openings"):
            assert params["profile_id"] == f"eq.{PROFILE_ID}"
            assert params["order"] == "day.desc"
            return httpx.Response(200, json=self.recent[: int(params["limit"])])
        if request.method == "GET" and path.endswith("/fortune_messages"):
            if params.get("id"):
                message_id = int(params["id"].removeprefix("eq."))
                return httpx.Response(200, json=[MESSAGES[message_id]])
            assert params["active"] == "is.true"
            return httpx.Response(200, json=[{"id": i} for i in self.active])
        return httpx.Response(404, json={"message": f"unexpected {request.method} {request.url}"})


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


def _wire(db: FakeDb, school_email_verified_at: str | None = "2026-10-01T00:00:00+00:00") -> TestClient:
    def wrapped(request: httpx.Request) -> httpx.Response:
        if "/auth/v1/user" in str(request.url):
            return httpx.Response(200, json={"id": PROFILE_ID})
        # 관문 조회는 select 키로 가른다(reference_backend_test_mock_traps).
        if request.method == "GET" and "student_verification" in request.url.params.get("select", ""):
            return httpx.Response(200, json=[{"student_verification": "verified", "department": "컴공",
                                              "school_email_verified_at": school_email_verified_at}])
        return db(request)

    client = httpx.AsyncClient(transport=httpx.MockTransport(wrapped))
    app.dependency_overrides[get_client] = lambda: client
    return TestClient(app)


def test_today_before_open():
    response = _wire(FakeDb()).get("/fortune/today", headers=AUTH_HEADERS)
    assert response.status_code == 200
    assert response.json() == {"day": "2026-12-13", "opened": False, "streak_days": 0, "note": None}


def test_today_after_open_shows_the_same_note():
    db = FakeDb(recent=[_opening("2026-12-13", 202, "공원", "밤 9시 50분"), _opening("2026-12-12")])
    response = _wire(db).get("/fortune/today", headers=AUTH_HEADERS)
    assert response.json() == {
        "day": "2026-12-13", "opened": True, "streak_days": 2,
        "note": {**MESSAGES[202], "place": "공원", "time_label": "밤 9시 50분"},
    }


def test_today_streak_keeps_yesterday_before_open():
    db = FakeDb(recent=[_opening("2026-12-12"), _opening("2026-12-11"), _opening("2026-12-09")])
    body = _wire(db).get("/fortune/today", headers=AUTH_HEADERS).json()
    assert (body["opened"], body["streak_days"]) == (False, 2)


def test_open_grants_one_heart():
    db = FakeDb()
    response = _wire(db).post("/fortune/today/open", headers=AUTH_HEADERS)
    assert response.status_code == 200
    body = response.json()
    sent = db.rpc_calls[0]
    assert body["hearts_granted"] == 1
    assert body["day"] == "2026-12-13"
    assert body["streak_days"] == 1
    assert {body["note"]["headline"], body["note"]["body"]} == set(MESSAGES[sent["p_message_id"]].values())
    assert body["note"]["place"] in PLACES and body["note"]["time_label"] in TIMES
    assert sent["p_profile_id"] == PROFILE_ID


def test_open_twice_same_note_one_heart():
    # 다른 기기가 먼저 깼다 — rpc 는 그날 기존 줄과 granted false 를 준다. 새로 고른 값이 아니라 그 값을 보여 준다.
    db = FakeDb(rpc={"message_id": 202, "place": "공원", "time_label": "밤 9시 50분", "granted": False})
    body = _wire(db).post("/fortune/today/open", headers=AUTH_HEADERS).json()
    assert body["hearts_granted"] == 0
    assert body["note"] == {**MESSAGES[202], "place": "공원", "time_label": "밤 9시 50분"}


def test_open_after_open_today_skips_the_rpc():
    db = FakeDb(recent=[_opening("2026-12-13", 303, "공원", "밤 9시")])
    body = _wire(db).post("/fortune/today/open", headers=AUTH_HEADERS).json()
    assert db.rpc_calls == []
    assert body == {"day": "2026-12-13", "hearts_granted": 0, "streak_days": 1,
                    "note": {**MESSAGES[303], "place": "공원", "time_label": "밤 9시"}}


def test_open_avoids_recent_messages():
    db = FakeDb(recent=[_opening("2026-12-12", 303), _opening("2026-12-11", 202)])
    body = _wire(db).post("/fortune/today/open", headers=AUTH_HEADERS).json()
    assert db.rpc_calls[0]["p_message_id"] == 101
    assert body["streak_days"] == 3


@pytest.mark.parametrize(("now", "day"), [
    (datetime(2026, 12, 12, 15, 0, 0, tzinfo=UTC), "2026-12-13"),
    (datetime(2026, 12, 12, 14, 59, 59, tzinfo=UTC), "2026-12-12"),
])
def test_day_boundary_uses_seoul(now, day):
    app.dependency_overrides[get_now] = lambda: now
    db = FakeDb()
    test_client = _wire(db)
    assert test_client.get("/fortune/today", headers=AUTH_HEADERS).json()["day"] == day
    test_client.post("/fortune/today/open", headers=AUTH_HEADERS)
    assert db.rpc_calls[0]["p_day"] == day


def test_unverified_caller_rejected():
    assert _wire(FakeDb()).get("/fortune/today").status_code == 401
    assert _wire(FakeDb()).post("/fortune/today/open").status_code == 401
    assert _wire(FakeDb(), school_email_verified_at=None).post(
        "/fortune/today/open", headers=AUTH_HEADERS).status_code == 403


@pytest.mark.parametrize(("method", "path"), [("GET", "/fortune/today"), ("POST", "/fortune/today/open")])
def test_db_down_is_503(method, path):
    response = _wire(FakeDb(fail=True)).request(method, path, headers=AUTH_HEADERS)
    assert response.status_code == 503
    assert response.json()["detail"] == errors.AUTH_UNAVAILABLE

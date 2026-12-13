import json
import logging
from datetime import datetime, timedelta, timezone

import httpx
import pytest
from fastapi.testclient import TestClient

import app.core.batch_auth as batch_auth
from app.cards.push import FcmSender
from app.cards.repository import CardRepository
from app.chat.batch_router import last_call_body, run_chat_gate
from app.chat.repository import ChatRepository
from app.core.deps import get_client, get_settings
from app.core.time import SEOUL
from app.main import app
from app.settings import Settings

URL = "https://x.supabase.co/rest/v1"
MATCH_ID = "33333333-3333-3333-3333-333333333333"
A = "11111111-1111-1111-1111-111111111111"
B = "22222222-2222-2222-2222-222222222222"

# 리마인드 창은 매칭 48시간 뒤(마감 24시간 전)부터 한 시간이다. 20일 13:20 매칭 → 22일 13:20~14:20.
MATCHED_AT = datetime(2026, 9, 20, 13, 20, tzinfo=SEOUL)

AUDIENCE = "https://campus-mate-backend.example.run.app"
SCHEDULER = "campus-mate-scheduler@example.iam.gserviceaccount.com"


class _FakeCredentials:
    valid = True
    token = "ya29.test"


def _settings(**overrides) -> Settings:
    return Settings(
        supabase_url="https://x.supabase.co", supabase_service_role_key="service-key",
        auth_hook_signing_secret="whsec_test", discord_webhook_url="https://discord.com/api/webhooks/t",
        google_cloud_project="campus-mate-test", openai_api_key="sk-test",
        phone_encryption_key="phone-key-test", identity_hmac_key="identity-key-test", **overrides,
    )


def _match(**overrides) -> dict:
    participants = overrides.pop("participants", None) or [
        {"profile_id": A, "trust_response": None, "left_at": None, "last_read_at": None},
        {"profile_id": B, "trust_response": None, "left_at": None, "last_read_at": None},
    ]
    return {
        "id": MATCH_ID, "profile_a": A, "profile_b": B,
        "created_at": MATCHED_AT.isoformat(),
        "trust_passed_at": None, "chat_closed_at": None,
        "match_participants": participants, **overrides,
    }


def _first_page(request: httpx.Request, rows: list) -> list:
    """열린 방 읽기는 빈 쪽이 올 때까지 쪽을 넘긴다(read_all_pages). 이어 읽기(id=gt.)에는 빈 쪽을 줘 끝낸다."""
    return [] if "id" in request.url.params else rows


class _Run:
    """배치 한 번을 돌리고 무슨 일이 있었는지 모아 준다."""

    def __init__(self, matches: list[dict], *, patch_rows: list[dict] | None = None):
        self.pushes: list[dict] = []
        self.patches: list[dict] = []
        self._matches = matches
        self._patch_rows = patch_rows

    def _handler(self, request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if "fcm.googleapis.com" in url:
            self.pushes.append(json.loads(request.content)["message"])
            return httpx.Response(200, json={"name": "projects/x/messages/1"})
        if "/rest/v1/matches" in url:
            if request.method == "PATCH":
                self.patches.append(json.loads(request.content))
                return httpx.Response(200, json=self._patch_rows if self._patch_rows is not None
                                      else [{"id": MATCH_ID}])
            return httpx.Response(200, json=_first_page(request, self._matches))
        if "/rest/v1/push_tokens" in url:
            return httpx.Response(200, json=[{"token": "tok"}])
        if "/rest/v1/notification_settings" in url:
            return httpx.Response(200, json=[])
        return httpx.Response(200, json=[])

    async def at(self, now: datetime) -> dict:
        client = httpx.AsyncClient(transport=httpx.MockTransport(self._handler))
        repo = ChatRepository(URL, "service-key", client)
        push_repo = CardRepository(URL, "service-key", client)
        sender = FcmSender("campus-mate", client, credentials=_FakeCredentials())
        return await run_chat_gate(repo, push_repo, sender, now)


async def test_nothing_happens_before_the_reminder_window():
    run = _Run([_match()])
    early = MATCHED_AT + timedelta(hours=47, minutes=40)
    assert await run.at(early) == {"reminded": 0, "closed": 0, "passed": 0}
    assert run.pushes == []


async def test_no_reminder_at_the_old_24_hour_window():
    """리마인드는 48시간째로 옮겼다(사용자 11-24) — 옛 24시간 창에는 아무것도 안 간다."""
    run = _Run([_match()])
    assert await run.at(datetime(2026, 9, 21, 14, 0, tzinfo=SEOUL)) == {"reminded": 0, "closed": 0, "passed": 0}
    assert run.pushes == []


async def test_both_sides_are_reminded_inside_the_window():
    run = _Run([_match()])
    result = await run.at(datetime(2026, 9, 22, 14, 0, tzinfo=SEOUL))

    assert result == {"reminded": 2, "closed": 0, "passed": 0}
    assert run.pushes[0]["data"]["route"] == "chat"


async def test_the_window_closes_after_an_hour():
    run = _Run([_match()])
    assert (await run.at(datetime(2026, 9, 22, 15, 0, tzinfo=SEOUL)))["reminded"] == 0


async def test_a_dawn_window_is_moved_to_the_morning_batch():
    """새벽 창을 그대로 두면 조용한 시간에 버려지고, 창이 한 번뿐이라 영영 안 온다."""
    dawn = _match(created_at=datetime(2026, 9, 20, 3, 40, tzinfo=SEOUL).isoformat())

    assert (await _Run([dawn]).at(datetime(2026, 9, 22, 3, 0, tzinfo=SEOUL)))["reminded"] == 0
    assert (await _Run([dawn]).at(datetime(2026, 9, 22, 8, 0, tzinfo=SEOUL)))["reminded"] == 1 * 2


async def test_people_who_already_accepted_are_not_reminded():
    half = _match(participants=[
        {"profile_id": A, "trust_response": "accept", "left_at": None, "last_read_at": None},
        {"profile_id": B, "trust_response": None, "left_at": None, "last_read_at": None},
    ])
    assert (await _Run([half]).at(datetime(2026, 9, 22, 14, 0, tzinfo=SEOUL)))["reminded"] == 1


async def test_the_room_is_closed_once_the_deadline_passes():
    run = _Run([_match()])
    result = await run.at(MATCHED_AT + timedelta(hours=72, minutes=1))

    assert result == {"reminded": 0, "closed": 1, "passed": 0}
    # 닫는다 = 한 칸 찍기다. 메시지를 지우는 요청은 나가지 않는다(결정 3·4).
    assert run.patches == [{"chat_closed_at": (MATCHED_AT + timedelta(hours=72, minutes=1)).isoformat()}]


async def test_a_stranded_double_accept_is_stamped_instead_of_closed():
    """양쪽 다 수락했는데 도장이 없는 방은 닫지 않고 배치가 대신 찍는다(#77 리뷰 권고 1번).

    `/trust` 가 도장 직전에 끊기면 이 모양이 남는다. 닫아 버리면 되살릴 길이 없다."""
    stranded = _match(participants=[
        {"profile_id": A, "trust_response": "accept", "left_at": None, "last_read_at": None},
        {"profile_id": B, "trust_response": "accept", "left_at": None, "last_read_at": None},
    ])
    run = _Run([stranded])
    now = MATCHED_AT + timedelta(hours=73)

    assert await run.at(now) == {"reminded": 0, "closed": 0, "passed": 1}
    assert run.patches == [{"trust_passed_at": now.isoformat()}]


async def test_a_stranded_double_accept_is_stamped_before_the_deadline_too():
    """기한 전이라도 다음 매시 배치에서 바로 찍는다(#78 리뷰 권고, 백로그 16).

    기한 뒤에만 찍으면 둘 다 수락한 방이 최대 72시간 동안 잠겨 있다. 이미 둘 다 수락했으니
    리마인드도 보내지 않는다."""
    stranded = _match(participants=[
        {"profile_id": A, "trust_response": "accept", "left_at": None, "last_read_at": None},
        {"profile_id": B, "trust_response": "accept", "left_at": None, "last_read_at": None},
    ])
    run = _Run([stranded])
    now = MATCHED_AT + timedelta(hours=23)

    assert await run.at(now) == {"reminded": 0, "closed": 0, "passed": 1}
    assert run.patches == [{"trust_passed_at": now.isoformat()}]
    assert run.pushes == []


async def test_the_room_is_not_closed_a_minute_early():
    run = _Run([_match()])
    assert (await run.at(MATCHED_AT + timedelta(hours=71, minutes=59)))["closed"] == 0


async def test_the_room_stays_open_past_the_old_48_hour_deadline():
    """마감은 매칭 72시간 뒤다(사용자 11-24) — 옛 48시간을 넘긴 49시간에는 닫지 않는다."""
    run = _Run([_match()])
    assert await run.at(MATCHED_AT + timedelta(hours=49)) == {"reminded": 0, "closed": 0, "passed": 0}
    assert run.patches == []


async def test_rerunning_the_batch_does_not_count_the_same_room_twice():
    """재시도로 두 번 돌아도 이미 닫힌 방은 고쳐지지 않아 숫자가 늘지 않는다."""
    run = _Run([_match()], patch_rows=[])
    assert (await run.at(MATCHED_AT + timedelta(hours=73)))["closed"] == 0


async def test_a_room_someone_left_is_skipped_by_both_passes():
    """결정 7·11: 한쪽이 나간 방은 리마인드도 마감도 하지 않는다."""
    gone = _match(participants=[
        {"profile_id": A, "trust_response": None, "left_at": "2026-09-20T20:00:00+09:00",
         "last_read_at": None},
        {"profile_id": B, "trust_response": None, "left_at": None, "last_read_at": None},
    ])

    quiet = {"reminded": 0, "closed": 0, "passed": 0}
    assert await _Run([gone]).at(datetime(2026, 9, 22, 14, 0, tzinfo=SEOUL)) == quiet
    assert await _Run([gone]).at(MATCHED_AT + timedelta(hours=73)) == quiet


async def test_the_run_logs_one_summary_line(caplog):
    gone = _match(participants=[
        {"profile_id": A, "trust_response": None, "left_at": "2026-09-20T20:00:00+09:00", "last_read_at": None},
        {"profile_id": B, "trust_response": None, "left_at": None, "last_read_at": None},
    ])
    caplog.set_level(logging.INFO, logger="app.chat.batch_router")
    await _Run([_match(), gone]).at(MATCHED_AT + timedelta(hours=73))

    assert [r.getMessage() for r in caplog.records if r.name == "app.chat.batch_router"] == [
        "매시 채팅 배치 열린 방=2 건너뜀(나감·정지)=1 도장=0 닫음=1 리마인드=0 마지막알림=0"]


# 마감 3시간 전 마지막 알림 ---------------------------------------------------------------
# MATCHED_AT(20일 13:20) 매칭 → 마감 23일 13:20 → 마지막 알림 창 23일 10:00~11:00.
LAST_CALL_RUN = datetime(2026, 9, 23, 10, 0, 2, tzinfo=SEOUL)


async def test_both_sides_get_the_last_call_three_hours_before_the_deadline():
    run = _Run([_match()])
    await run.at(LAST_CALL_RUN)

    assert [(p["notification"], p["data"]) for p in run.pushes] == [
        ({"title": "곧 매칭 대화가 사라져요", "body": "오후 1시 20분까지 카카오톡 아이디 공유를 정해 주세요"},
         {"route": "chat", "match_id": MATCH_ID}),
    ] * 2


async def test_the_last_call_uses_the_trust_reminder_switch():
    """앱이 이미 아는 kind 라 앱 업데이트 없이 설정 스위치가 그대로 먹는다 — 끈 사람에게는 안 간다."""
    run = _Run([_match()])
    original = run._handler

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/rest/v1/notification_settings":
            return httpx.Response(200, json=[{"trust_reminder": False}])
        return original(request)

    run._handler = handler
    await run.at(LAST_CALL_RUN)
    assert run.pushes == []


async def test_only_people_who_have_not_answered_get_the_last_call():
    half = _match(participants=[
        {"profile_id": A, "trust_response": "accept", "left_at": None, "last_read_at": None},
        {"profile_id": B, "trust_response": None, "left_at": None, "last_read_at": None},
    ])
    run = _Run([half])
    await run.at(LAST_CALL_RUN)

    assert [p["data"]["match_id"] for p in run.pushes] == [MATCH_ID]


async def test_no_last_call_outside_its_window():
    for now in (LAST_CALL_RUN - timedelta(hours=1), LAST_CALL_RUN + timedelta(hours=1)):
        run = _Run([_match()])
        await run.at(now)
        assert run.pushes == [], now


async def test_rooms_someone_left_or_was_suspended_from_get_no_last_call():
    left = _match(participants=[
        {"profile_id": A, "trust_response": None, "left_at": "2026-09-21T20:00:00+09:00", "last_read_at": None},
        {"profile_id": B, "trust_response": None, "left_at": None, "last_read_at": None},
    ])
    for room in (left, _with_status("suspended", "active"), _with_status("active", "withdrawn")):
        run = _Run([room])
        await run.at(LAST_CALL_RUN)
        assert run.pushes == []


async def test_a_failing_last_call_does_not_stop_the_next_person(caplog):
    run = _Run([_match()])
    original = run._handler
    calls: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if "fcm.googleapis.com" in str(request.url):
            calls.append("fcm")
            if len(calls) == 1:
                raise RuntimeError("첫 사람 알림이 터진다")
        return original(request)

    run._handler = handler
    caplog.set_level(logging.INFO, logger="app.chat.batch_router")
    await run.at(LAST_CALL_RUN)

    assert len(calls) == 2
    assert caplog.records[-1].getMessage() == (
        "매시 채팅 배치 열린 방=1 건너뜀(나감·정지)=0 도장=0 닫음=0 리마인드=0 마지막알림=1")


@pytest.mark.parametrize(("deadline", "now", "text"), [
    (datetime(2026, 9, 22, 13, 20, tzinfo=SEOUL), datetime(2026, 9, 22, 10, 0, tzinfo=SEOUL), "오후 1시 20분"),
    (datetime(2026, 9, 22, 13, 0, tzinfo=SEOUL), datetime(2026, 9, 22, 10, 0, tzinfo=SEOUL), "오후 1시"),
    (datetime(2026, 9, 22, 12, 5, tzinfo=SEOUL), datetime(2026, 9, 22, 9, 0, tzinfo=SEOUL), "오후 12시 5분"),
    (datetime(2026, 9, 22, 11, 0, tzinfo=SEOUL), datetime(2026, 9, 22, 8, 0, tzinfo=SEOUL), "오전 11시"),
    # 조용한 시간을 피해 전날 21시에 보내면 마감은 다음 날이다.
    (datetime(2026, 9, 23, 9, 59, tzinfo=SEOUL), datetime(2026, 9, 22, 21, 0, tzinfo=SEOUL), "내일 오전 9시 59분"),
    (datetime(2026, 9, 23, 0, 30, tzinfo=SEOUL), datetime(2026, 9, 22, 21, 0, tzinfo=SEOUL), "내일 오전 12시 30분"),
    # DB 시각은 UTC 로 온다 — 서울 날짜 · 시각으로 바꿔 쓴다(UTC 15:30 = 서울 다음 날 00:30).
    (datetime(2026, 9, 22, 15, 30, tzinfo=timezone.utc), datetime(2026, 9, 22, 21, 0, tzinfo=SEOUL),
     "내일 오전 12시 30분"),
])
def test_last_call_body_names_the_deadline_in_seoul_time(deadline, now, text):
    assert last_call_body(deadline, now) == f"{text}까지 카카오톡 아이디 공유를 정해 주세요"


async def test_a_failing_push_does_not_stop_the_rest_of_the_run():
    run = _Run([_match()])
    original = run._handler

    def handler(request: httpx.Request) -> httpx.Response:
        if "fcm.googleapis.com" in str(request.url):
            raise httpx.ConnectError("네트워크 끊김")
        return original(request)

    run._handler = handler
    # 첫 사람의 알림이 터져도 두 번째 사람까지 돌고 200 으로 끝난다.
    assert await run.at(datetime(2026, 9, 22, 14, 0, tzinfo=SEOUL)) == {"reminded": 0, "closed": 0, "passed": 0}


# 엔드포인트 -------------------------------------------------------------------

@pytest.fixture
def oidc_overrides():
    app.dependency_overrides[get_settings] = lambda: _settings(
        batch_audience=AUDIENCE, batch_service_account=SCHEDULER
    )
    yield
    app.dependency_overrides.clear()


def test_the_batch_endpoint_requires_a_scheduler_id_token(oidc_overrides):
    """토큰 없이는 들어오지 못한다. 옛 공유 열쇠 헤더는 이제 문이 아니다(OIDC 전환 5단계)."""
    # get_client 을 덮어쓰지 않는 테스트라 lifespan 을 켜둔다(`with`).
    with TestClient(app) as client:
        assert client.post("/batch/chat-gate").status_code == 401
        assert client.post("/batch/chat-gate", headers={"X-Batch-Secret": "right"}).status_code == 401


def test_the_batch_endpoint_runs_with_a_scheduler_id_token(oidc_overrides, monkeypatch):
    def fake_verify(token, request, audience):
        # 카드 배치와 같은 audience(경로 없는 서비스 URL) 하나를 쓴다 — 서버 설정이 하나다.
        assert audience == AUDIENCE
        return {"email": SCHEDULER, "email_verified": True}

    monkeypatch.setattr(batch_auth.id_token, "verify_oauth2_token", fake_verify)
    client = httpx.AsyncClient(transport=httpx.MockTransport(lambda r: httpx.Response(200, json=[])))
    app.dependency_overrides[get_client] = lambda: client

    response = TestClient(app).post("/batch/chat-gate", headers={"Authorization": "Bearer id-token"})

    assert response.status_code == 200
    # 밤에 보류한 알림 아침 묶음(결정 4)도 같은 배치가 보낸다.
    assert response.json() == {"reminded": 0, "closed": 0, "passed": 0, "deferred_sent": 0,
                               "notifications_purged": 0, "photos_deleted": 0, "pending_expired": 0,
                               "graduate_photos_deleted": 0, "graduate_pending_expired": 0,
                               "graduate_verified_cancelled": 0}


def test_closing_from_the_batch_endpoint_tells_both_people(oidc_overrides, monkeypatch):
    """72시간 마감으로 닫힌 방은 목록에서 빠진다 — 두 사람에게 room_changed(closed) 를 쏜다(설계안 A)."""
    monkeypatch.setattr(batch_auth.id_token, "verify_oauth2_token",
                        lambda token, request, audience: {"email": SCHEDULER, "email_verified": True})
    expired = _match(created_at=(datetime.now(SEOUL) - timedelta(hours=73)).isoformat())
    broadcasts: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/realtime/v1/api/broadcast":
            broadcasts.extend(json.loads(request.content)["messages"])
            return httpx.Response(202)
        if request.url.path == "/rest/v1/matches":
            return httpx.Response(200, json=[{"id": MATCH_ID}] if request.method == "PATCH"
                                  else _first_page(request, [expired]))
        if request.url.path == "/rest/v1/match_participants" and request.url.params.get("left_at") == "is.null":
            return httpx.Response(200, json=[{"profile_id": A}, {"profile_id": B}])
        return httpx.Response(200, json=[])

    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    app.dependency_overrides[get_client] = lambda: client

    response = TestClient(app).post("/batch/chat-gate", headers={"Authorization": "Bearer id-token"})

    assert response.json()["closed"] == 1
    assert [(b["topic"], b["event"], b["payload"]) for b in broadcasts] == [
        (f"user:{A}", "room_changed", {"match_id": MATCH_ID, "reason": "closed"}),
        (f"user:{B}", "room_changed", {"match_id": MATCH_ID, "reason": "closed"}),
    ]


def test_a_dead_realtime_is_tried_once_per_batch_not_once_per_room(oidc_overrides, monkeypatch):
    """Realtime 장애 때 마감 방마다 제한시간을 기다리면 배치가 길어진다 — 첫 실패 뒤 나머지 방은 건너뛴다(검토 권고 1).
    첫 방은 한 번 다시 보낸 뒤 포기한다(12-12). 방 닫기 자체는 그대로 다 된다."""
    monkeypatch.setattr(batch_auth.id_token, "verify_oauth2_token",
                        lambda token, request, audience: {"email": SCHEDULER, "email_verified": True})
    old = (datetime.now(SEOUL) - timedelta(hours=73)).isoformat()
    rooms = [_match(id=f"room-{n}", created_at=old) for n in range(3)]
    attempts: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/realtime/v1/api/broadcast":
            attempts.append(request)
            raise httpx.ConnectTimeout("down", request=request)
        if request.url.path == "/rest/v1/matches":
            return httpx.Response(200, json=[{"id": "x"}] if request.method == "PATCH" else _first_page(request, rooms))
        if request.url.path == "/rest/v1/match_participants" and request.url.params.get("left_at") == "is.null":
            return httpx.Response(200, json=[{"profile_id": A}, {"profile_id": B}])
        return httpx.Response(200, json=[])

    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    app.dependency_overrides[get_client] = lambda: client

    response = TestClient(app).post("/batch/chat-gate", headers={"Authorization": "Bearer id-token"})

    assert response.json()["closed"] == 3
    assert len(attempts) == 2


# 조각 6: 정지 ------------------------------------------------------------------------

def _with_status(status_a: str, status_b: str, **overrides) -> dict:
    participants = overrides.pop("participants", None) or [
        {"profile_id": A, "trust_response": None, "left_at": None, "last_read_at": None},
        {"profile_id": B, "trust_response": None, "left_at": None, "last_read_at": None},
    ]
    participants[0]["profiles"] = {"status": status_a}
    participants[1]["profiles"] = {"status": status_b}
    return _match(participants=participants, **overrides)


async def test_a_room_with_a_suspended_side_is_left_untouched():
    """정지 중에 시간이 흘러 방이 닫히면 풀어 줘도 대화가 돌아오지 않는다 — 도장 · 리마인드 · 마감 모두 건너뛴다."""
    quiet = {"reminded": 0, "closed": 0, "passed": 0}
    both_accepted = [
        {"profile_id": A, "trust_response": "accept", "left_at": None, "last_read_at": None},
        {"profile_id": B, "trust_response": "accept", "left_at": None, "last_read_at": None},
    ]

    for run, now in (
        (_Run([_with_status("suspended", "active")]), datetime(2026, 9, 22, 14, 0, tzinfo=SEOUL)),
        (_Run([_with_status("active", "suspended")]), MATCHED_AT + timedelta(hours=73)),
        (_Run([_with_status("suspended", "active", participants=both_accepted)]), MATCHED_AT + timedelta(hours=23)),
    ):
        assert await run.at(now) == quiet
        assert run.pushes == []
        assert run.patches == []


async def test_an_active_room_still_runs_after_a_suspension_is_lifted():
    run = _Run([_with_status("active", "active")])
    assert (await run.at(MATCHED_AT + timedelta(hours=73)))["closed"] == 1


# 열린 방 목록이 1000줄에서 잘리던 것(최종 점검 11-13 ⑪) ------------------------------------------------
PAGE_CAP = 1000  # PostgREST db-max-rows(supabase/config.toml max_rows)


class _PagedRun(_Run):
    """matches 읽기를 PostgREST 처럼 흉내 낸다: order · id=gt. · limit 를 따르고 한 번에 1000줄까지만 준다.
    정렬을 달지 않으면 넣은 순서(오래된 방부터) 그대로 — 나간 방이 쌓이면 새 방이 1000줄 뒤로 밀린다."""

    def __init__(self, matches: list[dict]):
        super().__init__(matches)
        self.reads: list[httpx.QueryParams] = []

    def _handler(self, request: httpx.Request) -> httpx.Response:
        if request.url.path == "/rest/v1/matches" and request.method == "GET":
            params = request.url.params
            self.reads.append(params)
            rows = sorted(self._matches, key=lambda m: m["id"]) if params.get("order") == "id.asc" else self._matches
            if "id" in params:
                after = params["id"].removeprefix("gt.")
                rows = [m for m in rows if m["id"] > after]
            return httpx.Response(200, json=rows[:min(int(params.get("limit", PAGE_CAP)), PAGE_CAP)])
        return super()._handler(request)


def _room(i: int, **overrides) -> dict:
    return _match(id=f"{i:08x}-0000-4000-8000-000000000000", **overrides)


def _left_room(i: int) -> dict:
    # 한쪽이 나간 방 — 배치는 닫지 않고 건너뛴다(결정 7·11). 그래서 열린 채로 목록에 계속 남는다.
    return _room(i, participants=[
        {"profile_id": A, "trust_response": None, "left_at": "2026-09-01T20:00:00+09:00", "last_read_at": None},
        {"profile_id": B, "trust_response": None, "left_at": None, "last_read_at": None},
    ])


async def test_new_rooms_behind_1500_left_rooms_still_close_and_get_reminded():
    """나간 방이 1000개를 넘게 쌓이면 그 뒤의 새 방은 마감도 리마인드도 조용히 못 받았다."""
    now = datetime(2026, 9, 22, 14, 0, tzinfo=SEOUL)  # MATCHED_AT 방의 리마인드 창 안
    overdue = _room(1500, created_at=(now - timedelta(hours=73)).isoformat())
    waiting = _room(1501)
    run = _PagedRun([*(_left_room(i) for i in range(1500)), overdue, waiting])

    result = await run.at(now)

    assert result == {"reminded": 2, "closed": 1, "passed": 0}
    assert all(p.get("order") == "id.asc" for p in run.reads)


async def test_every_one_of_2500_open_rooms_is_read():
    rooms = [_room(i, created_at=(MATCHED_AT - timedelta(hours=54)).isoformat()) for i in range(2500)]
    run = _PagedRun(rooms)

    result = await run.at(MATCHED_AT + timedelta(hours=19))  # 전부 73시간이 지났다

    assert result["closed"] == 2500
    assert len(run.reads) == 4 and all(p.get("order") == "id.asc" for p in run.reads)  # 1000 · 1000 · 500 · 0


# 우리 통할까? 24시간 알림(설계 §3-8) -------------------------------------------------------------
GAME_ID = "44444444-4444-4444-4444-444444444444"
# 15일 13:20 시작 → 24시간 뒤 16일 13:20 부터 알림.
GAME_STARTED_AT = datetime(2026, 12, 15, 13, 20, tzinfo=SEOUL)


class _PairRun(_Run):
    """열린 방은 없고(게이트 배치는 할 일 없음) 우리 통할까? 한 판만 있다. 목은 서버가 건 조건을 그대로 따른다."""

    def __init__(self, *, left_at: str | None = None):
        super().__init__([])
        self.game = {
            "id": GAME_ID, "match_id": MATCH_ID, "started_by": A,
            "created_at": GAME_STARTED_AT.isoformat(),
            "expires_at": (GAME_STARTED_AT + timedelta(days=3)).isoformat(),
            "finished_at": None, "reminded_at": None,
            "matches": {"chat_closed_at": None, "match_participants": [
                {"profile_id": A, "left_at": None, "profiles": {"status": "active"}},
                {"profile_id": B, "left_at": left_at, "profiles": {"status": "active"}},
            ]},
        }
        self.game_patches: list[dict] = []
        self.push_to: list[str] = []

    def _handler(self, request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        params = request.url.params
        if "/rest/v1/pair_games" in url:
            if request.method == "PATCH":
                self.game_patches.append(json.loads(request.content))
                self.game = {**self.game, **json.loads(request.content)}
                return httpx.Response(200, json=[{"id": GAME_ID}])
            cutoff = datetime.fromisoformat(params["created_at"].removeprefix("lte."))
            now = datetime.fromisoformat(params["expires_at"].removeprefix("gt."))
            due = (self.game["reminded_at"] is None and params["reminded_at"] == "is.null"
                   and datetime.fromisoformat(self.game["created_at"]) <= cutoff
                   and datetime.fromisoformat(self.game["expires_at"]) > now)
            return httpx.Response(200, json=[self.game] if due else [])
        if "/rest/v1/profiles" in url:
            return httpx.Response(200, json=[{"nickname": "나비"}])
        if "/rest/v1/push_tokens" in url:
            self.push_to.append(params["profile_id"].removeprefix("eq."))
        return super()._handler(request)


async def test_pair_game_reminder_once_after_24h():
    run = _PairRun()

    await run.at(GAME_STARTED_AT + timedelta(hours=24, minutes=40))
    await run.at(GAME_STARTED_AT + timedelta(hours=25, minutes=40))

    assert [p["notification"]["body"] for p in run.pushes] == ["나비 님이 우리 통할까? 답을 기다리고 있어요"]
    assert run.push_to == [B]  # 아직 안 고른 상대에게만
    assert len(run.game_patches) == 1 and "reminded_at" in run.game_patches[0]


async def test_no_pair_game_reminder_before_24h():
    run = _PairRun()

    await run.at(GAME_STARTED_AT + timedelta(hours=23, minutes=40))

    assert run.pushes == [] and run.game_patches == []


@pytest.mark.parametrize("when, sent", [
    (datetime(2026, 12, 16, 21, 59, tzinfo=SEOUL), True),
    (datetime(2026, 12, 16, 22, 0, 2, tzinfo=SEOUL), False),
    (datetime(2026, 12, 17, 8, 0, 2, tzinfo=SEOUL), False),
    (datetime(2026, 12, 17, 11, 59, tzinfo=SEOUL), False),
    (datetime(2026, 12, 17, 12, 0, 2, tzinfo=SEOUL), True),
])
async def test_pair_game_reminder_only_from_noon_until_ten_pm(when, sent):
    """재촉 알림은 한국 시간 낮 12:00 ~ 밤 22:00 에만(12-12 사용자 결정). 24시간은 16일 13:20 에 찼다."""
    run = _PairRun()

    await run.at(when)

    assert len(run.pushes) == (1 if sent else 0)


async def test_pair_game_reminder_waits_for_noon():
    """밤에 걸린 알림은 버리지 않고 낮 12시 배치가 보낸다 — reminded_at 이 비어 있는 동안 다음 배치가 다시 본다."""
    run = _PairRun()

    await run.at(datetime(2026, 12, 16, 23, 0, 2, tzinfo=SEOUL))
    assert run.pushes == [] and run.game_patches == []

    await run.at(datetime(2026, 12, 17, 12, 0, 2, tzinfo=SEOUL))
    assert len(run.pushes) == 1


async def test_no_pair_game_reminder_when_the_partner_left():
    run = _PairRun(left_at=(GAME_STARTED_AT + timedelta(hours=2)).isoformat())

    await run.at(GAME_STARTED_AT + timedelta(hours=24, minutes=40))

    assert run.pushes == []

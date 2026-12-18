"""유료 카드(지시문 22 E · F): GET /cards/today 의 paid_card 와 POST /cards/paid/{offer_id}/purchase.

가짜 PostgREST 는 경로와 쿼리 키로만 가른다(URL 문자열 일부로 가르지 않는다). DB 계약:
paid_card_offers 표 · rpc/purchase_paid_card(하트 차감 · 카드 생성 · 제안 처리를 DB 가 한 번에)."""
import asyncio
import base64
import io
import json
import random
from datetime import datetime

import httpx
import pytest
from fastapi.testclient import TestClient
from PIL import Image

import app.cards.paid_preview as paid_preview
import app.cards.router as router_module
from app.cards.push import FcmSender
from app.core import errors
from app.core.deps import get_client, get_now, get_settings
from app.core.time import SEOUL
from app.main import app
from app.settings import Settings

ME = "11111111-1111-1111-1111-111111111111"
AUTH = {"Authorization": "Bearer valid-token"}
NOW = datetime(2026, 9, 21, 12, 0, tzinfo=SEOUL)          # 월요일 낮 — 이번 주기는 월 07:00 부터
CYCLE = datetime(2026, 9, 21, 7, 0, tzinfo=SEOUL)
LAST_CYCLE = datetime(2026, 9, 17, 7, 0, tzinfo=SEOUL)    # 지난 목요일
REGION_SETTINGS = [{"region_group": "seoul", "issue_weekdays": [1, 4], "issue_time": "07:00:00"}]
REASONS = [{"kind": "tendency", "text": "성향이 비슷해요"}, {"kind": "mbti", "text": "MBTI가 잘 맞아요"}]
# 결제 전에는 아바타 주소(경로에 상대 profile_id)를 싣지 않는다 — 서버가 줄인 작은 JPEG 만 preview 로 간다(보안 점검 #3).
PAID_CARD_KEYS = {"state", "offer_id", "band_count", "reasons", "preview", "cost"}
# 서버가 원본 아바타를 받는 Storage 경로(서비스 키로 읽는다).
AVATAR_OBJECT = "/storage/v1/object/avatars/"


def _png() -> bytes:
    """아바타 원본 대신 쓰는 1024×1536 PNG(늘 같은 그림)."""
    image = Image.linear_gradient("L").resize((1024, 1536)).convert("RGB")
    out = io.BytesIO()
    image.save(out, "PNG")
    return out.getvalue()


class _FakeCredentials:
    valid = True
    token = "ya29.test"


def _settings() -> Settings:
    return Settings(
        supabase_url="https://x.supabase.co", supabase_service_role_key="service-key",
        auth_hook_signing_secret="whsec_test", discord_webhook_url="https://discord.com/api/webhooks/t",
        google_cloud_project="campus-mate-test", openai_api_key="sk-test",
        phone_encryption_key="phone-key-test", identity_hmac_key="identity-key-test",
    )


def _profile(profile_id: str, **overrides) -> dict:
    """한 행에 카드 앞면 · 소유자 점수 칸 · 자격 판정 칸을 모두 담는다 — 어떤 select 로 읽어도 같은 사람이다."""
    return {
        "id": profile_id, "nickname": f"닉-{profile_id}", "birth_year": 2003, "major": "가짜학과",
        "status": "active", "auto_hidden_at": None, "matching_paused": False,
        "universities": {"name": "가짜대학교", "region_group": "seoul"},
        "profile_avatars": [{"storage_path": f"{profile_id}/a.png", "status": "ready",
                             "created_at": "2026-09-20T00:00:00+00:00"}],
        "gender": "male", "mbti": "INFP", "preferred_mbti_flags": {}, "height_cm": 170,
        "preferred_height_min": None, "preferred_height_max": None, "preferred_age_min": None,
        "preferred_age_max": None, "is_smoker": False, "religion": "none", "interest_tags": [],
        **overrides,
    }


def _candidate(i: int, pickable: bool = True) -> dict:
    return {"candidate_id": f"c{i:02d}", "trait_score": 1 - i / 100, "tag_score": 0.0, "text_score": 0.0,
            "mbti": None, "preferred_mbti_flags": {}, "height_cm": 165, "preferred_height_min": None,
            "preferred_height_max": None, "birth_year": 2003, "preferred_age_min": None,
            "preferred_age_max": None, "is_smoker": False, "religion": "none",
            "last_active_at": "2026-09-21T00:00:00+00:00", "pickable": pickable}


def _offer(offer_id: str = "offer-1", target_id: str = "c03", cycle: datetime = CYCLE,
           status: str = "offered", **overrides) -> dict:
    return {"id": offer_id, "owner_id": ME, "cycle_started_at": cycle.isoformat(), "target_id": target_id,
            "reasons": REASONS, "band_count": 4, "status": status, "purchased_card_id": None,
            "created_at": cycle.isoformat(), **overrides}


def _card(card_id: str, target_id: str, source: str = "daily") -> dict:
    return {"id": card_id, "owner_id": ME, "target_id": target_id, "source": source,
            "issued_at": "2026-09-21T07:00:00+09:00",
            "expires_at": None if source == "purchased" else "2126-09-24T07:00:00+09:00",
            "card_decisions": None}


def _in(value: str) -> list[str]:
    return value.removeprefix("in.(").removesuffix(")").split(",")


class _World:
    def __init__(self, offers=(), candidates=(), cards=(), profiles=None,
                 purchase=None, purchase_status: int = 200, region_settings=None, avatars=None, vectors=False,
                 matched=(), referrals=()):
        # 이미 나와 매칭된 사람(matches 행의 상대 id).
        self.matched = list(matched)
        # 추천 관계 (referee_id, referrer_id) 쌍.
        self.referrals = [{"referee_id": a, "referrer_id": b} for a, b in referrals]
        self.region_settings = REGION_SETTINGS if region_settings is None else region_settings
        # 내 벡터 세 개가 다 있는가 — 첫 카드(issue_first_card)만 본다. 기본은 없음이라 옛 시험은 첫 카드를 타지 않는다.
        self.vectors = vectors
        self.offers = [dict(o) for o in offers]
        self.candidates = list(candidates)
        self.cards = list(cards)
        self.profiles = profiles or {}
        self.purchase = purchase or {"result": "ok", "card_id": "card-new"}
        self.purchase_status = purchase_status
        self.calls: list[tuple[str, str]] = []
        self.rpc_bodies: list[dict] = []
        # Storage 의 아바타 원본(경로 → 바이트). 없는 경로는 404 다.
        self.avatars = avatars or {}
        self.downloads: list[str] = []
        # True 면 Storage 가 응답하지 않는다(시간 초과). 원본 요청이 달고 온 시간 제한을 적어 둔다.
        self.slow_storage = False
        self.download_timeouts: list[dict] = []

    def count(self, method: str, table: str) -> int:
        return self.calls.count((method, table))

    def writes(self) -> list[tuple[str, str]]:
        return [call for call in self.calls if call[0] != "GET"]

    def _person(self, profile_id: str) -> dict:
        return self.profiles.get(profile_id) or _profile(profile_id)

    def handle(self, request: httpx.Request) -> httpx.Response:
        path, params = request.url.path, request.url.params
        if path == "/auth/v1/user":
            return httpx.Response(200, json={"id": ME})
        if path.startswith(AVATAR_OBJECT) and request.method == "GET":
            key = path.removeprefix(AVATAR_OBJECT)
            self.downloads.append(key)
            self.download_timeouts.append(request.extensions["timeout"])
            if self.slow_storage:
                # 가짜 전송은 시간을 재지 않는다 — 진짜 클라이언트가 제한에 걸렸을 때 내는 예외를 그대로 낸다.
                raise httpx.ReadTimeout("storage did not answer", request=request)
            if key not in self.avatars:
                return httpx.Response(404, json={"error": "not_found"})
            return httpx.Response(200, content=self.avatars[key], headers={"Content-Type": "image/png"})
        table = path.removeprefix("/rest/v1/")
        self.calls.append((request.method, table))
        if table == "profiles":
            if "student_verification" in params.get("select", ""):
                return httpx.Response(200, json=[{"student_verification": "verified", "department": "컴공",
                                                  "school_email_verified_at": "2026-10-01T00:00:00+00:00"}])
            ids = _in(params["id"]) if params["id"].startswith("in.") else [params["id"].removeprefix("eq.")]
            return httpx.Response(200, json=[self._person(i) for i in ids])
        if table == "region_group_settings":
            return httpx.Response(200, json=self.region_settings)
        if table == "daily_cards" and request.method == "GET":
            return httpx.Response(200, json=self.cards)
        if table == "daily_cards" and request.method == "POST":
            card = {**json.loads(request.content), "id": f"card-new-{len(self.cards)}",
                    "issued_at": NOW.isoformat(), "card_decisions": None}
            self.cards.append(card)
            return httpx.Response(201, json=[card])
        if table == "profile_vectors":
            if getattr(self, "vectors_fail", False):
                return httpx.Response(500, json={"message": "boom"})
            return httpx.Response(200, json=[{"profile_id": ME}] if self.vectors else [])
        if table == "rpc/match_candidates":
            return httpx.Response(200, json=self.candidates)
        if table == "matches" and request.method == "GET":
            return httpx.Response(200, json=[
                {"id": f"match-{other}", "profile_a": ME, "profile_b": other,
                 "created_at": NOW.isoformat(), "match_participants": []} for other in self.matched])
        if table == "paid_card_offers":
            return self._offers(request, params)
        if table == "referrals":
            # 두 사람 쌍을 묻는 or 필터 — 두 id 가 다 들어 있는 행만 돌려준다.
            pair = params.get("or", "")
            return httpx.Response(200, json=[r for r in self.referrals
                                             if r["referee_id"] in pair and r["referrer_id"] in pair])
        if table == "rpc/purchase_paid_card":
            self.rpc_bodies.append(json.loads(request.content))
            return httpx.Response(self.purchase_status, json=self.purchase)
        if request.method != "GET":
            return httpx.Response(201, json=[])
        return httpx.Response(200, json=[])

    def _offers(self, request: httpx.Request, params: httpx.QueryParams) -> httpx.Response:
        if request.method == "POST":
            body = json.loads(request.content)
            row = {**body, "id": f"offer-new-{len(self.offers)}", "status": "offered", "purchased_card_id": None}
            self.offers.append(row)
            return httpx.Response(201, json=[row])
        if request.method == "PATCH":
            for offer in self.offers:
                if offer["id"] == params["id"].removeprefix("eq.") and offer["status"] == params["status"].removeprefix("eq."):
                    offer.update(json.loads(request.content))
            return httpx.Response(204)
        rows = self.offers
        if "id" in params:
            rows = [o for o in rows if o["id"] == params["id"].removeprefix("eq.")]
        if "purchased_card_id" in params:
            rows = [o for o in rows if o["purchased_card_id"] in _in(params["purchased_card_id"])]
        if "owner_id" in params:
            rows = [o for o in rows if o["owner_id"] == params["owner_id"].removeprefix("eq.")]
        if "status" in params:
            rows = [o for o in rows if o["status"] == params["status"].removeprefix("eq.")]
        if "cycle_started_at" in params:
            since = datetime.fromisoformat(params["cycle_started_at"].removeprefix("gte."))
            rows = [o for o in rows if datetime.fromisoformat(o["cycle_started_at"]) >= since]
        return httpx.Response(200, json=rows)


@pytest.fixture
def wire():
    # 미리보기 캐시는 프로세스에 하나라 시험끼리 섞이지 않게 앞뒤로 비운다.
    paid_preview.clear_cache()

    def build(world: _World) -> TestClient:
        http = httpx.AsyncClient(transport=httpx.MockTransport(world.handle))
        app.dependency_overrides[get_settings] = lambda: _settings()
        app.dependency_overrides[get_client] = lambda: http
        app.dependency_overrides[get_now] = lambda: NOW
        app.dependency_overrides[router_module.get_rng] = lambda: random.Random(0)
        app.dependency_overrides[router_module.get_sender] = lambda: FcmSender(
            "campus-mate-test", http, credentials=_FakeCredentials())
        return TestClient(app, raise_server_exceptions=False)

    yield build
    app.dependency_overrides.clear()
    paid_preview.clear_cache()


# GET /cards/today ----------------------------------------------------------------------------

def test_a_new_member_gets_a_free_card_on_the_first_visit(wire):
    """10-29: 지급일이 아니어도 가입 뒤 처음 오늘 탭을 열면 무료 카드 한 장 — 만료는 다음 지급 시각(월 낮 → 목 07:00)."""
    world = _World(candidates=[_candidate(i) for i in range(20)], vectors=True)
    client = wire(world)

    body = client.get("/cards/today", headers=AUTH).json()

    [card] = body["cards"]
    assert card["source"] == "daily"
    assert datetime.fromisoformat(card["expires_at"]) == datetime(2026, 9, 24, 7, 0, tzinfo=SEOUL)
    assert body["paid_card"]["state"] == "offered"
    # 무료 첫 카드는 유료 제안 대상과 다른 사람이다.
    assert world.offers[0]["target_id"] != world.cards[0]["target_id"]
    # 다시 열어도 한 장뿐이다 — 이제 "받은 적 있는 사람"이라 배치를 기다린다.
    client.get("/cards/today", headers=AUTH)
    assert world.count("POST", "daily_cards") == 1


class _RestingWorld(_World):
    """진짜 DB 처럼: 결정 전인 카드를 받은 사람은 후보 목록에 남되 pickable=false 다
    (match_candidates 20261028100000 의 resting 첫째 조건 — supabase/tests/match_candidates_pickable_test.sql 2106)."""
    def handle(self, request: httpx.Request) -> httpx.Response:
        response = super().handle(request)
        if request.url.path != "/rest/v1/rpc/match_candidates":
            return response
        carded = {card["target_id"] for card in self.cards}
        return httpx.Response(200, json=[
            {**c, "pickable": c["pickable"] and c["candidate_id"] not in carded} for c in self.candidates])


def test_a_lone_candidate_is_the_free_card_and_is_not_offered_again_when_reopened(wire):
    """사용자 결정 2026-11-03(미결45 ②): 후보가 한 명뿐인 첫 방문자는 유료 제안이 아니라 무료 카드를 받는다. 그 사람은 이제
    pickable=false 라 오늘 탭을 다시 열어도 GET /cards/today 의 제안 만들기(may_offer)가 같은 사람으로 제안을 되살리지 않는다."""
    world = _RestingWorld(candidates=[_candidate(0)], vectors=True)
    client = wire(world)

    opened = [client.get("/cards/today", headers=AUTH).json() for _ in range(2)]

    for body in opened:
        [card] = body["cards"]
        assert card["source"] == "daily"
        assert body["paid_card"] is None
        assert body["locked_card_available"] is False
        assert body["candidate_pool_empty"] is False
    assert [card["target_id"] for card in world.cards] == ["c00"]
    # 제안은 첫 지급 때 한 번 만들어져 접혔을 뿐이다 — 열 때마다 새 행이 쌓이지 않는다.
    assert [offer["status"] for offer in world.offers] == ["replaced"]
    assert world.count("POST", "paid_card_offers") == 1


def test_a_failing_first_card_still_shows_the_today_tab(wire, caplog):
    """첫 카드는 덤이다 — 그 단계가 실패해도(저장소 500) 오늘 탭은 평소처럼 200 으로 열린다. 로그에는 profile_id 만."""
    world = _World(candidates=[_candidate(i) for i in range(20)], vectors=True)
    world.vectors_fail = True

    response = wire(world).get("/cards/today", headers=AUTH)

    assert response.status_code == 200
    assert response.json()["paid_card"]["state"] == "offered"
    assert any("첫 카드" in r.getMessage() and ME in r.getMessage() for r in caplog.records)


def test_someone_who_already_had_a_card_gets_no_extra_one(wire):
    old = {**_card("card-old", "c09"), "card_decisions": {"card_id": "card-old"}}
    world = _World(candidates=[_candidate(i) for i in range(20)], cards=[old], vectors=True)

    wire(world).get("/cards/today", headers=AUTH)

    assert world.count("POST", "daily_cards") == 0

def test_a_live_offer_is_shown_without_recomputing_the_ranking(wire):
    world = _World(offers=[_offer()], candidates=[_candidate(i) for i in range(20)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert body["paid_card"] == {
        "state": "offered", "offer_id": "offer-1", "band_count": 4, "reasons": REASONS,
        "preview": None, "cost": 50,
    }
    assert body["locked_card_available"] is True
    # 제안이 살아 있으면 후보 전체 순위를 다시 매기지 않는다 — 후보 풀이 비지 않았다는 것도 제안으로 안다.
    assert world.count("POST", "rpc/match_candidates") == 0
    assert body["candidate_pool_empty"] is False
    assert world.writes() == []


def test_an_offered_card_carries_no_other_profile_field(wire):
    secret = _profile("c03", nickname="숨은닉네임", major="숨은학과", mbti="ENTJ", birth_year=1999,
                      universities={"name": "숨은대학교", "region_group": "seoul"})
    world = _World(offers=[_offer()], profiles={"c03": secret})

    paid = wire(world).get("/cards/today", headers=AUTH).json()["paid_card"]

    assert set(paid) == PAID_CARD_KEYS
    dumped = json.dumps(paid, ensure_ascii=False)
    for leak in ("숨은닉네임", "숨은학과", "ENTJ", "숨은대학교", "1999", "c03\""):
        assert leak not in dumped


def test_before_buying_nothing_in_the_response_points_at_the_person(wire):
    """응답을 가로채도 결제 전에는 원본 주소 · 저장소 경로 · 상대 profile_id 를 알 수 없다."""
    world = _World(offers=[_offer()], avatars={"c03/a.png": _png()})

    response = wire(world).get("/cards/today", headers=AUTH)

    assert response.status_code == 200
    preview = response.json()["paid_card"]["preview"]
    assert preview
    # base64 글자 안에 우연히 같은 글자가 있을 수 있어 preview 값은 빼고 본다.
    text = response.text.replace(preview, "")
    for leak in ("c03", "avatars/", "a.png", "storage/v1", "supabase.co"):
        assert leak not in text


def test_the_preview_is_a_tiny_jpeg_not_the_original(wire):
    original = _png()
    world = _World(offers=[_offer()], avatars={"c03/a.png": original})

    preview = base64.b64decode(wire(world).get("/cards/today", headers=AUTH).json()["paid_card"]["preview"])

    assert preview[:3] == b"\xff\xd8\xff"
    assert len(preview) <= 1500
    assert preview != original
    with Image.open(io.BytesIO(preview)) as image:
        assert image.width * image.height <= 16 * 16


@pytest.mark.parametrize("avatars", [{}, {"c03/a.png": b"not an image"}])
def test_a_failed_download_or_a_broken_image_leaves_the_preview_null(wire, avatars):
    """원본을 못 받거나 못 읽어도 카드는 그대로 열린다 — 앱은 회색 원을 그린다."""
    world = _World(offers=[_offer()], avatars=avatars)

    response = wire(world).get("/cards/today", headers=AUTH)

    assert response.status_code == 200
    paid = response.json()["paid_card"]
    assert paid["state"] == "offered"
    assert paid["preview"] is None


def test_a_slow_storage_gives_up_quickly_and_leaves_the_preview_null(wire):
    """원본 받기가 오늘 탭 응답을 오래 붙잡지 않는다 — 짧은 제한(2초 이하)에 걸리면 회색 원으로 그냥 연다."""
    world = _World(offers=[_offer()], avatars={"c03/a.png": _png()})
    world.slow_storage = True

    response = wire(world).get("/cards/today", headers=AUTH)

    assert response.status_code == 200
    assert response.json()["paid_card"]["state"] == "offered"
    assert response.json()["paid_card"]["preview"] is None
    [timeout] = world.download_timeouts
    assert all(seconds is not None and seconds <= 2.0 for seconds in timeout.values())


def test_the_same_avatar_is_downloaded_once(wire):
    world = _World(offers=[_offer()], avatars={"c03/a.png": _png()})
    client = wire(world)

    first = client.get("/cards/today", headers=AUTH).json()["paid_card"]["preview"]
    second = client.get("/cards/today", headers=AUTH).json()["paid_card"]["preview"]

    assert first == second
    assert world.downloads == ["c03/a.png"]


def test_shrinking_the_image_runs_off_the_event_loop(wire, monkeypatch):
    """디코딩 · 축소는 CPU 일이다 — 이벤트 루프 위에서 돌면 그동안 다른 요청이 멈춘다."""
    where = []
    shrink = paid_preview.blur_preview

    def spy(*args) -> bytes:
        try:
            asyncio.get_running_loop()
            where.append("event loop")
        except RuntimeError:
            where.append("worker thread")
        return shrink(*args)

    monkeypatch.setattr(paid_preview, "blur_preview", spy)
    world = _World(offers=[_offer()], avatars={"c03/a.png": _png()})

    wire(world).get("/cards/today", headers=AUTH)

    assert where == ["worker thread"]


def test_after_buying_the_card_shows_the_avatar_as_before(wire):
    """산 카드는 무료 카드와 같은 앞면이다 — 원본 아바타 주소가 그대로 간다."""
    world = _World(offers=[_offer(status="purchased", purchased_card_id="card-p")],
                   candidates=[_candidate(i) for i in range(20)],
                   cards=[_card("card-p", "c03", source="purchased")])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    [card] = body["cards"]
    assert card["profile"]["avatar_url"] == "https://x.supabase.co/storage/v1/object/public/avatars/c03/a.png"
    assert body["paid_card"] is None


def test_no_offer_yet_makes_one_lazily(wire):
    world = _World(candidates=[_candidate(i) for i in range(20)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert body["paid_card"]["state"] == "offered"
    assert set(body["paid_card"]) == PAID_CARD_KEYS
    assert body["paid_card"]["cost"] == 50
    assert world.count("POST", "paid_card_offers") == 1
    [made] = world.offers
    assert made["target_id"] in {f"c{i:02d}" for i in range(4)}  # 20명의 20% → 4명 구간
    assert datetime.fromisoformat(made["cycle_started_at"]) == CYCLE
    assert body["paid_card"]["band_count"] == made["band_count"] == 4
    assert body["locked_card_available"] is True


def test_opening_again_in_the_same_cycle_shows_the_same_person(wire):
    world = _World(candidates=[_candidate(i) for i in range(20)])
    client = wire(world)

    first = client.get("/cards/today", headers=AUTH).json()["paid_card"]
    second = client.get("/cards/today", headers=AUTH).json()["paid_card"]

    assert first["offer_id"] == second["offer_id"]
    assert world.count("POST", "paid_card_offers") == 1
    assert world.count("POST", "rpc/match_candidates") == 1


def test_an_empty_band_is_the_empty_state(wire):
    """후보는 있는데 상위 20% 가 모두 이미 본 사람이다 — 구매는 막히고 화면은 비어 있음을 그린다."""
    world = _World(candidates=[_candidate(i, pickable=i >= 5) for i in range(20)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert body["paid_card"] == {"state": "empty"}
    assert body["locked_card_available"] is False
    assert body["candidate_pool_empty"] is False
    assert world.count("POST", "paid_card_offers") == 0


def test_no_pickable_candidate_is_null_and_the_pool_is_empty(wire):
    """이제 후보에 이미 본 사람도 들어 있다 — pickable 이 하나도 없어야 화면 11b 다."""
    world = _World(candidates=[_candidate(i, pickable=False) for i in range(20)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert body["paid_card"] is None
    assert body["candidate_pool_empty"] is True
    assert body["locked_card_available"] is False


def test_bought_this_cycle_is_null(wire):
    world = _World(offers=[_offer(status="purchased", purchased_card_id="card-p")],
                   candidates=[_candidate(i) for i in range(20)],
                   cards=[_card("card-p", "c03", source="purchased")])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert body["paid_card"] is None
    assert body["locked_card_available"] is False
    assert world.count("POST", "paid_card_offers") == 0


def test_last_cycles_purchase_does_not_block_this_cycle(wire):
    world = _World(offers=[_offer(cycle=LAST_CYCLE, status="purchased", purchased_card_id="card-p")],
                   candidates=[_candidate(i) for i in range(20)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert body["paid_card"]["state"] == "offered"


def test_a_suspended_target_is_replaced_when_opened(wire):
    world = _World(offers=[_offer(target_id="c03")], candidates=[_candidate(i) for i in range(20)],
                   profiles={"c03": _profile("c03", status="suspended")})

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert [o["status"] for o in world.offers if o["id"] == "offer-1"] == ["replaced"]
    assert body["paid_card"]["state"] == "offered"
    assert body["paid_card"]["offer_id"] != "offer-1"


def test_a_live_free_card_of_someone_already_matched_is_hidden(wire):
    """07:00 에 카드가 나간 뒤 다른 경로(받은 신청 수락)로 그 사람과 매칭됐다 — 오늘 화면에 그 카드가 남지 않는다."""
    world = _World(cards=[_card("card-1", "c05"), _card("card-2", "c06")], matched=["c05"],
                   candidates=[_candidate(i, pickable=i not in (5, 6)) for i in range(20)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert [card["profile"]["profile_id"] for card in body["cards"]] == ["c06"]


def test_a_live_offer_of_someone_already_matched_is_replaced_when_opened(wire):
    """유료 제안 대상과 그날 매칭됐다 — 그 사람의 흐린 칸을 그대로 두지 않고 새 사람으로 바꾼다."""
    world = _World(offers=[_offer(target_id="c03")], matched=["c03"],
                   candidates=[_candidate(i, pickable=i != 3) for i in range(20)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert [o["status"] for o in world.offers if o["id"] == "offer-1"] == ["replaced"]
    assert body["paid_card"]["state"] == "offered"
    assert body["paid_card"]["offer_id"] != "offer-1"
    assert [o["target_id"] for o in world.offers if o["status"] == "offered"] != ["c03"]


@pytest.mark.parametrize("pair", [("c03", ME), (ME, "c03")])
def test_a_live_offer_of_a_referral_partner_is_replaced_when_opened(wire, pair):
    """12-18 「양쪽 다」: 추천으로 이어진 사람(내 코드로 가입 · 내가 그 사람 코드로 가입)은 유료 제안에도 나오지 않는다.
    후보 SQL 이 새 후보에서 빼지만, 그 전에 정해 둔 이번 주기 제안은 SQL 을 다시 거치지 않고 읽힌다 — 열 때 바꾼다."""
    world = _World(offers=[_offer(target_id="c03")], candidates=[_candidate(i) for i in range(20)],
                   referrals=[pair])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert [o["status"] for o in world.offers if o["id"] == "offer-1"] == ["replaced"]
    assert body["paid_card"]["state"] == "offered"
    assert [o["target_id"] for o in world.offers if o["status"] == "offered"] != ["c03"]


def test_the_only_card_being_a_match_with_no_one_left_is_the_empty_pool(wire):
    """하나뿐인 카드의 상대와 매칭됐고 더 뽑을 사람이 없다 — 카드 0장 · 11b(빈 후보) · 제안 없음."""
    world = _World(cards=[_card("card-1", "c00")], matched=["c00"], candidates=[_candidate(0, pickable=False)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert body["cards"] == []
    assert body["paid_card"] is None
    assert body["candidate_pool_empty"] is True


def test_last_cycles_offer_expires_when_opened(wire):
    world = _World(offers=[_offer(cycle=LAST_CYCLE)], candidates=[_candidate(i) for i in range(20)])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert [o["status"] for o in world.offers if o["id"] == "offer-1"] == ["expired"]
    assert body["paid_card"]["offer_id"] != "offer-1"


def test_a_bought_card_carries_its_reasons_and_a_free_card_does_not(wire):
    world = _World(offers=[_offer(cycle=LAST_CYCLE, status="purchased", purchased_card_id="card-p")],
                   cards=[_card("card-d", "t1"), _card("card-p", "t2", source="purchased"),
                          _card("card-q", "t3", source="purchased")],
                   candidates=[_candidate(i) for i in range(20)])

    cards = wire(world).get("/cards/today", headers=AUTH).json()["cards"]

    by_id = {card["card_id"]: card for card in cards}
    assert "reasons" not in by_id["card-d"]
    assert by_id["card-p"]["reasons"] == REASONS
    # 제안을 못 찾으면 빈 목록이다.
    assert by_id["card-q"]["reasons"] == []


def test_the_design_comment_about_locked_cards_is_gone():
    source = open(router_module.__file__, encoding="utf-8").read()
    assert "아직 생기지 않는다" not in source


# POST /cards/paid/{offer_id}/purchase ---------------------------------------------------------

def _no_side_writes(world: _World) -> None:
    """하트 차감 · daily_cards 생성 · 제안 처리는 DB 함수 한 번이 한다 — 서버가 따로 쓰지 않는다."""
    assert world.writes() == [("POST", "rpc/purchase_paid_card")]
    assert not any("heart" in table for _, table in world.calls)


@pytest.mark.parametrize("result", ["ok", "already_purchased"])
def test_buying_returns_the_card_id(wire, result):
    world = _World(offers=[_offer()], purchase={"result": result, "card_id": "card-new"})

    response = wire(world).post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert response.status_code == 200
    assert response.json() == {"card_id": "card-new"}
    assert world.rpc_bodies == [{"p_owner": ME, "p_offer": "offer-1"}]
    _no_side_writes(world)


def test_pressing_buy_twice_gives_the_same_answer(wire):
    world = _World(offers=[_offer()])
    client = wire(world)

    first = client.post("/cards/paid/offer-1/purchase", headers=AUTH)
    world.purchase = {"result": "already_purchased", "card_id": "card-new"}
    second = client.post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert first.json() == second.json() == {"card_id": "card-new"}
    # 한 번 누를 때 RPC 는 정확히 한 번이다.
    assert world.count("POST", "rpc/purchase_paid_card") == 2


def test_purchase_error_wording_is_pinned_because_the_app_compares_it():
    """앱(frontend/lib/matching/model/data/paid_card.dart)이 옛 방식으로 문구를 글자 그대로 비교한다 — 바꾸면 앱이 일반 실패로 떨어진다."""
    assert errors.HEARTS_NOT_ENOUGH == "하트가 모자라요"
    assert errors.PAID_OFFER_GONE == "지금은 열 수 없는 카드예요"


def test_not_enough_hearts_is_402(wire):
    world = _World(offers=[_offer()], purchase={"result": "not_enough_hearts"})

    response = wire(world).post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert response.status_code == 402
    # 앱(paid_card.dart)이 detail 문구와 code 둘 다로 가른다 — 모양 {"detail", "code"} 를 못 박는다.
    assert response.json() == {"detail": "하트가 모자라요", "code": "hearts_not_enough"}
    _no_side_writes(world)


def test_a_gone_offer_is_409(wire):
    world = _World(offers=[_offer()], purchase={"result": "offer_gone"})

    response = wire(world).post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert response.status_code == 409
    assert response.json() == {"detail": "지금은 열 수 없는 카드예요", "code": "paid_offer_gone"}
    _no_side_writes(world)


@pytest.mark.parametrize("offers", [[_offer(owner_id="22222222-2222-2222-2222-222222222222")], []])
def test_someone_elses_or_a_missing_offer_is_404(wire, offers):
    world = _World(offers=offers)

    response = wire(world).post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert response.status_code == 404
    assert response.json()["detail"] == errors.CARD_NOT_FOUND
    assert world.count("POST", "rpc/purchase_paid_card") == 0
    assert world.writes() == []


def test_a_failing_purchase_function_is_a_5xx_and_nothing_else_is_written(wire):
    world = _World(offers=[_offer()], purchase={"message": "boom"}, purchase_status=503)

    response = wire(world).post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert response.status_code >= 500
    _no_side_writes(world)


def test_without_region_settings_the_paid_card_is_null(wire):
    """지역 설정 행이 없으면 주기를 몰라 제안을 만들지도 읽지도 않는다 — 다음 지급 시각도 null."""
    world = _World(offers=[_offer()], candidates=[_candidate(i) for i in range(20)], region_settings=[])

    body = wire(world).get("/cards/today", headers=AUTH).json()

    assert body["paid_card"] is None
    assert body["locked_card_available"] is False
    assert body["next_issue_at"] is None
    assert world.count("POST", "paid_card_offers") == 0


def test_an_unknown_purchase_result_is_a_5xx_and_nothing_else_is_written(wire):
    """DB 계약 밖의 result 는 성공으로 읽지 않고 그대로 500 으로 올린다(반쪽 상태를 만들지 않는다)."""
    world = _World(offers=[_offer()], purchase={"result": "surprise"})

    response = wire(world).post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert response.status_code == 500
    _no_side_writes(world)


@pytest.mark.parametrize("purchase", [{"result": "already_purchased", "card_id": None},
                                      {"result": "already_purchased"}])
def test_already_purchased_but_the_card_is_gone_is_409(wire, purchase):
    """산 카드가 지워져 card_id 가 null(또는 없음)이면 줄 카드가 없다 — 500 이 아니라 앱이 화면을 새로 읽게 409 다."""
    world = _World(offers=[_offer()], purchase=purchase)

    response = wire(world).post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert response.status_code == 409
    assert response.json() == {"detail": "지금은 열 수 없는 카드예요", "code": "paid_offer_gone"}
    _no_side_writes(world)


def test_ok_without_a_card_id_is_a_5xx(wire):
    """ok 는 항상 card_id 를 담는다는 계약이다 — 깨졌으면 null 카드를 200 으로 주지 않는다."""
    world = _World(offers=[_offer()], purchase={"result": "ok", "card_id": None})

    response = wire(world).post("/cards/paid/offer-1/purchase", headers=AUTH)

    assert response.status_code == 500
    _no_side_writes(world)

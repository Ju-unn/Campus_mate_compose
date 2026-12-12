"""저녁 6시 카드 광고 푸시(사용자 12-01 「1번 지금 만들어줘」) — 마케팅 동의자 중 아직 고르지 않은 카드가 있는 사람에게 하루 한 번.

PostgREST · FCM 은 아래 _World 가 흉내 낸다. 거르는 칸은 우리가 보낸 매개변수 그대로만 따른다 — 서버에 거르기를 빼먹고 보내면
걸러지지 않은 줄이 돌아와 시험이 떨어진다. 진짜 PostgREST 가 같은 뜻으로 읽는지는 로컬 스택에서 따로 본다.
"""
import json
from datetime import datetime, timedelta, timezone

import httpx
import pytest

from app.cards.push import FcmSender
from app.cards.reminder import send_card_reminders
from app.cards.repository import NOTIFICATION_DEFAULTS, CardRepository
from app.core.time import SEOUL

URL = "https://x.supabase.co/rest/v1"
EVENING = datetime(2026, 12, 1, 18, 0, tzinfo=SEOUL)
NEXT_MONDAY = datetime(2026, 12, 7, 7, 0, tzinfo=SEOUL)
# 사용자가 고른 글자 그대로(12-01) — 바꾸면 이 시험이 먼저 떨어진다.
TITLE = "(광고) 도착한 카드가 있어요"
BODY = "지금 확인해 보세요 · 수신 거부: 설정 → 알림"
SERVER_MAX_ROWS = 1000


class _Credentials:
    valid = True
    token = "ya29.test"


class _World:
    def __init__(self):
        self.profiles: dict[str, dict] = {}
        self.settings: dict[str, dict] = {}
        self.cards: list[dict] = []
        self.blocks: list[tuple[str, str]] = []   # (막은 사람, 막힌 사람)
        self.matches: list[tuple[str, str]] = []
        # profiles 읽기가 500 으로 떨어지는 사람(DB 장애 흉내).
        self.broken: set[str] = set()
        self.pushes: list[dict] = []
        self.requests: list[httpx.Request] = []
        # 동의자 목록을 준 직후 한 번 부른다 — "목록을 읽은 뒤 보내기 전에 스위치를 껐다"를 흉내 낸다.
        self.after_listing = None

    def person(self, pid: str, *, marketing: bool | None = True, status: str = "active", paused: bool = False,
               auto_hidden: bool = False, devices: int = 1) -> str:
        """marketing=None 이면 알림 설정 줄이 없는 사람(새 가입자)이다."""
        self.profiles[pid] = {"status": status, "matching_paused": paused,
                              "auto_hidden_at": "2026-11-30T09:00:00+09:00" if auto_hidden else None,
                              "tokens": [f"{pid}-device{i}" for i in range(devices)]}
        if marketing is not None:
            self.settings[pid] = {**NOTIFICATION_DEFAULTS, "profile_id": pid, "marketing": marketing}
        return pid

    def card(self, owner: str, target: str | None = None, *, expires_at: datetime | None = NEXT_MONDAY,
             decided: bool = False) -> None:
        """상대를 안 주면 오늘 탭에 그대로 보이는 평범한 상대(설정 줄 없음 — 광고 대상이 아니다)를 만든다."""
        if target is None:
            target = self.person(f"{owner}-partner", marketing=None)
        self.cards.append({"id": f"{len(self.cards):08x}-0000-4000-8000-000000000000", "owner": owner,
                           "target": target, "expires_at": expires_at, "decided": decided})

    def repo(self) -> CardRepository:
        return CardRepository(URL, "service-key", httpx.AsyncClient(transport=httpx.MockTransport(self.handle)))

    def sender(self) -> FcmSender:
        return FcmSender("campus-mate", httpx.AsyncClient(transport=httpx.MockTransport(self.handle)),
                         credentials=_Credentials())

    def pushed_tokens(self) -> list[str]:
        return [push["token"] for push in self.pushes]

    def handle(self, request: httpx.Request) -> httpx.Response:
        self.requests.append(request)
        if request.url.host == "fcm.googleapis.com":
            self.pushes.append(json.loads(request.content)["message"])
            return httpx.Response(200, json={})
        if request.method != "GET":
            # 알림함 · 아침 보관함 쓰기 등. 광고는 아무것도 쓰지 않는다 — 시험이 requests 로 본다.
            return httpx.Response(201)
        params = request.url.params
        table = request.url.path.removeprefix("/rest/v1/")
        if table == "daily_cards":
            return self._page(self._open_cards(params), params, "id")
        if table == "notification_settings" and params.get("profile_id", "").startswith("eq."):
            row = self.settings.get(params["profile_id"].removeprefix("eq."))
            return httpx.Response(200, json=[row] if row else [])
        if table == "notification_settings":
            response = self._page(self._consenters(params), params, "profile_id")
            if self.after_listing is not None:
                self.after_listing()
                self.after_listing = None
            return response
        if table == "profiles":
            pid = params["id"].removeprefix("eq.")
            if pid in self.broken:
                return httpx.Response(500, json={"message": "db down"})
            profile = self.profiles[pid]
            if params["select"] == "status":  # notify 의 정지 · 탈퇴 관문
                return httpx.Response(200, json=[{"status": profile["status"]}])
            # 카드 앞면 프로필(오늘 탭 판정) — 판정이 보는 칸만 싣는다.
            return httpx.Response(200, json=[{"id": pid, "status": profile["status"],
                                              "auto_hidden_at": profile["auto_hidden_at"]}])
        if table == "blocks":
            me = params["or"].split("blocker_id.eq.")[1].split(",")[0]
            return httpx.Response(200, json=[{"blocker_id": a, "blocked_id": b} for a, b in self.blocks if me in (a, b)])
        if table == "matches":
            me = params["or"].split("profile_a.eq.")[1].split(",")[0]
            return httpx.Response(200, json=[
                {"id": f"match-{i}", "profile_a": a, "profile_b": b, "created_at": "2026-11-30T09:00:00+09:00",
                 "match_participants": []} for i, (a, b) in enumerate(self.matches) if me in (a, b)])
        if table == "profile_private":
            # 번호가 없는 사람들 — 지인 차단 판정은 같은 함수를 쓰는 오늘 탭 시험(test_cards_hidden.py)이 본다.
            return httpx.Response(200, json=[])
        if table == "push_tokens":
            tokens = self.profiles[params["profile_id"].removeprefix("eq.")]["tokens"]
            return httpx.Response(200, json=[{"token": token, "platform": "android"} for token in tokens])
        raise AssertionError(f"모르는 요청 {request.method} {request.url}")

    def _open_cards(self, params) -> list[dict]:
        assert "card_decisions" in params["select"]
        cards = self.cards
        if "expires_at" in params:
            after = datetime.fromisoformat(params["expires_at"].removeprefix("gt."))
            cards = [card for card in cards if card["expires_at"] is not None and card["expires_at"] > after]
        # card_decisions.card_id 가 PK 라 임베드는 객체 하나거나 null 이다(repository.fetch_live_cards 와 같다).
        return [{"id": card["id"], "owner_id": card["owner"], "target_id": card["target"],
                 "card_decisions": {"card_id": card["id"]} if card["decided"] else None} for card in cards]

    def _consenters(self, params) -> list[dict]:
        rows = list(self.settings.values())
        if params.get("marketing") == "eq.true":
            rows = [row for row in rows if row["marketing"]]
        inner = "profiles!inner(" in params.get("select", "")
        out = []
        for row in rows:
            profile = self.profiles[row["profile_id"]]
            ok = ((params.get("profiles.status") != "eq.active" or profile["status"] == "active")
                  and (params.get("profiles.matching_paused") != "eq.false" or not profile["matching_paused"])
                  and (params.get("profiles.auto_hidden_at") != "is.null" or profile["auto_hidden_at"] is None))
            if ok:
                out.append({"profile_id": row["profile_id"], "profiles": {
                    "status": profile["status"], "matching_paused": profile["matching_paused"]}})
            elif not inner:
                # !inner 가 없으면 PostgREST 는 줄을 빼지 않고 임베드만 null 로 준다.
                out.append({"profile_id": row["profile_id"], "profiles": None})
        return out

    @staticmethod
    def _page(rows: list[dict], params, key: str) -> httpx.Response:
        """order · key=gt. · limit 를 따르고, 몇 줄을 달라 해도 SERVER_MAX_ROWS 에서 말없이 자른다(db-max-rows)."""
        if params.get("order") == f"{key}.asc":
            rows = sorted(rows, key=lambda row: row[key])
        if key in params and params[key].startswith("gt."):
            rows = [row for row in rows if row[key] > params[key].removeprefix("gt.")]
        return httpx.Response(200, json=rows[:min(int(params.get("limit", SERVER_MAX_ROWS)), SERVER_MAX_ROWS)])


async def _run(world: _World, now: datetime = EVENING) -> dict:
    return await send_card_reminders(world.repo(), world.sender(), now=now)


async def test_only_marketing_consenters_with_an_open_card_get_the_ad():
    world = _World()
    for pid in (world.person("agreed"), world.person("declined", marketing=False),
                world.person("no-settings-row", marketing=None)):
        world.card(pid)

    result = await _run(world)

    assert world.pushed_tokens() == ["agreed-device0"]
    assert result["targets"] == 1 and result["sent"] == 1


async def test_a_decided_or_expired_card_is_not_a_reason_to_send():
    world = _World()
    world.card(world.person("decided"), decided=True)
    world.card(world.person("expired"), expires_at=EVENING - timedelta(minutes=1))
    world.card(world.person("expires-now"), expires_at=EVENING)
    world.person("no-card")

    result = await _run(world)

    assert world.pushed_tokens() == []
    assert result["targets"] == 0


async def test_paused_and_inactive_accounts_get_nothing():
    """카드 지급 대상(card_issue_owners)과 같은 뜻 — 일시중지 · 가입 중 · 정지 · 자동 가림은 빠진다."""
    world = _World()
    for pid in (world.person("paused", paused=True), world.person("suspended", status="suspended"),
                world.person("signing-up", status="pending"), world.person("auto-hidden", auto_hidden=True)):
        world.card(pid)

    result = await _run(world)

    assert world.pushed_tokens() == []
    assert result["targets"] == 0


# 오늘 탭(cards/router.py get_today_cards)이 카드를 숨기는 상대 — 그런 카드만 남은 사람은 볼 카드가 없다.
_HIDE_PARTNER = {
    "i-blocked": lambda world: world.blocks.append(("owner", "partner")),
    "blocked-me": lambda world: world.blocks.append(("partner", "owner")),
    "matched": lambda world: world.matches.append(("owner", "partner")),
    "suspended": lambda world: world.profiles["partner"].update(status="suspended"),
    "withdrawn": lambda world: world.profiles["partner"].update(status="withdrawn"),
    "auto-hidden": lambda world: world.profiles["partner"].update(auto_hidden_at="2026-11-30T09:00:00+09:00"),
}


@pytest.mark.parametrize("hide", _HIDE_PARTNER)
async def test_a_card_the_today_tab_hides_is_not_a_reason_to_send(hide):
    world = _World()
    world.card(world.person("owner"), world.person("partner", marketing=None))
    _HIDE_PARTNER[hide](world)

    result = await _run(world)

    assert world.pushed_tokens() == []
    assert result == {"targets": 1, "sent": 0, "skipped": 0, "failed": 0, "no_visible_card": 1,
                      "outside_ad_hours": 0}


async def test_one_card_still_shown_is_enough():
    world = _World()
    owner = world.person("owner")
    world.card(owner, world.person("partner", marketing=None))
    world.blocks.append(("owner", "partner"))
    world.card(owner)  # 기본 상대는 오늘 탭에 보인다

    result = await _run(world)

    assert world.pushed_tokens() == ["owner-device0"]
    assert result["sent"] == 1 and result["no_visible_card"] == 0


async def test_one_persons_failure_does_not_stop_the_next():
    """notify 는 DB 오류를 삼키고 0 을 돌려준다 — 그 사람은 skipped 다. 오늘 탭 판정이 터지면 failed 다. 뒷사람은 그대로 받는다."""
    world = _World()
    world.card(world.person("a-db-down"))
    world.broken.add("a-db-down")  # 그 사람 상태 읽기(notify 준비)가 500
    world.card(world.person("b-partner-unreadable"), world.person("broken-partner", marketing=None))
    world.broken.add("broken-partner")  # 카드 상대 프로필 읽기(오늘 탭 판정)가 500
    world.card(world.person("c-fine"))

    result = await _run(world)

    assert world.pushed_tokens() == ["c-fine-device0"]
    assert result == {"targets": 3, "sent": 1, "skipped": 1, "failed": 1, "no_visible_card": 0,
                      "outside_ad_hours": 0}


async def test_several_open_cards_still_mean_one_ad():
    world = _World()
    owner = world.person("two-cards")
    world.card(owner)
    world.card(owner, expires_at=NEXT_MONDAY + timedelta(days=1))
    world.card(owner, decided=True)

    result = await _run(world)

    assert world.pushed_tokens() == ["two-cards-device0"]
    assert result == {"targets": 1, "sent": 1, "skipped": 0, "failed": 0, "no_visible_card": 0,
                      "outside_ad_hours": 0}


async def test_the_ad_carries_the_chosen_words_and_opens_the_today_tab():
    world = _World()
    world.card(world.person("agreed"))

    await _run(world)

    assert world.pushes[0]["notification"] == {"title": TITLE, "body": BODY}
    # 앱(push_route.dart)은 daily_card 를 오늘 탭으로 연다 — card_id 없이도 된다.
    assert world.pushes[0]["data"] == {"route": "daily_card"}


async def test_turning_marketing_off_after_the_listing_still_stops_the_ad():
    """notify 가 보내기 직전에 스위치를 한 번 더 본다 — kind 가 marketing 일 때만이다.
    다른 kind 이름이면 설정에 그 키가 없어 켜진 것(True)으로 읽혀 동의를 거둔 사람에게도 간다."""
    world = _World()
    world.card(world.person("changed-mind"))
    world.after_listing = lambda: world.settings["changed-mind"].update(marketing=False)

    result = await _run(world)

    assert world.pushed_tokens() == []
    assert result["targets"] == 1 and result["sent"] == 0 and result["skipped"] == 1


async def test_the_ad_is_not_kept_in_the_inbox():
    """알림함 · 아침 보관함 쓰기가 하나도 없다. 조용한 시간(22~8시)은 광고 시간(8~21시)과 겹치지 않아 켠 사람도 18시에 받는다."""
    world = _World()
    world.card(world.person("agreed"))
    world.settings["agreed"]["quiet_hours"] = True

    await _run(world)

    assert len(world.pushes) == 1
    assert [request for request in world.requests if request.method != "GET" and request.url.host != "fcm.googleapis.com"] == []


@pytest.mark.parametrize("now", [
    datetime(2026, 12, 1, 21, 0, tzinfo=SEOUL),
    datetime(2026, 12, 1, 23, 59, tzinfo=SEOUL),
    datetime(2026, 12, 2, 0, 0, tzinfo=SEOUL),
    datetime(2026, 12, 2, 7, 59, tzinfo=SEOUL),
    # 서울 21:30 — 시계가 UTC 로 와도 서울 시각으로 판단한다.
    datetime(2026, 12, 1, 12, 30, tzinfo=timezone.utc),
])
async def test_nothing_is_sent_or_even_read_between_21_and_8(now):
    """정보통신망법: 21시 ~ 다음날 8시에는 광고를 보내지 않는다. 배치가 늦게 돌아도(재시도 · 손으로 실행) 그 시각이면 접는다."""
    world = _World()
    world.card(world.person("agreed"))

    result = await _run(world, now)

    assert world.requests == []
    assert result == {"targets": 0, "sent": 0, "skipped": 0, "failed": 0, "no_visible_card": 0,
                      "outside_ad_hours": 1}


@pytest.mark.parametrize("now", [
    datetime(2026, 12, 1, 8, 0, tzinfo=SEOUL),
    datetime(2026, 12, 1, 20, 59, tzinfo=SEOUL),
])
async def test_the_edges_of_the_allowed_hours_still_send(now):
    world = _World()
    world.card(world.person("agreed"), expires_at=NEXT_MONDAY)

    result = await _run(world, now)

    assert result["sent"] == 1 and result["outside_ad_hours"] == 0


async def test_open_card_owners_are_read_past_the_server_row_cap():
    world = _World()
    for i in range(2500):
        world.card(f"{i:08x}-1111-4000-8000-000000000000")

    owners = await world.repo().fetch_undecided_cards_by_owner(EVENING)

    assert len(owners) == 2500


async def test_marketing_recipients_are_read_past_the_server_row_cap():
    world = _World()
    for i in range(2500):
        world.person(f"{i:08x}-2222-4000-8000-000000000000")

    recipients = await world.repo().fetch_marketing_recipients()

    assert len(recipients) == 2500

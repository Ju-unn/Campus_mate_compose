"""관리자 탈퇴 사유 집계(12-12 사용자 「웹 페이지에도 탈퇴사유 바로 볼 수 있으면 좋겠어 집계 내고 싶어서」).

경로 이름에 'withdraw' 를 쓰지 않는다(test_admin_route_names) — /admin/leave-reasons.
오늘은 world.now(한국 시간 2026-10-18)다."""
import pytest

from admin_world import ADMIN, STRANGER, bearer

ADMIN_HEADERS = bearer(sub=ADMIN, aal="aal2")
URL = "/admin/leave-reasons"
CODES = ["not_met", "poor_matching", "found_partner", "hard_to_use", "cost", "privacy", "other", None]


def _row(n: int, reason: str | None, on: str = "2026-10-18", text: str | None = None) -> dict:
    return {"id": f"00000000-0000-0000-0000-{n:012d}", "reason": reason, "other_text": text, "withdrawn_on": on}


def _counts(body: dict) -> dict:
    return {r["reason"]: r["count"] for r in body["reasons"]}


@pytest.mark.parametrize(("who", "headers", "status", "detail"), [
    ("로그인 안 함", {}, 401, None),
    ("2단계 전", bearer(sub=ADMIN, aal="aal1"), 403, "mfa_required"),
    ("관리자 아님", bearer(sub=STRANGER, aal="aal2"), 403, "not_admin"),
])
def test_leave_reasons_are_behind_the_admin_gate(client, world, who, headers, status, detail):
    if who == "관리자 아님":
        world.caller = STRANGER

    response = client.get(URL, headers=headers)

    assert response.status_code == status
    if detail:
        assert response.json()["detail"] == detail
    assert world.calls("GET", "/rest/v1/withdrawal_reasons") == []


def test_every_reason_is_counted_in_app_order_with_zeros_and_skips_last(client, world):
    world.leave_reasons = [_row(1, "cost"), _row(2, "cost"), _row(3, None), _row(4, "other", text="글"),
                           _row(5, "other")]

    response = client.get(URL, headers=ADMIN_HEADERS)

    assert response.status_code == 200
    body = response.json()
    assert body["total"] == 5 and body["chosen"] == 4
    assert [r["reason"] for r in body["reasons"]] == CODES
    assert _counts(body) == {"not_met": 0, "poor_matching": 0, "found_partner": 0, "hard_to_use": 0,
                             "cost": 2, "privacy": 0, "other": 2, None: 1}


def test_others_are_newest_first_capped_at_fifty_and_only_written_ones(client, world):
    world.leave_reasons = [_row(n, "other", on=f"2026-10-{1 + n % 18:02d}", text=f"글{n}") for n in range(60)]
    world.leave_reasons += [_row(100, "other", on="2026-10-18"), _row(101, "cost", on="2026-10-18")]

    others = client.get(URL, headers=ADMIN_HEADERS).json()["others"]

    assert len(others) == 50
    assert set(others[0]) == {"withdrawn_on", "text"}
    assert all(o["text"] for o in others)
    dates = [o["withdrawn_on"] for o in others]
    assert dates == sorted(dates, reverse=True) and dates[0] == "2026-10-18"


@pytest.mark.parametrize(("days", "since", "previous_since"),
                         [(30, "2026-09-19", "2026-08-20"), (90, "2026-07-21", "2026-04-22")])
def test_days_counts_only_the_last_kst_days_including_today(client, world, days, since, previous_since):
    world.leave_reasons = [_row(1, "cost", on=since), _row(2, "cost", on="2026-07-20"), _row(3, None)]

    body = client.get(f"{URL}?days={days}", headers=ADMIN_HEADERS).json()

    assert body["total"] == 2
    # 직전 기간까지 한 번에 읽는다(read_all_pages 한 벌) — 나누기는 서버가
    query = world.calls("GET", "/rest/v1/withdrawal_reasons")[0].url.params
    assert query["withdrawn_on"] == f"gte.{previous_since}"
    assert query["select"] == "id,reason,other_text,withdrawn_on"


def test_previous_total_counts_the_thirty_days_right_before_with_exact_edges(client, world):
    """오늘 10-18 · 30일: 지금 = 09-19~10-18, 직전 = 08-20~09-18(양 끝 포함). 건너뜀(null)도 센다."""
    world.leave_reasons = [_row(1, "cost", on="2026-08-19"),  # 직전 기간 하루 앞 — 안 셈
                           _row(2, "cost", on="2026-08-20"),  # 직전 첫날
                           _row(3, None, on="2026-09-18"),    # 직전 마지막날(건너뜀)
                           _row(4, "privacy", on="2026-09-19")]  # 지금 첫날

    body = client.get(f"{URL}?days=30", headers=ADMIN_HEADERS).json()

    assert body["previous_total"] == 2
    assert body["total"] == 1 and _counts(body)["cost"] == 0 and _counts(body)[None] == 0


def test_previous_total_for_ninety_days(client, world):
    """90일: 지금 = 07-21~10-18, 직전 = 04-22~07-20."""
    world.leave_reasons = [_row(1, "cost", on="2026-04-21"), _row(2, "cost", on="2026-04-22"),
                           _row(3, "other", on="2026-07-20", text="글"), _row(4, "cost", on="2026-07-21")]

    body = client.get(f"{URL}?days=90", headers=ADMIN_HEADERS).json()

    assert body["previous_total"] == 2
    assert body["total"] == 1 and body["others"] == []


def test_without_days_everything_is_counted(client, world):
    world.leave_reasons = [_row(1, "cost", on="2025-01-01"), _row(2, "privacy")]

    body = client.get(URL, headers=ADMIN_HEADERS).json()

    assert body["total"] == 2 and body["previous_total"] is None
    assert "withdrawn_on" not in world.calls("GET", "/rest/v1/withdrawal_reasons")[0].url.params


@pytest.mark.parametrize("days", ["7", "0", "x"])
def test_days_is_thirty_ninety_or_absent(client, world, days):
    assert client.get(f"{URL}?days={days}", headers=ADMIN_HEADERS).status_code == 422
    assert world.calls("GET", "/rest/v1/withdrawal_reasons") == []


def test_reads_past_the_postgrest_row_cap(client, world):
    world.leave_reasons = [_row(n, "cost") for n in range(2001)]

    body = client.get(URL, headers=ADMIN_HEADERS).json()

    assert body["total"] == 2001
    # 1000 · 1000 · 1 · 빈 쪽 — 빈 쪽이 와야 끝(read_all_pages)
    assert len(world.calls("GET", "/rest/v1/withdrawal_reasons")) == 4

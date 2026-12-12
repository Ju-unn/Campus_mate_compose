"""탈퇴 사유(12-12 사용자 결정, pen 28-B): 탈퇴가 끝난 뒤 누가 썼는지 없이 한 줄 남긴다. 실패해도 탈퇴는 성공이다."""
import logging

import pytest

from account_world import AUTH, ME

SECRET = "비밀스러운 기타 사유"


def _withdraw(client, reason):
    return client.post("/account/withdraw", headers=AUTH, json={"withdrawal_reason": reason})


def test_an_old_app_without_the_field_leaves_nothing(client, world):
    assert client.post("/account/withdraw", headers=AUTH).status_code == 200
    assert client.post("/account/withdraw", headers=AUTH, json={}).status_code == 401  # 이미 탈퇴
    assert world.leave_reasons == []


def test_an_old_app_body_with_only_the_apple_code_leaves_nothing(client, world):
    assert client.post("/account/withdraw", headers=AUTH, json={"apple_authorization_code": None}).status_code == 200
    assert world.leave_reasons == []


def test_a_chosen_reason_is_kept_with_only_the_kst_date(client, world):
    response = _withdraw(client, {"reason": "poor_matching", "other_text": None})

    assert response.status_code == 200
    # NOW 는 한국 시간 09-27 04:00(UTC 09-26) — 날짜는 한국 날짜. 사람을 가리킬 칸은 없다.
    assert world.leave_reasons == [{"reason": "poor_matching", "other_text": None, "withdrawn_on": "2026-09-27"}]
    assert world.calls("POST", "/rest/v1/withdrawal_reasons")[0].headers["authorization"] == "Bearer service-key"


def test_skipping_is_one_row_with_no_reason(client, world):
    assert _withdraw(client, {"reason": None}).status_code == 200
    assert world.leave_reasons == [{"reason": None, "other_text": None, "withdrawn_on": "2026-09-27"}]


@pytest.mark.parametrize(("text", "kept"), [
    ("  앱이 느려요  ", "앱이 느려요"),
    ("   ", None),
    ("", None),
    (None, None),
    ("가" * 200, "가" * 200),
    ("  " + "가" * 200 + "  ", "가" * 200),
], ids=["trim", "spaces", "empty", "none", "200", "200-padded"])
def test_other_keeps_the_trimmed_text_or_null(client, world, text, kept):
    assert _withdraw(client, {"reason": "other", "other_text": text}).status_code == 200
    assert world.leave_reasons == [{"reason": "other", "other_text": kept, "withdrawn_on": "2026-09-27"}]


@pytest.mark.parametrize("reason", [
    {"reason": "bored", "other_text": None},
    {"reason": "OTHER", "other_text": None},
    {"reason": "cost", "other_text": "글"},
    {"reason": None, "other_text": "글"},
    {"reason": "other", "other_text": "가" * 201},
], ids=["unknown", "case", "text-not-other", "text-skipped", "201"])
def test_a_bad_reason_is_422_before_anything_changes(client, world, reason):
    response = _withdraw(client, reason)

    assert response.status_code == 422
    assert world.withdraw_bodies == []
    assert world.profiles[ME]["status"] == "active"
    assert world.leave_reasons == []
    assert SECRET not in response.text


def test_failing_to_keep_the_reason_still_withdraws_and_logs_no_text(client, world, caplog):
    world.fail = {"POST /rest/v1/withdrawal_reasons"}

    with caplog.at_level(logging.DEBUG):
        response = _withdraw(client, {"reason": "other", "other_text": SECRET})

    assert response.status_code == 200
    assert world.profiles[ME]["status"] == "withdrawn"
    assert len(world.calls("POST", "/auth/v1/logout")) == 1
    assert "withdrawal_reason" in caplog.text
    assert SECRET not in caplog.text


def test_a_failed_withdrawal_keeps_no_reason(client, world):
    world.fail = {"POST /rest/v1/rpc/withdraw_account"}

    assert _withdraw(client, {"reason": "cost"}).status_code == 500
    assert world.calls("POST", "/rest/v1/withdrawal_reasons") == []


def test_calling_again_after_withdrawal_keeps_no_second_reason(client, world):
    assert _withdraw(client, {"reason": "cost"}).status_code == 200
    assert _withdraw(client, {"reason": "cost"}).status_code == 401

    assert len(world.leave_reasons) == 1

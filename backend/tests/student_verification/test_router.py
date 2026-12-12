import json
from uuid import UUID

import httpx
import pytest
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from app.consents.policy import CONSENT_VERSION, REQUIRED_KINDS
from app.core import errors
from app.core.deps import get_client, get_settings
from app.main import app
from app.settings import Settings
from app.student_verification.router import fetch_verification_status
from input_rules_cases import CASES

PROFILE_ID = UUID("11111111-1111-1111-1111-111111111111")
JPEG = b"\xff\xd8\xff" + b"fake-student-id-bytes"
AUTH_HEADERS = {"Authorization": "Bearer valid-token"}


@pytest.fixture(autouse=True)
def overrides():
    app.dependency_overrides[get_settings] = lambda: Settings(
            supabase_url="https://x.supabase.co",
            supabase_service_role_key="service-key",
            auth_hook_signing_secret="whsec_test",
            discord_webhook_url="https://discord.com/api/webhooks/test",
            google_cloud_project="campus-mate-test",
            openai_api_key="sk-test",
            phone_encryption_key="phone-key-test", identity_hmac_key="identity-key-test",
    )
    yield
    app.dependency_overrides.clear()


def _wire(gate_row: dict, reject_reason: str | None = None) -> list[httpx.Request]:
    """목 트랜스포트를 라우터에 주입하고, 나간 요청 목록을 돌려준다."""
    sent: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        sent.append(request)
        url = str(request.url)
        if "/auth/v1/user" in url:
            return httpx.Response(200, json={"id": str(PROFILE_ID)})
        if "/rest/v1/student_verification_attempts" in url and request.method == "GET":
            return httpx.Response(200, json=[{"reject_reason": reject_reason}])
        # 여기 테스트는 이번 판 동의를 마친 사용자다(동의 전은 tests/consents).
        if "/rest/v1/user_consents" in url and request.method == "GET":
            return httpx.Response(200, json=[{"kind": k, "version": CONSENT_VERSION} for k in sorted(REQUIRED_KINDS)])
        if "/rest/v1/profiles" in url and request.method == "GET":
            return httpx.Response(200, json=[gate_row])
        return httpx.Response(200, json=[])

    app.dependency_overrides[get_client] = lambda: httpx.AsyncClient(transport=httpx.MockTransport(handler))
    return sent


# 소셜 로그인 전환: 여기 사람은 학교 메일 확인을 마쳤다(전은 school_email_verified_at=None 으로 따로 본다).
SCHOOL_EMAIL_VERIFIED_AT = "2026-10-01T00:00:00+00:00"


def _gate_row(status: str = "none", department: str | None = None,
              school_email_verified_at: str | None = SCHOOL_EMAIL_VERIFIED_AT) -> dict:
    return {"student_verification": status, "department": department, "universities": {"name": "서울대학교"},
            "school_email_verified_at": school_email_verified_at}


# 졸업생 인증(졸업증명서)이 더한 새 칸. 옛 앱은 읽지 않는다 — 플래그 꺼짐 · 방법 미선택이면 아래 기본값이다.
_GRADUATE_FIELDS = {"graduate_enabled": False, "verification_method": None, "graduate": None}


def _old_app_fields(response) -> dict:
    """옛 앱이 읽는 다섯 칸. 새 칸은 기본값으로 따로 확인한다(값 · 이름이 옛 서버와 같아야 옛 앱이 안 깨진다)."""
    body = response.json()
    assert {key: body[key] for key in _GRADUATE_FIELDS} == _GRADUATE_FIELDS
    return {key: value for key, value in body.items() if key not in _GRADUATE_FIELDS}


def _calls(sent: list[httpx.Request], method: str, fragment: str) -> list[httpx.Request]:
    return [r for r in sent if r.method == method and fragment in str(r.url)]


# --- POST /student-verification 은 없앴다(학생증 제거 10-17, 설계 결정 9) ---------------------------


def test_submitting_a_student_id_is_no_longer_a_route():
    sent = _wire(_gate_row("none"))

    response = TestClient(app).post(
        "/student-verification", files={"photo": ("student-id.jpg", JPEG, "application/octet-stream")},
        data={"real_name": "홍길동"}, headers=AUTH_HEADERS,
    )

    assert response.status_code in (404, 405)
    assert "/student-verification" not in {r.path for r in app.routes if isinstance(r, APIRoute)}
    assert _calls(sent, "POST", "/storage/v1/") == []


# --- GET /me/verification-status --------------------------------------------


def _fetch_status(headers: dict = AUTH_HEADERS):
    return TestClient(app).get("/me/verification-status", headers=headers)


def test_status_verified_with_school_info():
    sent = _wire(_gate_row("verified", department="컴퓨터공학과"))

    response = _fetch_status()

    assert response.status_code == 200
    assert _old_app_fields(response) == {"status": "verified", "has_school_info": True, "reject_reason": None,
                                         "consent": "current", "school_email_verified": True}
    assert _calls(sent, "GET", "/student_verification_attempts") == []


def test_status_verified_without_school_info():
    _wire(_gate_row("verified", department=None))

    response = _fetch_status()

    assert _old_app_fields(response) == {"status": "verified", "has_school_info": False, "reject_reason": None,
                                         "consent": "current", "school_email_verified": True}


# 학과 예시는 앱 시험과 같이 쓰는 표(tests/fixtures/input_rules_cases.json)에 있다 — 앱이 통과시키고 서버가 거절하면 가입이 막힌다.
# 통과 쪽에는 알파벳 순서 3글자가 든 실제 영문 학과(Korean Studies · Defense …)가 있다(11-18 사용자 ② — 학과에는 순서 규칙이 없다).
JUNK_DEPARTMENTS = CASES["department"]["reject"]
REAL_DEPARTMENTS = CASES["department"]["accept"]


@pytest.mark.parametrize(("department", "has_school_info"), [
    (None, False),
    *[(department, False) for department in JUNK_DEPARTMENTS],
    *[(department, True) for department in REAL_DEPARTMENTS],
])
def test_status_sends_a_junk_department_back_to_school_info(department, has_school_info):
    """운영에 학과 "." 로 가입을 마친 사람이 있다(11-18 사용자 「학과만 다시 띄우기」). 학과 제출과 같은 규칙에 안 맞으면
    has_school_info=false — 지금 앱이 3c 로 보내 다시 적게 한다(앱 · DB 수정 없이)."""
    _wire(_gate_row("verified", department=department))

    assert _fetch_status().json()["has_school_info"] is has_school_info


@pytest.mark.parametrize("old_student_number", ["7", "123", "2021", "2021123", "20211234", None])
def test_status_does_not_send_an_old_student_number_back_to_school_info(old_student_number):
    """3c 가 예전에 받은 1 · 3 · 4 · 7 · 8자리 학번을 가진 사람도 학과가 맞으면 3c 로 돌아가지 않는다 —
    has_school_info 는 학과만 본다(학번은 2자리로 조인 뒤에도 다시 묻지 않는다, 할 일 #9)."""
    gate_row = {**_gate_row("verified", department="컴퓨터공학과"), "student_number": old_student_number}
    _wire(gate_row)

    assert _fetch_status().json()["has_school_info"] is True


@pytest.mark.parametrize("student_id", ["none", "pending", "verified", "rejected"])
def test_old_app_contract_five_fields_and_the_status_is_always_verified(student_id):
    """옛 앱(빌드 15 · TF 16 · vc8)은 이 응답의 다섯 칸을 읽고 status != verified 면 학생증 화면(3b)으로 보낸다
    (frontend/lib/auth/gate/model/repository/http_verification_gate_repository.dart). DB 값과 상관없이 늘 verified · 사유 없음이다."""
    sent = _wire(_gate_row(student_id), reject_reason="사진이 흐려요")

    response = _fetch_status()

    assert response.status_code == 200
    assert _old_app_fields(response) == {"status": "verified", "has_school_info": False, "reject_reason": None,
                                         "consent": "current", "school_email_verified": True}
    assert _calls(sent, "GET", "/student_verification_attempts") == []


def test_status_says_when_the_school_email_is_not_verified_yet():
    """소셜로 막 가입한 사람(학교 메일 전)도 이 응답에 닿는다 — 앱이 학교 메일 화면으로 보낸다."""
    _wire(_gate_row("none", school_email_verified_at=None))

    response = _fetch_status()

    assert response.status_code == 200
    assert response.json()["school_email_verified"] is False
    # 옛 응답을 쓰는 앱이 아직 있다 — 기존 필드는 그대로 나간다.
    assert {"status", "has_school_info", "reject_reason", "consent"} <= response.json().keys()


def test_the_gate_order_is_written_down_on_the_status_endpoint():
    """앱이 이 응답으로 다음 화면을 고른다 — 순서를 문서로 고정한다."""
    assert "정지 → 동의 → 학교 메일 → 학과와 학번" in fetch_verification_status.__doc__


def test_a_login_only_api_turns_a_withdrawn_account_away_with_401_and_the_header():
    """get_caller(로그인만) 쪽도 탈퇴 계정은 막는다 — 상태 한 번 조회로 가른다(편차 1)."""
    _wire({**_gate_row("verified", department="컴퓨터공학과"), "status": "withdrawn"})

    response = _fetch_status()

    assert response.status_code == 401
    assert response.json()["detail"] == "탈퇴한 계정이에요"
    assert response.headers["X-Account-Status"] == "withdrawn"


def test_a_login_only_api_still_answers_a_suspended_account():
    """정지는 get_caller 에서 막지 않는다(그대로) — 정지 안내 화면과 탈퇴가 이 문으로 들어온다."""
    _wire({**_gate_row("verified", department="컴퓨터공학과"), "status": "suspended"})

    assert _fetch_status().status_code == 200


def test_status_returns_401_without_authorization_header():
    sent = _wire(_gate_row("none"))

    response = _fetch_status(headers={})

    assert response.status_code == 401
    assert _calls(sent, "GET", "/rest/v1/profiles") == []


# --- POST /school-info -------------------------------------------------------


def _post_school_info(headers: dict = AUTH_HEADERS, student_number: str = "21"):
    return TestClient(app).post(
        "/school-info",
        json={"department": "컴퓨터공학과", "student_number": student_number, "academic_status": "undergraduate"},
        headers=headers,
    )


@pytest.mark.parametrize("student_id", ["none", "pending", "verified", "rejected"])
def test_school_info_saves_whatever_the_student_id_state(student_id):
    sent = _wire(_gate_row(student_id))

    response = _post_school_info()

    assert response.status_code == 200
    assert response.json() == {"ok": True}
    patch = _calls(sent, "PATCH", "/rest/v1/profiles")[0]
    assert json.loads(patch.content) == {"major": "컴퓨터공학과", "student_number": "21", "academic_status": "undergraduate"}
    assert dict(patch.url.params) == {"id": f"eq.{PROFILE_ID}"}


# 통과 · 거절 표는 PATCH /me/profile 학번 칸(tests/me/test_me_profile_update.py)과 같다 — 규칙도 me/schemas.py 하나다.
@pytest.mark.parametrize("student_number", ["21", "05"])
def test_school_info_takes_two_digits(student_number):
    sent = _wire(_gate_row("verified"))

    assert _post_school_info(student_number=student_number).status_code == 200
    assert json.loads(_calls(sent, "PATCH", "/rest/v1/profiles")[0].content)["student_number"] == student_number


@pytest.mark.parametrize("student_number", [
    # 앱 StudentNumber 시험(student_number_test.dart)의 거절 값과 같은 표(21자 값은 pydantic 목록 detail 이라 뺀다)
    "1", "2", "7", "210", "123", "1234", "ab", "2 1", "２１", "a1", "2a", "", " 21", "21\n",
    "2021", "2021123456", "21a", "이십일", "-1",
])
def test_school_info_turns_away_anything_but_two_digits(student_number):
    """앱(vc18 · TF 25)은 글자 키패드에 20자까지 보낸다 — 서버가 막고, 앱은 문자열 detail 을 입력칸 아래에 그대로 띄운다."""
    sent = _wire(_gate_row("verified"))

    response = _post_school_info(student_number=student_number)

    assert response.status_code == 422
    # 글자 · 1자리 · 3자리 이상 · 빈 값 모두 한 문자열 문구(1.0.7 할 일 #9 — 학번은 2자리)
    assert response.json()["detail"] == errors.STUDENT_NUMBER_INVALID == "숫자를 입력해 주세요"
    assert _calls(sent, "PATCH", "/rest/v1/profiles") == []


@pytest.mark.parametrize("department", JUNK_DEPARTMENTS)
def test_school_info_turns_away_a_junk_department_with_a_string_detail(department):
    """운영에 학과 "." 가 들어왔다(11-18). 문자열 detail 이라야 앱이 버튼 위에 그대로 띄운다(목록이면 "알 수 없는 오류")."""
    sent = _wire(_gate_row("verified"))

    response = TestClient(app).post(
        "/school-info", json={"department": department, "student_number": "21", "academic_status": "undergraduate"},
        headers=AUTH_HEADERS,
    )

    assert response.status_code == 422
    assert response.json()["detail"] == errors.INVALID_INPUT
    assert _calls(sent, "PATCH", "/rest/v1/profiles") == []


@pytest.mark.parametrize("department", REAL_DEPARTMENTS)
def test_school_info_takes_a_real_department(department):
    sent = _wire(_gate_row("verified"))

    response = TestClient(app).post(
        "/school-info", json={"department": f" {department} ", "student_number": "21", "academic_status": "undergraduate"},
        headers=AUTH_HEADERS,
    )

    assert response.status_code == 200
    # 앞뒤 공백은 정리해서 저장한다.
    assert json.loads(_calls(sent, "PATCH", "/rest/v1/profiles")[0].content)["major"] == department


def test_school_info_is_403_with_the_status_header_for_a_suspended_account():
    # 결정 9(B6, 10-01): 정지 계정은 학과 · 학번을 저장하지 못한다. 앱은 헤더로 정지 안내 화면을 띄운다.
    sent = _wire({**_gate_row("verified"), "status": "suspended"})

    response = _post_school_info()

    assert response.status_code == 403
    assert response.json()["detail"] == errors.ACCOUNT_SUSPENDED
    assert response.headers["X-Account-Status"] == "suspended"
    assert _calls(sent, "PATCH", "/rest/v1/profiles") == []


@pytest.mark.parametrize("student_id", ["none", "verified"])
def test_school_info_is_403_before_the_school_email(student_id):
    sent = _wire(_gate_row(student_id, school_email_verified_at=None))

    response = _post_school_info()

    assert response.status_code == 403
    assert response.json()["detail"] == errors.SCHOOL_EMAIL_REQUIRED
    assert _calls(sent, "PATCH", "/rest/v1/profiles") == []


def test_school_info_answers_a_suspended_account_before_the_school_email():
    _wire({**_gate_row("verified", school_email_verified_at=None), "status": "suspended"})

    assert _post_school_info().headers["X-Account-Status"] == "suspended"


def test_a_suspended_account_can_still_read_its_verification_status():
    # 결정 9: 인증 상태 조회는 열어 둔다 — 정지 안내 화면까지 가는 길이다.
    _wire({**_gate_row("verified", department="컴퓨터공학과"), "status": "suspended"})

    response = _fetch_status()

    assert response.status_code == 200
    assert response.json()["status"] == "verified"


# ---- 신분(1.0.7 1-1, 사용자 결정 11-24 「대학생 · 대학원생 · 졸업생」) ----


@pytest.mark.parametrize("status", ["undergraduate", "graduate_student", "alumni"])
def test_school_info_saves_the_chosen_academic_status(status):
    sent = _wire(_gate_row("verified"))

    response = TestClient(app).post(
        "/school-info",
        json={"department": "컴퓨터공학과", "student_number": "21", "academic_status": status},
        headers=AUTH_HEADERS,
    )

    assert response.status_code == 200
    patch = json.loads(_calls(sent, "PATCH", "/rest/v1/profiles")[0].content)
    assert patch == {"major": "컴퓨터공학과", "student_number": "21", "academic_status": status}


def test_school_info_without_academic_status_is_422_before_saving():
    """신분은 필수다 — 지금 스토어 앱(1.0.7 · 1.0.8)의 3c 는 늘 싣는다. 칸을 빼던 1.0.6 길은 지웠다."""
    sent = _wire(_gate_row("verified"))

    response = TestClient(app).post(
        "/school-info", json={"department": "컴퓨터공학과", "student_number": "21"}, headers=AUTH_HEADERS,
    )

    assert response.status_code == 422
    assert _calls(sent, "PATCH", "/rest/v1/profiles") == []


@pytest.mark.parametrize("status", ["professor", "", "Alumni", None])
def test_school_info_turns_away_an_unknown_academic_status(status):
    sent = _wire(_gate_row("verified"))

    response = TestClient(app).post(
        "/school-info",
        json={"department": "컴퓨터공학과", "student_number": "21", "academic_status": status},
        headers=AUTH_HEADERS,
    )

    assert response.status_code == 422
    assert _calls(sent, "PATCH", "/rest/v1/profiles") == []

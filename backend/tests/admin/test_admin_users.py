"""관리자 사용자 목록 · 학교 메일 찾기 · 상세 · 메모(설계 10-18 §8-3, 계획서 2026-10-18-admin-users-billing Task 2)."""
import logging

import pytest

from admin_world import ADMIN, STRANGER, bearer, user_profile
from app.core import errors
from app.signup_policy import bytea_literal, hash_email

U1 = "11111111-0000-0000-0000-000000000001"
U2 = "11111111-0000-0000-0000-000000000002"
ADMIN_HEADERS = bearer(sub=ADMIN, aal="aal2")
EMAIL = "alice.test@campus.ac.kr"
HMAC_LITERAL = bytea_literal(hash_email("identity-key-test", EMAIL))
ROUTES = [
    ("get", "/admin/users", None),
    ("get", "/admin/users/totals", None),
    ("post", "/admin/users/search", {"school_email": EMAIL}),
    ("get", f"/admin/users/{U1}", None),
    ("post", f"/admin/users/{U1}/notes", {"text": "메모"}),
]


def _two_users(world) -> None:
    world.user_profiles[U1] = user_profile(U1, "닉네임A", created_at="2026-09-30T00:00:00+00:00")
    world.user_profiles[U2] = user_profile(U2, "닉네임B", status="suspended", university=None, created_at="2026-10-10T00:00:00+00:00",
                                           gender="female", acquisition_channel="instagram")


def _detail_world(world) -> None:
    world.user_profiles[U1] = user_profile(U1, "닉네임A", avatar=f"{U1}/a.png", acquisition_channel="other",
                                           acquisition_note="학교 게시판")
    world.report_targets += [U1, U1]
    world.contact_blocks[U1] = 14
    world.balances[U1] = 120
    world.ledger[U1] = [
        {"id": "l1", "created_at": "2026-10-18T10:02:00+00:00", "amount": 40, "reason": "free_task"},
        {"id": "l2", "created_at": "2026-10-17T21:30:00+00:00", "amount": -30, "reason": "extra_card"},
    ]
    world.purchases = [{
        "id": "p1", "profile_id": U1, "store": "play_store", "product_id": "heart_100", "status": "granted", "is_test": False,
        "heart_amount": 100, "bonus_hearts": 50, "clawed_back_hearts": None, "purchased_at": "2026-10-10T09:20:00+00:00",
        "store_order_id": "GPA.1234-5678-9012-34567", "token_hash": "ab" * 32,
    }]
    world.action_rows = [{
        "id": "a1", "created_at": "2026-10-12T00:00:00+00:00", "admin_user_id": ADMIN, "action": "profile_note",
        "target_type": "profile", "target_id": U1, "reason": "결제 문의, 영수증 확인함",
    }, {
        "id": "a2", "created_at": "2026-10-13T00:00:00+00:00", "admin_user_id": ADMIN, "action": "profile_suspend",
        "target_type": "profile", "target_id": U1, "reason": "정지 기록은 메모가 아니다",
    }]
    world.auth_users[U1] = {"id": U1, "email": "secret@gmail.com", "identities": [
        {"provider": "kakao", "identity_data": {"sub": "123456789"}}]}


# 관문 ---------------------------------------------------------------------------

@pytest.mark.parametrize(("method", "url", "body"), ROUTES)
@pytest.mark.parametrize(("who", "headers", "status", "detail"), [
    ("로그인 안 함", {}, 401, None),
    ("2단계 전", bearer(sub=ADMIN, aal="aal1"), 403, "mfa_required"),
    ("관리자 아님", bearer(sub=STRANGER, aal="aal2"), 403, "not_admin"),
])
def test_every_user_route_is_behind_the_admin_gate(client, world, method, url, body, who, headers, status, detail):
    _two_users(world)
    if who == "관리자 아님":
        world.caller = STRANGER

    response = getattr(client, method)(url, headers=headers, **({"json": body} if body else {}))

    assert response.status_code == status
    if detail:
        assert response.json()["detail"] == detail
    assert world.calls("GET", "/rest/v1/profiles") == [] and world.actions == []


# 목록 ---------------------------------------------------------------------------

def test_list_is_newest_first_with_report_counts_in_one_query(client, world):
    _two_users(world)
    world.report_targets += [U1, U1, U2]

    response = client.get("/admin/users", headers=ADMIN_HEADERS)

    assert response.status_code == 200
    assert response.json() == {"items": [
        {"id": U2, "nickname": "닉네임B", "university": None, "status": "suspended",
         "created_at": "2026-10-10T00:00:00+00:00", "report_count": 1, "gender": "female", "acquisition_channel": "instagram"},
        {"id": U1, "nickname": "닉네임A", "university": "테스트대학교", "status": "active",
         "created_at": "2026-09-30T00:00:00+00:00", "report_count": 2, "gender": "male", "acquisition_channel": None},
    ], "total": 2, "page": 1, "size": 20}
    [listing] = world.calls("GET", "/rest/v1/profiles")
    assert (listing.url.params["order"], listing.url.params["offset"], listing.url.params["limit"]) == ("created_at.desc,id.desc", "0", "20")
    assert listing.headers["prefer"] == "count=exact"  # 한 쪽과 전체 건수를 한 번에
    assert len(world.calls("GET", "/rest/v1/reports")) == 1  # 줄마다 따로 세지 않는다


def _many_users(world, n: int) -> list[str]:
    ids = [f"11111111-0000-0000-0000-{i:012d}" for i in range(1, n + 1)]
    for i, uid in enumerate(ids):
        world.user_profiles[uid] = user_profile(uid, f"사람{i}", created_at=f"2026-10-{1 + i // 24:02d}T{i % 24:02d}:00:00+00:00")
    return ids


def test_every_user_is_reachable_page_by_page(client, world):
    ids = _many_users(world, 45)  # 기본 20줄씩 — 3쪽
    newest_first = list(reversed(ids))

    pages = [client.get("/admin/users", params={"page": p}, headers=ADMIN_HEADERS).json() for p in (1, 2, 3)]

    assert [len(p["items"]) for p in pages] == [20, 20, 5]
    assert [u["id"] for p in pages for u in p["items"]] == newest_first
    assert {(p["total"], p["page"]) for p in pages} == {(45, 1), (45, 2), (45, 3)}
    assert world.calls("GET", "/rest/v1/profiles")[-1].url.params["offset"] == "40"


def test_a_page_past_the_end_is_empty_but_keeps_the_total(client, world):
    _many_users(world, 3)

    body = client.get("/admin/users", params={"page": 9, "size": 2}, headers=ADMIN_HEADERS).json()

    assert body == {"items": [], "total": 3, "page": 9, "size": 2}


def test_the_total_counts_only_rows_matching_the_search(client, world):
    _two_users(world)

    body = client.get("/admin/users", params={"q": "닉네임B", "size": 1}, headers=ADMIN_HEADERS).json()

    assert ([u["id"] for u in body["items"]], body["total"]) == ([U2], 1)


@pytest.mark.parametrize("query", ["page=0", "size=0", "size=101", "limit=0", "page=x"])
def test_list_paging_is_bounded(client, world, query):
    response = client.get(f"/admin/users?{query}", headers=ADMIN_HEADERS)

    assert response.status_code == (200 if query == "limit=0" else 422)  # 옛 limit 은 이제 모르는 칸이라 무시된다
    if response.status_code == 422:
        assert world.calls("GET", "/rest/v1/profiles") == []


def test_nickname_search_escapes_like_wildcards(client, world):
    _two_users(world)

    client.get("/admin/users", params={"q": "50%_"}, headers=ADMIN_HEADERS)

    assert world.calls("GET", "/rest/v1/profiles")[0].url.params["nickname"] == "ilike.*50\\%\\_*"


def test_search_by_profile_id_and_admins_never_appear(client, world):
    _two_users(world)
    world.user_profiles[ADMIN] = user_profile(ADMIN, "관리자")

    by_id = client.get("/admin/users", params={"q": U2}, headers=ADMIN_HEADERS).json()["items"]
    by_admin_id = client.get("/admin/users", params={"q": ADMIN}, headers=ADMIN_HEADERS).json()["items"]
    everyone = client.get("/admin/users", headers=ADMIN_HEADERS).json()["items"]

    assert [u["id"] for u in by_id] == [U2]
    assert by_admin_id == []
    assert client.get("/admin/users", params={"q": ADMIN}, headers=ADMIN_HEADERS).json()["total"] == 0
    assert ADMIN not in [u["id"] for u in everyone]
    # 관리자 제외는 PostgREST 필터로 한다 — 쪽 나누기와 limit 이 관리자 때문에 어긋나지 않게.
    assert world.calls("GET", "/rest/v1/profiles")[-1].url.params["id"] == f"not.in.({ADMIN})"


# 정렬(머리 칸 누르기, 사용자 요청 11-22) · 학교로 찾기 ------------------------------------

U3 = "11111111-0000-0000-0000-000000000003"


def _three_schools(world) -> None:
    _two_users(world)  # U1 테스트대학교 · U2 학교 없음(인증 전)
    world.user_profiles[U3] = user_profile(U3, "닉네임C", university="가나대학교", created_at="2026-10-20T00:00:00+00:00")


@pytest.mark.parametrize(("sort", "direction", "order"), [
    ("created_at", "asc", "created_at.asc,id.asc"),
    ("nickname", "asc", "nickname.asc.nullslast,id.asc"),
    ("id", "desc", "id.desc"),
    ("university", "desc", "universities(name).desc.nullslast,id.desc"),
    ("status", "asc", "status.asc,id.asc"),
    ("gender", "desc", "gender.desc.nullslast,id.desc"),
    ("acquisition_channel", "asc", "acquisition_channel.asc.nullslast,id.asc"),
])
def test_sort_and_dir_become_one_postgrest_order_ending_in_id(client, world, sort, direction, order):
    _two_users(world)

    response = client.get("/admin/users", params={"sort": sort, "dir": direction}, headers=ADMIN_HEADERS)

    assert response.status_code == 200
    [listing] = world.calls("GET", "/rest/v1/profiles")
    assert listing.url.params["order"] == order


def test_sort_by_school_name_keeps_people_without_a_school_last_both_ways(client, world):
    _three_schools(world)

    def ids(direction: str) -> list[str]:
        body = client.get("/admin/users", params={"sort": "university", "dir": direction}, headers=ADMIN_HEADERS).json()
        return [u["id"] for u in body["items"]]

    assert ids("asc") == [U3, U1, U2]
    assert ids("desc") == [U1, U3, U2]


@pytest.mark.parametrize("query", [
    "sort=report_count",  # 받은 신고는 다른 표에서 세는 값이라 서버 정렬이 안 된다
    "sort=password", "sort=nickname.asc,id", "sort=universities(name)", "dir=up", "dir=ASC",
])
def test_sort_outside_the_allowlist_is_422_without_touching_the_db(client, world, query):
    response = client.get(f"/admin/users?{query}", headers=ADMIN_HEADERS)

    assert response.status_code == 422
    assert world.calls("GET", "/rest/v1/profiles") == []


def test_school_filter_is_a_partial_name_match_and_the_total_follows_it(client, world):
    _three_schools(world)

    body = client.get("/admin/users", params={"school": " 가나 ", "size": 1}, headers=ADMIN_HEADERS).json()

    assert ([u["id"] for u in body["items"]], body["total"]) == ([U3], 1)
    [listing] = world.calls("GET", "/rest/v1/profiles")
    # 학교가 없는 사람까지 빼려면 inner 임베드여야 한다(그냥 임베드면 학교 칸만 null 이 되고 사람은 남는다)
    assert "universities!inner(name)" in listing.url.params["select"]
    assert listing.url.params["universities.name"] == "ilike.*가나*"


def test_school_filter_works_with_sort_and_paging(client, world):
    _three_schools(world)
    world.user_profiles[U2]["universities"] = {"name": "가나대학교 세종캠퍼스"}

    body = client.get("/admin/users", params={"school": "가나", "sort": "nickname", "dir": "desc", "page": 2, "size": 1},
                      headers=ADMIN_HEADERS).json()

    assert ([u["id"] for u in body["items"]], body["total"], body["page"]) == ([U2], 2, 2)


def test_school_filter_escapes_like_wildcards(client, world):
    _three_schools(world)

    client.get("/admin/users", params={"school": "50%_\\"}, headers=ADMIN_HEADERS)

    assert world.calls("GET", "/rest/v1/profiles")[0].url.params["universities.name"] == "ilike.*50\\%\\_\\\\*"


def test_blank_school_is_no_filter(client, world):
    _three_schools(world)

    body = client.get("/admin/users", params={"school": "   "}, headers=ADMIN_HEADERS).json()

    assert body["total"] == 3
    params = world.calls("GET", "/rest/v1/profiles")[0].url.params
    assert "universities.name" not in params and "!inner" not in params["select"]


def test_school_filter_is_bounded(client, world):
    response = client.get("/admin/users", params={"school": "가" * 41}, headers=ADMIN_HEADERS)

    assert response.status_code == 422
    assert world.calls("GET", "/rest/v1/profiles") == []


def test_school_search_text_never_reaches_the_logs_or_the_action_log(client, world, caplog):
    _three_schools(world)
    caplog.set_level(logging.DEBUG)

    client.get("/admin/users", params={"school": "가나비밀"}, headers=ADMIN_HEADERS)

    assert "가나비밀" not in caplog.text
    assert world.actions == []


# 합계(성별 · 들어온 경로) ------------------------------------------------------------

def test_totals_count_withdrawn_apart_from_gender_but_keep_them_in_channel(client, world):
    # 관리자는 빼고, 탈퇴한 사람은 성별 칸에서 빼 따로 센다(사용자 요청 2026-12-01). 가입 중 · 정지는 성별 칸에 남는다.
    # 들어온 경로는 탈퇴도 센다 — 남 + 여 + 미입력 + 탈퇴 = 경로 합계. 고르기 전(null)은 none.
    world.user_profiles[U1] = user_profile(U1, "닉네임A", acquisition_channel="everytime")
    world.user_profiles[U2] = user_profile(U2, "닉네임B", status="suspended", gender="female")
    world.user_profiles["u3"] = user_profile("u3", None, status="pending", gender=None, acquisition_channel="other",
                                             acquisition_note="메모")
    world.user_profiles["u4"] = user_profile("u4", "탈퇴자", status="withdrawn", gender="female", acquisition_channel="friend")
    world.user_profiles[ADMIN] = user_profile(ADMIN, "관리자", acquisition_channel="instagram")

    response = client.get("/admin/users/totals", headers=ADMIN_HEADERS)

    assert response.status_code == 200
    assert response.json() == {
        "gender": {"male": 1, "female": 1, "none": 1},
        "withdrawn": 1,
        "acquisition_channel": {"everytime": 1, "instagram": 0, "friend": 1, "community": 0, "other": 1, "none": 1},
    }
    counts = world.calls("GET", "/rest/v1/profiles")
    assert len(counts) == 10  # 칸 값마다 한 번(null 포함) + 탈퇴 한 번 — 줄을 내려받아 세지 않는다(PostgREST 1000줄 상한)
    for request in counts:
        assert request.headers["prefer"] == "count=exact" and request.url.params["limit"] == "1"
        assert request.url.params["id"] == f"not.in.({ADMIN})"
    statuses = sorted((("gender" in r.url.params, "acquisition_channel" in r.url.params, r.url.params.get("status"))
                       for r in counts), key=str)
    assert statuses == sorted([(True, False, "neq.withdrawn")] * 3 + [(False, False, "eq.withdrawn")]
                              + [(False, True, None)] * 6, key=str)
    # 개수만 — 닉네임 · 프로필 id · 메모는 싣지 않는다
    for secret in ("닉네임A", "탈퇴자", "메모", U1, "u3"):
        assert secret not in response.text


E2E_UNI = "22222222-0000-0000-0000-0000000000e2"
E2E_UNI_2 = "22222222-0000-0000-0000-0000000000e3"
REAL_UNI = "22222222-0000-0000-0000-000000000001"


def _school_world(world) -> None:
    """시험 학교(region_group 'e2e') 둘 · 진짜 학교 하나. 학교 없는 가입 중 한 명."""
    world.universities = {E2E_UNI: "e2e", E2E_UNI_2: "e2e", REAL_UNI: "seoul"}
    world.user_profiles[U1] = user_profile(U1, "닉네임A", university_id=REAL_UNI, acquisition_channel="everytime")
    world.user_profiles[U2] = user_profile(U2, "시험A", university_id=E2E_UNI, gender="female", acquisition_channel="instagram")
    world.user_profiles["u3"] = user_profile("u3", "시험B", university_id=E2E_UNI_2, status="pending", acquisition_channel="friend")
    world.user_profiles["u4"] = user_profile("u4", None, status="pending", university=None, university_id=None, gender=None)
    world.user_profiles[ADMIN] = user_profile(ADMIN, "관리자", university_id=REAL_UNI, acquisition_channel="community")


def test_totals_leave_out_people_at_a_test_school(client, world):
    # 테스트대학(region_group 'e2e') 사람은 합계에서 빠진다 — 가입 중이어도.
    _school_world(world)

    response = client.get("/admin/users/totals", headers=ADMIN_HEADERS)

    assert response.status_code == 200
    assert response.json() == {
        "gender": {"male": 1, "female": 0, "none": 1},
        "withdrawn": 0,
        "acquisition_channel": {"everytime": 1, "instagram": 0, "friend": 0, "community": 0, "other": 0, "none": 1},
    }


def test_totals_leave_admins_and_test_schools_out_of_withdrawn_too(client, world):
    # 탈퇴 수도 같은 기준 — 시험 학교에서 탈퇴한 사람 · 관리자는 세지 않는다. 학교 인증 전에 탈퇴한 사람은 센다.
    _school_world(world)
    world.user_profiles["u5"] = user_profile("u5", "탈퇴A", university_id=REAL_UNI, status="withdrawn")
    world.user_profiles["u6"] = user_profile("u6", "탈퇴B", university_id=E2E_UNI, status="withdrawn")
    world.user_profiles["u7"] = user_profile("u7", None, university=None, university_id=None, status="withdrawn", gender=None)
    world.user_profiles[ADMIN]["status"] = "withdrawn"

    response = client.get("/admin/users/totals", headers=ADMIN_HEADERS)

    assert response.json()["withdrawn"] == 2
    assert response.json()["gender"] == {"male": 1, "female": 0, "none": 1}
    [withdrawn] = [r for r in world.calls("GET", "/rest/v1/profiles") if r.url.params.get("status") == "eq.withdrawn"]
    assert withdrawn.url.params["id"] == f"not.in.({ADMIN})"
    assert withdrawn.url.params["or"] == f"(university_id.is.null,university_id.not.in.({E2E_UNI},{E2E_UNI_2}))"


def test_totals_keep_a_signing_up_person_without_a_school(client, world):
    # 학교 메일 인증 전(university_id null)인 가입 중 사람은 시험 학교가 아니다 — 학교 표를 inner 로 끼우면 같이 빠진다.
    _school_world(world)
    del world.user_profiles[U1]

    response = client.get("/admin/users/totals", headers=ADMIN_HEADERS)

    assert response.json()["gender"] == {"male": 0, "female": 0, "none": 1}
    assert response.json()["acquisition_channel"]["none"] == 1


def test_totals_send_the_school_filter_and_the_admin_filter_on_every_count(client, world):
    _school_world(world)

    client.get("/admin/users/totals", headers=ADMIN_HEADERS)

    counts = world.calls("GET", "/rest/v1/profiles")
    assert len(counts) == 10
    for request in counts:
        assert request.url.params["id"] == f"not.in.({ADMIN})"
        assert request.url.params["or"] == f"(university_id.is.null,university_id.not.in.({E2E_UNI},{E2E_UNI_2}))"
    [schools] = world.calls("GET", "/rest/v1/universities")
    assert schools.url.params["region_group"] == "eq.e2e"


def test_totals_without_any_test_school_send_no_school_filter(client, world):
    # 시험 학교가 하나도 없으면 빈 not.in.() 을 보내지 않는다(PostgREST 가 문법 오류로 거절한다).
    world.universities = {REAL_UNI: "seoul"}
    world.user_profiles[U1] = user_profile(U1, "닉네임A", university_id=REAL_UNI)

    response = client.get("/admin/users/totals", headers=ADMIN_HEADERS)

    assert response.json()["gender"] == {"male": 1, "female": 0, "none": 0}
    assert all("or" not in request.url.params for request in world.calls("GET", "/rest/v1/profiles"))


# 학교 메일 찾기 ------------------------------------------------------------------

def test_search_by_school_email_finds_by_hmac_only(client, world):
    _two_users(world)
    world.claims = [{"profile_id": U1, "school_email_hmac": HMAC_LITERAL, "key_version": 1}]

    response = client.post("/admin/users/search", json={"school_email": f"  {EMAIL.upper()}  "}, headers=ADMIN_HEADERS)

    assert [u["id"] for u in response.json()["items"]] == [U1]
    claim_query = world.calls("GET", "/rest/v1/school_email_claims")[0]
    assert claim_query.url.params["school_email_hmac"] == f"eq.{HMAC_LITERAL}"  # 대문자 · 공백도 hash_email 규칙 그대로
    assert "alice" not in str(claim_query.url).lower()


def test_search_by_school_email_not_found_is_an_empty_list(client, world):
    _two_users(world)

    response = client.post("/admin/users/search", json={"school_email": "nobody@campus.ac.kr"}, headers=ADMIN_HEADERS)

    assert response.status_code == 200 and response.json() == {"items": []}


def test_search_by_school_email_hides_an_admin_profile(client, world):
    world.user_profiles[ADMIN] = user_profile(ADMIN, "관리자")
    world.claims = [{"profile_id": ADMIN, "school_email_hmac": HMAC_LITERAL, "key_version": 1}]

    response = client.post("/admin/users/search", json={"school_email": EMAIL}, headers=ADMIN_HEADERS)

    assert response.json() == {"items": []}


def test_school_email_never_reaches_response_logs_or_actions(client, world, caplog):
    caplog.set_level(logging.DEBUG)
    _two_users(world)
    world.claims = [{"profile_id": U1, "school_email_hmac": HMAC_LITERAL, "key_version": 1}]
    responses = [
        client.post("/admin/users/search", json={"school_email": EMAIL}, headers=ADMIN_HEADERS),  # 찾음
        client.post("/admin/users/search", json={"school_email": "other.test@campus.ac.kr"}, headers=ADMIN_HEADERS),  # 없음
        client.post("/admin/users/search", json={"school_email": "alice.test"}, headers=ADMIN_HEADERS),  # 모양이 틀림
    ]
    world.table_status["/rest/v1/school_email_claims"] = 500
    responses.append(client.post("/admin/users/search", json={"school_email": EMAIL}, headers=ADMIN_HEADERS))  # 저장소 실패

    assert [r.status_code for r in responses] == [200, 200, 422, 500]
    assert responses[2].json()["detail"] == errors.INVALID_INPUT  # 입력을 되돌리지 않는다(FastAPI 기본 422 는 input 을 싣는다)
    for needle in ("alice.test", "other.test"):
        assert not any(needle in r.text for r in responses)
        assert needle not in caplog.text
        assert not any(needle.encode() in r.content or needle in str(r.url) for r in world.requests)
    assert world.actions == []  # 검색은 기록하지 않는다(pen "검색어는 기록되지 않아요")


@pytest.mark.parametrize("email", ["", "no-at-sign", "a@b", "two@@x.kr", "sp ace@x.kr", "a@" + "b" * 250 + ".kr"])
def test_search_rejects_malformed_input_without_touching_the_db(client, world, email):
    response = client.post("/admin/users/search", json={"school_email": email}, headers=ADMIN_HEADERS)

    assert response.status_code == 422
    if email:
        assert email not in response.text
    assert world.calls("GET", "/rest/v1/school_email_claims") == []


# 상세 ---------------------------------------------------------------------------

def test_detail_has_everything_the_screen_needs(client, world):
    _detail_world(world)

    response = client.get(f"/admin/users/{U1}", headers=ADMIN_HEADERS)

    assert response.status_code == 200
    body = response.json()
    assert body == {
        "id": U1, "nickname": "닉네임A", "university": "테스트대학교", "status": "active",
        "created_at": "2026-09-30T00:00:00+00:00", "report_count": 2,
        "gender": "male", "acquisition_channel": "other", "acquisition_note": "학교 게시판",
        "last_active_at": "2026-10-18T00:00:00+00:00", "auto_hidden_at": None,
        "avatar_url": f"https://x.supabase.co/storage/v1/object/public/avatars/{U1}/a.png",
        "school_email_verified": True, "login_providers": ["kakao"], "heart_balance": 120, "contact_block_count": 14,
        "hearts": [
            {"id": "l1", "created_at": "2026-10-18T10:02:00+00:00", "amount": 40, "reason": "free_task", "balance_after": 120},
            {"id": "l2", "created_at": "2026-10-17T21:30:00+00:00", "amount": -30, "reason": "extra_card", "balance_after": 80},
        ],
        "purchases": [{
            "id": "p1", "store": "play_store", "product_id": "heart_100", "status": "granted", "is_test": False,
            "granted_hearts": 150, "bonus_hearts": 50, "clawed_back_hearts": None, "purchased_at": "2026-10-10T09:20:00+00:00",
        }],
        "notes": [{"id": "a1", "created_at": "2026-10-12T00:00:00+00:00", "admin_user_id": ADMIN, "text": "결제 문의, 영수증 확인함"}],
    }
    # 로그인 메일 · 카카오 회원번호 · 주문 번호 · 토큰 해시는 어디에도 없다.
    for secret in ("secret@gmail.com", "123456789", "GPA.1234", "abab"):
        assert secret not in response.text


def test_detail_survives_an_auth_admin_failure(client, world):
    _detail_world(world)
    world.auth_user_status = 500

    response = client.get(f"/admin/users/{U1}", headers=ADMIN_HEADERS)

    assert response.status_code == 200 and response.json()["login_providers"] is None


def test_detail_of_an_unverified_user_without_a_school_or_ledger(client, world):
    world.user_profiles[U2] = user_profile(U2, None, status="pending", university=None, school_email_verified_at=None)

    body = client.get(f"/admin/users/{U2}", headers=ADMIN_HEADERS).json()

    assert body["university"] is None and body["school_email_verified"] is False
    assert body["heart_balance"] == 0 and body["hearts"] == [] and body["purchases"] == [] and body["notes"] == []


def test_detail_of_a_withdrawn_user_still_opens(client, world):
    world.user_profiles[U2] = user_profile(U2, "탈퇴자", status="withdrawn")

    assert client.get(f"/admin/users/{U2}", headers=ADMIN_HEADERS).json()["status"] == "withdrawn"


def test_detail_of_an_admin_or_a_missing_user_is_404(client, world):
    world.user_profiles[ADMIN] = user_profile(ADMIN, "관리자")

    assert client.get(f"/admin/users/{ADMIN}", headers=ADMIN_HEADERS).status_code == 404
    assert client.get(f"/admin/users/{U2}", headers=ADMIN_HEADERS).status_code == 404


# 메모 ---------------------------------------------------------------------------

def test_note_is_one_action_row_and_nothing_else(client, world):
    _two_users(world)

    response = client.post(f"/admin/users/{U1}/notes", json={"text": "  결제 문의 접수  "},
                           headers={**ADMIN_HEADERS, "X-Forwarded-For": "203.0.113.7"})

    assert response.status_code == 200 and response.json() == {"saved": True}
    assert world.actions == [{
        "admin_user_id": ADMIN, "action": "profile_note", "target_type": "profile", "target_id": U1,
        "before": None, "after": None, "reason": "결제 문의 접수", "ip": "203.0.113.7",
    }]
    assert [r for r in world.requests if r.method in ("PATCH", "DELETE")] == []


@pytest.mark.parametrize("text", ["", "   ", "가" * 501])
def test_note_text_is_one_to_five_hundred_characters(client, world, text):
    _two_users(world)

    assert client.post(f"/admin/users/{U1}/notes", json={"text": text}, headers=ADMIN_HEADERS).status_code == 422
    assert world.actions == []


def test_note_accepts_exactly_five_hundred_characters(client, world):
    _two_users(world)

    assert client.post(f"/admin/users/{U1}/notes", json={"text": "가" * 500}, headers=ADMIN_HEADERS).status_code == 200


def test_note_on_an_admin_or_a_missing_user_is_404_and_unrecorded(client, world):
    world.user_profiles[ADMIN] = user_profile(ADMIN, "관리자")

    assert client.post(f"/admin/users/{ADMIN}/notes", json={"text": "x"}, headers=ADMIN_HEADERS).status_code == 404
    assert client.post(f"/admin/users/{U2}/notes", json={"text": "x"}, headers=ADMIN_HEADERS).status_code == 404
    assert world.actions == []


def test_note_on_a_withdrawn_user_is_saved(client, world):
    world.user_profiles[U2] = user_profile(U2, "탈퇴자", status="withdrawn")

    assert client.post(f"/admin/users/{U2}/notes", json={"text": "탈퇴 문의 응대"}, headers=ADMIN_HEADERS).status_code == 200
    assert len(world.actions) == 1


@pytest.mark.parametrize(("status", "code", "expected"), [(422, "23514", 422), (500, None, 500)])
def test_note_surfaces_a_failed_record_insert(client, world, status, code, expected):
    _two_users(world)
    world.action_insert_status, world.action_insert_code = status, code

    assert client.post(f"/admin/users/{U1}/notes", json={"text": "x"}, headers=ADMIN_HEADERS).status_code == expected

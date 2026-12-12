"""15c 자기소개 · 15-6 닉네임 · 키 저장 PATCH /me/profile(계획서 2-5)."""
import json
import logging
from datetime import datetime, timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock

import httpx
import pytest

import app.profile_onboarding.router as onboarding_router
from tests.me.test_me_profile import AUTH_HEADERS, PROFILE_ID, _wire, overrides  # noqa: F401 — autouse 픽스처
from app.core.deps import get_now
from app.core.time import SEOUL
from app.main import app

NOW = datetime(2026, 9, 28, 14, 0, tzinfo=SEOUL)
CURRENT = {"nickname": "하늘", "nickname_changed_at": "2026-08-01T00:00:00+09:00"}  # 58일 전 — 바꿀 수 있다
LOCKED = {"nickname": "하늘", "nickname_changed_at": "2026-09-20T00:00:00+09:00"}   # 8일 전 — 잠김


def _patch(
    body: dict, current: dict = CURRENT, seen: list | None = None,
    conflict: bool = False, patch_error_code: str | None = None, embed_error: Exception | None = None,
) -> httpx.Response:
    """profiles GET(select=nickname,nickname_changed_at) → [current], profiles PATCH → 204(conflict 면 409 23505),
    profile_vectors POST → 201. seen 에 가드 뒤 요청을 쌓는다."""
    seen = [] if seen is None else seen

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        path, params = request.url.path, request.url.params
        # 같은 profiles 를 닉네임 조회와 벡터 재료 조회가 둘 다 읽는다 — select 키로 가른다.
        if request.method == "GET" and path.endswith("/profiles"):
            if params.get("select") == "nickname,nickname_changed_at":
                return httpx.Response(200, json=[current])
            return httpx.Response(200, json=[{"bio": "새 소개"}])
        if request.method == "GET" and path.endswith("/survey_answers"):
            return httpx.Response(200, json=[])
        if request.method == "PATCH" and path.endswith("/profiles"):
            if conflict:
                return httpx.Response(409, json={"code": "23505", "message": "duplicate key"})
            if patch_error_code:
                return httpx.Response(400, json={"code": patch_error_code, "message": "check"})
            return httpx.Response(204)
        if request.method == "POST" and path.endswith("/profile_vectors"):
            return httpx.Response(201)
        return httpx.Response(404, json={"message": f"unexpected {request.method} {request.url}"})

    openai_client = AsyncMock()
    openai_client.embeddings.create.return_value = SimpleNamespace(
        data=[SimpleNamespace(embedding=[0.1] * 512), SimpleNamespace(embedding=[0.2] * 512)]
    )
    openai_client.embeddings.create.side_effect = embed_error
    app.dependency_overrides[onboarding_router.get_openai] = lambda: openai_client
    app.dependency_overrides[get_now] = lambda: NOW
    return _wire(handler).patch("/me/profile", headers=AUTH_HEADERS, json=body)


def _profile_patches(seen):
    return [json.loads(r.content) for r in seen if r.method == "PATCH" and r.url.path.endswith("/profiles")]


def _vector_saves(seen):
    return [r for r in seen if r.method == "POST" and r.url.path.endswith("/profile_vectors")]


def test_bio_is_trimmed_saved_and_refreshes_the_vectors():
    seen = []
    response = _patch({"bio": "  새 소개  "}, seen=seen)

    assert response.status_code == 200
    assert response.json() == {"ok": True}
    assert _profile_patches(seen) == [{"bio": "새 소개"}]
    assert len(_vector_saves(seen)) == 1


def test_an_openai_timeout_does_not_undo_the_bio_save():
    """임베딩이 시간 안에 안 와도 저장은 남고 응답은 200 이다 — 벡터는 다음 저장이 메운다."""
    seen = []
    response = _patch({"bio": "새 소개"}, seen=seen, embed_error=TimeoutError("slow"))

    assert response.status_code == 200
    assert response.json() == {"ok": True}
    assert _profile_patches(seen) == [{"bio": "새 소개"}]
    assert _vector_saves(seen) == []


def test_blank_bio_is_422_and_writes_nothing():
    seen = []
    assert _patch({"bio": "   "}, seen=seen).status_code == 422
    assert _profile_patches(seen) == []


def test_bio_over_a_thousand_characters_is_422_and_writes_nothing():
    # 자유 글 상한(2026-10-12 보안 점검 #11) — 온보딩 /bio 와 같은 1000자.
    seen = []
    assert _patch({"bio": "가" * 1001}, seen=seen).status_code == 422
    assert _profile_patches(seen) == []


def test_bio_of_a_thousand_characters_is_saved():
    seen = []
    assert _patch({"bio": "가" * 1000}, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"bio": "가" * 1000}]


def test_bio_line_endings_are_saved_as_newlines():
    seen = []
    assert _patch({"bio": "주말엔\r\n산책해요"}, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"bio": "주말엔\n산책해요"}]


def test_bio_with_forty_one_lines_is_422_and_writes_nothing():
    # 앱은 8줄로 막는다. 서버는 옛 앱 · 직접 호출 방어용으로 40줄까지 받는다(1000자 ÷ 25).
    seen = []
    assert _patch({"bio": "\n".join(["가"] * 41)}, seen=seen).status_code == 422
    assert _profile_patches(seen) == []


def test_an_empty_body_is_422():
    # 고칠 칸이 없는 요청은 앱 버그다 — 아무것도 안 쓰고 200 을 주면 숨는다.
    assert _patch({}).status_code == 422


@pytest.mark.parametrize("body", [{"nickname": None}, {"height_cm": None}, {"bio": None}])
def test_null_nickname_height_or_bio_is_422(body):
    # 앱은 null 을 보내지 않는다. 보내면 온보딩 완료 check 가 막아 뜻 모를 오류가 되니 앞에서 막는다(편차 S5 — 보낸 칸 전부).
    seen = []
    assert _patch(body, seen=seen).status_code == 422
    assert _profile_patches(seen) == []


def test_status_is_never_touched():
    seen = []
    _patch({"bio": "새 소개"}, seen=seen)
    assert _profile_patches(seen)
    assert all("status" not in body for body in _profile_patches(seen))


def test_new_nickname_saves_and_starts_the_thirty_days():
    seen = []
    assert _patch({"nickname": "바다"}, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"nickname": "바다", "nickname_changed_at": "now()"}]
    # 닉네임은 문장 재료가 아니다.
    assert _vector_saves(seen) == []


def test_same_nickname_does_not_restart_the_thirty_days():
    seen = []
    # 15-6 은 키만 고쳐도 닉네임을 같이 보낸다. 같으면 잠금 검사도 안 하고 쓰지도 않는다.
    assert _patch({"nickname": "하늘", "height_cm": 180}, current=LOCKED, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"height_cm": 180}]


def test_same_nickname_alone_writes_nothing():
    seen = []
    assert _patch({"nickname": "하늘"}, current=LOCKED, seen=seen).status_code == 200
    assert _profile_patches(seen) == []


def test_height_saves_while_the_nickname_is_locked():
    seen = []
    assert _patch({"height_cm": 175}, current=LOCKED, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"height_cm": 175}]
    # 키는 문장 재료가 아니다.
    assert _vector_saves(seen) == []


def test_changing_the_nickname_within_thirty_days_is_409():
    seen = []
    response = _patch({"nickname": "바다"}, current=LOCKED, seen=seen)
    assert response.status_code == 409
    assert response.json() == {"detail": "닉네임은 30일에 한 번 바꿀 수 있어요"}
    assert _profile_patches(seen) == []


def test_the_thirty_days_end_exactly_at_the_line():
    # 바꾼 지 정확히 30일이 된 순간부터 된다 — get_now 를 끼워 경계를 본다(벽시계 금지).
    at_line = {"nickname": "하늘", "nickname_changed_at": (NOW - timedelta(days=30)).isoformat()}
    assert _patch({"nickname": "바다"}, current=at_line).status_code == 200


def test_one_second_before_the_line_is_still_locked():
    almost = {"nickname": "하늘", "nickname_changed_at": (NOW - timedelta(days=30) + timedelta(seconds=1)).isoformat()}
    assert _patch({"nickname": "바다"}, current=almost).status_code == 409


def test_never_changed_nickname_can_change_now():
    assert _patch({"nickname": "바다"}, current={"nickname": "하늘", "nickname_changed_at": None}).status_code == 200


def test_taken_nickname_is_409():
    response = _patch({"nickname": "바다"}, conflict=True)
    assert response.status_code == 409
    assert response.json() == {"detail": "이미 있는 닉네임이에요"}


@pytest.mark.parametrize("nickname", ["aaa", "AAa", "가가가", "abc", "Abcd", "cba", "ADMIN", "Staff", "관리자", "개발자", "시발"])
def test_junk_nickname_is_422_with_the_taken_text(nickname):
    """출시된 앱(15-6)은 이 문구만 닉네임 칸 아래로 보낸다 — 다른 문구면 '저장하지 못했어요' 가 된다.
    1.0.7 은 code 를 보고 "쓸 수 없는 닉네임이에요" 로 보인다(진짜 중복 409 에는 code 가 없다 — test_taken_nickname_is_409)."""
    seen = []
    response = _patch({"nickname": nickname}, seen=seen)
    assert response.status_code == 422
    assert response.json() == {"detail": "이미 있는 닉네임이에요", "code": "NICKNAME_NOT_ALLOWED"}
    assert _profile_patches(seen) == []


@pytest.mark.parametrize("nickname", ["aaa", "관리자"])
def test_an_old_junk_nickname_kept_as_is_does_not_block_other_saves(nickname):
    """키만 고친 저장도 닉네임을 같이 보낸다 — 예전에 들어온 "aaa" · 금지어 닉네임을 그대로 두면 막지 않는다(새로 쓰는 값만 막는다)."""
    seen = []
    old = {"nickname": nickname, "nickname_changed_at": None}
    assert _patch({"nickname": nickname, "height_cm": 180}, current=old, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"height_cm": 180}]


def test_a_double_letter_nickname_saves():
    assert _patch({"nickname": "땅땅이"}).status_code == 200


@pytest.mark.parametrize("nickname", ["a", "여섯글자닉네", "하늘!", "하 늘", "%_"])
def test_badly_formed_nickname_is_422(nickname):
    seen = []
    assert _patch({"nickname": nickname}, seen=seen).status_code == 422
    assert _profile_patches(seen) == []


def test_height_outside_the_db_range_is_422():
    # DB check(120~230)가 23514 로 막고 raise_for_status 가 422 로 바꾼다 — 가짜 PATCH 가 23514 로 답하게 한다.
    response = _patch({"height_cm": 300}, patch_error_code="23514")
    assert response.status_code == 422
    assert response.json() == {"detail": "입력한 값을 다시 확인해 주세요"}


def test_rejects_missing_login():
    assert _wire(lambda r: httpx.Response(404)).patch("/me/profile", json={"bio": "새 소개"}).status_code == 401


# ---- 기본 정보 수정 확대: MBTI · 종교 · 흡연 · 얼굴상 · 인상 (사용자 결정 2026-10-10) ----

@pytest.mark.parametrize("body", [
    {"mbti": "ENFP"}, {"mbti": "ISTJ"}, {"religion": "buddhist"}, {"religion": "none"},
    {"is_smoker": True}, {"is_smoker": False},
    {"animal_type": "hamster", "impression_type": "innocent"},
])
def test_new_fields_are_saved_as_sent(body):
    seen = []
    assert _patch(body, seen=seen).status_code == 200
    assert _profile_patches(seen) == [body]


def test_mbti_null_clears_it_as_not_chosen():
    seen = []
    assert _patch({"mbti": None}, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"mbti": None}]
    assert _vector_saves(seen) == []   # MBTI 는 10-28 부터 문장에 없다 — 계수로만 비교하니 다시 만들 일이 없다


@pytest.mark.parametrize("body", [
    {"mbti": "enfp"}, {"mbti": "ENF"}, {"mbti": "XXXX"}, {"mbti": "ENFPX"}, {"mbti": ""},
    {"religion": "islam"}, {"religion": ""}, {"religion": None},
    {"is_smoker": None}, {"is_smoker": "yes"},
    {"animal_type": "dragon", "impression_type": "kind"},
    {"animal_type": "dog", "impression_type": "scary"},
    {"animal_type": None, "impression_type": None},
])
def test_bad_values_for_the_new_fields_are_422_and_write_nothing(body):
    seen = []
    assert _patch(body, seen=seen).status_code == 422
    assert _profile_patches(seen) == []


@pytest.mark.parametrize("body", [{"animal_type": "dog"}, {"impression_type": "kind"}])
def test_animal_and_impression_come_as_a_pair(body):
    # 문장은 둘 다 있어야 만들어진다 — 한쪽만 바꾸면 반쪽 얼굴상이 남는다.
    seen = []
    assert _patch(body, seen=seen).status_code == 422
    assert _profile_patches(seen) == []


@pytest.mark.parametrize("body", [{"religion": "catholic", "is_smoker": True}, {"mbti": "INTJ"}])
def test_coefficient_only_fields_do_not_rebuild_the_vectors(body):
    # 종교 · 흡연 · MBTI 는 감점 계수로만 쓰이고 문장에는 안 들어간다(matching/scoring.py, MBTI 는 10-28 부터).
    seen = []
    assert _patch(body, seen=seen).status_code == 200
    assert _vector_saves(seen) == []
    assert not [r for r in seen if r.method == "GET" and r.url.path.endswith("/survey_answers")]


@pytest.mark.parametrize("body", [
    {"animal_type": "fox", "impression_type": "chic"}, {"bio": "새 소개"},
])
def test_sentence_fields_rebuild_the_vectors(body):
    seen = []
    assert _patch(body, seen=seen).status_code == 200
    assert len(_vector_saves(seen)) == 1


def test_mixed_save_rebuilds_the_vectors_once():
    seen = []
    assert _patch({"religion": "none", "bio": "새 소개"}, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"religion": "none", "bio": "새 소개"}]
    assert len(_vector_saves(seen)) == 1


def test_nickname_lock_still_blocks_a_save_that_also_carries_new_fields():
    seen = []
    assert _patch({"nickname": "바다", "mbti": "INTJ"}, current=LOCKED, seen=seen).status_code == 409
    assert _profile_patches(seen) == []


def test_log_has_changed_field_names_and_profile_id_but_never_the_values(caplog):
    with caplog.at_level(logging.INFO, logger="app.me.router"):
        assert _patch({"mbti": "INTJ", "religion": "buddhist", "is_smoker": True}).status_code == 200
    text = caplog.text
    assert "is_smoker" in text and "mbti" in text and "religion" in text
    assert PROFILE_ID in text
    for value in ("INTJ", "buddhist", "True"):
        assert value not in text


# ---- 학번 (1.0.7 할 일 #1 · #9 확장, 사용자 결정 「기본정보수정에 학번칸 넣자」) ----
# 반각 숫자 정확히 2자리. 3c(POST /school-info)도 같은 규칙 · 같은 표다(tests/student_verification/test_router.py).

@pytest.mark.parametrize("student_number", ["21", "05"])
def test_two_digit_student_number_is_saved(student_number):
    seen = []
    assert _patch({"student_number": student_number}, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"student_number": student_number}]
    # 학번은 문장 재료가 아니다 — 벡터를 다시 만들지 않는다.
    assert _vector_saves(seen) == []


@pytest.mark.parametrize("student_number", ["1", "2", "123", "210", "1234", "ab", "2 1", "２１", "a1", "2a", "", " 21", "21\n"])
def test_bad_student_number_is_422_with_a_string_detail_and_writes_nothing(student_number):
    """detail 이 목록이면 앱이 "알 수 없는 오류" 를 띄운다 — 3c 와 같은 문자열 문구로 거절한다."""
    seen = []
    response = _patch({"student_number": student_number, "height_cm": 180}, seen=seen)
    assert response.status_code == 422
    assert response.json() == {"detail": "숫자를 입력해 주세요"}
    assert _profile_patches(seen) == []


def test_save_without_student_number_does_not_touch_it():
    seen = []
    assert _patch({"height_cm": 175}, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"height_cm": 175}]


@pytest.mark.parametrize("old", ["7", "123", "2021", "2021123", "20211234", None])
def test_an_old_student_number_of_any_length_does_not_block_other_saves(old):
    """3c 가 예전에 받은 1 · 3 · 4 · 7 · 8자리나 빈 학번을 가진 사람도 학번을 안 보내면 다른 칸을 고칠 수 있다 —
    학번은 보냈을 때만 본다(DB 의 옛 값을 읽지도 않는다)."""
    seen = []
    current = {**CURRENT, "student_number": old}
    assert _patch({"nickname": "하늘", "height_cm": 180}, current=current, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"height_cm": 180}]


def test_null_student_number_is_422():
    # 비우는 화면이 없다 — 다른 칸과 같이 null 은 막는다.
    seen = []
    assert _patch({"student_number": None}, seen=seen).status_code == 422
    assert _profile_patches(seen) == []


def test_junk_nickname_still_blocks_a_save_that_also_carries_a_good_student_number():
    seen = []
    response = _patch({"student_number": "21", "nickname": "aaa"}, seen=seen)
    assert response.status_code == 422
    assert response.json() == {"detail": "이미 있는 닉네임이에요", "code": "NICKNAME_NOT_ALLOWED"}
    assert _profile_patches(seen) == []


def test_log_names_the_student_number_field_but_never_its_value(caplog):
    with caplog.at_level(logging.INFO, logger="app.me.router"):
        assert _patch({"student_number": "21"}).status_code == 200
    messages = " ".join(record.getMessage() for record in caplog.records)
    assert "student_number" in messages
    assert "21" not in messages


# ---- 신분(1.0.7 1-1) — 15-6 에서 언제든 바꾼다. "안 고름" 으로 되돌리는 길은 없다(대장 11-24) ----

@pytest.mark.parametrize("status", ["undergraduate", "graduate_student", "alumni"])
def test_academic_status_is_saved(status):
    seen = []
    assert _patch({"academic_status": status}, seen=seen).status_code == 200
    assert _profile_patches(seen) == [{"academic_status": status}]
    assert _vector_saves(seen) == []


@pytest.mark.parametrize("status", [None, "professor", "", "ALUMNI"])
def test_null_or_unknown_academic_status_is_422_and_writes_nothing(status):
    seen = []
    assert _patch({"academic_status": status}, seen=seen).status_code == 422
    assert _profile_patches(seen) == []

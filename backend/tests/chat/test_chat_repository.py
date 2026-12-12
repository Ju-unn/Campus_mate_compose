import json
import logging
from datetime import datetime

import httpx
import pytest

from app.chat.repository import ChatRepository
from app.core.time import SEOUL
from private_columns import plaintext_gone

URL = "https://x.supabase.co/rest/v1"
ME = "11111111-1111-1111-1111-111111111111"
MATCH = "22222222-2222-2222-2222-222222222222"
# messages.id 는 uuid 다 — 커서 id 도 그 모양이어야 한다.
OLDEST = "44444444-4444-4444-4444-444444444444"


def _repo(handler) -> ChatRepository:
    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    return ChatRepository(URL, "service-key", client)


async def test_conversations_hide_closed_rooms_and_rooms_i_left():
    """결정 3·7: 닫힌 방과 내가 나간 방만 뺀다. 상대가 나간 방은 목록에 남아야 한다."""
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[])

    await _repo(handler).fetch_conversations(ME)

    params = seen[0]
    assert params["profile_id"] == f"eq.{ME}"
    assert params["left_at"] == "is.null"
    assert params["matches.chat_closed_at"] == "is.null"
    # 상대 쪽 left_at 은 조건에 들어가면 안 된다 — 들어가면 나간 상대의 방이 목록에서 사라진다.
    assert "matches.match_participants.left_at" not in params


async def test_messages_ask_for_the_newest_fifty_first():
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[])

    await _repo(handler).fetch_messages(MATCH)

    # id 가 두 번째 정렬 열쇠다 — 같은 시각 두 줄의 순서가 흔들리면 페이지 경계에서 줄이 샌다.
    assert seen[0]["order"] == "created_at.desc,id.desc"
    assert seen[0]["limit"] == "50"
    assert "or" not in seen[0]


async def test_older_messages_are_asked_for_with_before():
    """id 가 없으면 고를 것이 하나뿐이라 or 로 감싸지 않는다(#77 리뷰 권고 2번)."""
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[])

    before = datetime(2026, 9, 22, 10, 0, tzinfo=SEOUL)
    await _repo(handler).fetch_messages(MATCH, before=before)

    assert seen[0]["created_at"] == f"lt.{before.isoformat()}"
    assert "or" not in seen[0]


async def test_the_cursor_keeps_ties_from_being_skipped():
    """같은 트랜잭션에서 들어간 두 줄은 created_at 이 같다. 시각만으로 자르면 하나가 사라진다."""
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[])

    before = datetime(2026, 9, 22, 10, 0, tzinfo=SEOUL)
    await _repo(handler).fetch_messages(MATCH, before=before, before_id=OLDEST)

    cursor = before.isoformat()
    assert seen[0]["or"] == f"(created_at.lt.{cursor},and(created_at.eq.{cursor},id.lt.{OLDEST}))"


async def test_a_cursor_id_that_is_not_a_uuid_never_reaches_the_or_filter():
    """라우터가 422 로 막지만, 필터 문법 안에 넣기 전에 저장소도 한 번 더 본다(보안 점검 10-16 #14)."""
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[])

    before = datetime(2026, 9, 22, 10, 0, tzinfo=SEOUL)
    with pytest.raises(ValueError):
        await _repo(handler).fetch_messages(MATCH, before=before, before_id="1,or(id.eq.x)")
    assert seen == []


async def test_unread_count_skips_my_own_messages():
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[{"id": "m1"}, {"id": "m2"}])

    assert await _repo(handler).count_unread(MATCH, ME, "2026-09-22T10:00:00+09:00") == 2
    assert seen[0]["sender_id"] == f"neq.{ME}"
    assert seen[0]["created_at"] == "gt.2026-09-22T10:00:00+09:00"


async def test_unread_count_without_a_read_mark_counts_everything():
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[{"id": "m1"}])

    assert await _repo(handler).count_unread(MATCH, ME, None) == 1
    assert "created_at" not in seen[0]


async def test_system_messages_send_their_kind_explicitly():
    """기본값에 기대면 kind 를 빠뜨린 자리가 조용히 말풍선이 된다."""
    seen: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content))
        return httpx.Response(201, json=[{"id": "msg-1"}])

    await _repo(handler).insert_message(MATCH, ME, "가나다님이 채팅방을 나갔어요", kind="left")

    assert seen[0]["kind"] == "left"
    assert seen[0]["match_id"] == MATCH


async def test_leave_is_false_when_it_was_already_left():
    """두 번 나가면 두 번째는 고친 행이 없다 — 시스템 줄을 두 번 넣지 않게 하는 신호다."""
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[])

    assert await _repo(handler).leave(MATCH, ME, datetime.now(SEOUL)) is False
    assert seen[0]["left_at"] == "is.null"


async def test_trust_accept_only_writes_when_nothing_was_answered():
    seen: list[tuple[httpx.QueryParams, dict]] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append((request.url.params, json.loads(request.content)))
        return httpx.Response(200, json=[{"profile_id": ME}])

    assert await _repo(handler).save_trust_accept(MATCH, ME, datetime.now(SEOUL)) is True

    params, body = seen[0]
    assert params["trust_response"] == "is.null"
    # 거절을 쓰는 길은 없다(결정 11) — 이 메서드는 accept 만 쓴다.
    assert body["trust_response"] == "accept"


async def test_pass_trust_gate_is_false_when_someone_already_stamped_it():
    def handler(request: httpx.Request) -> httpx.Response:
        assert request.url.params["trust_passed_at"] == "is.null"
        return httpx.Response(200, json=[])

    assert await _repo(handler).pass_trust_gate(MATCH, datetime.now(SEOUL)) is False


async def test_close_chat_is_false_when_it_was_already_closed():
    def handler(request: httpx.Request) -> httpx.Response:
        assert request.url.params["chat_closed_at"] == "is.null"
        return httpx.Response(200, json=[])

    assert await _repo(handler).close_chat(MATCH, datetime.now(SEOUL)) is False


async def test_open_matches_skip_passed_and_closed_ones():
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[])

    await _repo(handler).fetch_open_matches()

    assert seen[0]["trust_passed_at"] == "is.null"
    assert seen[0]["chat_closed_at"] == "is.null"
    # 상한이 없으면 db-max-rows 에 조용히 잘려 마감이 밀린다.
    assert int(seen[0]["limit"]) > 0


async def test_open_matches_warn_when_the_limit_is_reached(caplog):
    """상한에 닿으면 뒤쪽 매칭이 리마인드도 마감도 못 받는다 — 조용히 넘기지 않는다(권고 3번)."""
    def handler(request: httpx.Request) -> httpx.Response:
        # 빈 쪽이 와야 쪽 넘김이 끝난다 — 이어 읽기(id=gt.)에는 빈 쪽.
        return httpx.Response(200, json=[] if "id" in request.url.params else [{"id": MATCH}, {"id": MATCH}])

    with caplog.at_level(logging.WARNING):
        await _repo(handler).fetch_open_matches(warn_at=2)

    assert "상한" in caplog.text


async def test_fetch_match_refuses_someone_elses_room():
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json=[{
            "id": MATCH, "profile_a": "a", "profile_b": "b", "created_at": "2026-09-22T10:00:00+09:00",
            "trust_passed_at": None, "chat_closed_at": None,
            "match_participants": [{"profile_id": "a"}, {"profile_id": "b"}],
        }])

    assert await _repo(handler).fetch_match(MATCH, ME) is None


# 나가기 + 시스템 줄(조각 6: /leave 와 차단이 같이 쓴다) --------------------------------

def _leave_handler(seen: list[tuple[str, str, dict | None]], *, stamped: bool):
    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content) if request.content else None
        seen.append((request.method, request.url.path, body))
        if request.method == "PATCH":
            return httpx.Response(200, json=[{"profile_id": ME}] if stamped else [])
        if request.method == "GET":
            return httpx.Response(200, json=[{"nickname": "가나다"}])
        return httpx.Response(201, json=[{"id": "msg-1", **body}])
    return handler


async def test_leave_and_announce_stamps_first_then_writes_the_left_line():
    seen: list[tuple[str, str, dict | None]] = []

    assert await _repo(_leave_handler(seen, stamped=True)).leave_and_announce(
        MATCH, ME, datetime.now(SEOUL)) is True

    assert [method for method, _, _ in seen] == ["PATCH", "GET", "POST"]
    line = seen[-1][2]
    assert line["kind"] == "left"
    assert line["body"] == "가나다님이 채팅방을 나갔어요"


async def test_leave_and_announce_writes_nothing_when_already_left():
    seen: list[tuple[str, str, dict | None]] = []

    assert await _repo(_leave_handler(seen, stamped=False)).leave_and_announce(
        MATCH, ME, datetime.now(SEOUL)) is False

    assert [method for method, _, _ in seen] == ["PATCH"]


async def test_match_between_looks_the_pair_up_in_stored_order():
    """matches 는 profile_a < profile_b 로 저장된다(create_match). 누가 먼저 묻든 같은 행을 찾아야 한다."""
    seen: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params)
        return httpx.Response(200, json=[])

    assert await _repo(handler).fetch_match_between(MATCH, ME) is None

    assert seen[0]["profile_a"] == f"eq.{ME}"
    assert seen[0]["profile_b"] == f"eq.{MATCH}"
    assert "match_participants(" in seen[0]["select"]


async def test_rooms_carry_each_participants_status():
    """정지는 조회 시점 판정이다(조각 6) — 방 · 배치 · 매칭 사이 조회가 참가자마다 status 를 같이 읽는다."""
    seen: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.params["select"])
        return httpx.Response(200, json=[])

    repo = _repo(handler)
    await repo.fetch_match(MATCH, ME)
    await repo.fetch_open_matches()
    await repo.fetch_match_between(MATCH, ME)

    assert all("match_participants(" in s and "profiles(status)" in s for s in seen)


# 카카오톡 아이디 읽기(M2 — 암호문 열을 복호화해서만 읽는다. 평문 열은 없다) -----------------------
def _kakao_repo(decrypt, seen):
    """decrypt: 복호화 RPC 의 응답(함수면 호출). profile_private 평문 열은 없다(쓰면 42703)."""
    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        if request.url.path.endswith("/rpc/decrypt_profile_private"):
            return decrypt(request) if callable(decrypt) else httpx.Response(200, json=decrypt)
        return plaintext_gone(request) or httpx.Response(200, json=[])

    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    return ChatRepository(URL, "service-key", client, encryption_key="enc-key")


async def test_fetch_kakao_id_reads_the_decrypted_value():
    seen: list[httpx.Request] = []
    repo = _kakao_repo([{"real_name": None, "kakao_id": "enc_id"}], seen)

    assert await repo.fetch_kakao_id(ME) == "enc_id"

    assert [r.url.path.rsplit("/", 1)[1] for r in seen] == ["decrypt_profile_private"]
    assert json.loads(seen[0].content) == {"p_profile": ME, "p_key": "enc-key"}


async def test_fetch_kakao_id_is_none_when_the_encrypted_column_is_empty_without_a_plaintext_read():
    for decrypted in ([], [{"real_name": None, "kakao_id": None}]):
        seen: list[httpx.Request] = []

        assert await _kakao_repo(decrypted, seen).fetch_kakao_id(ME) is None
        assert [r.url.path.rsplit("/", 1)[1] for r in seen] == ["decrypt_profile_private"]


async def test_fetch_kakao_id_raises_when_decrypt_fails_without_a_plaintext_read(caplog):
    """"없음" 으로 삼키면 상대가 아이디를 안 낸 것처럼 보인다 — 실패는 실패로 올린다."""
    seen: list[httpx.Request] = []
    repo = _kakao_repo(lambda request: httpx.Response(404, json={"message": "no function"}), seen)

    with caplog.at_level(logging.DEBUG), pytest.raises(httpx.HTTPStatusError):
        await repo.fetch_kakao_id(ME)

    assert [r.url.path.rsplit("/", 1)[1] for r in seen] == ["decrypt_profile_private"]
    assert "enc-key" not in caplog.text


async def test_fetch_kakao_id_without_a_key_refuses_to_read():
    """키를 안 넘긴 저장소(배치 등)는 읽을 길이 없다 — 조용히 None 이 아니라 바로 오류다(배선 실수를 드러낸다)."""
    seen: list[httpx.Request] = []
    repo = ChatRepository(URL, "service-key", httpx.AsyncClient(transport=httpx.MockTransport(
        lambda request: seen.append(request) or httpx.Response(200, json=[]))))

    with pytest.raises(RuntimeError):
        await repo.fetch_kakao_id(ME)
    assert seen == []


# 재전송 두 줄 막기(1.0.7 #8, client_id) ------------------------------------------
CLIENT_ID = "55555555-5555-5555-5555-555555555555"


async def test_a_client_id_send_lets_the_unique_constraint_drop_a_repeat():
    """같은 (방, 보낸이, client_id) 는 한 번만 들어가야 한다 — on conflict do nothing 으로 보낸다."""
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(201, json=[{"id": "msg-1", **json.loads(request.content)}])

    message, created = await _repo(handler).insert_message(MATCH, ME, "안녕", client_id=CLIENT_ID)

    assert created is True
    assert message["id"] == "msg-1"
    assert json.loads(seen[0].content)["client_id"] == CLIENT_ID
    assert seen[0].url.params["on_conflict"] == "match_id,sender_id,client_id"
    assert seen[0].headers["Prefer"] == "resolution=ignore-duplicates,return=representation"


async def test_a_repeated_client_id_reads_back_only_my_own_line():
    """겹쳐서 빈 응답이 오면 그 줄을 되읽는다. 조건에 sender_id = 나 가 꼭 있어야 한다 —
    없으면 상대가 같은 client_id 로 보낸 줄을 내 응답으로 읽어 올 수 있다."""
    reads: list[httpx.QueryParams] = []
    stored = {"id": "msg-1", "match_id": MATCH, "sender_id": ME, "kind": "text", "body": "안녕",
              "client_id": CLIENT_ID, "created_at": "2026-11-24T10:00:00+09:00"}

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "POST":
            return httpx.Response(201, json=[])
        reads.append(request.url.params)
        return httpx.Response(200, json=[stored])

    message, created = await _repo(handler).insert_message(MATCH, ME, "안녕", client_id=CLIENT_ID)

    assert (message, created) == (stored, False)
    assert reads[0]["match_id"] == f"eq.{MATCH}"
    assert reads[0]["sender_id"] == f"eq.{ME}"
    assert reads[0]["client_id"] == f"eq.{CLIENT_ID}"


async def test_without_a_client_id_the_insert_is_the_old_plain_one():
    """시스템 줄(left · trust_accept)은 client_id 를 싣지 않고 on_conflict 도 걸지 않는다 — 평범한 insert 다."""
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(201, json=[{"id": "msg-1"}])

    _, created = await _repo(handler).insert_message(MATCH, ME, "안녕")

    assert created is True
    assert "client_id" not in json.loads(seen[0].content)
    assert "on_conflict" not in seen[0].url.params
    assert seen[0].headers["Prefer"] == "return=representation"


async def test_find_sent_is_none_when_no_line_has_my_client_id():
    """닫힌 · 나간 방의 재전송 확인용 — 없으면 None(새 글이라 라우터가 409 로 거절한다)."""
    reads: list[httpx.QueryParams] = []

    def handler(request: httpx.Request) -> httpx.Response:
        reads.append(request.url.params)
        return httpx.Response(200, json=[])

    assert await _repo(handler).find_sent(MATCH, ME, CLIENT_ID) is None
    assert (reads[0]["match_id"], reads[0]["sender_id"], reads[0]["client_id"]) == (
        f"eq.{MATCH}", f"eq.{ME}", f"eq.{CLIENT_ID}")


async def test_a_conflicting_insert_whose_line_vanished_is_still_a_named_error():
    """insert 가 겹쳤는데 되읽기가 비면 이름 있는 오류(500) — find_sent 를 나눠도 이 계약은 그대로다."""
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(201 if request.method == "POST" else 200, json=[])

    with pytest.raises(RuntimeError, match="client_id 재전송 줄 없음"):
        await _repo(handler).insert_message(MATCH, ME, "안녕", client_id=CLIENT_ID)

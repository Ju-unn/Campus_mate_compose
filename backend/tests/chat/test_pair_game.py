import random
from datetime import datetime, timedelta

from app.chat import pair_game
from app.core.time import SEOUL

ME = "me"
PARTNER = "partner"
NOW = datetime(2026, 12, 14, 12, 0, tzinfo=SEOUL)

# 주제마다 세 개씩이면 고르기 규칙을 다 볼 수 있다.
BY_TOPIC = {
    "date": [101, 102, 103],
    "food": [201, 202, 203],
    "rest": [301, 302, 303],
    "habit": [401, 402, 403],
    "love": [501, 502, 503],
}


def test_pick_one_per_topic_unseen_first():
    seen = {101: NOW, 102: NOW, 201: NOW, 301: NOW, 302: NOW}
    for seed in range(20):
        picked = pair_game.pick_questions(BY_TOPIC, seen, random.Random(seed))
        assert len(picked) == 5
        # 주제 순서 그대로 하나씩
        assert [q // 100 for q in picked] == [1, 2, 3, 4, 5]
        assert not set(picked) & set(seen)


def test_pick_oldest_seen_when_topic_exhausted():
    seen = {
        101: NOW - timedelta(days=1),
        102: NOW - timedelta(days=9),  # 가장 오래전에 본 것
        103: NOW - timedelta(days=3),
    }
    picked = pair_game.pick_questions(BY_TOPIC, seen, random.Random(0))
    assert picked[0] == 102


def _game(**overrides) -> dict:
    return {
        "started_by": ME,
        "expires_at": (NOW + timedelta(days=2)).isoformat(),
        **overrides,
    }


def _room(*, chat_closed_at=None, my_left_at=None, partner_left_at=None, partner_status="active"):
    match = {"chat_closed_at": chat_closed_at}
    mine = {"profile_id": ME, "left_at": my_left_at}
    partner = {"profile_id": PARTNER, "left_at": partner_left_at, "profiles": {"status": partner_status}}
    return match, mine, partner


def _state(game, my_answers, partner_answers, **room):
    match, mine, partner = _room(**room)
    return pair_game.game_state(game, my_answers, partner_answers, match, mine, partner, NOW, ME)


def test_state_none_without_game():
    assert _state(None, 0, 0) is None


def test_state_waiting_partner():
    state = _state(_game(), 5, 0)
    assert state == {"status": "waiting_partner", "started_by_me": True,
                     "expires_at": _game()["expires_at"], "result": None}


def test_state_my_turn():
    state = _state(_game(started_by=PARTNER), 0, 5)
    assert state["status"] == "my_turn"
    assert state["started_by_me"] is False


def test_state_finished():
    assert _state(_game(), 5, 5)["status"] == "finished"


def test_state_closed_on_expiry():
    expired = _game(expires_at=NOW.isoformat())  # 딱 그 시각부터 닫힘
    assert _state(expired, 5, 0)["status"] == "closed"
    assert _state(expired, 0, 5)["status"] == "closed"


def test_state_finished_stays_after_expiry():
    """끝난 판은 3일이 지나도 결과가 남는다."""
    expired = _game(expires_at=(NOW - timedelta(days=5)).isoformat())
    assert _state(expired, 5, 5)["status"] == "finished"


def test_state_closed_when_partner_gone():
    assert _state(_game(), 5, 0, partner_left_at=NOW.isoformat())["status"] == "closed"
    # 정지된 상대도 나간 것과 같다(gate.is_gone)
    assert _state(_game(), 0, 5, partner_status="suspended")["status"] == "closed"


def test_state_closed_when_i_left():
    assert _state(_game(), 5, 0, my_left_at=NOW.isoformat())["status"] == "closed"


def test_state_closed_when_chat_closed():
    assert _state(_game(), 0, 5, chat_closed_at=NOW.isoformat())["status"] == "closed"


def test_state_finished_stays_after_partner_left():
    """둘 다 끝낸 뒤 상대가 나가도 이미 본 결과 카드는 사라지지 않는다."""
    assert _state(_game(), 5, 5, partner_left_at=NOW.isoformat())["status"] == "finished"


def test_build_result_only_same():
    rows = [{"id": q, "topic": "x", "option_a": f"A{q}", "option_b": f"B{q}"}
            for q in (101, 201, 301, 401, 501)]
    mine = {101: "a", 201: "b", 301: "a", 401: "a", 501: "b"}
    theirs = {101: "a", 201: "a", 301: "a", 401: "b", 501: "b"}

    result = pair_game.build_result(rows, mine, theirs, 5)

    assert result["same_count"] == 3
    assert result["my_hearts"] == 5
    assert result["same"] == [
        {"question_id": 101, "option_a": "A101", "option_b": "B101", "choice": "a"},
        {"question_id": 301, "option_a": "A301", "option_b": "B301", "choice": "a"},
        {"question_id": 501, "option_a": "A501", "option_b": "B501", "choice": "b"},
    ]


def test_build_result_none_same():
    rows = [{"id": 101, "topic": "date", "option_a": "밥", "option_b": "카페"}]
    result = pair_game.build_result(rows, {101: "a"}, {101: "b"}, 0)
    assert result == {"same_count": 0, "same": [], "my_hearts": 0}

import random
from datetime import date

from app.fortune.content import PLACES, TIMES
from app.fortune.picker import pick_message, streak_days


def test_content_lists_are_30_each_without_duplicates():
    assert len(PLACES) == 30 and len(set(PLACES)) == 30
    assert len(TIMES) == 30 and len(set(TIMES)) == 30


def test_pick_avoids_recent():
    for seed in range(50):
        assert pick_message([1, 2, 3, 4, 5], [5, 4, 3, 2], random.Random(seed)) == 1


def test_pick_window_is_active_minus_one():
    # 쓰는 문구 3개면 최근 2번만 본다 — 3일 전 문구(1)는 다시 나올 수 있다.
    for seed in range(50):
        assert pick_message([1, 2, 3], [3, 2, 1], random.Random(seed)) == 1


def test_pick_falls_back_when_all_recent():
    assert pick_message([7], [7], random.Random(0)) == 7
    picked = {pick_message([1, 2], [], random.Random(seed)) for seed in range(50)}
    assert picked == {1, 2}


def test_pick_ignores_recent_ids_that_are_no_longer_active():
    # 끈 문구(9)가 최근 기록에 있어도 창은 쓰는 문구 수 - 1 = 1칸이다 — 9 만 보고 1 · 2 둘 다 후보.
    picked = {pick_message([1, 2], [9, 1], random.Random(seed)) for seed in range(50)}
    assert picked == {1, 2}


def test_streak_counts_from_today_or_yesterday():
    today = date(2026, 12, 13)
    assert streak_days([date(2026, 12, 13), date(2026, 12, 12), date(2026, 12, 11), date(2026, 12, 9)], today) == 3
    assert streak_days([date(2026, 12, 12), date(2026, 12, 11)], today) == 2
    assert streak_days([date(2026, 12, 10)], today) == 0
    assert streak_days([], today) == 0

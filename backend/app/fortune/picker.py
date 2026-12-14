"""포춘쿠키 문구 고르기 · 연속 일수(설계서 §3). 무작위는 넘겨받은 rng 만 쓴다 — 시험이 고정한다."""
import random
from datetime import date, timedelta


def pick_message(active_ids: list[int], recent_ids: list[int], rng: random.Random) -> int:
    """쓰는 문구 중 최근 (쓰는 수 - 1)번 기록에 없는 것 하나. recent_ids 는 최근 것부터. 후보가 비면 쓰는 문구 전체에서."""
    window = set(recent_ids[: len(active_ids) - 1])
    candidates = sorted(set(active_ids) - window) or sorted(active_ids)
    return rng.choice(candidates)


def streak_days(days: list[date], today: date) -> int:
    """오늘(깼으면) 또는 어제부터 거꾸로 하루도 안 빠지고 깬 날 수."""
    opened = set(days)
    day = today if today in opened else today - timedelta(days=1)
    count = 0
    while day in opened:
        count += 1
        day -= timedelta(days=1)
    return count

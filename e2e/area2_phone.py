"""영역 2 폰 A 한 대 — 1차 16(홈 09b · 추천 시트 16i · 알림 설정 16d · 하트 목록 18a/18b 읽기).
기대값은 바탕화면 E2E_최종테스트_시나리오.md 영역 2 의 그 줄이다. 앱 쪽은 frontend/integration_test/area2.dart 의 같은 번호.

폰 가설은 area1.PHONE 에 더해 `python -m e2e run area2-phone-a` 한 번으로 돈다. 계정은 `run.account('home')`(온보딩 끝 · active),
판정은 앱이 하고 DB 값은 여기서 본다. 쓰기는 이번 실행이 만든 계정 id 에만(area2._guard). 운영 시험대학 행은 읽기만 한다.
"""

import re

from e2e import area1, tools
from e2e.area1 import Check, _api, _app, _on_phone, _one, _patch, _rows, _signed_in, _test_university
from e2e.area2 import _guard
from e2e.tools import Blocked

REFERRAL_CODE = re.compile(r'[A-HJ-NP-Z2-9]{6}')  # profiles_referral_code_format — 0 · O · 1 · I 없음
# 홈 완성도(backend/app/home/completion.py) 넷 — 하나 채울 때마다 10. 사진은 API 로 셋째 장, 나머지는 프로필 값을 바로 쓴다.
FILLS = {
    'mbti': {'mbti': 'ENFP'},
    'height': {'preferred_height_min': 160, 'preferred_height_max': 185},
    'interests': {'interest_tags': ['카페가기', '자전거', '패션', '산책', '영화']},
}


# ── 홈 09b ──────────────────────────────────────────────────────────────────────────────────────────

def _school(run):
    school = _test_university(run)
    if not school:
        raise Blocked('시험대학 행을 못 찾음')
    return _one(run, f'universities?id=eq.{school}&select=card_opens_at,name')


def p_home_01(run, phone):
    """학교가 이미 열려(card_opens_at = null) 있어야 09b 가 보인다 — 운영 값은 바꾸지 않고, 아니면 계정도 안 만들고 blocked."""
    opens = _school(run).get('card_opens_at')
    if opens is not None:
        raise Blocked(f'시험대학 card_opens_at = {opens} — null 이어야 한다(운영 값은 안 바꾼다)')
    return _on_phone('home')(run, phone)


def _count(run, path):
    """PostgREST 전체 건수(Prefer count=exact → Content-Range 의 / 뒤)."""
    reply = tools.call('GET', f"{run.cfg['SUPABASE_URL']}/rest/v1/{path}&limit=1",
                       {'apikey': run.key, 'Authorization': f'Bearer {run.key}', 'Prefer': 'count=exact'})
    total = reply.headers.get('content-range', '').rpartition('/')[2]
    if reply.status >= 300 or not total.isdigit():
        raise Blocked(f'{path} 세기 {reply.status}')
    return int(total)


def _not_in(column, ids):
    """`&column=not.in.(…)` — 뺄 사람이 없으면 빈 글자(빈 not.in.() 을 보내지 않는다)."""
    return f"&{column}=not.in.({','.join(ids)})" if ids else ''


def _stats(run):
    """home_stats 와 같은 뜻을 따로 센다 — 받은 사람 기준 카드 · active · pending · withdrawn 프로필(12-12 부터, suspended 제외) ·
    사람이 쓴 말풍선(text)이 한 건이라도 있는 매칭 · 매칭 전체(말풍선 무관, 20261212131000). 시험 학교(region_group 'e2e') 사람은 home_stats 의 test_people 처럼 뺀다
    (카드는 받은 사람, 가입은 그 사람, 매칭은 양쪽 어느 쪽이든). 학교가 아직 없는 사람은 시험 학교 사람이 아니라 센다.
    shortcut: 시험 학교 사람 id 를 주소에 싣는다 — 수백 명이 되면 주소가 길어진다, 그때 서버와 같은 rpc/home_stats 를 직접 부른다."""
    people = [row['id'] for row in _rows(run, 'profiles?select=id,universities!inner()&universities.region_group=eq.e2e')]
    return (_count(run, f"daily_cards?select=id{_not_in('owner_id', people)}"),
            _count(run, f"profiles?select=id&status=in.(active,pending,withdrawn){_not_in('id', people)}"),
            _count(run, 'matches?select=id,messages!inner(id)&messages.kind=eq.text'
                        f"{_not_in('profile_a', people)}{_not_in('profile_b', people)}"),
            _count(run, f"matches?select=id{_not_in('profile_a', people)}{_not_in('profile_b', people)}"))


def _numbers(reply):
    body = reply[1] if reply[0] == 200 and isinstance(reply[1], dict) else {}
    # matches 는 12-12 서버부터 있다 — 옛 서버면 None 이라 DB 값과 어긋나 fail 이다.
    return tuple(body.get(k) for k in ('delivered_cards', 'signups', 'conversations_started', 'matches'))


def p_home_02(run, phone):
    check = Check()
    account, token = _signed_in(run, 'home')
    before = _stats(run)
    summary = _numbers(_api(run, 'GET', '/home/summary', account['token']))
    # 숫자 줄(가입자 수 · 매칭 성립 쌍 · 리뷰 칸)은 문턱 없이 화면에 보인다 — 앱은 링크 칸만 보고, 숫자는 서버 /home/summary 값과 DB 계산값을 맞춘다.
    _app(check, phone(token_hash=token))
    # ponytail: 시험 중엔 실사용자가 없어 값이 안 움직인다 — 그 사이 바뀌었으면 앱이 끝난 뒤 값과 맞춰 본다.
    db = before if summary == before else _stats(run)
    # 가입 수 기준이 없어져(2026-12-12) 서버가 0 으로 숨기는 일이 없다 — 0 도 DB 와 같아야 한다.
    check.that(summary == db, f'/home/summary {summary} ≠ DB {db}')
    return check.result()


def p_home_03(run, phone):
    check = Check()
    _, token = _signed_in(run, 'home')
    # home_stats 의 array_agg(... order by name) 와 같은 정렬 — 이름 비교는 DB 정렬 규칙(collation)에 맡긴다.
    # 시험 학교(region_group 'e2e')는 목록에서 뺀다(사용자 결정 2026-11-12) — DB 질의도 같은 규칙으로 묻고, 시험대학이 어느 쪽에도 없어야 한다.
    names = [r['name'] for r in _rows(run, 'universities?select=name,profiles!inner(id)&profiles.status=eq.active&region_group=neq.e2e&order=name.asc')]
    test_school = _school(run).get('name')
    said = _app(check, phone(token_hash=token))
    check.that(test_school not in names, f'참여 중인 대학 DB 목록에 시험대학 {test_school!r} 이 있다 {names}')
    if said.get('result') == 'pass':
        shown = said.get('campuses') or []
        check.that(test_school not in shown, f'참여 중인 대학 칩에 시험대학 {test_school!r} 이 있다 {shown}')
        check.that(shown == names, f'칩 순서 {said.get("campuses")} ≠ DB {names}')
    return check.result()


def _fill(run, account, what):
    _guard(run, account['id'])
    if what == 'photo':  # 자리 0 · 1 은 계정 공장이 올렸다
        reply = tools.form(f"{run.cfg['API_BASE_URL']}/profile-onboarding/photos", account['token'],
                           {'position': 2, 'is_avatar_source': 'false'}, ('photo', 'e2e2.png', tools.PHOTO.read_bytes(), 'image/png'))
        if reply[0] >= 300:
            raise Blocked(f'사진 셋째 장 {reply[0]} {reply[1]}')
    else:
        _patch(run, f"profiles?id=eq.{account['id']}", FILLS[what])


def p_home_04(run, phone):
    check = Check()
    account, token = _signed_in(run, 'home')
    me = _one(run, f"profiles?id=eq.{account['id']}"
                   '&select=mbti,preferred_height_min,preferred_height_max,interest_tags,profile_photos(count)')
    start = ((me.get('profile_photos') or [{}])[0].get('count'), me.get('mbti'), me.get('preferred_height_min'),
             me.get('preferred_height_max'), len(me.get('interest_tags') or []))
    if start != (2, None, None, None, 3):
        raise Blocked(f'홈 계정 시작값이 (사진 2, MBTI 없음, 선호 키 없음 둘, 관심사 3) 이 아님 {start}')
    _app(check, phone(token_hash=token, percent=60))
    return check.result()


def p_home_05(run, phone):
    """채우고 앱을 새로 켜기를 세 번 — 앱은 켤 때만 요약을 읽으므로 midway 보다 재시작이 시나리오("매번 앱 재시작") 그대로다."""
    check = Check()
    account, token = _signed_in(run, 'home')
    for n, (what, percent) in enumerate((('photo', 70), ('mbti', 80), ('height', 90))):
        _fill(run, account, what)
        _app(check, phone(**({'token_hash': token} if n == 0 else {'fresh': False}), percent=percent), f'{percent}%')
    return check.result()


def p_home_06(run, phone):
    check = Check()
    account, token = _signed_in(run, 'home')
    for what in ('photo', 'mbti', 'height', 'interests'):
        _fill(run, account, what)
    _app(check, phone(token_hash=token, percent=100))
    return check.result()


def p_home_12(run, phone):
    """리뷰 띠는 11-16 v3.1 에서 실제 스토어 값으로 돌아왔다(목값 아님 — 값은 backend/tests/home/test_store_ratings.py). 레일 그림은 앱이 말한 출처가 서버가 흐려 준 바이트(`memory`, `/home/people`)이거나
    앱 안 에셋(인원 부족 기본 그림 칸)인지 여기서 본다 — 네트워크 주소(원본 아바타)면 fail."""
    check = Check()
    _, token = _signed_in(run, 'home')
    said = _app(check, phone(token_hash=token))
    if said.get('result') == 'pass':
        rail = said.get('rail') or []
        check.that(rail and all(p == 'memory' or str(p).startswith('assets/') for p in rail),
                   f'레일 그림이 서버 흐린 그림 · 앱 에셋이 아님 {rail}')
    return check.result()


# ── 알림 설정 16d ───────────────────────────────────────────────────────────────────────────────────

def p_card_21(run, phone):
    check = Check()
    account, token = _signed_in(run, 'home')
    if _rows(run, f"notification_settings?profile_id=eq.{account['id']}&select=profile_id"):
        raise Blocked('새 계정인데 notification_settings 행이 있음 — 기본값을 볼 수 없다')
    _app(check, phone(token_hash=token))
    return check.result()


# ── 추천 시트 16i ───────────────────────────────────────────────────────────────────────────────────

def _db_code(run, account, check):
    code = _one(run, f"profiles?id=eq.{account['id']}&select=referral_code").get('referral_code') or ''
    check.that(REFERRAL_CODE.fullmatch(code), f'DB 코드 {code!r} 가 대문자 · 숫자 6자(0 · O · 1 · I 없음)가 아님')
    return code


def p_ref_01(run, phone):
    check = Check()
    account, token = _signed_in(run, 'home')
    said = _app(check, phone(token_hash=token))
    code = _db_code(run, account, check)
    if said.get('result') == 'pass':
        check.that(said.get('code') == code, f'시트 코드 {said.get("code")!r} ≠ DB {code!r}')
    return check.result()


def p_ref_02(run, phone):
    """첫 켬에서 열기 · 닫고 다시 열기, 다시 켬에서 같은 둘 — 앱이 연 때마다 읽은 코드를 모두 말한다."""
    check = Check()
    account, token = _signed_in(run, 'home')
    codes = []
    for label, job in (('첫 켬', {'token_hash': token}), ('다시 켬', {'fresh': False})):
        codes += _app(check, phone(**job), label).get('codes') or []
    code = _db_code(run, account, check)
    check.that(len(codes) >= 3, f'시트를 연 횟수 {len(codes)}(기대 3 이상)')
    check.that(all(c == code for c in codes), f'코드 {codes} — DB {code!r} 와 다른 것이 있음')
    return check.result()


def p_ref_03(run, phone):
    check = Check()
    account, token = _signed_in(run, 'home')
    said = _app(check, phone(token_hash=token))
    code = _db_code(run, account, check)
    if said.get('result') == 'pass':
        check.that(said.get('code') == code, f'시트 코드 {said.get("code")!r} ≠ DB {code!r}')
        check.that(said.get('clipboard') == code, f'클립보드 {said.get("clipboard")!r} ≠ 코드 {code!r}')
    return check.result()


PHONE = {
    'E-HOME-01': p_home_01, 'E-HOME-02': p_home_02, 'E-HOME-03': p_home_03, 'E-HOME-04': p_home_04,
    'E-HOME-05': p_home_05, 'E-HOME-06': p_home_06, 'E-HOME-10': _on_phone('home'), 'E-HOME-11': _on_phone('home'),
    'E-HOME-12': p_home_12,
    'E-REF-01': p_ref_01, 'E-REF-02': p_ref_02, 'E-REF-03': p_ref_03,
    'E-CARD-21': p_card_21,
    'E-HEART-01': _on_phone('home'), 'E-HEART-02': _on_phone('home'), 'E-HEART-03': _on_phone('home'),
}

area1.PHONE.update(PHONE)
area1.BUNDLES['area2-phone-a'] = list(PHONE)

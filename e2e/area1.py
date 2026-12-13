"""영역 1 묶음 1 — API 가설 20(진행만, 폰 없음, 묶음 area1-b1 — 20번째 E-AUTH-24 는 10-18 보안 점검에서 더함)와 폰 가설 33(아래 PHONE, 묶음 area1-b1-phone).
기대값은 바탕화면 E2E_최종테스트_시나리오.md 영역 1 의 그 줄이다.

가설 하나 = 함수 하나 `(run) -> (결과, 메모)`. 계정은 [Run.account] 로 그때그때 새로 만든다(별칭 번호는 다시 안 쓴다).

소셜 로그인 전환(20261008 마이그레이션): 앱은 카카오 · 구글(· 애플)로만 가입한다. email 방식(학교 메일 OTP) 가입은 이제 로그인한 뒤
학교 메일 인증(02)이 잠깐 만드는 임시 계정이라 프로필이 생기지 않는다 — E-AUTH-01 · 02 는 그것을 본다. 가입 직전 훅은 email 방식에
학교 도메인 · + 별칭만 검사하므로 E-AUTH-03 · 04 · 06 은 그대로다. 재가입 제한은 10-18 보안 점검부터 훅이 아니라 메일 주인 확인(OTP) 뒤
POST /school-email/verify 에서만 본다(422 SCHOOL_EMAIL_REJOIN_BLOCKED). 시험 계정은 관리자가 만든 email 방식 계정에
공장이 프로필을 직접 넣은 것이다(tools.Run.account).

학교 메일 + 별칭 금지(10-18 보안 점검): 훅이 등록된 학교 도메인의 `이름+…@` 에 번호 메일을 보내지 않는다. 별칭으로 번호를 요청하던
E-AUTH-01 · 02 · 14 · 16 은 막아 두고(ALIAS_OTP), 그 거절 자체는 E-AUTH-24 가 본다. 관리자 생성(계정 공장)은 훅을 타지 않아 그대로다.
"""

import base64
import functools
import random
import string
import time
import uuid
from datetime import datetime, timedelta, timezone

from e2e import phone_sms, tools
from e2e.tools import Blocked

SEOUL = timezone(timedelta(hours=9))  # 서버 나이 계산(core/time.py)과 같은 날짜

REJECTED = '등록되지 않은 학교 메일이에요'  # 서버 errors.SCHOOL_EMAIL_UNKNOWN_DOMAIN(훅 · verify 가 같은 문구)
ALIAS_REJECTED = '학교 메일 원래 주소로 인증해 주세요'  # 서버 errors.SCHOOL_EMAIL_ALIAS(훅 · verify 가 같은 문구)
# 시험 메일함은 하나라 별칭 없이는 새 학교 메일 주소를 만들 수 없다 — 별칭으로 번호를 요청하는 가설은 확인할 수 없다.
ALIAS_OTP_BLOCKED = '학교 메일 + 별칭 금지(10-18 보안)로 이 방식은 확인 불가 — 시험 메일함 하나로는 별칭 없이 새 학교 메일을 만들 수 없음'
ALIAS_OTP = False  # 별칭이 아닌 새 시험 학교 메일을 만들 길이 생기면 켠다 — 판정은 그대로 남겨 둔다
DEPARTMENT_REQUIRED = '학과 정보를 먼저 입력해 주세요'  # 서버 errors.DEPARTMENT_REQUIRED — 학생증 관문은 없어졌다(학생증 제거 10-17)
CONSENT_REQUIRED = '약관 동의를 먼저 해 주세요'
INVALID_INPUT = '입력한 값을 다시 확인해 주세요'
PHONE_INVALID = '올바른 휴대폰 번호를 입력해 주세요'  # 서버 errors.PHONE_NUMBER_INVALID(422)
CONSENT_VERSION = '2026-10-20'  # backend/app/consents/policy.py CONSENT_VERSION
TINY_JPEG = b'\xff\xd8\xff\xe0' + bytes(16) + b'\xff\xd9'  # 사진 검사 전에 막히는 요청에 싣는 사진이라 내용은 상관없다


def _detail(body):
    """FastAPI `detail`(글자 · 검증 오류 목록) 또는 GoTrue `msg` → 글자."""
    if not isinstance(body, dict):
        return body
    detail = body.get('detail', body.get('msg', body.get('message')))
    if isinstance(detail, list):
        return ' / '.join(str(d.get('msg', d)) if isinstance(d, dict) else str(d) for d in detail)
    return detail


class Check:
    """어긋난 것을 모아 마지막에 한 번 판정한다 — 메모에 무엇이 어긋났는지 다 남는다."""

    def __init__(self):
        self.problems = []

    def reply(self, label, reply, status, detail=None, contains=None):
        got, body = reply
        if got != status:
            self.problems.append(f'{label}: {got}(기대 {status}) {_detail(body)}')
        elif detail is not None and _detail(body) != detail:
            self.problems.append(f'{label}: 문구 {_detail(body)!r}')
        elif contains is not None and contains not in str(_detail(body)):
            self.problems.append(f'{label}: 문구 {_detail(body)!r}')

    def that(self, ok, problem):
        if not ok:
            self.problems.append(problem)

    def result(self, note=''):
        return ('fail', '; '.join(self.problems)) if self.problems else ('pass', note)


def _api(run, method, path, token, body=None, **options):
    return tools.api(run.cfg, method, path, token, body, **options)


def _rows(run, path):
    status, rows = tools.rest(run.cfg, run.key, 'GET', path)
    if status != 200:
        raise Blocked(f'{path} 읽기 {status}')
    return rows


def _patch(run, path, body):
    status, got = tools.rest(run.cfg, run.key, 'PATCH', path, body)
    if status >= 300:
        raise Blocked(f'{path} 바꾸기 {status} {got}')


def _otp(run, email):
    """학교 메일 인증(02)의 번호 요청과 같은 가입 요청(공개 키, 새 사용자 만들기 켬) — email 방식 임시 계정이 생긴다."""
    return tools.call('POST', f"{run.cfg['SUPABASE_URL']}/auth/v1/otp", {'apikey': run.cfg['SUPABASE_ANON_KEY']},
                      {'email': email, 'create_user': True})


def _find_user(run, email):
    return next((u for u in tools.auth_users(run.cfg, run.key) if (u.get('email') or '').lower() == email.lower()), None)


def _test_university(run):
    """시험 대학(region_group 'e2e' 한 곳) — 계정 공장이 프로필에 넣는 학교와 같다(tools.e2e_university)."""
    return tools.e2e_university(run.cfg, run.key)


def _signed_up(run, n, email, check):
    """가입 요청으로 생긴 계정을 찾아 accounts.json 에 적는다(뒷정리 대상)."""
    user = _find_user(run, email)
    check.that(user is not None, 'auth 사용자 0명')
    if user:
        run.remember({'n': n, 'email': email, 'id': user['id'], 'stage': 'new',
                      'at': datetime.now(timezone.utc).isoformat(timespec='seconds')})
    return user


def _no_user(run, email, check):
    """거절돼야 할 주소로 계정이 생겼으면 바로 지운다 — example.com 은 뒷정리 정규식 밖이라 남으면 안 지워진다."""
    user = _find_user(run, email)
    if not user:
        return
    kept = tools.keep(run.out.parent)
    if user['id'] in kept:  # 번호표가 지워져 별칭이 겹친 경우 — 그래도 KEEP 은 안 지운다
        check.problems.append(f"계정이 있다({user['id']}) — KEEP 이라 안 지움")
        return
    tools.delete_user(run.cfg, run.key, user['id'], kept)
    check.problems.append(f"계정이 만들어졌다({user['id']}) — 바로 지움")


NO_PROFILE = '소셜 로그인 전환으로 기대 변경 — email 방식 가입은 auth 사용자만 생기고 프로필 0행'


def _signed_up_without_profile(run, label, n, email):
    """email 방식 가입 요청 → 200 · auth 사용자 1명 · profiles 0행(가입 트리거가 email 방식을 건너뛴다, 20261008010000 ⑤).
    생긴 계정은 accounts.json 에 적어 뒷정리가 지운다(지우지 못해도 서버 정리 배치가 하루 뒤 프로필 없는 email 계정을 지운다)."""
    check = Check()
    check.reply(label, _otp(run, email), 200)
    if user := _signed_up(run, n, email, check):
        rows = _rows(run, f"profiles?id=eq.{user['id']}&select=id")
        check.that(not rows, f'profiles {len(rows)}행(기대 0 — email 방식은 프로필을 만들지 않는다)')
    return check.result(NO_PROFILE)


def auth_01(run):
    """시험 메일 도메인(등록된 학교)으로 가입 요청 — 소셜 로그인 전환으로 기대 변경: 예전 "프로필 pending 1행" → 이제 프로필 0행."""
    n, email = run.alias()
    return _signed_up_without_profile(run, '가입 요청', n, email)


def auth_02(run):
    """대문자 도메인도 훅이 소문자로 읽어 통과한다 — 소셜 로그인 전환으로 기대 변경: 프로필 0행(예전 "같은 학교 프로필 1행")."""
    n, email = run.alias(tools.mail_base(run.cfg)[1].upper())
    return _signed_up_without_profile(run, '대문자 도메인 가입', n, email)


def _rejected(run, domain, expected=REJECTED):
    check = Check()
    _, email = run.alias(domain)
    check.reply('가입 요청', _otp(run, email), 422, expected)
    _no_user(run, email, check)
    return check.result()


def auth_24(run):
    """등록된 시험 메일 도메인의 + 별칭으로 번호를 요청하면 훅이 별칭 문구로 거절한다(10-18 보안) — 메일도 계정도 생기지 않는다."""
    return _rejected(run, None, ALIAS_REJECTED)


def _alias_otp(case):
    """별칭으로 번호를 요청하는 가설. 막혀 있으면 번호 요청 · 계정 · 앱 모두 전에 blocked(area1_b2._same_mail 과 같은 틀)."""
    @functools.wraps(case)
    def guarded(run, *args):
        if not ALIAS_OTP:
            raise Blocked(ALIAS_OTP_BLOCKED)
        return case(run, *args)
    return guarded


def auth_03(run):
    return _rejected(run, 'example.com')


def auth_04(run):
    return _rejected(run, f"mail.{tools.mail_base(run.cfg)[1]}")


def auth_06(run):
    check = Check()
    url, body = f"{run.cfg['API_BASE_URL']}/hooks/before-user-created", {'user': {'email': 'e2e@example.com'}}
    check.reply('서명 없음', tools.call('POST', url, None, body), 401, 'invalid signature')
    forged = {'webhook-id': f'msg_{uuid.uuid4().hex}', 'webhook-timestamp': str(int(time.time())),
              'webhook-signature': 'v1,' + base64.b64encode(bytes(32)).decode()}
    check.reply('틀린 서명', tools.call('POST', url, forged, body), 401, 'invalid signature')
    return check.result()


def auth_13(run):
    """관리자 생성이 가입 훅을 타는지 모른다(T1). 소셜 로그인 전환 뒤 가입 트리거는 email 방식을 막지 않고 건너뛰므로
    (예전에는 등록 안 된 도메인이면 트리거가 오류를 냈다) 막을 수 있는 것은 훅 하나다 — 훅의 거절 문구가 아니면 fail."""
    check = Check()
    _, email = run.alias('example.com')
    status, body = tools.admin(run.cfg, run.key, 'POST', 'users', {'email': email, 'email_confirm': True})
    check.that(status >= 400, f'관리자 생성이 {status} 로 성공 — 훅이 관리자 생성을 안 탄다')
    check.that(status < 400 or REJECTED in str(_detail(body)), f'{status} 이지만 훅의 거절 문구가 아님: {_detail(body)}')
    _no_user(run, email, check)
    return check.result('가입 훅이 막음')


def gate_06(run):
    check = Check()
    account = run.account('gate_done')
    _patch(run, f"profiles?id=eq.{account['id']}", {'status': 'suspended'})
    cards = _api(run, 'GET', '/cards/today', account['token'])
    check.reply('카드', cards, 403, '이용이 제한된 계정이에요')
    check.that(cards.headers.get('x-account-status') == 'suspended', f"X-Account-Status {cards.headers.get('x-account-status')}")
    check.reply('인증 상태', _api(run, 'GET', '/me/verification-status', account['token']), 200)
    return check.result()


def gate_15(run):
    check = Check()
    account = run.account('new')
    check.reply('필수 하나', _api(run, 'POST', '/me/consents', account['token'], {'agreed': ['terms']}), 400,
                '필수 항목에 모두 동의해 주세요')
    check.reply('안 받는 항목', _api(run, 'POST', '/me/consents', account['token'],
                                    {'agreed': ['terms', 'privacy', 'sensitive_religion']}), 422)
    rows = _rows(run, f"user_consents?profile_id=eq.{account['id']}&select=kind")
    check.that(not rows, f'user_consents {len(rows)}행')
    return check.result()


def _form(run, path, token, fields, file, **options):
    """multipart 한 번 — [file] = (칸 이름, 파일 이름, 바이트)."""
    boundary = uuid.uuid4().hex
    parts = [f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode() for k, v in fields.items()]
    name, filename, data = file
    parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"; filename="{filename}"\r\n'
                 f'Content-Type: image/jpeg\r\n\r\n'.encode() + data + f'\r\n--{boundary}--\r\n'.encode())
    return tools.call('POST', f"{run.cfg['API_BASE_URL']}{path}", {'Authorization': f'Bearer {token}'},
                      raw=(b''.join(parts), f'multipart/form-data; boundary={boundary}'), **options)


def gate_16(run):
    """학생증 제출 경로는 없어졌다(학생증 제거 10-17) — 옛 앱이 보내는 요청 그대로 404, 파일 · 시도 행도 안 생긴다."""
    check = Check()
    account = run.account('new')
    reply = _form(run, '/student-verification', account['token'], {'real_name': '홍길동'}, ('photo', 'id.jpg', TINY_JPEG))
    check.reply('옛 학생증 제출', reply, 404)
    files = list(tools.storage_paths(run.cfg, run.key, 'student-id-temp', account['id']))
    check.that(not files, f'student-id-temp 파일 {len(files)}개')
    rows = _rows(run, f"student_verification_attempts?profile_id=eq.{account['id']}&select=id")
    check.that(not rows, f'attempts {len(rows)}행')
    return check.result()


def gate_20(run):
    """E-GATE-17 계정(온보딩 끝, 옛 판 동의만)은 홈 계정이라 묶음 2다 — 학과까지 마친 계정으로 대신한다.
    user_consents 는 고치지 않는 기록이라 서비스 키도 update 권한이 없다(20260929010000:22-23).
    그래서 판을 바꾸지 않고 옛 판 행을 처음부터 넣는다. /school-info 는 동의 · 학생증을 안 보므로(get_caller) 그다음에 학과를 넣는다."""
    check = Check()
    account = run.account('new')
    status, body = tools.rest(run.cfg, run.key, 'POST', 'user_consents',
                              [{'profile_id': account['id'], 'kind': k, 'version': '2026-09-01'} for k in ('privacy', 'terms')])
    if status >= 300:
        raise Blocked(f'옛 판 동의 넣기 {status} {body}')
    reply = _api(run, 'POST', '/school-info', account['token'],
                 {'department': '컴퓨터공학과', 'student_number': '21', 'academic_status': 'undergraduate'})
    if reply[0] >= 300:
        raise Blocked(f'학과 저장 {reply[0]} {reply[1]}')
    check.reply('다음 단계', _api(run, 'GET', '/profile-onboarding/next-step', account['token']), 403, CONSENT_REQUIRED)
    check.reply('카드', _api(run, 'GET', '/cards/today', account['token']), 200)
    return check.result()


def gate_50(run):
    """학생증은 관문이 아니다(학생증 제거 10-17) — 학생증 상태가 none 이든 옛 대기(pending) 행이 남았든 학과 전이면 학과 관문에 막힌다.
    대기 행은 공장 단계가 없어져 가설이 그 칸만 직접 쓴다(운영에 남은 옛 계정과 같은 모양)."""
    check = Check()
    for label, state in (('none', None), ('pending', 'pending')):
        account = run.account('consented')
        if state:
            _patch(run, f"profiles?id=eq.{account['id']}", {'student_verification': state})
        for path in ('/cards/today', '/home/summary', '/profile-onboarding/next-step'):
            check.reply(f'{label} {path}', _api(run, 'GET', path, account['token']), 403, DEPARTMENT_REQUIRED)
        token = f"e2e-fake-{account['n']}"
        try:
            reply = _api(run, 'POST', '/cards/push-tokens', account['token'], {'token': token, 'platform': 'android'})
            check.reply(f'{label} 알림 토큰', reply, 200)
            check.that(reply[1] == {'ok': True}, f'{label} 알림 토큰 본문 {reply[1]}')
        finally:
            # FCM 400 은 죽은 토큰으로 안 쳐서 남는다 — 가짜 토큰은 바로 지운다.
            _api(run, 'DELETE', f'/cards/push-tokens/{token}', account['token'])
    return check.result()


def gate_51(run):
    """학생증 없이 학교 메일 인증만 한 계정도 학과를 저장할 수 있다(학생증 제거 10-17 — /school-info 의 학생증 검사가 빠졌다)."""
    check = Check()
    account = run.account('consented')
    check.reply('학과 저장', _api(run, 'POST', '/school-info', account['token'],
                                {'department': '컴퓨터공학과', 'student_number': '21', 'academic_status': 'undergraduate'}), 200)
    rows = _rows(run, f"profiles?id=eq.{account['id']}&select=major")
    check.that(rows and rows[0]['major'] == '컴퓨터공학과', f'major {rows}')
    return check.result()


def gate_55(run):
    check = Check()
    account = run.account('consented')  # 학교 메일 인증 · 동의까지 — 이제 바로 다음 관문이 학과다
    check.reply('카드', _api(run, 'GET', '/cards/today', account['token']), 403, DEPARTMENT_REQUIRED)
    return check.result()


def onb_08(run):
    check = Check()
    account = run.account('gate_done')
    year = datetime.now(SEOUL).year
    check.reply('너무 어림', _api(run, 'POST', '/profile-onboarding/basic-info', account['token'],
                                {**tools.basic_info(), 'birth_year': year - 18}), 422, contains=f'{year - 19}년생부터 가입할 수 있어요')
    check.reply('1949', _api(run, 'POST', '/profile-onboarding/basic-info', account['token'],
                            {**tools.basic_info(), 'birth_year': 1949}), 422, INVALID_INPUT)
    rows = _rows(run, f"profiles?id=eq.{account['id']}&select=nickname")
    check.that(rows and rows[0]['nickname'] is None, f'nickname {rows}')
    return check.result()


def onb_14(run):
    """번호는 암호문으로 저장된다(사용자 결정 8) — 평문 '+8210…' 대신 '암호문이 채워졌다' 를 본다."""
    check = Check()
    account = run.account('gate_done')
    check.reply('유선 번호', _api(run, 'POST', '/profile-onboarding/basic-info', account['token'],
                                {**tools.basic_info(), 'phone_number': '02-123-4567'}), 422, PHONE_INVALID)
    phone = tools.basic_info()['phone_number'].replace('010-', '+82 10-')
    check.reply('+82 번호', _api(run, 'POST', '/profile-onboarding/basic-info', account['token'],
                               {**tools.basic_info(), 'phone_number': phone}), 200)
    rows = _rows(run, f"profile_private?profile_id=eq.{account['id']}&select=phone_number")
    stored = rows[0]['phone_number'] if rows else None
    check.that(stored and '+8210' not in str(stored), f'phone_number {stored!r}')
    return check.result()


def onb_29(run):
    check = Check()
    account = run.account('basic')
    trials = ((['없는태그', '카페가기', '자전거'], '목록에 없는 태그'),
              (['카페가기', '카페가기', '자전거'], '같은 태그를 두 번 고를 수 없어요'),
              (['카페가기', '자전거'], '최소 3개를 골라야 해요'),
              (['카페가기', '자전거', '패션', '반려동물', '술', '산책'], '최대 5개까지 고를 수 있어요'))
    for tags, message in trials:
        check.reply(f'태그 {len(tags)}개', _api(run, 'POST', '/profile-onboarding/interests', account['token'], {'tags': tags}),
                    422, contains=message)
    rows = _rows(run, f"profiles?id=eq.{account['id']}&select=interest_tags")
    check.that(rows and not rows[0]['interest_tags'], f'interest_tags {rows}')
    return check.result()


def onb_32(run):
    """매번 바로 행 수를 본다 — 답을 먼저 넣고 종교를 나중에 저장하면 마지막 줄에서 행이 남는다."""
    check = Check()
    account = run.account('basic')
    answers = {str(axis): 0.5 for axis in range(1, 10)}
    trials = (('값 0.3', {**answers, '1': 0.3}, 'none'), ('축 10', {**answers, '10': 0.5}, 'none'), ('없는 종교', answers, 'jedi'))
    for label, given, religion in trials:
        check.reply(label, _api(run, 'POST', '/profile-onboarding/survey', account['token'],
                                {'answers': given, 'religion': religion, 'is_smoker': False}), 422, INVALID_INPUT)
        rows = _rows(run, f"survey_answers?profile_id=eq.{account['id']}&select=axis")
        check.that(not rows, f'{label} 뒤 survey_answers {len(rows)}행')
    return check.result()


def onb_45(run):
    check = Check()
    account = run.account('basic')
    base = {'preferred_age_min': 20, 'preferred_age_max': 30, 'preferred_animal_types': ['dog'], 'preferred_impression_types': ['kind']}
    trials = (('나이 거꾸로', {**base, 'preferred_age_min': 30, 'preferred_age_max': 20}, INVALID_INPUT),
              ('얼굴상 4개', {**base, 'preferred_animal_types': ['dog', 'cat', 'fox', 'bear']}, None),
              ('얼굴상 0개', {**base, 'preferred_animal_types': []}, None))
    for label, body, detail in trials:
        check.reply(label, _api(run, 'POST', '/profile-onboarding/ideal-conditions', account['token'], body), 422, detail)
    rows = _rows(run, f"profiles?id=eq.{account['id']}&select=preferred_age_min")
    check.that(rows and rows[0]['preferred_age_min'] is None, f'preferred_age_min {rows}')
    return check.result()


def onb_69(run):
    check = Check()
    account = run.account('consented')  # 학과 전 — 추천 코드도 관문(get_verified_caller) 뒤다
    check.reply('추천 코드', _api(run, 'POST', '/referral/redeem', account['token'], {'code': 'ABCDEF'}), 403, DEPARTMENT_REQUIRED)
    return check.result()


CASES = {
    'E-AUTH-01': _alias_otp(auth_01), 'E-AUTH-02': _alias_otp(auth_02), 'E-AUTH-03': auth_03, 'E-AUTH-04': auth_04,
    'E-AUTH-06': auth_06,
    'E-AUTH-13': auth_13, 'E-GATE-06': gate_06, 'E-GATE-15': gate_15, 'E-GATE-16': gate_16, 'E-GATE-20': gate_20,
    'E-GATE-50': gate_50, 'E-GATE-51': gate_51, 'E-GATE-55': gate_55, 'E-ONB-08': onb_08, 'E-ONB-14': onb_14,
    'E-ONB-29': onb_29, 'E-ONB-32': onb_32, 'E-ONB-45': onb_45, 'E-ONB-69': onb_69,
    'E-AUTH-24': auth_24,  # 학교 메일 + 별칭 금지(10-18 보안) — 시나리오 md 에 줄 추가 필요
}
BUNDLES = {'area1-b1': list(CASES)}


def attempt(run, case):
    """가설 하나. 준비가 안 되면 blocked."""
    try:
        return CASES[case](run)
    except Blocked as e:
        return 'blocked', str(e)


# ── 폰 가설 34 중 33(E-ONB-05 는 두 기기라 묶음 6 · E-GATE-30~32 는 학생증 제거 10-17 로 뺌) ─────────────────────────────────────────────────────────────────────────────────
# 함수 하나 `(run, phone) -> (결과, 메모)`. phone(**일감) 은 앱을 한 번 새로 켜 같은 번호의 앱 쪽
# (frontend/integration_test/area1.dart)을 돌리고 앱이 한 말(dict, 답이 없으면 None)을 돌려준다. 일감 키:
#   token_hash  관리자 generate_link 1회용 토큰 — 앱이 이것으로 로그인한다(없으면 로그아웃 상태 = 시작 화면 'start' 로 시작)
#   fresh=False 앱이 저장된 세션을 그대로 쓴다(재시작 가설). 기본은 앞 세션을 지우고 시작
#   expect      도착해야 할 화면 이름(앱 쪽 `screens` 의 키)
#   limit       기다릴 초(없으면 다시 켠 경우 5, 새로 켠 경우 30) — 느린 에뮬 가설만 넓힌다
# 화면을 누르고 보는 판정은 앱이 하고, 여기서는 계정을 준비하고 DB 에 남은 것을 본다.

PHONE_SKIPPED = {'E-ONB-05': '두 기기가 1초 안에 같이 눌러야 한다 — 묶음 6(area1-b6, A폰 + B에뮬)에서'}


class Phone:
    """[tools.Run.phone] 을 가설 하나에 묶는다 — 일감에 번호를 붙이고, 맨 위 화면을 볼 수 있게 한다."""

    def __init__(self, run, hub, serial, case):
        self.run, self.hub, self.serial, self.case = run, hub, serial, case

    def __call__(self, midway=None, **job):
        return self.run.phone(self.hub, self.serial, {'case': self.case, **job}, midway=midway)

    def top(self):
        return next((line.strip() for line in tools.adb(self.serial, 'shell', 'dumpsys', 'activity', 'activities').splitlines()
                     if 'topResumedActivity' in line or 'mResumedActivity' in line), '')


def _app(check, said, label='앱'):
    """앱이 한 말을 판정에 넣는다. 앱이 막혔다고 하면(blocked) 가설도 blocked."""
    if said is None:
        check.problems.append(f'{label}: 시간 안에 답하지 않음')
        return {}
    if said.get('result') == 'blocked':
        raise Blocked(f"{label}: {said.get('note', '')}")
    if said.get('result') != 'pass':
        check.problems.append(f"{label}: {said.get('note') or said.get('result')}")
    return said


def _signed_in(run, stage):
    """[stage] 계정과, 앱이 그 계정으로 로그인할 1회용 토큰."""
    account = run.account(stage)
    return account, run.link(account['email'])


def _plain(phone, **job):
    return phone(**job)


def _texting_setup(run):
    """문자 인증을 거치는 가설의 준비 → (시험 번호, 서버 로그 읽개). 계정을 만들기 전에 부른다.
    운영이면 [Blocked](인증번호 받기를 누르지 않는다) · 시험 번호나 서버 로그 파일을 모르면 [Blocked] · 로컬 DB 의 인증 줄 · 묶임을 비운다."""
    phone_sms.require_local(run.cfg)
    number = _phone_number()
    log = phone_sms.CodeLog(phone_sms.server_log(run.cfg), number[-4:])
    phone_sms.reset(run)
    return number, log


def _texting(run):
    """[_texting_setup] 을 하고 앱을 켜는 함수 `launch(phone, **job)` 를 돌려준다. launch 는 일감에 시험 번호를 싣고,
    앱이 `code` 에서 멈추면 서버 로그에서 읽은 인증번호를 건넨다(e2e/phone_sms.py)."""
    number, log = _texting_setup(run)

    def launch(phone, **job):
        return phone(midway=lambda said: {'code': log.next_code()}, phone=number, **job)
    return launch


def _on_phone(stage, texting=False, **job):
    """계정 하나를 [stage] 로 만들어 앱에서 돌린다 — 판정은 앱이 다 한다. [texting] 이면 앱이 시험 번호로 문자 인증을 거친다."""
    def case(run, phone):
        check = Check()
        launch = _texting(run) if texting else _plain
        _, token = _signed_in(run, stage)
        _app(check, launch(phone, token_hash=token, **job))
        return check.result()
    return case


def _nickname():
    """대문자로 시작하는 영문 5자 — 대소문자만 바꾼 이름이 같은 이름으로 막히는지 볼 때도 쓴다."""
    return random.choice(string.ascii_uppercase) + ''.join(random.choices(string.ascii_lowercase, k=4))


def _phone_number():
    """문자가 나갈 수 있는 곳에 쓰는 번호 — 시험 번호 하나뿐이다(무작위 번호는 남의 폰에 문자가 간다). 읽는 곳: e2e/phone_sms.py.
    무작위 번호가 남은 자리는 문자가 안 나가는 곳뿐이다 — 계정 공장의 API 저장(tools.basic_info) · 04-1 에 치기만 하고 받기는 안 누르는 가설."""
    return phone_sms.test_phone()


def _basic(run, account, **override):
    """04-1 을 API 로 채운다(닉네임 등을 정해서)."""
    reply = _api(run, 'POST', '/profile-onboarding/basic-info', account['token'], {**tools.basic_info(), **override})
    if reply[0] >= 300:
        raise Blocked(f'기본 정보 저장 {reply[0]} {_detail(reply[1])}')


def _one(run, path):
    rows = _rows(run, path)
    return rows[0] if rows else {}


def _at(text):
    return datetime.fromisoformat(text.replace('Z', '+00:00'))


def p_auth_05(run, phone):
    """소셜 로그인 전환 뒤 02 는 로그인한 계정의 학교 메일 인증이다 — 학교 메일 인증 전 계정(needs_school_email)으로 로그인시켜
    02 에서 등록 안 된 도메인을 넣는다. 훅이 거절하므로 임시 계정이 생기면 안 된다(생겼으면 바로 지운다)."""
    check = Check()
    _, token = _signed_in(run, 'needs_school_email')
    _, email = run.alias('example.com')
    _app(check, phone(token_hash=token, email=email))
    _no_user(run, email, check)
    return check.result()


def p_auth_16(run, phone):
    """02 → 03 에서 틀린 코드(학교 메일 인증 전 계정으로 로그인해 02 에 간다). 앱이 실제로 코드를 요청한다 — 테스트대학 메일함에
    메일 1통이 간다(읽지 않음). 번호 요청이 만든 email 방식 임시 계정은 뒷정리 목록에 적는다."""
    check = Check()
    _, token = _signed_in(run, 'needs_school_email')
    n, email = run.alias()
    _app(check, phone(token_hash=token, email=email))
    _signed_up(run, n, email, check)  # 요청으로 생긴 임시 계정을 뒷정리 목록에
    return check.result()


def p_auth_17(run, phone):
    """시나리오는 기기 둘 · force-stop — A폰 한 대, run-as kill 로 끈다(force-stop 은 FCM 을 멈춘다)."""
    check = Check()
    for stage, screen in (('new', 'consent'), ('consented', '3c'), ('basic', '04-1b')):
        _, token = _signed_in(run, stage)
        _app(check, phone(token_hash=token, expect=screen), f'{stage} 첫 로그인')
        _app(check, phone(fresh=False, expect=screen), f'{stage} 다시 켬')
    return check.result()


def p_auth_20(run, phone):
    check = Check()
    account, token = _signed_in(run, 'consented')
    _app(check, phone(token_hash=token, expect='3c'), '로그인')  # 동의 다음은 3c(10-17 학생증 제거로 3b 가 없다)
    out = tools.call('POST', f"{run.cfg['SUPABASE_URL']}/auth/v1/logout?scope=global",
                     {'apikey': run.cfg['SUPABASE_ANON_KEY'], 'Authorization': f"Bearer {account['token']}"})
    if out[0] >= 300:
        raise Blocked(f'전체 로그아웃 {out[0]}')
    _app(check, phone(fresh=False, expect='start'), '다시 켬')  # 로그아웃 상태의 첫 화면(소셜 로그인 전환 뒤 시작 화면)
    return check.result()


def p_auth_21(run, phone):
    """X 는 시나리오의 '온보딩 끝' 대신 04-1b 계정 — 홈 계정은 묶음 2다. 앞 계정 상태를 안 물려받는지는 같다."""
    check = Check()
    _, first = _signed_in(run, 'basic')
    _, second = _signed_in(run, 'new')
    _app(check, phone(token_hash=first, second=second))
    return check.result()


def p_gate_02(run, phone):
    check = Check()
    for stage, screen in (('consented', '3c'), ('gate_done', '04-1')):  # 학생증 단계(3b)는 10-17 에 없어졌다
        _, token = _signed_in(run, stage)
        _app(check, phone(token_hash=token, expect=screen), stage)
    return check.result()


def p_gate_03(run, phone):
    """동의 전 · 학과 전 · 온보딩 중 · 홈 계정 넷(홈은 묶음 2 의 계정 공장 home 단계)."""
    check = Check()
    for stage in ('new', 'consented', 'basic', 'home'):
        account, token = _signed_in(run, stage)
        _patch(run, f"profiles?id=eq.{account['id']}", {'status': 'suspended'})
        _app(check, phone(token_hash=token), stage)
    return check.result()


def _consents(run, account_id):
    return _rows(run, f'user_consents?profile_id=eq.{account_id}&select=kind,version')


def p_gate_08(run, phone):
    check = Check()
    account, token = _signed_in(run, 'new')
    _app(check, phone(token_hash=token))
    rows = _consents(run, account['id'])
    check.that(sorted((r['kind'], r['version']) for r in rows) == [('privacy', CONSENT_VERSION), ('terms', CONSENT_VERSION)],
               f'user_consents {rows}')
    settings = _one(run, f"notification_settings?profile_id=eq.{account['id']}&select=marketing")
    check.that(not settings.get('marketing'), f'marketing {settings}')
    return check.result()


def p_gate_09(run, phone):
    check = Check()
    account, token = _signed_in(run, 'new')
    said = _app(check, phone(token_hash=token))
    settings = _one(run, f"notification_settings?profile_id=eq.{account['id']}&select=marketing,marketing_consented_at")
    check.that(settings.get('marketing') is True, f'marketing {settings}')
    if said.get('tapped_at') and settings.get('marketing_consented_at'):
        gap = abs((_at(settings['marketing_consented_at']) - _at(said['tapped_at'])).total_seconds())
        check.that(gap <= 60, f"동의 시각이 누른 시각과 {gap:.0f}초 차이")
    else:
        check.that(False, f"시각 없음 — 앱 {said.get('tapped_at')} · 서버 {settings.get('marketing_consented_at')}")
    return check.result()


def p_gate_11(run, phone):
    """앱은 "보기" 를 누르자마자 pass 를 말한다 — 브라우저가 뜨면 앱 프레임이 멎어 앱 쪽에선 기다릴 수 없다.
    그래서 브라우저가 맨 위로 오는지는 여기서 1초 간격으로 10번까지 본다(처음 여는 브라우저는 5초를 넘기기도 한다)."""
    check = Check()
    _, token = _signed_in(run, 'new')
    _app(check, phone(token_hash=token))
    top = ''
    for _ in range(10):
        top = phone.top()
        if top and tools.PACKAGE not in top:
            break
        time.sleep(1)
    check.that(top and tools.PACKAGE not in top, f'맨 위 화면이 브라우저가 아님: {top or "못 읽음"}')
    return check.result()


def p_gate_13(run, phone):
    check = Check()
    account, token = _signed_in(run, 'new')
    _app(check, phone(token_hash=token))
    rows = _consents(run, account['id'])
    check.that(len(rows) == 2, f'user_consents {len(rows)}행')
    return check.result()


def p_gate_52(run, phone):
    check = Check()
    account, token = _signed_in(run, 'consented')  # 3c 계정 — 동의 다음이 바로 3c 다(학생증 제거 10-17)
    university = _one(run, f"profiles?id=eq.{account['id']}&select=university_id").get('university_id') or _test_university(run)
    name = _one(run, f'universities?id=eq.{university}&select=name').get('name')
    if not name:
        raise Blocked('테스트대학 이름을 못 읽음')
    _app(check, phone(token_hash=token, university=name))
    return check.result()


def p_gate_54(run, phone):
    check = Check()
    account, token = _signed_in(run, 'consented')  # 3c 계정 — 동의 다음이 바로 3c 다(학생증 제거 10-17)
    _app(check, phone(token_hash=token))
    saved = _one(run, f"profiles?id=eq.{account['id']}&select=major,student_number")
    check.that(saved.get('major') == '컴퓨터공학과' and saved.get('student_number') == '21', f'profiles {saved}')
    return check.result()


def p_gate_56(run, phone):
    """관문 앞 등록(A7) — 3c 에서 10초 기다린 뒤 1행, 저장해 관문이 열린 뒤 다시 켜도 같은 1행."""
    check = Check()
    account, token = _signed_in(run, 'consented')  # 3c 계정 — 동의 다음이 바로 3c 다(학생증 제거 10-17)
    tokens = f"push_tokens?profile_id=eq.{account['id']}&select=token"
    _app(check, phone(token_hash=token), '3c 도착')
    before = _rows(run, tokens)
    check.that(len(before) == 1, f'저장 전 push_tokens {len(before)}행')
    _app(check, phone(fresh=False), '저장')
    after = _rows(run, tokens)
    check.that(after == before, f'저장 뒤 push_tokens {after}(전 {before})')
    return check.result()


def p_onb_03(run, phone):
    check = Check()
    nickname = _nickname()
    _basic(run, run.account('gate_done'), nickname=nickname)
    _, token = _signed_in(run, 'gate_done')
    _app(check, phone(token_hash=token, nickname=nickname))
    return check.result()


def p_onb_04(run, phone):
    check = Check()
    account = run.account('gate_done')
    nickname = _nickname()
    _basic(run, account, nickname=nickname)
    _patch(run, f"profile_private?profile_id=eq.{account['id']}", {'phone_number': None})
    _app(check, phone(token_hash=run.link(account['email']), nickname=nickname))
    return check.result()


def p_onb_06(run, phone):
    return _on_phone('gate_done', texting=True, year=datetime.now(SEOUL).year - 19)(run, phone)


def _phone_stored(run, account_id, number, check):
    """번호는 암호문으로 저장된다(사용자 결정 8) — 평문이 안 보이고 암호문 · 지인 대조 해시가 채워졌는지만 본다.
    판정 문구에 저장된 값을 적지 않는다 — 평문이면 시험 번호가 결과 파일에 남는다."""
    row = _one(run, f'profile_private?profile_id=eq.{account_id}&select=phone_number,phone_hmac')
    digits = number.replace('-', '')[1:]  # 010… → 10…(+82 뒤 모양)
    check.that(row.get('phone_number') and digits not in str(row['phone_number']), 'phone_number 가 비었거나 암호화되지 않은 채 저장됨')
    check.that(bool(row.get('phone_hmac')), 'phone_hmac 비어 있음')


def p_onb_11(run, phone):
    check = Check()
    launch = _texting(run)
    account, token = _signed_in(run, 'gate_done')
    _app(check, launch(phone, token_hash=token))
    _phone_stored(run, account['id'], _phone_number(), check)
    return check.result()


def p_onb_13(run, phone):
    check = Check()
    _, token = _signed_in(run, 'gate_done')
    _app(check, phone(token_hash=token), '앱')
    # 가입 번호는 010 + 8자리만이다(2026-10-15 대장 지시, 전화번호_인증 §8 결정 1 추천안) — 옛 10자리는 API 로 넣어도 막힌다.
    account = run.account('gate_done')
    check.reply('API 10자리', _api(run, 'POST', '/profile-onboarding/basic-info', account['token'],
                                  {**tools.basic_info(), 'phone_number': '011-123-4567'}), 422, PHONE_INVALID)
    row = _one(run, f"profile_private?profile_id=eq.{account['id']}&select=phone_number,phone_hmac")
    check.that(not row.get('phone_number') and not row.get('phone_hmac'), f'막힌 번호가 저장됨 {row!r}')
    return check.result()


def _mbti_empty(run, phone):
    check = Check()
    launch = _texting(run)  # E-ONB-16 · 17 은 둘 다 문자 인증을 거쳐 "다음" 을 누른다
    account, token = _signed_in(run, 'gate_done')
    _app(check, launch(phone, token_hash=token))
    saved = _one(run, f"profiles?id=eq.{account['id']}&select=mbti")
    check.that(saved.get('mbti') is None, f'mbti {saved}')
    return check.result()


def p_onb_18(run, phone):
    check = Check()
    account, token = _signed_in(run, 'basic')
    _app(check, phone(token_hash=token, kakao='  cm_test  '))
    saved = run.read_private(account['id'])['kakao_id']
    check.that(saved == 'cm_test', f'kakao_id {saved!r}')
    return check.result()


PHONE = {
    'E-AUTH-05': p_auth_05, 'E-AUTH-16': _alias_otp(p_auth_16), 'E-AUTH-17': p_auth_17, 'E-AUTH-20': p_auth_20, 'E-AUTH-21': p_auth_21,
    'E-GATE-01': _on_phone('new'), 'E-GATE-02': p_gate_02, 'E-GATE-03': p_gate_03, 'E-GATE-07': _on_phone('new'),
    'E-GATE-08': p_gate_08, 'E-GATE-09': p_gate_09, 'E-GATE-10': _on_phone('new'), 'E-GATE-11': p_gate_11,
    'E-GATE-13': p_gate_13, 'E-GATE-14': _on_phone('new'), 'E-GATE-52': p_gate_52,  # E-GATE-30~32(3b 실명 칸)는 10-17 에 뺐다
    'E-GATE-53': _on_phone('consented'), 'E-GATE-54': p_gate_54, 'E-GATE-56': p_gate_56,
    'E-ONB-01': _on_phone('gate_done'), 'E-ONB-02': _on_phone('gate_done'), 'E-ONB-03': p_onb_03, 'E-ONB-04': p_onb_04,
    'E-ONB-06': p_onb_06, 'E-ONB-07': _on_phone('gate_done', texting=True), 'E-ONB-10': _on_phone('gate_done', texting=True), 'E-ONB-11': p_onb_11,
    'E-ONB-12': _on_phone('gate_done'), 'E-ONB-13': p_onb_13, 'E-ONB-15': _on_phone('gate_done'), 'E-ONB-16': _mbti_empty,
    'E-ONB-17': _mbti_empty, 'E-ONB-18': p_onb_18,
    # 소셜 로그인 전환으로 더한 가설 — 동의 화면에서 로그아웃하면 시작 화면 · 소셜 버튼(카카오 → 구글, 애플 없음). 판정은 앱이 다 한다.
    'E-AUTH-23': _on_phone('new'),
}
BUNDLES['area1-b1-phone'] = list(PHONE)


def attempt_phone(run, case, phone):
    """폰 가설 하나. 계정 준비가 안 되거나 앱이 막혔다고 하면 blocked."""
    try:
        result = PHONE[case](run, phone)
    except Blocked as e:
        return 'blocked', str(e)
    if result[0] == 'fail' and getattr(phone, 'serial', None):
        run.shot(phone.serial, case)
    return result

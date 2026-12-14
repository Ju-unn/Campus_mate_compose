"""영역 1 계정 공장 · 뒷정리 · API 가설 시험 — 운영 없이 가짜 HTTP 로 돈다. 저장소 루트에서 `python -m unittest e2e.test_area1`."""

import json
import re
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest import mock
from urllib.parse import parse_qsl, urlsplit

from e2e import area1, tools
from e2e.tools import Blocked, Reply, Run

CFG = {'SUPABASE_URL': 'https://sb.test', 'SUPABASE_ANON_KEY': 'anon', 'API_BASE_URL': 'https://api.test',
       'E2E_MAIL_BASE': 'base@gmail.com'}
SV = '학생증 인증을 먼저 끝내 주세요'  # 옛 서버(학생증 제거 10-17 전) 문구 — 이제 이 답이 오면 fail 이다
DEPT = '학과 정보를 먼저 입력해 주세요'  # 서버 errors.DEPARTMENT_REQUIRED — 학생증 관문이 빠져 학과 관문이 먼저 막는다
INVALID = '입력한 값을 다시 확인해 주세요'
PHONE_INVALID = {'detail': '올바른 휴대폰 번호를 입력해 주세요', 'code': 'phone_number_invalid'}  # 서버 errors.PHONE_NUMBER_INVALID · CODE_PHONE_NUMBER_INVALID
REJECT = {'msg': '등록되지 않은 학교 메일이에요'}  # 서버 errors.SCHOOL_EMAIL_UNKNOWN_DOMAIN
ALIAS_REJECT = {'msg': '학교 메일 원래 주소로 인증해 주세요'}  # 서버 errors.SCHOOL_EMAIL_ALIAS


def is_test_school_lookup(url):
    """tools.e2e_university 의 질의 — 지역 · 이름이 둘 다 맞을 때만. 같은 지역의 다른 학교 질의(area2_time_batch 의 닫힌 학교 찾기)는 아니다."""
    parts = urlsplit(url)
    query = dict(parse_qsl(parts.query))
    return parts.path == '/rest/v1/universities' and query.get('region_group') == 'eq.e2e' and query.get('name') == 'eq.테스트대학'


def with_private_key(case):
    """실명 · 카톡 아이디 RPC 의 키(환경 변수) — 시험 동안만 가짜 값으로 둔다(Run.read_private · seed_private)."""
    patcher = mock.patch.dict(tools.os.environ, {tools.PRIVATE_KEY_ENV: 'k'})
    patcher.start()
    case.addCleanup(patcher.stop)


class FakeServer:
    """운영 대신 답한다. routes[(메서드, 경로)] = Reply 또는 Reply 목록(차례로, 마지막은 계속). 나머지는 성공 기본값."""

    def __init__(self, routes=None):
        self.routes = {k: list(v) if isinstance(v, list) else v for k, v in (routes or {}).items()}
        self.calls = []
        self.urls = []
        self.raws = []  # (메서드, 주소, 바이트) — multipart · 파일 올리기
        self.headers = []  # (메서드, 경로, 헤더) — Prefer 같은 요청 머리를 본다
        self.users = []
        self._ids = 0  # 사용자를 지워도 id 가 다시 안 나오게

    def __call__(self, method, url, headers=None, body=None, raw=None, **options):
        path = urlsplit(url).path
        self.calls.append((method, path, body))
        self.urls.append((method, url))
        self.headers.append((method, path, dict(headers or {})))
        if raw:
            self.raws.append((method, url, raw[0]))
        route = self.routes.get((method, path))
        if isinstance(route, list):
            return route.pop(0) if len(route) > 1 else route[0]
        if route is not None:
            return route
        if (method, path) in (('POST', '/auth/v1/admin/users'), ('POST', '/auth/v1/otp')):
            self._ids += 1
            user = {'id': f'id-{self._ids}', 'email': body['email']}
            self.users.append(user)
            return Reply(200, user)
        if (method, path) == ('GET', '/auth/v1/admin/users'):
            return Reply(200, {'users': self.users})
        if path == '/auth/v1/admin/generate_link':
            return Reply(200, {'hashed_token': 'h'})
        if (method, path) == ('PATCH', '/rest/v1/user_consents'):
            # 운영과 같게 — service_role 은 select · insert 만 있다(20260929010000_create_user_consents.sql:22-23).
            return Reply(403, {'code': '42501', 'message': 'permission denied for table user_consents'})
        if path == '/auth/v1/verify':
            return Reply(200, {'access_token': 'tok'})
        if method == 'GET' and is_test_school_lookup(url):
            return Reply(200, [{'id': 'U'}])  # 시험 대학 = region_group 'e2e' 의 테스트대학 한 곳(tools.e2e_university)
        if method == 'GET' and path.startswith('/rest/v1/') or path.startswith('/storage/v1/object/list/'):
            return Reply(200, [])
        return Reply(200, None)

    def paths(self, method=None):
        return [p for m, p, _ in self.calls if method in (None, m)]


class Base(unittest.TestCase):
    KEPT = '00000000-0000-4000-8000-00000000000a'

    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        (self.root / 'KEEP.txt').write_text(f'MANUAL {self.KEPT}\n', encoding='utf-8')
        self.run = Run(self.root / 'area1-b1', 'b', cfg=CFG, key='svc')
        with_private_key(self)
        # E-AUTH-01 · 02 · 14 · 16 은 막혀 있다(AliasOtpBlockedTest) — 남겨 둔 판정은 켜고 본다
        alias_otp = mock.patch.object(area1, 'ALIAS_OTP', True)
        alias_otp.start()
        self.addCleanup(alias_otp.stop)

    def serve(self, routes=None):
        fake = FakeServer(routes)
        patcher = mock.patch.object(tools, 'call', fake)
        patcher.start()
        self.addCleanup(patcher.stop)
        return fake


class ReplyTest(unittest.TestCase):
    def test_unpacks_as_status_and_body_and_keeps_headers_case_insensitive(self):
        reply = Reply(403, {'detail': 'x'}, {'X-Account-Status': 'suspended'})
        status, body = reply
        self.assertEqual((status, body), (403, {'detail': 'x'}))
        self.assertEqual(reply.headers.get('x-account-status'), 'suspended')


class AliasTest(Base):
    def test_first_alias_is_1001_and_numbers_are_never_reused(self):
        self.assertEqual(self.run.alias(), (1001, 'base+e2e1001@gmail.com'))
        self.assertEqual(self.run.alias('example.com'), (1002, 'base+e2e1002@example.com'))
        # 다른 묶음 폴더 · 새 실행도 같은 번호표를 이어 쓴다.
        again = Run(self.root / 'area1-b2', 'b', cfg=CFG, key='svc')
        self.assertEqual(again.alias()[0], 1003)


class AccountTest(Base):
    def test_basic_account_walks_every_step_and_is_written_down_without_token(self):
        fake = self.serve()
        account = self.run.account('basic')

        self.assertEqual((account['email'], account['stage'], account['token']), ('base+e2e1001@gmail.com', 'basic', 'tok'))
        self.assertEqual(fake.paths('POST'), ['/auth/v1/admin/users', '/rest/v1/profiles', '/rest/v1/school_email_claims',
                                              '/auth/v1/admin/generate_link',
                                              '/auth/v1/verify', '/me/consents', '/school-info', '/profile-onboarding/basic-info'])
        # 학생증 단계는 없다(학생증 제거 10-17) — 학교 메일 인증 시각(프로필 행) + 학과(/school-info)면 관문을 지난다.
        self.assertEqual([b for m, p, b in fake.calls if (m, p) == ('PATCH', '/rest/v1/profiles')], [])
        profile = [b for m, p, b in fake.calls if (m, p) == ('POST', '/rest/v1/profiles')][0]
        self.assertTrue(profile['school_email_verified_at'])
        self.assertEqual([b['department'] for m, p, b in fake.calls if p == '/school-info'], ['컴퓨터공학과'])
        nickname = [b for m, p, b in fake.calls if p == '/profile-onboarding/basic-info'][0]['nickname']
        self.assertRegex(nickname, r'^[A-Za-z]{5}$')
        written = json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))
        self.assertEqual(written, [{'n': 1001, 'email': 'base+e2e1001@gmail.com', 'id': 'id-1', 'stage': 'basic',
                                    'at': written[0]['at']}])
        self.assertNotIn('tok', json.dumps(written))

    def test_there_is_no_student_id_stage_any_more(self):
        # 학생증 제거(10-17): 동의(consented) 다음이 바로 학과(gate_done)다. 옛 단계 이름은 계정을 만들기 전에 막는다.
        self.assertEqual(tools.STAGES[tools.STAGES.index('consented') + 2], 'gate_done')  # 사이는 곁가지 needs_school_email 뿐
        fake = self.serve()
        for gone in ('pending', 'verified'):
            with self.subTest(stage=gone), self.assertRaises(ValueError):
                self.run.account(gone)
        self.assertEqual(fake.users, [])

    def test_consented_account_stops_before_the_department(self):
        fake = self.serve()
        self.assertEqual(self.run.account('consented')['stage'], 'consented')
        self.assertEqual([b for m, p, b in fake.calls if (m, p) == ('PATCH', '/rest/v1/profiles')], [])
        self.assertNotIn('/school-info', fake.paths())

    # 소셜 로그인 전환(20261008010000 ⑤): 가입 트리거는 email 방식 계정에 프로필을 만들지 않는다 — 공장이 서비스 키로 대신 만든다.
    def _profile_rows(self, fake):
        return [b for m, p, b in fake.calls if (m, p) == ('POST', '/rest/v1/profiles')]

    # 추천인 코드 — 칸 기본값 generate_referral_code() 는 운영에서 서비스 키도 못 불러(403 42501) 공장이 직접 뽑는다.
    # 꼴은 profiles_referral_code_format(20260928010000_create_referrals.sql), 겹치면 profiles_referral_code_key 가 23505.
    CODE = r'^[A-HJ-NP-Z2-9]{6}$'
    TAKEN = Reply(409, {'code': '23505', 'message': 'duplicate key value violates unique constraint "profiles_referral_code_key"'})

    def test_a_taken_referral_code_is_drawn_again_and_the_account_goes_on(self):
        fake = self.serve({('POST', '/rest/v1/profiles'): [self.TAKEN, Reply(201, None)]})
        self.run.account('new')
        first, second = self._profile_rows(fake)
        self.assertNotEqual(first['referral_code'], second['referral_code'])
        self.assertRegex(second['referral_code'], self.CODE)
        self.assertEqual({k: v for k, v in first.items() if k != 'referral_code'},
                         {k: v for k, v in second.items() if k != 'referral_code'})
        self.assertIn('/auth/v1/verify', fake.paths())

    def test_referral_code_stops_after_five_taken_draws(self):
        fake = self.serve({('POST', '/rest/v1/profiles'): self.TAKEN})
        with self.assertRaisesRegex(Blocked, '프로필 만들기 409'):
            self.run.account('new')
        self.assertEqual(len({r['referral_code'] for r in self._profile_rows(fake)}), 5)
        self.assertNotIn('/auth/v1/verify', fake.paths())

    def test_referral_code_uses_only_the_databases_32_letters(self):
        sql = (tools.ROOT / 'supabase' / 'migrations' / '20260928010000_create_referrals.sql').read_text(encoding='utf-8')
        letters, = re.findall(r"substr\('([A-Z0-9]+)'", sql)
        self.assertEqual(letters, 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789')
        fake = self.serve()
        for _ in range(200):
            self.run._profile({'id': 'id-1'}, school_email=False)
        drawn = ''.join(r['referral_code'] for r in self._profile_rows(fake))
        self.assertEqual(set(drawn), set(letters))  # 0 · 1 · I · O 없이 32글자 모두(1200글자에서 하나라도 빠질 확률 ≈ 32·e⁻³⁸)

    def test_factory_makes_the_profile_itself_with_the_test_university_and_school_email_verified(self):
        fake = self.serve()
        before = datetime.now(timezone.utc)
        self.run.account('new')
        rows = self._profile_rows(fake)
        self.assertEqual(len(rows), 1)
        row = rows[0]
        self.assertEqual(sorted(row), ['id', 'referral_code', 'school_email_verified_at', 'university_id'])
        self.assertEqual((row['id'], row['university_id']), ('id-1', 'U'))
        self.assertRegex(row['referral_code'], self.CODE)
        at = datetime.fromisoformat(row['school_email_verified_at'])
        self.assertIsNotNone(at.tzinfo)
        self.assertLessEqual(abs((at - before).total_seconds()), 60)
        # 학교는 region_group 'e2e' 의 테스트대학 한 곳(area1._test_university 와 같은 질의)
        self.assertTrue(any(m == 'GET' and is_test_school_lookup(u) for m, u in fake.urls), fake.urls)
        # 두 번 불러도(재시도) 한 행 — ignore-duplicates 로 멱등
        prefer = [h.get('Prefer') for m, p, h in fake.headers if (m, p) == ('POST', '/rest/v1/profiles')]
        self.assertEqual(prefer, ['resolution=ignore-duplicates'])

    def test_profile_comes_right_after_the_account_and_before_any_sign_in(self):
        fake = self.serve()
        self.run.account('consented')
        posts = fake.paths('POST')
        self.assertEqual(posts[:4], ['/auth/v1/admin/users', '/rest/v1/profiles', '/rest/v1/school_email_claims',
                                     '/auth/v1/admin/generate_link'])

    def _claims(self, fake):
        return [b for m, p, b in fake.calls if (m, p) == ('POST', '/rest/v1/school_email_claims')]

    def test_factory_writes_one_claims_row_with_a_random_hash_and_the_profiles_school_and_time(self):
        # 탈퇴(account/router.py withdraw)가 claims 의 해시로 재가입 제한 행을 남기게 — 진짜 메일 HMAC 은 FastAPI 만 계산하므로 임의값.
        fake = self.serve()
        self.run.account('basic')
        profile, = self._profile_rows(fake)
        claims = self._claims(fake)
        self.assertEqual(len(claims), 1)
        claim = claims[0]
        self.assertEqual(sorted(claim), ['key_version', 'profile_id', 'provider', 'school_email_hmac', 'university_id', 'verified_at'])
        self.assertEqual((claim['profile_id'], claim['provider'], claim['key_version']), ('id-1', 'email', 1))
        self.assertEqual((claim['university_id'], claim['verified_at']), (profile['university_id'], profile['school_email_verified_at']))
        self.assertRegex(claim['school_email_hmac'], r'^\\x[0-9a-f]{64}$')  # bytea 32바이트(area1_b2 · area5_wd 와 같은 꼴)
        prefer = [h.get('Prefer') for m, p, h in fake.headers if (m, p) == ('POST', '/rest/v1/school_email_claims')]
        self.assertEqual(prefer, ['resolution=ignore-duplicates'])
        posts = fake.paths('POST')
        self.assertLess(posts.index('/rest/v1/profiles'), posts.index('/rest/v1/school_email_claims'))  # FK — 프로필이 먼저
        self.assertLess(posts.index('/rest/v1/school_email_claims'), posts.index('/auth/v1/verify'))

    def test_each_account_gets_its_own_hash(self):
        fake = self.serve()
        self.run.account('new')
        self.run.account('new')
        hashes = [c['school_email_hmac'] for c in self._claims(fake)]
        self.assertEqual(len(set(hashes)), 2)

    def test_failed_claims_insert_is_blocked_before_signing_in(self):
        fake = self.serve({('POST', '/rest/v1/school_email_claims'): Reply(409, {'message': 'conflict'})})
        with self.assertRaisesRegex(Blocked, '학교 메일 기록 409'):
            self.run.account('new')
        self.assertNotIn('/auth/v1/verify', fake.paths())

    def test_needs_school_email_account_has_no_claims_row(self):
        # 학교 메일 인증 전 — claims 는 university_id not null 이고, 있으면 complete_school_email_verification 이 already_verified 로 본다.
        fake = self.serve()
        self.run.account('needs_school_email')
        self.assertEqual(self._claims(fake), [])

    def test_claims_go_away_with_the_account_by_cascade_so_cleanup_is_unchanged(self):
        sql = (tools.ROOT / 'supabase' / 'migrations' / '20261008030000_create_school_email_claims.sql').read_text(encoding='utf-8')
        self.assertIn('profile_id uuid not null unique references public.profiles (id) on delete cascade', sql)
        self.assertIn("provider text not null check (provider in ('kakao', 'google', 'apple', 'email'))", sql)
        profiles = (tools.ROOT / 'supabase' / 'migrations' / '20260913054544_create_profiles.sql').read_text(encoding='utf-8')
        self.assertIn('id uuid primary key references auth.users (id) on delete cascade', profiles)

    def test_no_test_university_is_blocked_but_the_created_account_is_already_written(self):
        fake = self.serve({('GET', '/rest/v1/universities'): Reply(200, [])})
        with self.assertRaisesRegex(Blocked, '시험 대학'):
            self.run.account('new')
        self.assertEqual(self._profile_rows(fake), [])
        written = json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))
        self.assertEqual([(a['id'], a['stage']) for a in written], [('id-1', 'new')])

    def test_failed_profile_insert_is_blocked_before_signing_in(self):
        fake = self.serve({('POST', '/rest/v1/profiles'): Reply(409, {'message': 'conflict'})})
        with self.assertRaisesRegex(Blocked, '프로필 만들기 409'):
            self.run.account('new')
        self.assertEqual(len(self._profile_rows(fake)), 1)  # 코드 겹침(23505)이 아닌 409 는 다시 뽑지 않는다
        self.assertNotIn('/auth/v1/verify', fake.paths())
        written = json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))
        self.assertEqual([a['id'] for a in written], ['id-1'])

    def test_needs_school_email_account_has_a_profile_before_school_email_and_has_consented(self):
        # 앱의 needsSchoolEmail 관문(02)에 걸리는 계정 — 소셜 pending 프로필처럼 학교 · 인증 시각이 비어 있다.
        fake = self.serve()
        account = self.run.account('needs_school_email')
        self.assertEqual(account['stage'], 'needs_school_email')
        row, = self._profile_rows(fake)
        self.assertRegex(row.pop('referral_code'), self.CODE)
        self.assertEqual(row, {'id': 'id-1', 'university_id': None, 'school_email_verified_at': None})
        self.assertIn('/me/consents', fake.paths('POST'))
        self.assertNotIn('/school-info', fake.paths())
        self.assertEqual([b for m, p, b in fake.calls if (m, p) == ('PATCH', '/rest/v1/profiles')], [])
        written = json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))
        self.assertEqual([a['stage'] for a in written], ['needs_school_email'])

    def test_failed_step_is_blocked_but_the_created_account_is_already_written(self):
        self.serve({('POST', '/me/consents'): Reply(500, None)})
        with self.assertRaises(Blocked):
            self.run.account('consented')
        written = json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))
        self.assertEqual([(a['id'], a['stage']) for a in written], [('id-1', 'new')])

    def test_verify_429_waits_a_minute_and_retries_once(self):
        fake = self.serve({('POST', '/auth/v1/verify'): [Reply(429, None), Reply(200, {'access_token': 'tok2'})]})
        with mock.patch.object(tools.time, 'sleep') as slept:
            self.assertEqual(self.run.sign_in('a@b.c'), 'tok2')
        slept.assert_called_once_with(60)
        self.assertEqual(fake.paths('POST').count('/auth/v1/verify'), 2)

    def test_verify_429_twice_is_blocked(self):
        fake = self.serve({('POST', '/auth/v1/verify'): [Reply(429, None), Reply(429, None)]})
        with mock.patch.object(tools.time, 'sleep') as slept, self.assertRaisesRegex(Blocked, 'verify 429'):
            self.run.sign_in('a@b.c')
        slept.assert_called_once_with(60)
        self.assertEqual(fake.paths('POST').count('/auth/v1/verify'), 2)

    def test_other_verify_failure_is_blocked_without_waiting(self):
        fake = self.serve({('POST', '/auth/v1/verify'): Reply(500, None)})
        with mock.patch.object(tools.time, 'sleep') as slept, self.assertRaisesRegex(Blocked, 'verify 500'):
            self.run.sign_in('a@b.c')
        slept.assert_not_called()
        self.assertEqual(fake.paths('POST').count('/auth/v1/verify'), 1)

    def test_unknown_stage_is_refused(self):
        with self.assertRaises(ValueError):
            self.run.account('chat')


class PatternTest(unittest.TestCase):
    def test_only_numbered_e2e_aliases_of_the_base_match(self):
        pattern = tools.e2e_pattern(CFG)
        self.assertTrue(pattern.match('base+e2e1001@gmail.com'))
        self.assertTrue(pattern.match('base+e2e1@gmail.com'))
        for email in ('base@gmail.com', 'base+e2e@gmail.com', 'base+e2e1x@gmail.com', 'other+e2e1@gmail.com',
                      'xbase+e2e1@gmail.com', 'base+e2e1@example.com', 'base+e2e1@gmail.com.evil', 'base+e2e1@gmailxcom'):
            self.assertIsNone(pattern.match(email), email)

    def test_keep_ids_are_every_uuid_in_the_file(self):
        text = ('KEEP e40f107a-0000-4000-8000-000000000001 (원래 테스트대학)\n'
                'MANUAL f9ea5e1e-0000-4000-8000-000000000002 (손 가입)\n')
        self.assertEqual(tools.keep_ids(text), {'e40f107a-0000-4000-8000-000000000001', 'f9ea5e1e-0000-4000-8000-000000000002'})

    def test_real_users_are_neither_e2e_aliases_nor_kept(self):
        users = [{'id': 'k', 'email': 'teacher@gmail.com'}, {'id': 'a', 'email': 'base+e2e1001@gmail.com'},
                 {'id': 'r', 'email': 'student@snu.ac.kr'}, {'id': 'p', 'phone': '821000000000'}]
        self.assertEqual([u['id'] for u in tools.real_users(users, tools.e2e_pattern(CFG), {'k'})], ['r', 'p'])


class CleanupTest(Base):
    def setUp(self):
        super().setUp()
        self.keep = self.KEPT

    def test_failed_storage_delete_stops_before_the_account_is_deleted(self):
        # 파일이 남은 채 계정을 지우면 `{id}/` 가 고아가 되고, 다음 뒷정리는 그 사용자를 못 본다.
        fake = self.serve({('POST', '/storage/v1/object/list/avatars'): Reply(200, [{'name': 'a.png', 'id': 'f1'}]),
                           ('DELETE', '/storage/v1/object/avatars'): Reply(500, None)})
        with self.assertRaises(SystemExit):
            tools.delete_user(CFG, 'svc', 'gone', set())
        self.assertNotIn('/auth/v1/admin/users/gone', fake.paths('DELETE'))

    def test_no_real_users_passes_and_any_real_user_stops(self):
        fake = self.serve()
        fake.users = [{'id': self.keep, 'email': 'teacher@gmail.com'}, {'id': 'a', 'email': 'base+e2e1001@gmail.com'}]
        self.assertEqual(tools.ensure_no_real_users(CFG, 'svc', self.root), 0)
        fake.users.append({'id': 'r', 'email': 'student@snu.ac.kr'})
        with self.assertRaises(SystemExit):
            tools.ensure_no_real_users(CFG, 'svc', self.root)

    def test_storage_then_admin_delete_only_for_unkept_e2e_aliases(self):
        fake = self.serve({('POST', '/storage/v1/object/list/avatars'): Reply(200, [{'name': 'a.png', 'id': 'f1'}])})
        fake.users = [{'id': self.keep, 'email': 'base+e2e1@gmail.com'}, {'id': 'gone', 'email': 'base+e2e1001@gmail.com'}]

        tools.cleanup(CFG, 'svc', self.root)

        deletes = [(p, b) for m, p, b in fake.calls if m == 'DELETE']
        self.assertEqual(deletes, [('/storage/v1/object/avatars', {'prefixes': ['gone/a.png']}),
                                   ('/rest/v1/reports', None), ('/auth/v1/admin/users/gone', None)])
        listed = [p for m, p, b in fake.calls if p.startswith('/storage/v1/object/list/')]
        self.assertEqual(sorted(listed), sorted(f'/storage/v1/object/list/{b}' for b in tools.BUCKETS))

    def test_reports_by_or_about_the_account_go_before_the_account(self):
        # reports 는 계정을 지워도 set null 로 남아 대시보드에 주인 없는 열린 신고가 된다(create_reports.sql:9,13).
        fake = self.serve()
        tools.delete_user(CFG, 'svc', 'gone', set())
        deletes = [u for m, u in fake.urls if m == 'DELETE']
        self.assertEqual(deletes, ['https://sb.test/rest/v1/reports?or=(reporter_id.eq.gone,target_profile_id.eq.gone)',
                                   'https://sb.test/auth/v1/admin/users/gone'])

    def test_failed_reports_delete_stops_before_the_account_is_deleted(self):
        # 계정이 먼저 지워지면 신고 칸이 비어 다음 뒷정리가 그 행을 찾을 길이 없다.
        fake = self.serve({('DELETE', '/rest/v1/reports'): Reply(500, None)})
        with self.assertRaisesRegex(SystemExit, '신고 지우기 실패'):
            tools.delete_user(CFG, 'svc', 'gone', set())
        self.assertNotIn('/auth/v1/admin/users/gone', fake.paths('DELETE'))

    def test_delete_user_refuses_a_kept_id(self):
        fake = self.serve()
        with self.assertRaises(SystemExit):
            tools.delete_user(CFG, 'svc', self.keep, {self.keep})
        self.assertEqual(fake.paths('DELETE'), [])

    def test_stops_before_touching_anything_when_a_real_user_exists(self):
        fake = self.serve()
        fake.users = [{'id': 'gone', 'email': 'base+e2e1001@gmail.com'}, {'id': 'r', 'email': 'student@snu.ac.kr'}]
        with self.assertRaises(SystemExit):
            tools.cleanup(CFG, 'svc', self.root)
        self.assertEqual(fake.paths('DELETE'), [])

    def test_signup_blocks_outside_the_start_snapshot_are_deleted(self):
        (self.root / tools.BLOCKS_SNAPSHOT).write_text(json.dumps(['\\x01']), encoding='utf-8')
        fake = self.serve({('GET', '/rest/v1/signup_blocks'): Reply(200, [{'email_hmac': '\\x01'}, {'email_hmac': '\\x02'}])})

        tools.cleanup(CFG, 'svc', self.root)

        self.assertEqual([p for m, p, b in fake.calls if m == 'DELETE'], ['/rest/v1/signup_blocks'])
        self.assertIn('eq.%5Cx02', [u for m, u in fake.urls if m == 'DELETE'][0])

    def test_signup_blocks_are_left_alone_without_a_snapshot(self):
        fake = self.serve({('GET', '/rest/v1/signup_blocks'): Reply(200, [{'email_hmac': '\\x02'}])})
        tools.cleanup(CFG, 'svc', self.root)
        self.assertEqual(fake.paths('DELETE'), [])

    def test_snapshot_is_taken_once(self):
        self.serve({('GET', '/rest/v1/signup_blocks'): Reply(200, [{'email_hmac': '\\x01'}])})
        tools.snapshot_blocks(CFG, 'svc', self.root)
        self.serve({('GET', '/rest/v1/signup_blocks'): Reply(200, [{'email_hmac': '\\x09'}])})
        tools.snapshot_blocks(CFG, 'svc', self.root)
        self.assertEqual(json.loads((self.root / tools.BLOCKS_SNAPSHOT).read_text(encoding='utf-8')), ['\\x01'])


# 가설마다 (통과 응답, 하나만 어긋난 응답). 어긋난 쪽은 fail 이어야 한다 — 기대 판단이 실제로 무언가를 본다는 증거.
YEAR = datetime.now(area1.SEOUL).year
# 소셜 로그인 전환 뒤 email 방식 가입(학교 메일 OTP)은 프로필을 만들지 않는다(20261008010000 ⑤) — 한 행이라도 있으면 fail.
PROFILE_ROW = Reply(200, [{'id': 'id-1'}])
CASES = {
    'E-AUTH-01': ({('GET', '/rest/v1/profiles'): Reply(200, [])}, {('GET', '/rest/v1/profiles'): PROFILE_ROW}),
    'E-AUTH-02': ({('GET', '/rest/v1/profiles'): Reply(200, [])}, {('GET', '/rest/v1/profiles'): PROFILE_ROW}),
    'E-AUTH-03': ({('POST', '/auth/v1/otp'): Reply(422, REJECT)}, {}),
    # 등록된 시험 도메인의 + 별칭은 훅이 별칭 문구로 거절한다 — 다른 거절 문구(미등록 도메인)면 fail.
    'E-AUTH-24': ({('POST', '/auth/v1/otp'): Reply(422, ALIAS_REJECT)}, {('POST', '/auth/v1/otp'): Reply(422, REJECT)}),
    'E-AUTH-04': ({('POST', '/auth/v1/otp'): Reply(422, REJECT)},
                  {('POST', '/auth/v1/otp'): Reply(422, {'msg': '재가입이 제한된 메일이에요'})}),
    'E-AUTH-06': ({('POST', '/hooks/before-user-created'): Reply(401, {'detail': 'invalid signature'})},
                  {('POST', '/hooks/before-user-created'): [Reply(401, {'detail': 'invalid signature'}), Reply(200, {})]}),
    'E-AUTH-13': ({('POST', '/auth/v1/admin/users'): Reply(422, REJECT)}, {}),
    'E-GATE-06': ({('GET', '/cards/today'): Reply(403, {'detail': '이용이 제한된 계정이에요'}, {'X-Account-Status': 'suspended'})},
                  {('GET', '/cards/today'): Reply(403, {'detail': '이용이 제한된 계정이에요'})}),
    'E-GATE-15': ({('POST', '/me/consents'): [Reply(400, {'detail': '필수 항목에 모두 동의해 주세요'}), Reply(422, {'detail': []})]},
                  {('POST', '/me/consents'): [Reply(400, {'detail': '필수 항목에 모두 동의해 주세요'}), Reply(200, {'ok': True})]}),
    # 학생증 제출 경로는 없어졌다(학생증 제거 10-17) — 옛 앱이 불러도 404. 옛 서버의 동의 403 이 오면 fail.
    'E-GATE-16': ({('POST', '/student-verification'): Reply(404, {'detail': 'Not Found'})},
                  {('POST', '/student-verification'): Reply(403, {'detail': '약관 동의를 먼저 해 주세요'})}),
    'E-GATE-20': ({('GET', '/profile-onboarding/next-step'): Reply(403, {'detail': '약관 동의를 먼저 해 주세요'})},
                  {('GET', '/profile-onboarding/next-step'): Reply(200, {})}),
    'E-GATE-50': ({('GET', p): Reply(403, {'detail': DEPT}) for p in ('/cards/today', '/home/summary', '/profile-onboarding/next-step')}
                  | {('POST', '/cards/push-tokens'): Reply(200, {'ok': True})},
                  {('GET', p): Reply(403, {'detail': SV}) for p in ('/cards/today', '/home/summary', '/profile-onboarding/next-step')}
                  | {('POST', '/cards/push-tokens'): Reply(200, {'ok': True})}),
    'E-GATE-51': ({('POST', '/school-info'): Reply(200, {'ok': True}), ('GET', '/rest/v1/profiles'): Reply(200, [{'major': '컴퓨터공학과'}])},
                  {('POST', '/school-info'): Reply(403, {'detail': SV}), ('GET', '/rest/v1/profiles'): Reply(200, [{'major': None}])}),
    'E-GATE-55': ({('GET', '/cards/today'): Reply(403, {'detail': '학과 정보를 먼저 입력해 주세요'})},
                  {('GET', '/cards/today'): Reply(403, {'detail': SV})}),
    'E-ONB-14': ({('POST', '/profile-onboarding/basic-info'): [Reply(422, PHONE_INVALID), Reply(200, {'ok': True})],
                  ('GET', '/rest/v1/profile_private'): Reply(200, [{'phone_number': '\\xdeadbeef'}])},
                 {('POST', '/profile-onboarding/basic-info'): [Reply(422, PHONE_INVALID), Reply(200, {'ok': True})],
                  ('GET', '/rest/v1/profile_private'): Reply(200, [{'phone_number': None}])}),
    'E-ONB-29': ({('POST', '/profile-onboarding/interests'): [
                      Reply(422, {'detail': "목록에 없는 태그: ['없는태그']"}), Reply(422, {'detail': '같은 태그를 두 번 고를 수 없어요'}),
                      Reply(422, {'detail': '최소 3개를 골라야 해요'}), Reply(422, {'detail': '최대 5개까지 고를 수 있어요'})],
                  ('GET', '/rest/v1/profiles'): Reply(200, [{'interest_tags': None}])},
                 {('POST', '/profile-onboarding/interests'): [
                      Reply(422, {'detail': "목록에 없는 태그: ['없는태그']"}), Reply(422, {'detail': '같은 태그를 두 번 고를 수 없어요'}),
                      Reply(422, {'detail': '최소 3개를 골라야 해요'}), Reply(200, {'ok': True})],
                  ('GET', '/rest/v1/profiles'): Reply(200, [{'interest_tags': None}])}),
    'E-ONB-32': ({('POST', '/profile-onboarding/survey'): Reply(422, {'detail': INVALID})},
                 {('POST', '/profile-onboarding/survey'): Reply(422, {'detail': INVALID}),
                  ('GET', '/rest/v1/survey_answers'): [Reply(200, []), Reply(200, []), Reply(200, [{'axis': 1}])]}),
    'E-ONB-45': ({('POST', '/profile-onboarding/ideal-conditions'): [Reply(422, {'detail': INVALID}), Reply(422, {'detail': []})],
                  ('GET', '/rest/v1/profiles'): Reply(200, [{'preferred_age_min': None}])},
                 {('POST', '/profile-onboarding/ideal-conditions'): [Reply(200, {'ok': True}), Reply(422, {'detail': []})],
                  ('GET', '/rest/v1/profiles'): Reply(200, [{'preferred_age_min': None}])}),
    'E-ONB-69': ({('POST', '/referral/redeem'): Reply(403, {'detail': DEPT})},
                 {('POST', '/referral/redeem'): Reply(403, {'detail': SV})}),
}
# E-ONB-08 은 올해에 따라 문구가 바뀌어 위 표 밖에서 만든다.
CASES['E-ONB-08'] = (
    {('POST', '/profile-onboarding/basic-info'): [Reply(422, {'detail': [{'msg': f'Value error, {YEAR - 19}년생부터 가입할 수 있어요'}]}),
                                                   Reply(422, {'detail': INVALID})],
     ('GET', '/rest/v1/profiles'): Reply(200, [{'nickname': None}])},
    {('POST', '/profile-onboarding/basic-info'): [Reply(422, {'detail': [{'msg': f'Value error, {YEAR - 19}년생부터 가입할 수 있어요'}]}),
                                                   Reply(200, {'ok': True})],
     ('GET', '/rest/v1/profiles'): Reply(200, [{'nickname': None}])},
)


class HypothesisTest(Base):
    def test_bundle_is_the_19_api_hypotheses_of_the_plan_and_the_alias_one(self):
        self.assertEqual(area1.BUNDLES['area1-b1'], [
            'E-AUTH-01', 'E-AUTH-02', 'E-AUTH-03', 'E-AUTH-04', 'E-AUTH-06', 'E-AUTH-13',
            'E-GATE-06', 'E-GATE-15', 'E-GATE-16', 'E-GATE-20', 'E-GATE-50', 'E-GATE-51', 'E-GATE-55',
            'E-ONB-08', 'E-ONB-14', 'E-ONB-29', 'E-ONB-32', 'E-ONB-45', 'E-ONB-69',
            'E-AUTH-24'])  # 학교 메일 + 별칭 금지(10-18 보안)
        self.assertLessEqual(set(CASES), set(area1.CASES))  # 묶음 2(area1_b2)가 더한 것은 빼고

    def test_expected_answers_pass_and_one_changed_answer_fails(self):
        for case, (good, bad) in CASES.items():
            with self.subTest(case=case):
                self.serve(good)
                result, note = area1.CASES[case](self.run)
                self.assertEqual(result, 'pass', note)
                self.serve(bad)
                result, note = area1.CASES[case](self.run)
                self.assertEqual(result, 'fail')
                self.assertTrue(note)

    def test_rejected_domain_that_got_through_is_deleted_at_once(self):
        # example.com 은 뒷정리 정규식 밖이라, 잘못 만들어진 계정은 그 자리에서 지워야 남지 않는다.
        for case in ('E-AUTH-03', 'E-AUTH-13'):
            with self.subTest(case=case):
                fake = self.serve()
                self.assertEqual(area1.CASES[case](self.run)[0], 'fail')
                self.assertEqual(fake.paths('DELETE'), ['/rest/v1/reports', '/auth/v1/admin/users/id-1'])

    def test_fake_push_token_is_deleted_even_when_the_hypothesis_fails(self):
        fake = self.serve(CASES['E-GATE-50'][1])
        area1.CASES['E-GATE-50'](self.run)
        self.assertEqual(len([p for p in fake.paths('DELETE') if p.startswith('/cards/push-tokens/')]), 2)

    def test_auth_13_only_the_hook_can_stop_it_now(self):
        # 소셜 로그인 전환 뒤 트리거는 email 방식을 막지 않고 건너뛴다(20261008010000 ⑤) — 남은 방어는 훅 하나다.
        self.serve({('POST', '/auth/v1/admin/users'): Reply(422, REJECT)})
        self.assertEqual(area1.CASES['E-AUTH-13'](self.run), ('pass', '가입 훅이 막음'))
        self.serve({('POST', '/auth/v1/admin/users'): Reply(500, {'msg': 'Database error creating new user'})})
        result, note = area1.CASES['E-AUTH-13'](self.run)
        self.assertEqual(result, 'fail')
        self.assertIn('Database error', note)

    def test_auth_01_and_02_sign_up_makes_an_auth_user_but_no_profile(self):
        for case in ('E-AUTH-01', 'E-AUTH-02'):
            with self.subTest(case=case):
                fake = self.serve({('GET', '/rest/v1/profiles'): Reply(200, [])})
                self.assertEqual(area1.CASES[case](self.run)[0], 'pass')
                self.assertEqual(fake.paths('POST')[0], '/auth/v1/otp')
                self.assertIn('/rest/v1/profiles', fake.paths('GET'))
                self.assertNotIn('/rest/v1/profiles', fake.paths('POST'))  # 시험이 프로필을 만들어 주지 않는다
                # 가입 요청으로 생긴 계정은 accounts.json 에 적어 뒷정리가 지운다
                written = json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))
                self.assertIn(fake.users[-1]['id'], [a['id'] for a in written])

    def test_auth_01_without_an_auth_user_is_a_fail(self):
        self.serve({('POST', '/auth/v1/otp'): Reply(200, {})})
        result, note = area1.CASES['E-AUTH-01'](self.run)
        self.assertEqual(result, 'fail')
        self.assertIn('auth 사용자 0명', note)

    def test_the_rejected_text_is_the_servers_unknown_domain_text(self):
        errors = (tools.ROOT / 'backend' / 'app' / 'core' / 'errors.py').read_text(encoding='utf-8')
        server = re.search(r'^SCHOOL_EMAIL_UNKNOWN_DOMAIN = "([^"]+)"', errors, re.M).group(1)
        self.assertEqual(area1.REJECTED, server)

    def test_the_alias_text_is_the_servers_alias_text_and_the_hook_says_it(self):
        errors = (tools.ROOT / 'backend' / 'app' / 'core' / 'errors.py').read_text(encoding='utf-8')
        server = re.search(r'^SCHOOL_EMAIL_ALIAS = "([^"]+)"', errors, re.M).group(1)
        self.assertEqual(area1.ALIAS_REJECTED, server)
        self.assertEqual(ALIAS_REJECT['msg'], server)
        hook = (tools.ROOT / 'backend' / 'app' / 'auth_hooks' / 'router.py').read_text(encoding='utf-8')
        self.assertIn('return HookDecision.reject(errors.SCHOOL_EMAIL_ALIAS)', hook)

    def test_the_consent_version_is_the_servers_consent_version(self):
        policy = (tools.ROOT / 'backend' / 'app' / 'consents' / 'policy.py').read_text(encoding='utf-8')
        server = re.search(r'^CONSENT_VERSION = "([^"]+)"', policy, re.M).group(1)
        self.assertEqual(area1.CONSENT_VERSION, server)

    def test_auth_24_asks_with_a_plus_alias_of_the_test_school_domain(self):
        fake = self.serve({('POST', '/auth/v1/otp'): Reply(422, ALIAS_REJECT)})
        self.assertEqual(area1.CASES['E-AUTH-24'](self.run), ('pass', ''))
        [sent] = [b for m, p, b in fake.calls if (m, p) == ('POST', '/auth/v1/otp')]
        self.assertRegex(sent['email'], r'^base\+e2e\d+@gmail\.com$')  # 등록된 시험 메일 도메인 + 별칭

    def test_auth_24_deletes_an_account_the_hook_let_through(self):
        fake = self.serve()  # 훅이 막지 않아 가짜가 계정을 만든다
        result, note = area1.CASES['E-AUTH-24'](self.run)
        self.assertEqual(result, 'fail')
        self.assertIn('/auth/v1/admin/users/id-1', fake.paths('DELETE'))


class AliasOtpBlockedTest(Base):
    """학교 메일 + 별칭 금지(10-18 보안) — 시험 메일함 하나로는 별칭 없이 새 학교 메일을 만들 수 없어, 별칭으로 번호를 요청하는
    01 · 02 · 14 · 16 은 번호 요청 · 계정 · 앱 전에 blocked."""

    def setUp(self):
        super().setUp()
        closed = mock.patch.object(area1, 'ALIAS_OTP', False)
        closed.start()
        self.addCleanup(closed.stop)

    def test_the_four_alias_cases_are_blocked_before_anything_is_sent(self):
        from e2e import area1_b5  # noqa: F401 — E-AUTH-14 를 등록한다
        fake = self.serve()
        phone = mock.Mock()
        for case in ('E-AUTH-01', 'E-AUTH-02', 'E-AUTH-14', 'E-AUTH-16'):
            with self.subTest(case):
                if case in area1.PHONE:
                    result, note = area1.attempt_phone(self.run, case, phone)
                else:
                    result, note = area1.attempt(self.run, case)
                self.assertEqual(result, 'blocked', note)
                self.assertIn('학교 메일 + 별칭 금지(10-18 보안)로 이 방식은 확인 불가', note)
        self.assertEqual(fake.calls, [])
        phone.assert_not_called()

    def test_the_alias_rejection_case_and_the_unknown_domain_cases_stay_open(self):
        for case, name in (('E-AUTH-24', 'auth_24'), ('E-AUTH-03', 'auth_03'), ('E-AUTH-04', 'auth_04'), ('E-AUTH-13', 'auth_13')):
            self.assertIs(area1.CASES[case], getattr(area1, name))
        self.assertIs(area1.PHONE['E-AUTH-05'], area1.p_auth_05)

    def test_setup_failure_is_blocked(self):
        self.serve({('POST', '/me/consents'): Reply(503, None)})
        self.assertEqual(area1.attempt(self.run, 'E-GATE-55')[0], 'blocked')

    def test_gate_20_inserts_old_consents_instead_of_updating(self):
        # user_consents 는 고치지 않는 기록이라 update 권한이 없다 — 옛 판 행을 처음부터 넣어 재동의 전 계정을 만든다.
        fake = self.serve(CASES['E-GATE-20'][0])
        area1.CASES['E-GATE-20'](self.run)
        inserted = [b for m, p, b in fake.calls if (m, p) == ('POST', '/rest/v1/user_consents')]
        self.assertEqual(inserted, [[{'profile_id': 'id-1', 'kind': k, 'version': '2026-09-01'} for k in ('privacy', 'terms')]])
        self.assertNotIn('/me/consents', fake.paths())
        self.assertLess(fake.paths().index('/rest/v1/user_consents'), fake.paths().index('/school-info'))
        # 학과 저장은 학생증을 안 본다(학생증 제거 10-17) — 학생증 상태를 미리 고쳐 두지 않는다.
        self.assertEqual([b for m, p, b in fake.calls if (m, p) == ('PATCH', '/rest/v1/profiles')], [])

    def test_no_case_asks_the_factory_for_a_student_id_stage(self):
        # 학생증 단계(pending · verified)는 계정 공장에서 빠진다 — 관문 가설은 동의까지 한 계정(consented)으로 본다.
        for case in ('E-GATE-50', 'E-GATE-55', 'E-ONB-69'):
            with self.subTest(case=case):
                self.setUp()
                self.serve(CASES[case][0])
                area1.CASES[case](self.run)
                written = json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))
                self.assertEqual({a['stage'] for a in written}, {'consented'})

    def test_gate_50_also_looks_at_an_old_pending_row(self):
        # 운영에는 학생증 대기(pending) 행이 남은 옛 계정이 있다 — 가설이 그 칸만 직접 써서 같은 학과 관문을 받는지 본다.
        fake = self.serve(CASES['E-GATE-50'][0])
        area1.CASES['E-GATE-50'](self.run)
        patches = [(u, b) for (m, u), (_, p, b) in zip(fake.urls, fake.calls) if (m, p) == ('PATCH', '/rest/v1/profiles')]
        self.assertEqual([b for _, b in patches], [{'student_verification': 'pending'}])
        self.assertIn('id=eq.id-2', patches[0][0])  # 둘째 계정만

    def test_wrongly_created_account_on_the_keep_list_is_not_deleted(self):
        fake = self.serve()
        fake.users = [{'id': self.KEPT, 'email': 'base+e2e1001@example.com'}]
        self.assertEqual(area1.CASES['E-AUTH-03'](self.run)[0], 'fail')
        self.assertEqual(fake.paths('DELETE'), [])


if __name__ == '__main__':
    unittest.main()

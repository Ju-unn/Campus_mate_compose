"""계정 공장을 지금 운영 흐름에 맞춘 시험 — 신분(academic_status) · 전화 인증(phone_not_verified) · 시험 대학(region_group 'e2e').
운영 없이 가짜 HTTP 로 돈다. 서버 함수와 같은 값인지는 backend 코드를 직접 불러 비교한다(backend/.venv 파이썬).
`python -m pytest e2e/test_factory_flow.py`."""

import json
import re
import sys
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest import mock
from urllib.parse import parse_qsl, urlsplit

from e2e import tools
from e2e.test_area1 import Base
from e2e.test_local_guard import LOCAL, PROD, using
from e2e.tools import Blocked, Reply

sys.path.insert(0, str(tools.ROOT / 'backend'))
from app.profile_onboarding.phone_number import to_signup_e164  # noqa: E402
from app.signup_policy import IDENTITY_KEY_VERSION, bytea_literal, hash_phone  # noqa: E402
from app.student_verification.schemas import SchoolInfoRequest  # noqa: E402

sys.path.remove(str(tools.ROOT / 'backend'))

TEST_SCHOOL_URL = 'https://sb.test/rest/v1/universities?region_group=eq.e2e&name=eq.%ED%85%8C%EC%8A%A4%ED%8A%B8%EB%8C%80%ED%95%99&select=id'
KEY = 'test-only-identity-key'  # 시험용 가짜 키 — 진짜 키가 아니다
NOT_VERIFIED = Reply(422, {'detail': '휴대폰 번호 인증을 먼저 해 주세요', 'code': 'phone_not_verified'})  # 서버 errors.PHONE_NOT_VERIFIED · CODE_PHONE_NOT_VERIFIED


class AcademicStatusTest(Base):
    def test_school_info_sends_undergraduate_and_the_server_schema_accepts_it(self):
        fake = self.serve()
        self.run.account('gate_done')
        [body] = [b for m, p, b in fake.calls if p == '/school-info']
        self.assertEqual(body['academic_status'], 'undergraduate')
        SchoolInfoRequest(**body)  # 서버 검사(academic_status 필수 · 세 값)를 통과한다

    def test_every_school_info_body_in_the_harness_carries_academic_status(self):
        # 가설이 직접 부르는 /school-info(area1 E-GATE-17 · 51, area3_safe E-SAFE ④)도 신분이 없으면 서버가 422 로 막는다.
        for path in sorted((tools.ROOT / 'e2e').glob('*.py')):
            if path.name.startswith('test_'):
                continue
            for call in re.findall(r"'/school-info'.*?\}", path.read_text(encoding='utf-8'), re.S):
                with self.subTest(path.name):
                    self.assertIn('academic_status', call)


class TestUniversityTest(Base):
    def test_one_e2e_region_school_is_the_test_university(self):
        fake = self.serve()
        self.assertEqual(tools.e2e_university(self.run.cfg, self.run.key), 'U')
        self.assertIn(('GET', TEST_SCHOOL_URL), fake.urls)
        self.assertNotIn('/rest/v1/university_email_domains', fake.paths())

    def test_no_e2e_region_school_is_a_clear_block(self):
        self.serve({('GET', '/rest/v1/universities'): Reply(200, [])})
        with self.assertRaisesRegex(Blocked, r"시험 대학.*테스트대학.*region_group 'e2e'.*0곳"):
            tools.e2e_university(self.run.cfg, self.run.key)

    def test_two_e2e_region_schools_is_a_clear_block(self):
        self.serve({('GET', '/rest/v1/universities'): Reply(200, [{'id': 'U1'}, {'id': 'U2'}])})
        with self.assertRaisesRegex(Blocked, r"시험 대학.*테스트대학.*region_group 'e2e'.*2곳"):
            tools.e2e_university(self.run.cfg, self.run.key)

    def test_a_second_school_in_the_e2e_region_does_not_hide_the_test_university(self):
        # area2_time_batch 는 같은 e2e 지역에 둘째 학교(e2e-cohort-… · 손으로 만든 닫힌 학교)를 둔다 — 이름으로 테스트대학만 고른다.
        schools = [{'id': 'U', 'name': '테스트대학'}, {'id': 'C', 'name': 'e2e-cohort-abc'}, {'id': 'H', 'name': '테스트대학2(코호트용)'}]
        urls = []

        def server(method, url, headers=None, body=None, raw=None, **options):
            urls.append(url)
            query = dict(parse_qsl(urlsplit(url).query))
            rows = [r for r in schools if query.get('region_group') == 'eq.e2e' and query.get('name') in (None, f"eq.{r['name']}")]
            return Reply(200, [{'id': r['id']} for r in rows])

        with mock.patch.object(tools, 'call', server):
            self.assertEqual(tools.e2e_university(self.run.cfg, self.run.key), 'U')
        self.assertTrue(all(url.isascii() for url in urls), urls)  # urllib 은 한글 주소를 못 보낸다 — 이름은 % 로 감싼다

    def test_read_failure_is_blocked(self):
        self.serve({('GET', '/rest/v1/universities'): Reply(500, {'message': 'x'})})
        with self.assertRaisesRegex(Blocked, 'universities 읽기 500'):
            tools.e2e_university(self.run.cfg, self.run.key)


class PhoneVerificationTest(Base):
    def setUp(self):
        super().setUp()
        patcher = mock.patch.object(tools, 'identity_key', return_value=KEY)
        self.identity = patcher.start()
        self.addCleanup(patcher.stop)

    def basic_bodies(self, fake):
        return [b for m, p, b in fake.calls if p == '/profile-onboarding/basic-info']

    def test_phone_not_verified_gets_a_verified_row_the_server_accepts_then_basic_info_again(self):
        fake = self.serve({('POST', '/profile-onboarding/basic-info'): [NOT_VERIFIED, Reply(200, {'ok': True})]})
        before = datetime.now(timezone.utc)
        account = self.run.account('basic')

        self.assertEqual(account['stage'], 'basic')
        posts = fake.paths('POST')
        self.assertEqual(posts[-3:], ['/profile-onboarding/basic-info', '/rest/v1/phone_verifications', '/profile-onboarding/basic-info'])
        first, again = self.basic_bodies(fake)
        self.assertEqual(first, again)  # 인증한 번호와 같은 본문을 다시 낸다
        [row] = [b for m, p, b in fake.calls if p == '/rest/v1/phone_verifications']
        expected = bytea_literal(hash_phone(KEY, to_signup_e164(first['phone_number'])))
        self.assertEqual(row['phone_hmac'], expected)  # 서버 hash_phone(to_signup_e164(번호)) 와 같은 값
        self.assertEqual(row['phone_hmac_key_version'], IDENTITY_KEY_VERSION)
        self.assertEqual(row['profile_id'], account['id'])
        self.assertIsNone(row['used_at'])
        self.assertEqual(row['attempts'], 0)
        self.assertRegex(row['code_hash'], r'^\\x[0-9a-f]{64}$')  # verified_needs_code 제약 — 인증한 줄은 code_hash 가 있어야 한다
        verified = datetime.fromisoformat(row['verified_at'])
        self.assertLessEqual(abs((verified - before).total_seconds()), 60)  # 서버는 30분 안의 인증만 본다
        self.assertLessEqual(datetime.fromisoformat(row['sent_at']), verified)
        self.assertGreater(datetime.fromisoformat(row['expires_at']), datetime.fromisoformat(row['sent_at']))

    def test_e164_is_plus82_without_the_leading_zero(self):
        self.assertEqual(tools.phone_hmac(KEY, '010-2222-3456'), bytea_literal(hash_phone(KEY, '+821022223456')))

    def test_the_key_stays_in_memory_only(self):
        fake = self.serve({('POST', '/profile-onboarding/basic-info'): [NOT_VERIFIED, Reply(200, {'ok': True})]})
        self.run.account('basic')
        self.run.record('X', 'pass')
        sent = json.dumps([c[2] for c in fake.calls], ensure_ascii=False, default=str) + json.dumps(fake.urls)
        self.assertNotIn(KEY, sent)
        for path in self.run.out.rglob('*'):
            if path.is_file():
                self.assertNotIn(KEY, path.read_text(encoding='utf-8'), path)

    def test_the_key_is_read_once_per_run(self):
        self.serve({('POST', '/profile-onboarding/basic-info'): [NOT_VERIFIED, Reply(200, {'ok': True}), NOT_VERIFIED,
                                                                 Reply(200, {'ok': True})]})
        self.run.account('basic')
        self.run.account('basic')
        self.identity.assert_called_once_with()

    def test_already_accepted_basic_info_needs_no_key_and_no_row(self):
        fake = self.serve()
        self.run.account('basic')
        self.identity.assert_not_called()
        self.assertNotIn('/rest/v1/phone_verifications', fake.paths())

    def test_failed_row_insert_is_blocked_without_the_row_or_key_in_the_note(self):
        self.serve({('POST', '/profile-onboarding/basic-info'): NOT_VERIFIED,
                    ('POST', '/rest/v1/phone_verifications'): Reply(400, {'code': '23514', 'details': 'Failing row contains (secret)'})})
        with self.assertRaises(Blocked) as raised:
            self.run.account('basic')
        note = str(raised.exception)
        self.assertIn('phone_verifications 400 23514', note)
        self.assertNotIn('Failing row', note)
        self.assertNotIn(KEY, note)

    def test_still_not_verified_after_the_row_is_blocked(self):
        self.serve({('POST', '/profile-onboarding/basic-info'): NOT_VERIFIED})
        with self.assertRaisesRegex(Blocked, 'basic 422'):
            self.run.account('basic')


class IdentityKeyTest(Base):
    def test_production_reads_identity_hmac_key_from_secret_manager(self):
        with using(PROD), mock.patch.object(tools.subprocess, 'run', return_value=SimpleNamespace(stdout=f' {KEY} \n')) as run:
            self.assertEqual(tools.identity_key(), KEY)
        self.assertIn('--secret=identity-hmac-key', run.call_args.args[0])

    def test_local_is_blocked_before_gcloud_is_called(self):
        with using(LOCAL), mock.patch.object(tools.subprocess, 'run') as run:
            with self.assertRaises(Blocked):
                tools.identity_key()
        run.assert_not_called()


if __name__ == '__main__':
    import unittest
    unittest.main()

"""영역 1 폰 가설의 PC 쪽(계정 준비 · 앱에 넘길 일감 · DB 판정) 시험 — 폰 · 운영 없이 가짜 앱 · 가짜 HTTP 로 돈다.
저장소 루트에서 `python -m unittest e2e.test_area1_phone`."""

import json
import re
import threading
import unittest
from unittest import mock

from e2e import area1, tools
from e2e.test_area1 import CFG, Base
from e2e.test_area2_two_accept import label_backed
from e2e.test_phone_sms import FAKE_PHONE, LOCAL_DB, PROD, PROD_API, Texting, environment, forbid_requests
from e2e.tools import Reply

APP_PASS = {'result': 'pass'}
CHROME = 'topResumedActivity=ActivityRecord{1 u0 com.android.chrome/.Main t9}'
OURS = 'topResumedActivity=ActivityRecord{1 u0 io.github.juunn.campusmate/.MainActivity t9}'


class FakePhone:
    """앱 대신 답한다. [answers] 를 차례로(마지막은 계속) 돌려주고, 받은 일감을 [jobs] 에 남긴다."""

    def __init__(self, *answers, top=CHROME, midway_step=None):
        self.answers = list(answers) or [APP_PASS]
        self.jobs = []
        self._tops = list(top) if isinstance(top, list) else [top]
        self.midway_step = midway_step or {'step': 'x'}
        self.acted = []  # midway 를 부른 앱의 중간 말
        self.gave = []  # midway 가 앱에 돌려준 값(go 에 실려 가는 것 — 인증번호)
        self.serial = None

    def __call__(self, midway=None, **job):
        self.jobs.append(job)
        if midway:  # 앱이 중간에 멈춰 PC 가 무언가 한 뒤 이어 가는 가설
            self.gave.append(midway(self.midway_step))
            self.acted.append(self.midway_step['step'])
        return self.answers.pop(0) if len(self.answers) > 1 else self.answers[0]

    def top(self):
        """[top] 이 목록이면 부를 때마다 다음 것(마지막은 계속) — 브라우저가 늦게 뜨는 경우."""
        return self._tops.pop(0) if len(self._tops) > 1 else self._tops[0]


class PhoneBundleTest(Base):
    def test_bundle_is_the_34_phone_hypotheses_but_the_two_device_one(self):
        # E-GATE-30 · 31 · 32(3b 실명 칸)는 학생증 제거(10-17)로 앱 화면과 함께 빠졌다.
        plan = ('E-AUTH-05 16 17 20 21 E-GATE-01 02 03 07 08 09 10 11 13 14 52 53 54 56 '
                'E-ONB-01 02 03 04 05 06 07 10 11 12 13 15 16 17 18').split()
        cases, prefix = [], None
        for word in plan:
            if word.startswith('E-'):
                prefix, word = word.rsplit('-', 1)
            cases.append(f'{prefix}-{word}')
        self.assertEqual(len(cases), 34)
        for gone in ('E-GATE-30', 'E-GATE-31', 'E-GATE-32'):
            self.assertNotIn(gone, area1.PHONE)
        # 소셜 로그인 전환으로 더한 E-AUTH-23(로그아웃 뒤 시작 화면 · 소셜 버튼)이 끝에 붙는다
        self.assertEqual(area1.BUNDLES['area1-b1-phone'], [c for c in cases if c != 'E-ONB-05'] + ['E-AUTH-23'])
        self.assertLessEqual(set(area1.BUNDLES['area1-b1-phone']), set(area1.PHONE))
        self.assertIn('E-ONB-05', area1.PHONE_SKIPPED)


class PhoneAnswerTest(Base):
    def test_app_pass_is_pass_and_the_app_gets_a_sign_in_token(self):
        self.serve()
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-01', phone), ('pass', ''))
        self.assertEqual(phone.jobs, [{'token_hash': 'h'}])

    def test_app_fail_note_is_kept(self):
        self.serve()
        result, note = area1.attempt_phone(self.run, 'E-GATE-01', FakePhone({'result': 'fail', 'note': '뒤로 버튼 1개'}))
        self.assertEqual(result, 'fail')
        self.assertIn('뒤로 버튼 1개', note)

    def test_app_silence_is_fail(self):
        self.serve()
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-01', FakePhone(None))[0], 'fail')

    def test_app_blocked_is_blocked(self):
        self.serve()
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-01', FakePhone({'result': 'blocked', 'note': 'x'}))[0],
                         'blocked')

    def test_account_setup_failure_is_blocked_before_the_app_runs(self):
        self.serve({('POST', '/me/consents'): Reply(500, None)})
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-53', phone)[0], 'blocked')
        self.assertEqual(phone.jobs, [])


class ConsentTest(Base):
    GOOD = [{'kind': 'terms', 'version': '2026-10-20'}, {'kind': 'privacy', 'version': '2026-10-20'}]

    def test_gate_08_two_rows_and_marketing_off(self):
        self.serve({('GET', '/rest/v1/user_consents'): Reply(200, self.GOOD),
                    ('GET', '/rest/v1/notification_settings'): Reply(200, [{'marketing': False}])})
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-08', FakePhone())[0], 'pass')

    def test_gate_08_marketing_on_fails(self):
        self.serve({('GET', '/rest/v1/user_consents'): Reply(200, self.GOOD),
                    ('GET', '/rest/v1/notification_settings'): Reply(200, [{'marketing': True}])})
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-08', FakePhone())[0], 'fail')

    def test_gate_09_consent_time_within_a_minute_of_the_tap(self):
        settings = [{'marketing': True, 'marketing_consented_at': '2026-10-04T10:00:30+00:00'}]
        self.serve({('GET', '/rest/v1/notification_settings'): Reply(200, settings)})
        tapped = {'result': 'pass', 'tapped_at': '2026-10-04T10:00:00Z'}
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-09', FakePhone(tapped))[0], 'pass')
        late = {'result': 'pass', 'tapped_at': '2026-10-04T09:55:00Z'}
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-09', FakePhone(late))[0], 'fail')

    def test_gate_13_three_rows_fail(self):
        self.serve({('GET', '/rest/v1/user_consents'): Reply(200, self.GOOD + [self.GOOD[0]])})
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-13', FakePhone())[0], 'fail')

    def test_gate_11_browser_on_top_passes_and_our_app_on_top_fails(self):
        self.serve()
        with mock.patch.object(area1.time, 'sleep'):
            self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-11', FakePhone())[0], 'pass')
            self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-11', FakePhone(top=OURS))[0], 'fail')

    def test_gate_11_waits_for_a_browser_that_opens_late(self):
        self.serve()
        with mock.patch.object(area1.time, 'sleep'):
            late = FakePhone(top=[OURS, OURS, CHROME])
            self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-11', late)[0], 'pass')

    def test_gate_08_old_version_rows_fail(self):
        old = [{'kind': 'terms', 'version': '2026-09-01'}, {'kind': 'privacy', 'version': '2026-09-01'}]
        self.serve({('GET', '/rest/v1/user_consents'): Reply(200, old),
                    ('GET', '/rest/v1/notification_settings'): Reply(200, [{'marketing': False}])})
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-08', FakePhone())[0], 'fail')


class SessionTest(Base):
    def _school_email_profile(self, fake):
        return [b for m, p, b in fake.calls if (m, p) == ('POST', '/rest/v1/profiles')]

    def test_auth_05_signs_in_an_account_before_school_email_and_sends_an_example_com_address(self):
        # 소셜 로그인 전환 뒤 02 는 로그인한 계정의 학교 메일 인증 관문 — 학교 · 인증 시각이 빈 프로필이라야 앱이 02 로 보낸다
        fake = self.serve()
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-AUTH-05', phone)[0], 'pass')
        self.assertEqual(sorted(phone.jobs[0]), ['email', 'token_hash'])
        self.assertTrue(phone.jobs[0]['email'].endswith('@example.com'))
        row, = self._school_email_profile(fake)
        self.assertRegex(row.pop('referral_code'), r'^[A-HJ-NP-Z2-9]{6}$')  # 공장이 직접 뽑는 추천인 코드(test_area1 AccountTest.CODE)
        self.assertEqual(row, {'id': 'id-1', 'university_id': None, 'school_email_verified_at': None})
        self.assertIn('/me/consents', fake.paths('POST'))  # 동의가 학교 메일보다 앞 관문

    def test_auth_16_signs_in_an_account_before_school_email_and_keeps_the_temporary_account_for_cleanup(self):
        fake = self.serve()
        phone = FakePhone()

        def app(**job):  # 앱의 번호 요청이 email 방식 임시 계정을 만든다
            fake.users.append({'id': 'temp', 'email': job['email']})
            return phone(**job)
        self.assertEqual(area1.attempt_phone(self.run, 'E-AUTH-16', app)[0], 'pass')
        self.assertEqual(sorted(phone.jobs[0]), ['email', 'token_hash'])
        self.assertTrue(phone.jobs[0]['email'].endswith('@gmail.com'))  # 시험 메일 도메인 — 훅이 통과시켜 03 으로 간다
        self.assertEqual(self._school_email_profile(fake)[0]['school_email_verified_at'], None)
        written = [a['email'] for a in json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))]
        self.assertIn(phone.jobs[0]['email'], written)  # 번호 요청으로 생긴 임시 email 계정도 뒷정리 목록에

    def test_auth_23_is_a_signed_in_new_account_whose_logout_lands_on_the_start_screen(self):
        self.serve()
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-AUTH-23', phone), ('pass', ''))
        self.assertEqual(phone.jobs, [{'token_hash': 'h'}])

    def test_auth_05_account_made_anyway_is_deleted_and_fails(self):
        fake = self.serve({('GET', '/auth/v1/admin/users'): Reply(200, {'users': [
            {'id': '11111111-1111-4111-8111-111111111111', 'email': 'base+e2e1002@example.com'}]})})  # 1001 은 로그인할 계정
        self.assertEqual(area1.attempt_phone(self.run, 'E-AUTH-05', FakePhone())[0], 'fail')
        self.assertIn('/auth/v1/admin/users/11111111-1111-4111-8111-111111111111', fake.paths('DELETE'))

    def test_auth_17_restarts_each_stage_without_signing_in_again(self):
        self.serve()
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-AUTH-17', phone)[0], 'pass')
        self.assertEqual([(j.get('fresh', True), 'token_hash' in j) for j in phone.jobs], [(True, True), (False, False)] * 3)
        self.assertEqual([j['expect'] for j in phone.jobs[::2]], ['consent', '3c', '04-1b'])
        self.assertEqual(self.stages(), ['new', 'consented', 'basic'])  # 3c 계정 = 동의까지(학생증 단계는 없다)

    def stages(self):
        return [a['stage'] for a in json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))]

    def test_auth_20_logs_out_everywhere_between_the_two_runs(self):
        fake = self.serve()
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-AUTH-20', phone)[0], 'pass')
        self.assertIn('/auth/v1/logout', fake.paths('POST'))
        self.assertEqual([j.get('fresh', True) for j in phone.jobs], [True, False])
        self.assertEqual(phone.jobs[0]['expect'], '3c')  # 동의까지 한 계정의 다음 화면(10-17 학생증 제거로 3b 가 없다)
        self.assertEqual(phone.jobs[1]['expect'], 'start')  # 로그아웃 상태의 첫 화면(소셜 로그인 전환)

    def test_auth_20_logout_failure_is_blocked(self):
        self.serve({('POST', '/auth/v1/logout'): Reply(401, None)})
        self.assertEqual(area1.attempt_phone(self.run, 'E-AUTH-20', FakePhone())[0], 'blocked')

    def test_auth_21_gives_the_app_two_accounts(self):
        self.serve()
        phone = FakePhone()
        area1.attempt_phone(self.run, 'E-AUTH-21', phone)
        self.assertEqual(sorted(phone.jobs[0]), ['second', 'token_hash'])

    def test_gate_03_suspends_four_stages_including_home_before_opening_the_app(self):
        fake = self.serve()
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-03', phone)[0], 'pass')
        self.assertEqual([b for m, p, b in fake.calls if m == 'PATCH' and b == {'status': 'suspended'}], [{'status': 'suspended'}] * 4)
        self.assertEqual(len(phone.jobs), 4)
        self.assertIn('/profile-onboarding/bio', fake.paths('POST'))  # 넷째는 홈 계정


class GateTest(Base):
    def test_gate_02_consented_goes_to_3c_and_gate_done_to_04_1(self):
        self.serve()
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-02', phone)[0], 'pass')
        self.assertEqual([j['expect'] for j in phone.jobs], ['3c', '04-1'])

    def test_3c_cases_use_an_account_that_only_consented(self):
        # 3c 앞의 학생증 단계가 없어져(10-17) 3c 계정은 동의까지 한 계정이다.
        for case in ('E-GATE-52', 'E-GATE-53', 'E-GATE-54', 'E-GATE-56'):
            with self.subTest(case=case):
                self.setUp()
                self.serve()
                area1.attempt_phone(self.run, case, FakePhone())
                written = json.loads((self.run.out / 'accounts.json').read_text(encoding='utf-8'))
                self.assertEqual([a['stage'] for a in written], ['consented'])

    def test_gate_52_tells_the_app_the_school_name(self):
        school = Reply(200, [{'id': 'U'}])  # 시험 대학 찾기(region_group 'e2e') — 계정 공장 한 번 · 가설의 _test_university 한 번
        self.serve({('GET', '/rest/v1/universities'): [school, school, Reply(200, [{'name': '테스트대학교'}])]})
        phone = FakePhone()
        area1.attempt_phone(self.run, 'E-GATE-52', phone)
        self.assertEqual(phone.jobs[0]['university'], '테스트대학교')

    def test_gate_54_checks_what_was_saved(self):
        self.serve({('GET', '/rest/v1/profiles'): Reply(200, [{'major': '컴퓨터공학과', 'student_number': '21'}])})
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-54', FakePhone())[0], 'pass')
        self.serve({('GET', '/rest/v1/profiles'): Reply(200, [{'major': None, 'student_number': None}])})
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-54', FakePhone())[0], 'fail')

    def test_gate_56_one_token_row_before_and_after_saving(self):
        one = Reply(200, [{'token': 't1'}])
        self.serve({('GET', '/rest/v1/push_tokens'): one})
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-56', phone)[0], 'pass')
        self.assertEqual([j.get('fresh', True) for j in phone.jobs], [True, False])
        self.serve({('GET', '/rest/v1/push_tokens'): [one, Reply(200, [{'token': 't1'}, {'token': 't2'}])]})
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-56', FakePhone())[0], 'fail')

    def test_gate_56_no_token_before_saving_fails(self):
        self.serve({('GET', '/rest/v1/push_tokens'): Reply(200, [])})
        self.assertEqual(area1.attempt_phone(self.run, 'E-GATE-56', FakePhone())[0], 'fail')


class OnboardingTest(Base, Texting):
    def setUp(self):
        super().setUp()
        self.start_texting(self, '111111', '222222')  # 앞서 나간 옛 문자 — 건너뛰어야 한다

    TEXTING = ('E-ONB-06', 'E-ONB-07', 'E-ONB-10', 'E-ONB-11', 'E-ONB-16', 'E-ONB-17')
    NOT_TEXTING = ('E-ONB-01', 'E-ONB-02', 'E-ONB-12', 'E-ONB-13', 'E-ONB-15')

    def run_texting(self, case, phone=None, routes=None):
        """문자를 받는 가설 하나. 앱이 받기를 누르면 서버가 로그에 남기는 것을 0.05초 뒤 로그에 더해 흉내 낸다."""
        fake = self.serve({('GET', '/rest/v1/profile_private'): Reply(200, [{'phone_number': '\\x9f3a', 'phone_hmac': '\\x01'}]),
                           ('GET', '/rest/v1/profiles'): Reply(200, [{'mbti': None}]), **(routes or {})})
        phone = phone or FakePhone(midway_step={'step': 'code'})
        threading.Timer(0.05, self.sent, args=('333333',)).start()
        return area1.attempt_phone(self.run, case, phone), phone, fake

    def test_the_hypotheses_that_need_a_verified_number_get_the_test_number_and_the_code(self):
        for case in self.TEXTING:
            with self.subTest(case):
                self.start_texting(self, '111111', '222222')  # 가설마다 새 로그 — 앞서 나간 옛 문자(111111 · 222222)는 건너뛴다
                (result, note), phone, _ = self.run_texting(case)
                self.assertEqual(result, 'pass', note)
                self.assertEqual(phone.jobs[0]['phone'], FAKE_PHONE)
                self.assertEqual(phone.gave, [{'code': '333333'}])

    def test_the_other_04_1_hypotheses_never_text_and_get_no_number(self):
        for case in self.NOT_TEXTING:
            with self.subTest(case):
                fake = self.serve()
                phone = FakePhone()
                area1.attempt_phone(self.run, case, phone)
                self.assertNotIn('phone', phone.jobs[0])
                self.assertEqual([p for m, p, _ in fake.calls if p == '/rest/v1/phone_verifications'], [])

    def test_a_texting_hypothesis_starts_from_a_clean_limit_and_binding_table(self):
        _, _, fake = self.run_texting('E-ONB-16')
        calls = [(m, p) for m, p, _ in fake.calls]
        self.assertIn(('DELETE', '/rest/v1/phone_verifications'), calls)
        self.assertIn(('PATCH', '/rest/v1/profile_private'), calls)

    def test_a_production_target_is_blocked_before_any_account_or_app(self):
        for case in self.TEXTING:
            with self.subTest(case):
                attempts = forbid_requests(self)
                self.run.cfg = PROD
                phone = FakePhone()
                result, note = area1.attempt_phone(self.run, case, phone)
                self.run.cfg = CFG
                self.assertEqual(result, 'blocked')
                self.assertIn('운영', note)
                self.assertEqual(phone.jobs, [])
                self.assertEqual(attempts, [])

    def test_a_local_database_but_a_production_api_address_is_blocked_before_any_account_or_app(self):
        for case in self.TEXTING:
            with self.subTest(case):
                attempts = forbid_requests(self)
                self.run.cfg = {**CFG, 'SUPABASE_URL': LOCAL_DB, 'API_BASE_URL': PROD_API}
                phone = FakePhone()
                result, note = area1.attempt_phone(self.run, case, phone)
                self.run.cfg = CFG
                self.assertEqual(result, 'blocked')
                self.assertIn('API', note)
                self.assertEqual(phone.jobs, [])
                self.assertEqual(attempts, [])

    def test_without_the_test_number_the_hypothesis_is_blocked_not_run_with_a_random_one(self):
        for case in self.TEXTING:
            with self.subTest(case):
                self.serve()
                phone = FakePhone()
                with environment(E2E_SERVER_LOG=str(self.log)):
                    result, note = area1.attempt_phone(self.run, case, phone)
                self.assertEqual(result, 'blocked')
                self.assertIn('시험 번호', note)
                self.assertEqual(phone.jobs, [])

    def test_without_the_server_log_the_hypothesis_is_blocked_before_the_app_starts(self):
        for case in self.TEXTING:
            with self.subTest(case):
                self.serve()
                phone = FakePhone()
                with environment(E2E_TEST_PHONE=FAKE_PHONE):
                    result, note = area1.attempt_phone(self.run, case, phone)
                self.assertEqual(result, 'blocked')
                self.assertIn('E2E_SERVER_LOG', note)
                self.assertEqual(phone.jobs, [])

    def test_the_test_number_is_not_in_any_note_or_file_the_run_wrote(self):
        routes = {('GET', '/rest/v1/profile_private'): Reply(200, [{'phone_number': '+821098765432', 'phone_hmac': None}])}  # 암호화가 안 된 채 저장됨
        (result, note), _, _ = self.run_texting('E-ONB-11', routes=routes)
        self.assertEqual(result, 'fail')
        self.assertIn('phone_number', note)  # 평문이 저장됐다는 판정은 하되 값은 적지 않는다
        self.assertNotIn('9876', note)
        written = ''.join(path.read_text(encoding='utf-8', errors='ignore') for path in self.run.out.rglob('*') if path.is_file())
        self.assertNotIn('9876', written)

    def test_onb_03_someone_else_holds_the_nickname_the_app_types(self):
        fake = self.serve()
        phone = FakePhone()
        area1.attempt_phone(self.run, 'E-ONB-03', phone)
        held = [b['nickname'] for m, p, b in fake.calls if p == '/profile-onboarding/basic-info']
        self.assertIn(phone.jobs[0]['nickname'], held)
        self.assertRegex(phone.jobs[0]['nickname'], r'^[A-Z][a-z]{4}$')

    def test_onb_04_clears_the_phone_so_the_account_is_back_on_04_1(self):
        fake = self.serve()
        phone = FakePhone()
        area1.attempt_phone(self.run, 'E-ONB-04', phone)
        self.assertIn({'phone_number': None}, [b for m, p, b in fake.calls if m == 'PATCH' and p == '/rest/v1/profile_private'])
        self.assertIn(phone.jobs[0]['nickname'], [b['nickname'] for m, p, b in fake.calls if p == '/profile-onboarding/basic-info'])

    def test_onb_06_gives_the_app_the_youngest_birth_year(self):
        _, phone, _ = self.run_texting('E-ONB-06')
        self.assertEqual(phone.jobs[0]['year'], area1.datetime.now(area1.SEOUL).year - 19)

    def test_onb_11_phone_is_stored_encrypted_with_its_hmac(self):
        (result, note), _, _ = self.run_texting('E-ONB-11')
        self.assertEqual(result, 'pass', note)

    def test_onb_11_plain_number_or_missing_hmac_fails(self):
        for row in ({'phone_number': '+821098765432', 'phone_hmac': '\x01'}, {'phone_number': '\x9f3a', 'phone_hmac': None}):
            self.start_texting(self, '111111')
            (result, _), phone, _ = self.run_texting('E-ONB-11', routes={('GET', '/rest/v1/profile_private'): Reply(200, [row])})
            self.assertEqual(result, 'fail', row)
            self.assertEqual(phone.jobs[0]['phone'], FAKE_PHONE)

    def test_onb_13_api_refuses_the_old_ten_digit_number_and_stores_nothing(self):
        """가입 번호는 010 + 8자리만(2026-10-15 대장 지시 — 전화번호_인증 §8 결정 1 추천안). 옛 011 10자리는 422 다."""
        refused = {('POST', '/profile-onboarding/basic-info'): Reply(422, {'detail': '올바른 휴대폰 번호를 입력해 주세요'}),
                   ('GET', '/rest/v1/profile_private'): Reply(200, [{'phone_number': None, 'phone_hmac': None}])}
        fake = self.serve(refused)
        self.assertEqual(area1.attempt_phone(self.run, 'E-ONB-13', FakePhone())[0], 'pass')
        sent = [b['phone_number'] for m, p, b in fake.calls if p == '/profile-onboarding/basic-info']
        self.assertIn('011-123-4567', sent)
        for wrong in ({**refused, ('POST', '/profile-onboarding/basic-info'): Reply(200, {'ok': True})},
                      {**refused, ('GET', '/rest/v1/profile_private'): Reply(200, [{'phone_number': '\\x9f', 'phone_hmac': '\\x01'}])}):
            self.serve(wrong)
            self.assertEqual(area1.attempt_phone(self.run, 'E-ONB-13', FakePhone())[0], 'fail', wrong)

    def test_onb_16_and_17_need_an_empty_mbti(self):
        for case in ('E-ONB-16', 'E-ONB-17'):
            for mbti, expected in ((None, 'pass'), ('ENTP', 'fail')):
                self.start_texting(self, '111111')
                result, _, _ = self.run_texting(case, routes={('GET', '/rest/v1/profiles'): Reply(200, [{'mbti': mbti}])})
                self.assertEqual(result[0], expected, (case, mbti))

    def test_onb_18_kakao_id_is_trimmed(self):
        decrypt = ('POST', '/rest/v1/rpc/decrypt_profile_private')  # 평문 열은 M2 로 없어진다 — 복호화 RPC 로만 읽는다
        self.serve({decrypt: Reply(200, [{'real_name': None, 'kakao_id': 'cm_test'}])})
        phone = FakePhone()
        self.assertEqual(area1.attempt_phone(self.run, 'E-ONB-18', phone)[0], 'pass')
        self.assertEqual(phone.jobs[0]['kakao'], '  cm_test  ')
        self.serve({decrypt: Reply(200, [{'real_name': None, 'kakao_id': '  cm_test  '}])})
        self.assertEqual(area1.attempt_phone(self.run, 'E-ONB-18', FakePhone())[0], 'fail')


class StartScreenContractTest(unittest.TestCase):
    """앱 쪽(integration_test)의 화면 이름이 지금 앱 글자와 맞는지 — 소셜 로그인 전환으로 'login' 을 'start' · 'schoolEmail' 로 나눴다."""

    @staticmethod
    def read(*parts):
        return (tools.ROOT / 'frontend').joinpath(*parts).read_text(encoding='utf-8')

    def screens(self):
        source = self.read('integration_test', 'area1.dart')
        table = source[source.index('const screens = {'):source.index('};', source.index('const screens = {'))]
        return dict(re.findall(r"^  '([\w-]+)': '([^']*)',", table, re.M))

    def test_start_and_school_email_are_split_and_login_is_gone(self):
        screens = self.screens()
        self.assertNotIn('login', screens)
        # 화면 문구는 문구 파일(ARB)에 있다 — 그 글자의 키를 화면 파일이 읽어야 한다(1.0.2 B8).
        messages = tools.arb_messages()
        start = [self.read('lib', 'auth', 'social', 'view', 'start_view.dart')]
        sign_up = [self.read('lib', 'auth', 'school_email', 'view', 'sign_up_screen.dart')]
        self.assertTrue(label_backed(screens['start'], start, messages))
        self.assertTrue(label_backed(screens['schoolEmail'], sign_up, messages))

    def test_no_app_side_hypothesis_still_waits_for_the_old_login_screen(self):
        for path in sorted((tools.ROOT / 'frontend' / 'integration_test').glob('*.dart')):
            source = path.read_text(encoding='utf-8')
            self.assertNotIn("screen('login')", source, path.name)
            self.assertNotIn("arrive(tester, 'login'", source, path.name)

    def test_the_social_buttons_the_app_side_looks_for_are_the_app_labels(self):
        area1_dart = self.read('integration_test', 'area1.dart')
        labels = self.read('lib', 'auth', 'social', 'view', 'social_login_button.dart')
        for name in ('kakao', 'google'):
            label = re.search(rf"static const String {name} = '([^']+)';", labels).group(1)
            self.assertIn(f"'{label}'", area1_dart)
        self.assertIn("'E-AUTH-23': _session(", area1_dart)

    def test_the_rejected_text_on_02_is_the_servers(self):
        self.assertIn(f"const _rejected = '{area1.REJECTED}';", self.read('integration_test', 'area1.dart'))

    def test_tap_waits_past_the_longest_route_transition(self):
        # 탭이 아닌 화면은 플랫폼 기본 전환(안드로이드 450ms · iOS 500ms, app_router.dart `_PlatformRoute`)으로 뜨고 닫힌다 —
        # tap 뒤 대기가 그보다 짧으면 뒤로가기 직후 아직 닫히는 화면의 요소를 다음 tap 이 집는다(독립 검토 권고).
        source = self.read('integration_test', 'area1.dart')
        body = source[source.index('Future<void> tap('):source.index('Future<void> type(')]
        waits = [int(ms) for ms in re.findall(r'milliseconds: (\d+)', body)]
        self.assertTrue(waits and waits[-1] > 500, waits)


class PhoneVerificationContractTest(unittest.TestCase):
    """앱 쪽(integration_test)이 문자 인증을 거치는 길 — 인증번호 받기를 누르는 곳은 한 군데이고, 거기엔 PC 가 준 시험 번호만 들어간다."""

    SENDING = ('E-ONB-05', 'E-ONB-06', 'E-ONB-07', 'E-ONB-10', 'E-ONB-11', 'E-ONB-16', 'E-ONB-17')

    @staticmethod
    def sources():
        folder = tools.ROOT / 'frontend' / 'integration_test'
        return {path.name: path.read_text(encoding='utf-8') for path in sorted(folder.glob('*.dart'))}

    def case_body(self, source, case):
        start = source.index(f"'{case}': _session(")
        return source[start:source.index("'E-", start + 10)] if "'E-" in source[start + 10:] else source[start:]

    def test_no_hypothesis_is_blocked_for_want_of_a_verified_number_any_more(self):
        for name, source in self.sources().items():
            self.assertNotIn('_needsVerifiedPhone', source, name)

    def test_the_send_button_is_tapped_in_exactly_one_place_and_only_after_checking_the_typed_number_is_the_job_number(self):
        taps = [(name, source.count('tap(tester, button(_sendCode))')) for name, source in self.sources().items()]
        self.assertEqual([t for t in taps if t[1]], [('area1.dart', 1)])
        source = self.sources()['area1.dart']
        body = source[source.index('Future<void> _verifyPhone('):]
        body = body[:body.index('\n}\n')]
        self.assertLess(body.index("job['phone']"), body.index('tap(tester, button(_sendCode))'))
        self.assertLess(body.index('시험 번호가 아님'), body.index('tap(tester, button(_sendCode))'))
        self.assertIn("step('code')", body)

    def test_the_random_number_is_never_typed_by_a_sending_hypothesis(self):
        areas = self.sources()
        for case in self.SENDING:
            source = areas['area1_b6.dart'] if case == 'E-ONB-05' else areas['area1.dart']
            body = self.case_body(source, case)
            self.assertIn('_verifyPhone(', body.replace('_fillVerifiedBasics(', '_verifyPhone('), case)
            self.assertNotIn('_randomPhone', body, case)

    def test_the_labels_the_app_side_looks_for_are_the_app_labels(self):
        messages = tools.arb_messages()
        source = self.sources()['area1.dart']
        for const, key in (('_sendCode', 'profileBasicInfoPhoneSend'), ('_codePlaceholder', 'profileBasicInfoCodePlaceholder'),
                           ('_phoneVerified', 'profileBasicInfoPhoneVerified')):
            self.assertIn(f"const {const} = '{messages[key]}';", source)

    def test_the_two_device_hypothesis_waits_for_its_turn_before_asking_for_the_code(self):
        body = self.case_body(self.sources()['area1_b6.dart'], 'E-ONB-05')
        self.assertIn('waitForTurn: true', body)
        self.assertLess(body.index('_fillVerifiedBasics('), body.index("step('typed')"))


if __name__ == '__main__':
    unittest.main()

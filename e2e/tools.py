"""E2E 진행 프로그램의 연장 — 우편함 · adb · 설정 · Supabase/FastAPI 호출 · 결과 기록. 표준 라이브러리만 쓴다.

비밀값(서비스 키)은 [service_key] 로 그때그때 받아 메모리에만 둔다 — 파일 · 결과 · 로그에 적지 않는다.
"""

import contextlib
import hashlib
import hmac
import http.client
import importlib.util
import json
import os
import queue
import random
import re
import secrets
import ssl
import string
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from datetime import date, datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENV_FILE = ROOT / 'frontend' / 'e2e.env'
PACKAGE = 'io.github.juunn.campusmate'
# 자식 프로세스 출력은 UTF-8 로 읽는다 — 윈도 기본(cp949)으로 읽으면 dumpsys 의 한글에서 UnicodeDecodeError 로 stdout 이 None 이 된다.
TEXT = dict(capture_output=True, text=True, encoding='utf-8', errors='replace')
DEVICE_PORT = 8765  # 기기 쪽은 늘 이 포트 — PC 쪽 포트는 adb reverse 로 기기마다 가른다.
# 기기 이름 → PC 쪽 포트. 실폰 시리얼은 공개 저장소에 두지 않고 e2e.env 의 E2E_DEVICE_A 에서 읽는다.
DEVICES = {'A': 8765, 'B': 8766}
DEFAULT_SERIALS = {'B': 'emulator-5554'}


class Hub:
    """PC 우편함. 진행이 [tell] 로 넣은 일감을 앱이 GET /hear 로 가져가고, 앱이 POST /say 로 보낸 것을 진행이 [wait] 로 받는다."""

    def __init__(self, port):
        self._jobs = queue.Queue()
        self._said = queue.Queue()
        hub = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                url = urllib.parse.urlsplit(self.path)
                if url.path != '/hear':
                    return self.send_error(404)
                # 긴 폴링 — 기다리는 동안 일감이 오면 바로 준다. 앱은 204 면 다시 묻는다.
                # ponytail: 꺼진 앱의 늦은 /hear 가 다음 일감을 가로챌 수 있다 — 5초로 창을 좁혔다. 실제로 생기면 일감에 시도 번호를 붙여 앱이 확인.
                wait = float(urllib.parse.parse_qs(url.query).get('wait', ['5'])[0])
                try:
                    job = hub._jobs.get(timeout=wait) if wait > 0 else hub._jobs.get_nowait()
                except queue.Empty:
                    self.send_response(204)
                    return self.end_headers()
                body = json.dumps(job).encode()
                self.send_response(200)
                self.send_header('Content-Type', 'application/json')
                self.send_header('Content-Length', str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_POST(self):
                if self.path != '/say':
                    return self.send_error(404)
                hub._said.put(json.loads(self.rfile.read(int(self.headers['Content-Length']))))
                self.send_response(204)
                self.end_headers()

            def log_message(self, *args):
                pass

        self._server = ThreadingHTTPServer(('127.0.0.1', port), Handler)
        self.port = self._server.server_address[1]
        threading.Thread(target=self._server.serve_forever, daemon=True).start()

    def tell(self, job):
        """새 일감 하나만 남긴다 — 앞 시도에서 앱이 못 가져간 일감 · 늦게 온 말이 다음 시도에 섞이지 않게."""
        for q in (self._jobs, self._said):
            while not q.empty():
                q.get_nowait()
        self._jobs.put(job)

    def go(self, extra=None):
        """중간에 멈춘 앱을 다시 보낸다 — [tell] 과 달리 남은 말을 지우지 않는다. [extra](dict)는 앱이 `step` 의 답으로 듣는다."""
        self._jobs.put({**(extra or {}), 'go': True})

    def wait(self, timeout):
        """앱이 보낸 다음 말. [timeout] 초 안에 없으면 None. 가설 시간 상한이 먼저 닿으면 None 이 아니라 [CaseTimeout]."""
        left = _time_left()
        capped = left is not None and left < timeout
        try:
            return self._said.get(timeout=max(0, left) if capped else timeout)
        except queue.Empty:
            if capped:
                _expire('앱의 답을 기다리다 가설 시간 상한을 넘김')
            return None

    def result(self, timeout):
        """`result` 가 든 말이 올 때까지 — 중간 값(로그인 됨 등)은 건너뛴다. [timeout] 초 안에 없으면 None."""
        deadline = time.monotonic() + timeout
        while (said := self.wait(max(0, deadline - time.monotonic()))) is not None:
            if 'result' in said:
                return said
        return None

    def close(self):
        self._server.shutdown()
        self._server.server_close()


def env_file():
    """환경 변수 `E2E_ENV` 가 있으면 그 파일(로컬 Docker 시험용), 없으면 `frontend/e2e.env`."""
    return Path(os.environ['E2E_ENV']) if os.environ.get('E2E_ENV') else ENV_FILE


def is_local(cfg=None):
    """SUPABASE_URL 이 운영(`https://<ref>.supabase.co`)이 아니면 로컬 시험이다 — 운영 프로젝트(gcloud)로 가는 길을 모두 막는 기준.
    호스트 이름 끝이 `.supabase.co` 일 때만 운영으로 본다(`...supabase.co.evil.com` · `evilsupabase.co` · `운영@127.0.0.1` 은 로컬).
    [cfg] 가 없으면 env_file() 을 읽는다. 파일이 없을 때: E2E_ENV 를 직접 적었으면 로컬(오타를 운영으로 읽지 않는다), 아니면 늘 하던 대로 운영."""
    if cfg is None:
        if not env_file().exists():
            return bool(os.environ.get('E2E_ENV'))
        cfg = env()
    return not (urllib.parse.urlsplit(cfg.get('SUPABASE_URL', '')).hostname or '').endswith('.supabase.co')


def require_cloud(what):
    """gcloud(운영 프로젝트)를 부르는 함수의 첫 줄 — 로컬 시험이면 부르기 전에 [Blocked]."""
    if is_local():
        raise Blocked(f'{what}: 로컬 시험(SUPABASE_URL 이 운영이 아님)이라 gcloud(운영 프로젝트)를 부르지 않는다')


def arb_messages():
    """문구 파일(frontend/lib/l10n/app_ko.arb)의 문구 키 → 글자. `@키` 메타데이터와 `@@locale` 은 뺀다."""
    arb = json.loads((ROOT / 'frontend' / 'lib' / 'l10n' / 'app_ko.arb').read_text(encoding='utf-8'))
    return {key: value for key, value in arb.items() if not key.startswith('@')}


def arb_literals():
    """문구 파일(frontend/lib/l10n/app_ko.arb)의 문구마다 Dart 홑따옴표 문자열 모양(`'글자'`)으로 다시 감싼 글자를 줄마다 하나씩.
    화면 문구를 ARB 로 옮긴 뒤에도 "화면 코드에 `'글자'` 가 있다" 는 소스 읽기 시험이 그대로 맞게 한다(줄바꿈 · 따옴표 · 역슬래시는 Dart 소스 모양으로 이스케이프).
    `{이름}` 자리표시자가 든 문구는 Dart 보간(`$이름`)과 달라 이 모양으로 못 찾는다 — 그런 단언은 시험이 직접 ARB 를 읽는다."""
    escaped = (value.replace('\\', '\\\\').replace("'", "\\'").replace('\n', '\\n') for value in arb_messages().values())
    return '\n'.join(f"'{text}'" for text in escaped)


def lib_screens_text():
    """`frontend/lib` 의 모든 dart 소스 + [arb_literals]. 소스 읽기 시험이 "화면 어딘가에 이 글자가 있다" 를 볼 때 쓴다.
    생성 파일(lib/l10n/app_localizations*.dart)은 ARB 와 같은 글자라 빼서, 생성 여부와 상관없이 같은 결과가 나온다."""
    lib = ROOT / 'frontend' / 'lib'
    sources = [path.read_text(encoding='utf-8') for path in sorted(lib.rglob('*.dart')) if 'l10n' not in path.relative_to(lib).parts[:1]]
    return '\n'.join([*sources, arb_literals()])


def results_root(base, today=None):
    """결과 폴더. 로컬 시험은 `<base>/로컬_<날짜>` — 운영 signup_blocks 스냅샷 · 별칭 번호표와 섞이지 않는다."""
    return Path(base) / f'로컬_{today or date.today()}' if is_local() else Path(base)


def env(path=None):
    """`frontend/e2e.env`(gitignore) — 빌드의 --dart-define-from-file 과 같은 파일을 진행도 읽는다. `E2E_ENV` 로 다른 파일을 가리킬 수 있다."""
    path = path or env_file()
    if not Path(path).exists():
        raise SystemExit(f'{path} 가 없다 — SUPABASE_URL · SUPABASE_ANON_KEY · API_BASE_URL · E2E_MAIL_BASE · E2E_DEVICE_A 를 적는다.')
    pairs = {}
    for line in Path(path).read_text(encoding='utf-8').splitlines():
        line = line.strip()
        if line and not line.startswith('#') and '=' in line:
            key, value = line.split('=', 1)
            pairs[key.strip()] = value.strip()
    return pairs


def serial(name, cfg):
    """기기 이름(A · B) → adb 시리얼."""
    return cfg.get(f'E2E_DEVICE_{name}') or DEFAULT_SERIALS.get(name)


# ── 시간 상한 ──────────────────────────────────────────────────────────────────────────────────
# 에뮬 연락처 201명 넣기가 17분 넘게 걸려 SAFE-43 이 결과 없이 멈춘 일(10-05)에서 — 끝없이 기다리는 자리를 없앤다.
# adb 명령 하나는 ADB_TIMEOUT 초, 가설 하나는 CASE_LIMIT 초(가설마다 CASE_LIMITS 로 늘림). 넘으면 [CaseTimeout] → 그 가설만 blocked.

ADB_TIMEOUT = 120
CASE_LIMIT = 420
CASE_LIMITS = {}  # 가설 번호 → 초. 오래 걸리는 것이 스스로 적는다(연락처 201명 등)
_deadline = None  # 가설 하나의 끝 시각(monotonic) — run_case 가 건다
_patience = None  # 이 안에서 부르는 adb 명령 하나의 상한을 늘린다


class CaseTimeout(Exception):
    """가설 하나가 시간 상한을 넘김 — 결과는 fail 이 아니라 blocked(시간 초과)."""


@contextlib.contextmanager
def case_deadline(seconds):
    global _deadline
    _deadline = None if seconds is None else time.monotonic() + seconds
    try:
        yield
    finally:
        _deadline = None


@contextlib.contextmanager
def adb_patience(seconds):
    """오래 걸리는 것이 알려진 adb 명령(연락처 스크립트 · 앱 설치)만 상한을 늘린다. 가설 상한은 그대로 걸려 있다."""
    global _patience
    before, _patience = _patience, seconds
    try:
        yield
    finally:
        _patience = before


def _time_left():
    return None if _deadline is None else _deadline - time.monotonic()


def _expire(what):
    """상한을 넘겼다 — 한 번만 던지고 상한을 푼다(터진 뒤 연락처 지우기 · 권한 되돌리기 같은 뒤처리가 같은 상한에 또 막히지 않게)."""
    global _deadline
    _deadline = None
    raise CaseTimeout(what)


def lift_deadline():
    """뒤처리(연락처 지우기 · 권한 되돌리기)를 시작할 때 부른다 — 본문이 상한 바로 뒤에 끝나도 뒤처리의 첫 adb 가 호출 전에 막히지 않게.
    이미 지난 상한만 푼다(한 가설에서 on_device 를 두 번 쓰는 SAFE-36 의 둘째 판은 아직 상한 안이다). 뒤처리 adb 도 명령마다 ADB_TIMEOUT 상한은 있다."""
    global _deadline
    if _deadline is not None and _deadline <= time.monotonic():
        _deadline = None


def _limited(cmd, what, **options):
    allowed, left = _patience or ADB_TIMEOUT, _time_left()
    if left is not None:
        if left <= 0:
            _expire(f'가설 시간 상한을 넘김({what} 를 부르기 전)')
        allowed = min(allowed, left)
    try:
        return subprocess.run(cmd, timeout=allowed, **options).stdout
    except subprocess.TimeoutExpired:
        if left is not None and allowed >= left:
            _expire(f'가설 시간 상한을 넘김({what} 가 끝나기 전)')
        _expire(f'{what} 가 {allowed:.0f}초 안에 안 끝남')


def adb(serial, *args, check=True):
    return _limited(['adb', '-s', serial, *args], f'adb {" ".join(args)[:60]}', **TEXT, check=check)


def adb_bytes(serial, *args, check=False):
    """adb 출력을 바이트로 — 화면 사진 · uiautomator dump. [adb] 와 같은 상한을 쓴다."""
    return _limited(['adb', '-s', serial, *args], f'adb {" ".join(args)[:60]}', capture_output=True, check=check)


def devices():
    return _limited(['adb', 'devices'], 'adb devices', **TEXT)


def screencap(serial):
    """기기 화면 한 장(PNG 바이트)."""
    return adb_bytes(serial, 'exec-out', 'screencap', '-p', check=True)


def service_key():
    """서비스 키를 돌려준다 — 메모리에만 둔다. 환경 변수 `E2E_SERVICE_KEY`(로컬 스택 키)가 있으면 그 값, 없으면 운영 Secret Manager.
    로컬 시험에서 키가 없으면 운영 키를 받으러 가지 않고 멈춘다."""
    if os.environ.get('E2E_SERVICE_KEY'):
        return os.environ['E2E_SERVICE_KEY']
    require_cloud('서비스 키(Secret Manager) — 로컬 시험은 E2E_SERVICE_KEY 로 로컬 키를 준다')
    return subprocess.run(
        ['gcloud', 'secrets', 'versions', 'access', 'latest', '--secret=supabase-service-role-key'],
        **TEXT, check=True, shell=True,  # 윈도는 gcloud 가 .cmd 라 shell 로 부른다
    ).stdout.strip()


def identity_key():
    """서버 신원 해시 키(Secret Manager `identity-hmac-key`) — 전화 인증 줄의 번호 해시에만 쓰고 메모리에만 둔다.
    로컬 시험이면 운영 키를 받으러 가지 않고 멈춘다(로컬 서버는 보통 문자 인증을 끄고 돌아 이 키가 필요 없다)."""
    require_cloud('신원 해시 키(Secret Manager)')
    return subprocess.run(
        ['gcloud', 'secrets', 'versions', 'access', 'latest', '--secret=identity-hmac-key'],
        **TEXT, check=True, shell=True,  # 윈도는 gcloud 가 .cmd 라 shell 로 부른다
    ).stdout.strip()


def phone_hmac(key, raw):
    """04-1 번호 [raw] 의 해시(bytea `\\x…`) — 서버 basic-info 와 같은 값. 번호 모양은 서버 파일(profile_onboarding/phone_number.py,
    표준 라이브러리만 씀)의 to_signup_e164 를 그대로 불러 맞춘다(`+82` + 앞 0 뺀 숫자). HMAC 은 signup_policy.hash_phone 과 같은 한 줄 —
    그 파일은 httpx 를 불러 하네스가 못 읽는다. 같은 값인지는 test_factory_flow 가 서버 함수와 견준다."""
    spec = importlib.util.spec_from_file_location('server_phone_number', ROOT / 'backend' / 'app' / 'profile_onboarding' / 'phone_number.py')
    server = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(server)
    e164 = server.to_signup_e164(raw)
    if e164 is None:
        raise Blocked('가입 번호 규칙(to_signup_e164)에 안 맞는 번호 — 서버가 phone_number_invalid 로 거절한다')
    return f'\\x{hmac.new(key.encode(), e164.encode(), hashlib.sha256).hexdigest()}'


class Reply(tuple):
    """(상태 코드, 본문) — 둘로 풀어 쓰고, 응답 헤더는 [headers](소문자 키)로 본다(X-Account-Status 같은 가설)."""

    def __new__(cls, status, body, headers=None):
        reply = super().__new__(cls, (status, body))
        reply.headers = {k.lower(): v for k, v in (headers or {}).items()}
        return reply

    status = property(lambda self: self[0])
    body = property(lambda self: self[1])


# 일시적인 끊김(WinError 10054 · SSL bad record mac · 시간 초과 · DNS) — 재시도하면 되는 것들. HTTPError(상태 코드)는 URLError 의 자식이지만
# 아래 _send 가 먼저 Reply 로 바꾸므로 여기 오지 않는다.
TRANSIENT = (ConnectionError, ssl.SSLError, TimeoutError, urllib.error.URLError, http.client.HTTPException)
RETRIES = [0]  # 지난 take_retries 뒤로 다시 보낸 횟수 — 진행 프로그램이 가설 메모에 적는다
RETRIED = []  # 다시 보낸 요청의 "메서드 경로"(쿼리 · 주소 앞부분 · 토큰 없이, id 는 :id) — 어느 호출이었는지 메모에 적는다
_ID = re.compile(r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')


def take_retries():
    """가설 하나 동안 다시 보낸 횟수를 읽고 0 으로 돌린다(다시 보낸 요청 목록도 함께 비운다)."""
    count, RETRIES[0] = RETRIES[0], 0
    RETRIED.clear()
    return count


def retry_paths():
    """지난 take_retries 뒤로 다시 보낸 요청들의 "메서드 경로" — 비우지 않는다(비우는 건 take_retries)."""
    return list(RETRIED)


def call(method, url, headers=None, body=None, raw=None, tries=4, retry=True):
    """요청 하나 → [Reply]. 일시적인 끊김은 1 · 2 · 4초 간격으로 [tries]-1 번까지 다시 보낸다(안 되면 마지막 예외가 그대로 올라간다).
    서버에 닿았는지 모호한 POST 도 다시 보낸다 — 시험 데이터라 중복돼도 뒷정리가 지운다.
    두 번 적용되면 결과가 달라지는 요청(메시지 보내기 · 하트 차감 · 신고 · 투표)은 `retry=False` 로 한 번만 보낸다 —
    rest · admin · api · form 과 area1._api 가 그대로 넘긴다."""
    tries = tries if retry else 1
    for attempt in range(tries):
        try:
            return _send(method, url, headers, body, raw)
        except TRANSIENT:
            if attempt == tries - 1:
                raise
            RETRIES[0] += 1
            RETRIED.append(f"{method} {_ID.sub(':id', urllib.parse.urlsplit(url).path)}")
            time.sleep(2 ** attempt)


def _send(method, url, headers, body, raw):
    """요청 한 번 → [Reply]. 본문 JSON · JSON 아니면 글자 · 없으면 None — 4xx · 5xx 도 예외 없이 돌려준다(가설이 상태 코드를 본다).
    [raw] = (바이트, Content-Type) 면 JSON 대신 그대로 보낸다(사진 multipart · Storage 올리기)."""
    data, kind = raw if raw else (None if body is None else json.dumps(body).encode(), 'application/json')
    req = urllib.request.Request(url, data=data, method=method, headers={'Content-Type': kind, **(headers or {})})
    try:
        with urllib.request.urlopen(req, timeout=30) as res:
            status, got, head = res.status, res.read(), res.headers
    except urllib.error.HTTPError as e:
        status, got, head = e.code, e.read(), e.headers
    head = dict(head.items()) if head else {}
    if not got:
        return Reply(status, None, head)
    try:
        return Reply(status, json.loads(got), head)
    except ValueError:
        return Reply(status, got.decode(errors='replace'), head)


def rest(cfg, key, method, path, body=None, token=None, prefer=None, **options):
    """Supabase REST(`/rest/v1/...`). 서비스 키로 읽고 쓰거나, [key]=anon 키 + [token]=사용자 access_token 으로 RLS 를 거친다.
    [prefer] 는 PostgREST `Prefer` 머리(예: `resolution=ignore-duplicates` — 같은 기본 키가 있으면 넣지 않는다)."""
    headers = {'apikey': key, 'Authorization': f'Bearer {token or key}', **({'Prefer': prefer} if prefer else {})}
    return call(method, f"{cfg['SUPABASE_URL']}/rest/v1/{path}", headers, body, **options)


def admin(cfg, key, method, path, body=None, **options):
    """Supabase Auth 관리자(`/auth/v1/admin/...`) — generate_link · 사용자 삭제. 서비스 키로만."""
    return call(method, f"{cfg['SUPABASE_URL']}/auth/v1/admin/{path}", {'apikey': key, 'Authorization': f'Bearer {key}'}, body, **options)


def api(cfg, method, path, token, body=None, **options):
    """FastAPI(API_BASE_URL) — 사용자 access_token 으로."""
    return call(method, f"{cfg['API_BASE_URL']}{path}", {'Authorization': f'Bearer {token}'}, body, **options)


class Blocked(Exception):
    """가설 준비(계정 만들기 등)가 안 됨 — 결과는 fail 이 아니라 blocked."""


# 뒷정리가 비우는 버킷 — 사용자 파일은 모두 `{id}/` 아래다.
BUCKETS = ('avatars', 'profile-photos', 'student-id-temp', 'heart-task-proofs')
BLOCKS_SNAPSHOT = 'signup_blocks_시작.json'  # E2E_결과/ 안 — 이 밖의 재가입 제한만 시험이 만든 것이다
KEEP_FILE = 'KEEP.txt'  # E2E_결과/ 안 — 적힌 id 는 무슨 일이 있어도 지우지 않는다
# 계정 단계 = "여기까지 끝냈다". basic 뒤 이름은 서버 온보딩 단계(onboarding_progress._STEPS), home = 끝(complete)까지.
# 서버는 아바타 확인(avatar)을 06-3 뒤 맨 끝에 보지만(2026-10-17), 공장은 완성 행을 설문 바로 뒤에 넣는다 — 실제로도 04-3 에서
# 등록한 그림은 06-3 전에 다 된다. 그래야 ideal_note 계정이 06-3 → 리빌 → 20 을 지나고, home 의 06-3 저장이 서버에서 바로 가입을 끝낸다.
# 학생증 단계(pending · verified)는 학생증 제거(10-17)로 없앴다 — 관문은 학교 메일 인증 시각([_profile]) + 학과(gate_done)뿐이라
# consented 계정은 앱이 곧장 3c 로 보낸다.
# 곁가지 둘은 줄 밖이다: needs_school_email = 동의만 하고 학교 메일 인증 전(앱이 02 로 보낸다),
# bio = 완성 아바타 없이 자기소개까지(서버 다음 단계 avatar → 앱이 05-12 에서 기다린다).
STAGES = ('new', 'consented', 'needs_school_email', 'gate_done', 'basic', 'kakao', 'photos', 'appearance',
          'interests', 'my_traits', 'survey', 'avatar', 'ideal_conditions', 'ideal_traits', 'ideal_note', 'bio', 'home')
SIDE_STAGES = {'needs_school_email': ('consented',)}
SIDE_STAGES['bio'] = tuple(s for s in STAGES[1:STAGES.index('bio')] if s not in SIDE_STAGES and s != 'avatar') + ('bio',)
OLD_CONSENT_VERSION = '2026-09-01'  # 서버 상수(consents/policy.py)보다 옛 판 — 재동의 가설이 데이터로 흉내 낸다
PHOTO = ROOT / 'e2e' / 'fixtures' / 'mascot-male.png'  # 실제 사람 사진 대신 앱 마스코트 그림(SafeSearch 통과). 앱 안 그림은 WebP 로 줄여서 올릴 PNG 를 여기 따로 둔다
REFERRAL_LETTERS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'  # generate_referral_code() 와 같은 32글자(0 · O · 1 · I 뺌, 20260928010000)
_CODE_TRIES = 5  # 그 함수도 다섯 번까지 다시 뽑는다
TEST_REGION, TEST_UNIVERSITY = 'e2e', '테스트대학'  # 시험 대학 행(이름 · 지역) — urllib 은 한글 주소를 못 보내 이름은 quote 해서 싣는다
IDENTITY_KEY_VERSION = 1  # 서버 signup_policy.IDENTITY_KEY_VERSION — phone_verifications.phone_hmac_key_version
PRIVATE_KEY_ENV = 'PHONE_ENCRYPTION_KEY'  # 실명 · 카톡 아이디 암호화 키(서버 설정과 같은 이름) — 환경 변수로만 받는다. e2e.env 는 앱 빌드에 들어가서 안 된다


def referral_code():
    """profiles_referral_code_format(`^[A-HJ-NP-Z2-9]{6}$`)에 맞는 새 추천인 코드."""
    return ''.join(secrets.choice(REFERRAL_LETTERS) for _ in range(6))


def mail_base(cfg):
    """E2E_MAIL_BASE(`이름@도메인`) → (이름, 도메인). 시험 계정은 `이름+e2e번호@도메인`."""
    local, _, domain = cfg['E2E_MAIL_BASE'].partition('@')
    return local, domain or 'gmail.com'


def e2e_pattern(cfg):
    """뒷정리 대상 — 이 정규식에 맞는 주소만 지운다."""
    local, domain = mail_base(cfg)
    return re.compile(rf'^{re.escape(local)}\+e2e\d+@{re.escape(domain)}$')


def e2e_university(cfg, key):
    """시험 대학 id — region_group 'e2e' 의 [TEST_UNIVERSITY](메일 도메인은 지워져 도메인으로 못 찾는다). 꼭 한 곳이어야 한다.
    같은 지역에 둘째 학교(area2_time_batch 의 e2e-cohort-… · 손으로 만든 닫힌 학교)가 있어 지역만으로는 못 고른다.
    0곳 · 여러 곳이면 [Blocked] — 엉뚱한 학교에 시험 계정을 넣지 않는다. 공개 저장소라 학교 id 는 코드에 적지 않는다."""
    status, rows = rest(cfg, key, 'GET', f'universities?region_group=eq.{TEST_REGION}&name=eq.{urllib.parse.quote(TEST_UNIVERSITY)}&select=id')
    if status != 200:
        raise Blocked(f'universities 읽기 {status}')
    if len(rows) != 1:
        raise Blocked(f"시험 대학({TEST_UNIVERSITY}, region_group '{TEST_REGION}')이 {len(rows)}곳 — 꼭 한 곳이어야 한다")
    return rows[0]['id']


def keep_ids(text):
    return set(re.findall(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', text))


def keep(root):
    path = Path(root) / KEEP_FILE
    if not path.exists():
        raise SystemExit(f'{path} 가 없다 — 지우면 안 되는 계정을 모르면 지우지 않는다.')
    return keep_ids(path.read_text(encoding='utf-8'))


def auth_users(cfg, key):
    users, page = [], 1
    while True:
        status, body = admin(cfg, key, 'GET', f'users?page={page}&per_page=1000')
        if status != 200:
            raise SystemExit(f'사용자 목록을 못 읽었다({status})')
        users += body['users']
        if len(body['users']) < 1000:
            return users
        page += 1


def real_users(users, pattern, keep):
    """시험 계정(`+e2e` 별칭)도 KEEP 도 아닌 사용자 — 하나라도 있으면 운영 쓰기를 하지 않는다."""
    return [u for u in users if u['id'] not in keep and not pattern.match((u.get('email') or '').lower())]


def ensure_no_real_users(cfg, key, root):
    """운영 쓰기 · 지우기 전마다 — 실사용자가 하나라도 보이면 멈춘다(설계 2절 안전). 통과하면 0."""
    real = real_users(auth_users(cfg, key), e2e_pattern(cfg), keep(root))
    if real:
        raise SystemExit(f'실사용자 {len(real)}명이 보인다 — 멈춘다')
    return 0


def _service(cfg, key, method, path, body=None):
    return call(method, f"{cfg['SUPABASE_URL']}{path}", {'apikey': key, 'Authorization': f'Bearer {key}'}, body)


def storage_paths(cfg, key, bucket, prefix):
    """버킷 안 [prefix] 아래 파일 경로 전부(폴더는 따라 들어간다)."""
    status, items = _service(cfg, key, 'POST', f'/storage/v1/object/list/{bucket}', {'prefix': prefix, 'limit': 1000})
    if status != 200:
        raise SystemExit(f'{bucket}/{prefix} 목록을 못 읽었다({status})')
    for item in items:
        path = f"{prefix}/{item['name']}"
        if item.get('id') is None:
            yield from storage_paths(cfg, key, bucket, path)
        else:
            yield path


def delete_user(cfg, key, uid, keep):
    """버킷 4개의 `{id}/` 와 그 계정이 넣었거나 받은 신고를 지우고 관리자 삭제(프로필 이하는 cascade). KEEP 은 여기서 한 번 더 막는다."""
    if uid in keep:
        raise SystemExit(f'{uid} 는 KEEP 이다 — 지우지 않는다')
    for bucket in BUCKETS:
        paths = list(storage_paths(cfg, key, bucket, uid))
        if paths:
            status, body = _service(cfg, key, 'DELETE', f'/storage/v1/object/{bucket}', {'prefixes': paths})
            if status >= 300:  # 파일을 남긴 채 계정을 지우면 `{id}/` 가 고아가 된다
                raise SystemExit(f'{bucket}/{uid}/ 비우기 실패({status}) {body}')
    # 그 계정이 넣었거나 받은 신고 — 계정을 지우면 두 칸이 비어(on delete set null) 주인 없는 열린 신고로 남는다.
    status, body = rest(cfg, key, 'DELETE', f'reports?or=(reporter_id.eq.{uid},target_profile_id.eq.{uid})')
    if status >= 300:
        raise SystemExit(f'{uid} 의 신고 지우기 실패({status}) {body}')
    status, body = admin(cfg, key, 'DELETE', f'users/{uid}')
    if status >= 300:
        raise SystemExit(f'{uid} 삭제 실패({status}) {body}')


def snapshot_blocks(cfg, key, root):
    """처음 한 번만 — 그 뒤에 생긴 signup_blocks 행이 시험이 만든 것이다."""
    path = Path(root) / BLOCKS_SNAPSHOT
    if path.exists():
        return
    status, rows = rest(cfg, key, 'GET', 'signup_blocks?select=email_hmac')
    if status != 200:
        raise SystemExit(f'signup_blocks 를 못 읽었다({status})')
    path.write_text(json.dumps([r['email_hmac'] for r in rows]), encoding='utf-8')


def cleanup(cfg, key, root):
    """`+e2e` 계정 · 파일 · 시험이 만든 재가입 제한을 지운다. 실사용자가 보이면 아무것도 건드리지 않고 멈춘다."""
    kept, pattern = keep(root), e2e_pattern(cfg)
    ensure_no_real_users(cfg, key, root)
    for user in auth_users(cfg, key):
        if user['id'] not in kept and pattern.match(user['email'].lower()):
            delete_user(cfg, key, user['id'], kept)
            print(f"지움 {user['email']}")
    snapshot = Path(root) / BLOCKS_SNAPSHOT
    if not snapshot.exists():
        print(f'{snapshot.name} 가 없어 signup_blocks 는 건드리지 않았다')
        return
    start = set(json.loads(snapshot.read_text(encoding='utf-8')))
    status, rows = rest(cfg, key, 'GET', 'signup_blocks?select=email_hmac')
    if status != 200:
        raise SystemExit(f'signup_blocks 를 못 읽었다({status})')
    for row in rows:
        if row['email_hmac'] not in start:
            rest(cfg, key, 'DELETE', f"signup_blocks?email_hmac=eq.{urllib.parse.quote(row['email_hmac'])}")
            print('재가입 제한 1행 지움')


def form(url, token, fields, file=None, method='POST', **options):
    """multipart 한 번 — [file] = (칸 이름, 파일 이름, 바이트, Content-Type), 없으면 칸만 보낸다. [method] 는 PUT /me/photos 처럼 POST 가 아닌 것."""
    boundary = uuid.uuid4().hex
    parts = [f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode() for k, v in fields.items()]
    if file:
        name, filename, data, kind = file
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"; filename="{filename}"\r\n'
                     f'Content-Type: {kind}\r\n\r\n'.encode() + data + b'\r\n')
    parts.append(f'--{boundary}--\r\n'.encode())
    return call(method, url, {'Authorization': f'Bearer {token}'}, raw=(b''.join(parts), f'multipart/form-data; boundary={boundary}'), **options)


def batch(name):
    """Cloud Scheduler job `campus-mate-<name>` 을 지금 한 번 돌린다(정리 배치 = cleanup). 끝을 기다리지 않는다 —
    가설이 DB 를 다시 읽어 결과가 보일 때까지 기다린다.
    ponytail: gcloud 를 그대로 부른다(DEPLOY.md §정리 배치 "확인"). 스케줄러 SA ID 토큰으로 /batch/* 를 직접 부르는 길로
    바꾸려면 이 함수만 바꾸면 된다(tokenCreator 부여 · 회수가 따라온다).
    로컬 시험이면 부르지 않는다 — 로컬 서버의 /batch/* 는 구글이 서명한 ID 토큰(core/batch_auth.py)이 있어야 열려 로컬에서 직접 부를 길도 없다."""
    require_cloud(f'배치 {name}')
    subprocess.run(['gcloud', 'scheduler', 'jobs', 'run', f'campus-mate-{name}', '--location=asia-northeast3'],
                   **TEXT, check=True, shell=True)  # 윈도는 gcloud 가 .cmd 라 shell 로 부른다


def basic_info():
    """04-1 기본 정보 — 닉네임은 영문 5자 무작위(중복 금지), 번호도 무작위."""
    return {'nickname': ''.join(random.choices(string.ascii_letters, k=5)), 'birth_year': datetime.now().year - 22,
            'height_cm': 170, 'phone_number': f'010-{random.randint(0, 9999):04d}-{random.randint(0, 9999):04d}',
            'gender': 'male', 'mbti': None}


def verdict(said):
    """앱이 한 말 → (결과, 메모). 말이 없었으면 시간 초과 fail."""
    if said is None:
        return 'fail', '앱이 시간 안에 답하지 않음'
    return said['result'], said.get('note', '')


def latest(records):
    """가설마다 마지막 줄 — 재실행이 앞 결과를 덮는다."""
    return {r['case']: r for r in records}


def scenario_rows(md):
    """시나리오 md 의 가설 표 줄(`| E-… |`)만. 칸: 번호 · 가설 · 기기 · 준비 · 누르는 것 · 통과 조건 · 방식 · 근거."""
    rows = []
    for line in md.splitlines():
        # ponytail: 칸 안에 '|' 가 있으면 칸이 밀린다 — 앞 세 칸과 방식만 쓰므로, 생기면 그때 백틱 안 '|' 를 건너뛰게.
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        if re.fullmatch(r'E-[A-Z]+-\d+', cells[0]) and len(cells) >= 8:
            rows.append({'case': cells[0], 'hypothesis': cells[1], 'device': cells[2], 'method': cells[6]})
    return rows


# accounts.json · 별칭_번호표.txt 를 읽고 고쳐 쓰는 곳이 한 프로세스 안의 여러 스레드(두 기기 가설 · 병렬 호출)에서 동시에 불린다 — 모듈 잠금 하나로 막는다.
# ponytail: 프로세스 안의 스레드만 막는다(별칭_번호표.txt 는 묶음이 달라도 하나라, 진행 프로그램을 둘 동시에 돌리면 번호가 겹칠 수 있다 — 한 번에 하나만 돌리는 규칙에 기댄다).
_STATE_LOCK = threading.RLock()
_REPLACE_TRIES = 5  # 윈도는 다른 쪽이 그 파일을 열어 읽는 중이면 os.replace 가 PermissionError — 곧 다시 한다


def _write_atomic(path, text):
    """임시 파일에 다 쓴 뒤 os.replace 로 한 번에 바꾼다 — 읽는 쪽이 반쯤 쓰인 파일을 보지 않고, 중간에 죽어도 옛 파일이 그대로다."""
    tmp = path.with_name(f'{path.name}.{threading.get_ident()}.tmp')
    tmp.write_text(text, encoding='utf-8')
    for tries in range(_REPLACE_TRIES):
        try:
            os.replace(tmp, path)
            return
        except PermissionError:
            if tries == _REPLACE_TRIES - 1:
                tmp.unlink(missing_ok=True)
                raise
            time.sleep(0.05)


class Run:
    """한 묶음 실행 — 결과는 `<out>/results.jsonl` 한 줄씩(pass · fail · blocked · known · skip)."""

    _identity = None  # 신원 해시 키 — 처음 전화 인증 줄을 넣을 때 한 번 받아 메모리에만(_verify_phone)

    def __init__(self, out, build, revision=None, cfg=None, key=None):
        self.out = Path(out)
        self.out.mkdir(parents=True, exist_ok=True)
        self.build = build
        self.revision = revision
        self.cfg = cfg  # e2e.env — API 가설 · 계정 공장
        self.key = key  # 서비스 키 — 메모리에만

    def alias(self, domain=None):
        """처음 쓰는 별칭 `이름+e2e번호@도메인`. 번호표는 E2E_결과/ 에 하나 — 묶음이 달라도 번호를 다시 쓰지 않는다."""
        ticket = self.out.parent / '별칭_번호표.txt'
        with _STATE_LOCK:  # 읽기-쓰기가 한 덩어리여야 두 스레드가 같은 번호를 받지 않는다
            n = int(ticket.read_text(encoding='utf-8')) if ticket.exists() else 1001
            _write_atomic(ticket, str(n + 1))  # 쓰기 전에 넘긴다 — 실패한 번호도 다시 안 쓴다
        local, base = mail_base(self.cfg)
        return n, f'{local}+e2e{n}@{domain or base}'

    def remember(self, account):
        """accounts.json — 만든 즉시 적고 단계가 오를 때마다 고친다. 토큰은 적지 않는다."""
        path = self.out / 'accounts.json'
        with _STATE_LOCK:  # 읽고-고치고-쓰기 전체를 한 덩어리로 — 동시에 부르면 짧은 쪽 위에 긴 쪽 꼬리가 남아 json 이 깨졌다(E-CHAT-38 첫 실행)
            accounts = json.loads(path.read_text(encoding='utf-8')) if path.exists() else []
            accounts = [a for a in accounts if a['n'] != account['n']] + [{k: account[k] for k in ('n', 'email', 'id', 'stage', 'at')}]
            _write_atomic(path, json.dumps(accounts, ensure_ascii=False, indent=1))

    def account(self, stage, old_consent=False, academic_status='undergraduate', **basic):
        """새 시험 계정을 [stage] 까지 올려 {n, email, id, stage, at, token} 으로. 어느 단계든 안 되면 [Blocked].
        [old_consent] 면 동의를 옛 판 행으로 넣는다(재동의 가설 — 온보딩 API 는 동의 판을 안 본다, next-step 만 본다).
        [academic_status] 는 /school-info 의 신분(필수, undergraduate · graduate_student · alumni).
        [basic] 은 04-1 값을 정해 넣는다(같은 전화번호 가설).

        계정은 관리자 API 로 만든 email 방식 계정이다. 소셜 로그인 전환 뒤 가입 트리거(handle_new_user_profile)는 email
        방식에 프로필을 만들지 않으므로 [_profile] 이 서비스 키로 바로 만든다 — needs_school_email 만 학교 메일 인증 전으로."""
        if stage not in STAGES:
            raise ValueError(f'{stage} — 계정 단계는 {STAGES}')
        n, email = self.alias()
        status, body = admin(self.cfg, self.key, 'POST', 'users', {'email': email, 'email_confirm': True})
        if status != 200:
            raise Blocked(f'계정 만들기 {status} {body}')
        account = {'n': n, 'email': email, 'id': body['id'], 'stage': 'new',
                   'at': datetime.now(timezone.utc).isoformat(timespec='seconds')}
        self.remember(account)  # 프로필이 막혀도 뒷정리가 이 계정을 지운다
        self._profile(account, school_email=stage != 'needs_school_email')
        token = self.sign_in(email)
        if stage in SIDE_STAGES:
            steps = list(SIDE_STAGES[stage])
        else:
            steps = [s for s in STAGES[1:] if s not in SIDE_STAGES]
            steps = steps[:steps.index(stage) + 1] if stage != 'new' else []
        for step in steps:
            if step == 'consented' and old_consent:
                self._old_consent(account)
            else:
                self._step(step, account, token, basic, academic_status)
            account['stage'] = step
            self.remember(account)
        if account['stage'] != stage:  # needs_school_email — 동의까지 올린 뒤 이름을 단다
            account['stage'] = stage
            self.remember(account)
        return {**account, 'token': token}

    def _profile(self, account, school_email=True):
        """프로필 한 행을 서비스 키로 넣는다 — 학교 메일 인증 완료(⑩ complete_school_email_verification)가 남기는 두 칸과 추천인 코드.
        referral_code 기본값 generate_referral_code() 는 운영에서 서비스 키도 execute 가 없어(403 42501) 공장이 [referral_code] 로 뽑는다.
        ignore-duplicates 는 기본 키(id)만 보므로 코드가 겹치면 23505 — 그때만 새로 뽑아 DB 함수처럼 다섯 번까지.
        나머지 칸(status='pending' · interest_tags 등)은 상수 · now() 기본값이다 — 트리거도 `insert (id)` 만 한다.
        [school_email]=False 면 학교 · 인증 시각을 비운다(소셜 가입 직후의 pending 프로필과 같은 모양 → 앱이 02 로 보낸다).
        같은 id 가 이미 있으면 그대로 둔다(재시도 멱등). 인증한 계정이면 [_claim] 으로 학교 메일 기록 한 행도 넣는다."""
        if school_email:
            university = e2e_university(self.cfg, self.key)  # 시험 대학(지역 + 이름)이 한 곳이 아니면 여기서 Blocked
            verified_at = datetime.now(timezone.utc).isoformat(timespec='seconds')
        else:
            university = verified_at = None
        row = {'id': account['id'], 'university_id': university, 'school_email_verified_at': verified_at}
        for _ in range(_CODE_TRIES):
            reply = rest(self.cfg, self.key, 'POST', 'profiles', {**row, 'referral_code': referral_code()},
                         prefer='resolution=ignore-duplicates')
            if not (reply[0] == 409 and isinstance(reply[1], dict) and reply[1].get('code') == '23505'):
                break
        if reply[0] >= 300:
            raise Blocked(f'프로필 만들기 {reply[0]} {reply[1]}')
        if school_email:
            self._claim(account, university, verified_at)

    def _claim(self, account, university, verified_at):
        """school_email_claims 한 행 — 탈퇴(account/router.py withdraw)가 이 해시로 재가입 제한 행을 남긴다.
        진짜 학교 메일 HMAC 은 키가 FastAPI 에만 있어 못 만든다 — 계정마다 임의 32바이트(bytea `\\x…`)다. 그래서 "같은 메일로 다시
        가입하면 거절" 은 이 계정으로 확인할 수 없다(그런 가설은 막아 둔다). 학교 · 시각은 프로필과 같은 값, 가입 방식은 email.
        학교 메일 인증 전(needs_school_email)에는 넣지 않는다 — university_id 가 not null 이고, 행이 있으면 인증 함수가 already_verified 로 본다.
        계정을 지우면 profiles → claims 가 cascade 로 지워진다(뒷정리 그대로). 해시는 한 번 정해 다시 보내도 같은 행이라 멱등."""
        row = {'school_email_hmac': f'\\x{secrets.token_hex(32)}', 'university_id': university, 'profile_id': account['id'],
               'provider': 'email', 'key_version': 1, 'verified_at': verified_at}
        reply = rest(self.cfg, self.key, 'POST', 'school_email_claims', row, prefer='resolution=ignore-duplicates')
        if reply[0] >= 300:
            raise Blocked(f'학교 메일 기록 {reply[0]} {reply[1]}')

    def link(self, email):
        """관리자 generate_link 의 1회용 토큰(token_hash) — 메일이 나가지 않는다. 폰 가설은 이것을 앱에 넘긴다."""
        status, body = admin(self.cfg, self.key, 'POST', 'generate_link', {'type': 'magiclink', 'email': email})
        hashed = (body or {}).get('hashed_token') or (body or {}).get('properties', {}).get('hashed_token')
        if status != 200 or not hashed:
            raise Blocked(f'generate_link {status}')
        return hashed

    def sign_in(self, email):
        """[link] 로 받은 1회용 토큰으로 PC 쪽 로그인. 429(짧은 시간에 너무 많이 부름)면 60초 쉬고 새 토큰으로 한 번 더."""
        for wait in (60, None):
            status, body = call('POST', f"{self.cfg['SUPABASE_URL']}/auth/v1/verify", {'apikey': self.cfg['SUPABASE_ANON_KEY']},
                                {'type': 'magiclink', 'token_hash': self.link(email)})
            if status != 429 or wait is None:
                break
            time.sleep(wait)
        if status != 200:
            raise Blocked(f'verify {status}')
        return body['access_token']

    def read_private(self, profile_id):
        """실명 · 카톡 아이디 {real_name, kakao_id} — 서버와 같은 복호화 RPC(decrypt_profile_private)로 읽는다. 행이 없으면 둘 다 None.
        평문 열(real_name · kakao_id)은 M2 로 없어지므로 읽지 않는다."""
        body = self._private_rpc('decrypt_profile_private', {'p_profile': profile_id})
        row = body[0] if isinstance(body, list) and body else {}
        return {'real_name': row.get('real_name'), 'kakao_id': row.get('kakao_id')}

    def seed_private(self, profile_id, real_name=None, kakao_id=None):
        """준 칸만 서버와 같은 암호화 RPC(set_real_name · set_kakao_id)로 쓴다. None 은 그대로 두고, '' 는 비운다(DB 함수가 null 로 저장).
        set_real_name 은 행이 없으면 만들고, set_kakao_id 는 행이 있어야 바뀐다 — 계정 공장의 basic 단계가 행을 만든다."""
        for field, value in (('real_name', real_name), ('kakao_id', kakao_id)):
            if value is not None:
                self._private_rpc(f'set_{field}', {'p_profile': profile_id, f'p_{field}': value})

    def _private_rpc(self, name, args):
        # 키는 서버와 같은 PHONE_ENCRYPTION_KEY — JSON 바디로만 보낸다(주소에 넣으면 접근 로그에 남는다). 메모에는 상태 · 코드만 싣는다.
        key = os.environ.get(PRIVATE_KEY_ENV)
        if not key:
            raise Blocked(f'환경 변수 {PRIVATE_KEY_ENV} 가 없다 — 실명 · 카톡 아이디는 암호문이라 서버와 같은 키가 있어야 읽고 쓴다')
        status, body = rest(self.cfg, self.key, 'POST', f'rpc/{name}', {**args, 'p_key': key})
        if status >= 300:
            raise Blocked(f"{name} {status} {(body.get('code') if isinstance(body, dict) else None) or ''}".rstrip())
        return body

    def _old_consent(self, account):
        """user_consents 는 고치지 않는 기록이라 서비스 키도 update 권한이 없다 — 옛 판 행을 처음부터 넣는다."""
        reply = rest(self.cfg, self.key, 'POST', 'user_consents',
                     [{'profile_id': account['id'], 'kind': k, 'version': OLD_CONSENT_VERSION} for k in ('privacy', 'terms')])
        if reply[0] >= 300:
            raise Blocked(f'옛 판 동의 {reply[0]} {reply[1]}')

    def _photos(self, account, token):
        url = f"{self.cfg['API_BASE_URL']}/profile-onboarding/photos"
        data = PHOTO.read_bytes()
        for position in (0, 1):
            fields = {'position': position, 'is_avatar_source': 'true' if position == 0 else 'false'}
            reply = form(url, token, fields, ('photo', f'e2e{position}.png', data, 'image/png'))
            if reply[0] >= 300:
                return reply
        return reply

    def _avatar(self, account, status='ready'):
        """아바타는 AI 대신 DB 완성 행(계획 확인 9) — 그림은 avatars 버킷 `{id}/` 에 올려 뒷정리가 같이 지운다."""
        path = f"{account['id']}/e2e-{uuid.uuid4().hex}.png"
        uploaded = call('POST', f"{self.cfg['SUPABASE_URL']}/storage/v1/object/avatars/{path}",
                        {'apikey': self.key, 'Authorization': f'Bearer {self.key}'}, raw=(PHOTO.read_bytes(), 'image/png'))
        if uploaded[0] >= 300:
            return uploaded
        return rest(self.cfg, self.key, 'POST', 'profile_avatars',
                    {'profile_id': account['id'], 'storage_path': path, 'status': status})

    def _verify_phone(self, account, raw):
        """04-1 이 phone_not_verified 면 문자 인증이 끝난 줄 하나를 서비스 키로 넣는다 — 시험 계정에는 문자를 보내지 않는다.
        서버 check_verified_phone_number 가 보는 칸: 같은 계정 · 같은 번호 해시 · 키 버전 · 30분 안의 verified_at · used_at 없음.
        code_hash 는 verified_needs_code 제약 때문에 임의 32바이트. 메모에는 상태 · 코드만 싣는다(실패 행에 해시가 실려 온다)."""
        if self._identity is None:
            self._identity = identity_key()
        now = datetime.now(timezone.utc)
        row = {'profile_id': account['id'], 'phone_hmac': phone_hmac(self._identity, raw),
               'phone_hmac_key_version': IDENTITY_KEY_VERSION, 'code_hash': f'\\x{secrets.token_hex(32)}',
               'sent_at': now.isoformat(), 'expires_at': (now + timedelta(minutes=3)).isoformat(), 'attempts': 0,
               'verified_at': now.isoformat(), 'used_at': None}
        status, body = rest(self.cfg, self.key, 'POST', 'phone_verifications', row)
        if status >= 300:
            raise Blocked(f"phone_verifications {status} {(body.get('code') if isinstance(body, dict) else None) or ''}".rstrip())

    def _step(self, step, account, token, basic=None, academic_status='undergraduate'):
        on = lambda path, body: api(self.cfg, 'POST', f'/profile-onboarding/{path}', token, body)
        if step == 'consented':
            reply = api(self.cfg, 'POST', '/me/consents', token, {'agreed': ['terms', 'privacy']})
        elif step == 'gate_done':
            reply = api(self.cfg, 'POST', '/school-info', token,
                        {'department': '컴퓨터공학과', 'student_number': '21', 'academic_status': academic_status})
        elif step == 'basic':
            body = {**basic_info(), **(basic or {})}
            reply = on('basic-info', body)
            if isinstance(reply[1], dict) and reply[1].get('code') == 'phone_not_verified':  # 문자 인증 필수 서버
                self._verify_phone(account, body['phone_number'])
                reply = on('basic-info', body)
        elif step == 'kakao':
            reply = on('kakao-id', {'kakao_id': f"e2e{account['n']}"})
        elif step == 'photos':
            reply = self._photos(account, token)
        elif step == 'appearance':
            reply = on('appearance-type', {'animal_type': 'dog', 'impression_type': 'kind'})
        elif step == 'interests':
            reply = on('interests', {'tags': ['카페가기', '자전거', '패션']})
        elif step == 'my_traits':
            reply = on('my-traits', {'tags': ['깨끗한 피부', '좋은 비율', '달달한 목소리']})
        elif step == 'survey':
            reply = on('survey', {'answers': {str(axis): 0.5 for axis in range(1, 10)}, 'religion': 'none', 'is_smoker': False})
        elif step == 'avatar':
            reply = self._avatar(account)
        elif step == 'ideal_conditions':
            reply = on('ideal-conditions', {'preferred_age_min': 20, 'preferred_age_max': 30,
                                            'preferred_animal_types': ['dog'], 'preferred_impression_types': ['kind']})
        elif step == 'ideal_traits':
            reply = on('ideal-traits', {'tags': ['연상', '연하', '동갑']})
        elif step == 'ideal_note':
            reply = on('ideal-note', {'note': '대화가 잘 통하는 사람이면 좋겠어요'})
        else:  # bio · home — 같은 06-3 저장, 완성 아바타가 있느냐(home)만 다르다
            reply = on('bio', {'bio': '주말엔 카페에서 책을 읽어요.'})
        if reply[0] >= 300:
            raise Blocked(f'{step} {reply[0]} {reply[1]}')

    def shot(self, serial, case):
        """실패한 가설의 화면 한 장을 `<out>/shots/<번호>.png` 로 — 개인정보가 있을 수 있어 PC 에만 둔다. 못 찍어도 판정은 그대로."""
        try:
            path = self.out / 'shots' / f'{case}.png'
            path.parent.mkdir(exist_ok=True)
            path.write_bytes(screencap(serial))
            return path
        except Exception:
            return None

    @property
    def results(self):
        return self.out / 'results.jsonl'

    def record(self, case, result, note=''):
        line = {'case': case, 'result': result, 'note': note, 'build': self.build, 'revision': self.revision,
                'at': datetime.now(timezone.utc).isoformat(timespec='seconds')}
        with self.results.open('a', encoding='utf-8') as f:
            f.write(json.dumps(line, ensure_ascii=False) + '\n')
        return line

    def records(self):
        if not self.results.exists():
            return []
        return [json.loads(l) for l in self.results.read_text(encoding='utf-8').splitlines() if l.strip()]

    def phone(self, hub, serial, job, timeout=180, midway=None):
        """앱을 새로 켜서 가설 하나. 앱이 말한 결과(dict)를, 시간 안에 말이 없으면 None.

        [midway] 가 있으면 앱이 `step` 을 말하고 멈춘 사이에 PC 가 그것을 부르고({'go': True} 로 앱을 다시 보낸다)
        — 홈에 있는 동안 정지를 거는 가설(E-GATE-04)처럼 앱 실행 중간에 서버 상태를 바꿀 때. [midway] 가 dict 를 돌려주면
        그 값이 go 에 실려 앱의 `step` 이 돌려받는다(E-SAFE-57 의 두 번째 로그인 토큰).

        앞 프로세스를 `run-as … kill -9` 로 끝낸다(debug 빌드라 된다). `am kill` 은 방금 HOME 으로 내린 "직전 앱"
        (oom adj 700)을 죽이지 않아 monkey 가 옛 프로세스를 꺼내기만 하고 main 이 다시 안 돈다(10-04 실폰 확인).
        force-stop 은 앱을 stopped 상태로 만들어 FCM 을 멈추므로 쓰지 않는다 — kill -9 는 OS 가 메모리로 죽인 것과 같다.
        """
        adb(serial, 'shell', 'input', 'keyevent', 'KEYCODE_HOME')
        for _ in range(10):
            pid = adb(serial, 'shell', 'pidof', PACKAGE, check=False).strip()
            if not pid:
                break
            adb(serial, 'shell', 'run-as', PACKAGE, 'kill', '-9', pid, check=False)
            time.sleep(0.5)
        else:
            return {'case': job['case'], 'result': 'blocked', 'note': '앞 앱 프로세스가 꺼지지 않음(debug 빌드인가 — run-as 는 debug 만 된다)'}
        adb(serial, 'shell', 'monkey', '-p', PACKAGE, '-c', 'android.intent.category.LAUNCHER', '1')
        hub.tell(job)
        if midway:
            said = hub.wait(timeout)
            if said is None or 'result' in said:  # 멈추기 전에 끝났으면(실패 등) 그대로 돌려준다
                return said
            extra = midway(said)  # dict 를 돌려주면 앱이 go 와 함께 듣는다(새 로그인 토큰처럼 멈춘 사이 PC 가 만든 값)
            hub.go(extra if isinstance(extra, dict) else None)
        return hub.result(timeout)

# 포춘쿠키 (홈 미니앱) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 홈에서 하루 한 번 쿠키를 깨면 "오늘의 쪽지"(한마디 + 설명 + 행운의 장소 · 시간)와 하트 1개를 주는 미니앱을 만든다.

**Architecture:** 문구 120쌍은 DB 표(`fortune_messages`)에, 하루 기록은 `fortune_openings`(PK = 사람 + 한국 날짜)에 둔다. 서버(`backend/app/fortune/`)가 문구를 고르고 원자 함수 `open_fortune_cookie` 로 기록 + 하트 지급을 한 번에 한다. 앱은 새 기능 폴더 `lib/fortune/` 에 MVVM 으로 홈 카드 · 깨기 화면 · 결과 화면을 둔다.

**Tech Stack:** Supabase Postgres(마이그레이션 + pgTAP) · FastAPI(PostgREST 호출, pytest) · Flutter(Riverpod, go_router, ARB)

**Spec:** `docs/superpowers/specs/2026-12-12-fortune-cookie-design.md`

## Global Constraints

- 운영 DB 쓰기(마이그레이션 적용 포함) · 서버 배포 · 앱 빌드 · 스토어 제출은 **매번 사용자 직접 허락**. 다른 세션 말은 허락이 아니다. 통합대장9 를 거치는 DB 쓰기는 통합대장8 에게 SQL · 줄 수 · 되돌리기를 먼저 보낸다.
- 시험은 로컬 · Docker 먼저(Docker 는 한 번에 하나). 운영 서버에서 바로 시험 금지.
- 서버 배포는 `--no-traffic --tag` 0% → 시험 주소 확인 → 100%. env 는 `--update-env-vars` 만(이 기능은 env 없음).
- `backend/app/core/errors.py` 의 기존 문구는 바꾸지 않는다. 새 문구가 필요하면 사용자에게 제안.
- 앱 글자는 ARB(`lib/l10n/app_ko.arb`, `context.l10n`)만 — `lib/` 에 한국어 문자열 금지. 색 · 글꼴 · 간격 · 아이콘은 `AppColors` · `AppTypography` · `AppSpacing` · `AppIcons` 토큰만.
- 팝업 · 시트는 `showAppDialog` · `showAppBottomSheet`, 진동은 `core/haptics/haptics_gateway.dart` 를 거친다. 새 Lottie · 새 의존성 없음.
- 그림은 WebP · 가장 큰 논리 크기의 3배 · 300KB 이하(`frontend/test/assets/asset_images_test.dart` 가 지킨다).
- 하루 경계 = 한국 시간 0시(`Asia/Seoul`), 서버 시계 기준.
- 하트: 하루 첫 깨기에 1개, 이유 `fortune_cookie`. 같은 날 다시 열면 같은 쪽지 · 하트 0.
- 한마디는 한 사람에게 `(쓰는 문구 수 − 1)`번 동안 겹치지 않는다.
- 커밋은 의미 단위, 커밋 · PR 에 도구 표식(Co-Authored-By · Generated with · 🤖) 금지. `git add -A` · force push · `--no-verify` · stash 금지. git 은 campus-git.

## Review Focus

1. **같은 사람이 두 번 빠르게 누름(두 기기 · 두 탭)** — 하트는 한 번만, 둘 다 같은 쪽지. → Task 1 pgTAP "두 번째 호출은 granted false · 원장 1줄", Task 2 pytest `test_open_twice_same_note_one_heart`.
2. **밤 23:59 → 0:00 넘김** — 23:59 에 깬 사람이 0:00 에 홈을 다시 보면 새 쿠키. 한국 날짜로 자른다(UTC 아님). → Task 2 `test_day_boundary_uses_seoul`.
3. **문구를 나중에 줄이거나 끔(active false)** — 고를 후보가 비어도 오류 없이 하나를 준다. 지난 쪽지는 그대로. → Task 2 `test_pick_falls_back_when_all_recent`.
4. **쿠키 API 실패 · 느림** — 홈 다른 블록은 그대로 뜨고 쿠키 카드만 숨는다. → Task 4 `fortune card hides on failure`.
5. **「동작 줄이기」 켠 기기 · 두 번째 누름 뒤 응답 전 연타** — 움직임 없이 결과, 요청은 한 번. → Task 5 `second tap sends once`, `reduced motion shows result without animation`.

---

### Task 1: DB — 문구 표 · 기록 표 · 원자 함수

**Files:**
- Create: `supabase/migrations/<타임스탬프>_add_heart_reason_fortune_cookie.sql`
- Create: `supabase/migrations/<타임스탬프+1>_create_fortune_cookie.sql`
- Create: `supabase/tests/fortune_cookie_test.sql`
- Modify: `supabase/tests/purchases_test.sql:54-57` (heart_reason 목록에 `fortune_cookie` 추가)

**Interfaces:**
- Produces: 표 `public.fortune_messages(id smallint pk, topic text, headline text, body text, active boolean, created_at)`, `public.fortune_openings(profile_id uuid, day date, message_id smallint, place text, time_label text, created_at, pk(profile_id, day))`, 함수 `public.open_fortune_cookie(p_profile_id uuid, p_day date, p_message_id smallint, p_place text, p_time_label text) returns table (message_id smallint, place text, time_label text, granted boolean)`.

- [ ] **Step 1: pgTAP 시험 쓰기** — `fortune_cookie_test.sql`:
  - `fortune_messages` 시드 줄 수 = 120, topic 별 30, `char_length(body) <= 60` 인 줄 120.
  - 두 표 RLS 켜짐, `anon` · `authenticated` 의 select/insert 권한 없음(`has_table_privilege` false).
  - `open_fortune_cookie` 는 `service_role` 만 execute, `proconfig` 에 `search_path=""`.
  - 첫 호출 → `granted = true`, `heart_transactions` 에 `amount = 1 and reason = 'fortune_cookie'` 1줄, 잔액 +1.
  - 같은 날 두 번째 호출(다른 message_id 로 불러도) → `granted = false`, 돌려준 message_id · place · time_label 은 **첫 호출 값**, 원장은 여전히 1줄.
  - 다음 날 호출 → 새 줄 · `granted = true`.
- [ ] **Step 2: 시험이 실패하는지 확인** — Run: `supabase test db` (worktree 의 로컬 스택, 방법은 메모 `reference_pgtap_from_worktree`) · Expected: `fortune_messages` 없음으로 FAIL.
- [ ] **Step 3: 마이그레이션 쓰기** — 첫 파일은 `alter type public.heart_reason add value if not exists 'fortune_cookie';` 한 줄(새 enum 값은 같은 트랜잭션에서 못 쓴다 — `20261013010000_add_heart_reason_first_purchase_bonus.sql` 와 같은 이유). 둘째 파일은 설계서 §4 그대로: 두 표 + check + RLS 켜고 정책 없음 + `revoke all … from anon, authenticated` + 시드 120줄(설계서 부록 A 의 id · topic · 한마디 · 설명 그대로) + 함수. 함수 몸통은 `cast_poll_vote`(`20261016144525_poll_vote_reward_5_cap_15.sql`)처럼 `language plpgsql security invoker set search_path = ''`, `insert … on conflict (profile_id, day) do nothing returning …` 로 들어갔는지 보고, 들어갔으면 `perform public.grant_hearts(p_profile_id, 1, 'fortune_cookie', null)`. 끝에 `revoke execute … from public, anon, authenticated; grant execute … to service_role;`.
- [ ] **Step 4: 시험 통과 확인** — Run: `supabase test db` · Expected: 전부 PASS(`purchases_test.sql` 의 enum 목록도 고친 뒤 PASS).
- [ ] **Step 5: 커밋** — `feat(db): 포춘쿠키 문구 120쌍 · 하루 기록 · 하트 1개 원자 함수`

### Task 2: 서버 — 고르기 · `GET /fortune/today` · `POST /fortune/today/open`

**Files:**
- Create: `backend/app/fortune/__init__.py`, `backend/app/fortune/content.py`, `backend/app/fortune/picker.py`, `backend/app/fortune/repository.py`, `backend/app/fortune/router.py`
- Modify: `backend/app/main.py:75-103` (`app.include_router(fortune_router)`)
- Test: `backend/tests/fortune/__init__.py`, `backend/tests/fortune/test_fortune_picker.py`, `backend/tests/fortune/test_fortune_router.py`

**Interfaces:**
- Consumes: Task 1 의 표 · 함수(PostgREST `fortune_messages` · `fortune_openings` · `rpc/open_fortune_cookie`).
- Produces:
  - `content.PLACES: tuple[str, ...]`(30), `content.TIMES: tuple[str, ...]`(30) — 설계서 부록 B 그대로.
  - `picker.pick_message(active_ids: list[int], recent_ids: list[int], rng: random.Random) -> int` — `recent_ids` 는 최근 것부터, 앞의 `len(active_ids) − 1` 개만 본다.
  - `picker.streak_days(days: list[date], today: date) -> int` — 오늘 또는 어제부터 거꾸로 하루도 안 빠진 날 수.
  - `FortuneRepository(PostgrestRepository)`: `fetch_active_ids() -> list[int]`, `fetch_recent(profile_id, limit) -> list[dict]`(day 내림차순, message_id · day · place · time_label), `fetch_message(message_id) -> dict`(headline · body), `open(profile_id, day, message_id, place, time_label) -> dict`(rpc 결과 한 줄).
  - HTTP: `GET /fortune/today` → `{"day": str, "opened": bool, "streak_days": int, "note": None | {"headline","body","place","time_label"}}`. `POST /fortune/today/open` → `{"day", "note", "hearts_granted": 0|1, "streak_days"}`.

- [ ] **Step 1: 고르기 시험 쓰기** (`test_fortune_picker.py`)
  - `test_pick_avoids_recent`: active 1..5, recent [5,4,3,2] → 항상 1.
  - `test_pick_window_is_active_minus_one`: active [1,2,3], recent [3,2,1] → 앞 2개(3,2)만 보므로 항상 1.
  - `test_pick_falls_back_when_all_recent`: active [7], recent [7] → 7(오류 없음). active [1,2], recent [] → {1,2} 중 하나.
  - `test_streak_counts_from_today_or_yesterday`: today 12-13, days [12-13, 12-12, 12-11, 12-09] → 3; days [12-12, 12-11] → 2; days [12-10] → 0.
- [ ] **Step 2: 실패 확인** — Run: `cd backend && python -m pytest tests/fortune/test_fortune_picker.py -q`(파이썬 경로는 메모 `reference_backend_pytest_python`) · Expected: ImportError 로 FAIL.
- [ ] **Step 3: `content.py` · `picker.py` 구현** — 위 시그니처. 무작위는 넘겨받은 `rng` 만 쓴다(시험 고정용).
- [ ] **Step 4: 통과 확인** — 같은 명령 · Expected: PASS.
- [ ] **Step 5: 라우터 시험 쓰기** (`test_fortune_router.py`, 기존 `tests/community/test_community_polls.py` 처럼 PostgREST 를 `httpx.MockTransport` 로 막고 `get_verified_caller` · `get_now` 를 덮는다)
  - `test_today_before_open`: 기록 없음 → `opened false`, `note null`, `streak_days 0`.
  - `test_open_grants_one_heart`: rpc 가 `granted true` → `hearts_granted 1`, note 의 headline · body 는 `fortune_messages` 값, place ∈ PLACES, time_label ∈ TIMES.
  - `test_open_twice_same_note_one_heart`: rpc 가 `granted false` 와 기존 값을 주면 → `hearts_granted 0`, note 는 rpc 가 준 값(새로 고른 값 아님).
  - `test_day_boundary_uses_seoul`: now = `2026-12-12T15:00:00Z`(한국 12-13 0시) → rpc 에 보낸 `p_day` = `2026-12-13`; now = `2026-12-12T14:59:59Z` → `2026-12-12`.
  - `test_unverified_caller_rejected`: `get_verified_caller` 를 덮지 않으면 401/403(기존 관문 그대로).
  - `test_db_down_is_503`: PostgREST 500 → 503 `errors.AUTH_UNAVAILABLE`.
- [ ] **Step 6: 실패 확인** — Run: `python -m pytest tests/fortune -q` · Expected: 라우터 없음으로 FAIL.
- [ ] **Step 7: `repository.py` · `router.py` 구현, `main.py` 에 붙이기** — 날짜는 `now.astimezone(app.core.time.SEOUL).date()`. open 은: 최근 기록(`fetch_recent(limit=len(active))`) → 오늘 줄이 있으면 rpc 없이 그 쪽지와 `hearts_granted 0` → 없으면 `pick_message` + `random.choice(PLACES/TIMES)` → `open(...)` → rpc 가 돌려준 message_id 로 `fetch_message`. 저장소는 `community/router.py:_repo` 처럼 `caller.settings.postgrest_url` · `supabase_service_role_key` · `caller.client` 로 만든다.
- [ ] **Step 8: 통과 확인** — Run: `python -m pytest tests/fortune -q` 그리고 `python -m pytest -q`(전체, 다른 시험 안 깨짐) · Expected: PASS.
- [ ] **Step 9: 커밋** — `feat(server): 포춘쿠키 오늘 쪽지 조회 · 깨기 API`

### Task 3: 앱 — 데이터 · 저장소 · 뷰모델

**Files:**
- Create: `frontend/lib/fortune/model/data/fortune_today.dart`, `frontend/lib/fortune/model/repository/fortune_repository.dart`, `frontend/lib/fortune/model/repository/http_fortune_repository.dart`, `frontend/lib/fortune/model/repository/fortune_repository_provider.dart`, `frontend/lib/fortune/viewmodel/fortune_view_model.dart`
- Test: `frontend/test/fortune/model/data/fortune_today_test.dart`, `frontend/test/fortune/model/repository/fake_fortune_repository.dart`, `frontend/test/fortune/viewmodel/fortune_view_model_test.dart`

**Interfaces:**
- Consumes: Task 2 의 두 API.
- Produces:
  - `FortuneNote { String headline; String body; String place; String timeLabel; }`, `FortuneToday { DateTime day; bool opened; int streakDays; FortuneNote? note; int heartsGranted; }` + `fromJson`.
  - `abstract interface class FortuneRepository { Future<Result<FortuneToday>> today(); Future<Result<FortuneToday>> open(); }` (기존 `Result` · `Failure` 그대로).
  - `fortuneViewModelProvider` — 상태 `FortuneState { FortuneToday? today; bool opening; Failure? failure; }`, 메서드 `Future<void> load()`, `Future<void> open()`(opening 중 다시 부르면 아무것도 안 함). `ref.mounted` 확인 필수.

- [ ] **Step 1: 시험 쓰기** — `fromJson` 두 모양(깨기 전 · 뒤), 뷰모델: `load` 성공 → today 채움, `open` 두 번 연달아 → Fake 저장소 `open` 호출 1번, 실패 → `failure` 채우고 today 그대로.
- [ ] **Step 2: 실패 확인** — Run: `cd frontend && flutter test test/fortune` · Expected: FAIL(파일 없음).
- [ ] **Step 3: 구현** — 저장소는 `home/model/repository/http_home_repository.dart` 와 같은 HTTP 도우미를 쓴다.
- [ ] **Step 4: 통과 확인** — 같은 명령 · Expected: PASS.
- [ ] **Step 5: 커밋** — `feat(app): 포춘쿠키 데이터 · 저장소 · 뷰모델`

### Task 4: 앱 — 홈 카드(두 상태) · 그림 · 문구

**Files:**
- Create: `frontend/lib/fortune/view/fortune_home_card.dart`
- Create: `frontend/assets/images/game-fortune-cookie.webp`, `game-fortune-cookie-open.webp`, `ui-3d-sparkles.webp`, `ui-3d-heart.webp` (원본: pen 폴더 `design/designMaterialsCompact/`, 3배 크기로 줄여 300KB 이하)
- Modify: `frontend/lib/home/view/home_screen.dart:298-312` (`HomeGrid(...)` 다음 · `_ReviewStrip` 앞에 블록 하나), `frontend/lib/l10n/app_ko.arb`(설계서 §6.5 키 · 글자 그대로), 그림 경로 상수가 있는 파일(있으면 그 표에 4줄)
- Test: `frontend/test/fortune/view/fortune_home_card_test.dart`, `frontend/test/home/view/home_screen_test.dart`(자리 시험 1개 추가)

**Interfaces:**
- Consumes: Task 3 `fortuneViewModelProvider`.
- Produces: `FortuneHomeCard()` 위젯, 누르면 `context.push(AppRoutes.fortune)`(Task 5 가 경로를 만든다 — 이 작업에서 `AppRoutes.fortune = '/fortune'` 상수를 먼저 추가).

- [ ] **Step 1: 시험 쓰기**
  - `fortune card before open`: 「오늘의 포춘쿠키」 · 「톡톡 깨고 하트 1개 받기」 · 「깨기」, 닫힌 쿠키 그림.
  - `fortune card after open`: 「오늘의 쪽지」 · 「내일 0시에 새 쿠키」 · 「보기」, 열린 쿠키 그림, 높이가 깨기 전과 같다.
  - `fortune card hides on failure`: 저장소 실패 → `SizedBox.shrink`, 홈의 다른 블록(`HomeGrid`)은 보인다.
  - 홈 자리: `HomeGrid` 아래 · 평가 띠 위(띠가 없으면 `HomeGrid` 바로 아래).
- [ ] **Step 2: 실패 확인** — Run: `flutter test test/fortune/view test/home/view/home_screen_test.dart` · Expected: FAIL.
- [ ] **Step 3: 구현** — pen `MFVjq` · `Qbm6d` 값(설계서 §6.1). 그림 4개 복사 · 압축 후 `flutter test test/assets/asset_images_test.dart` 로 크기 규칙 확인.
- [ ] **Step 4: 통과 확인** — 같은 명령 + `flutter analyze` · Expected: PASS, 경고 0.
- [ ] **Step 5: 커밋** — 그림(`chore(assets)`)과 카드(`feat(app): 홈 포춘쿠키 카드`)를 나눠 2커밋.

### Task 5: 앱 — 깨기 화면 · 결과 화면 · 움직임

**Files:**
- Create: `frontend/lib/fortune/view/fortune_screen.dart`, `frontend/lib/fortune/view/fortune_cookie_tapper.dart`(숨쉬기 · 흔들 · 갈라짐), `frontend/lib/fortune/view/fortune_note_card.dart`
- Modify: `frontend/lib/core/router/app_router.dart`(`AppRoutes.fortune` → `FortuneScreen`)
- Test: `frontend/test/fortune/view/fortune_screen_test.dart`

**Interfaces:**
- Consumes: Task 3 뷰모델, Task 4 그림 · 문구 · 경로 상수, `core/haptics/haptics_gateway.dart`(시험에서 Fake).

- [ ] **Step 1: 시험 쓰기**
  - `first tap shakes and vibrates once`: 쿠키 한 번 누름 → Fake 진동 1번, 저장소 `open` 0번.
  - `second tap sends once`: 두 번 누르고 응답 전 세 번 더 → `open` 1번.
  - `shows note after open`: 결과에 한마디 · 설명 · 장소 · 시간 · 「재미로 보는 운세예요」, `heartsGranted 1` 이면 「하트 1개를 받았어요」, 0 이면 그 알약 없음.
  - `already opened skips cookie`: 오늘 이미 깬 상태로 들어오면 바로 결과.
  - `streak chip hidden at zero`: `streakDays 0` → 「연속」 글자 없음, 3 → 「연속 3일」.
  - `reduced motion shows result without animation`: `MediaQuery(disableAnimations: true)` 로 감싸고 두 번 누름 → `pump()` 한 번 뒤 결과(`pumpAndSettle` 없이).
  - `failure keeps cookie closed`: 저장소 실패 → 스낵바 「잠시 후 다시 시도해 주세요」, 닫힌 쿠키 그대로.
- [ ] **Step 2: 실패 확인** — Run: `flutter test test/fortune/view/fortune_screen_test.dart` · Expected: FAIL.
- [ ] **Step 3: 구현** — pen `v5uGAP` · `PWyK5` · `fYmQn` 값과 설계서 §6.2 · §6.3 시간(숨쉬기 1.0↔1.03, 흔들 0.3초, 갈라짐 0.4초, 떠오름 0.6초). 움직임은 Flutter 기본(`AnimationController`)만. 「오늘 카드 보러 가기」는 오늘 탭 경로로.
- [ ] **Step 4: 통과 확인** — 같은 명령 + `flutter analyze` · Expected: PASS.
- [ ] **Step 5: 화면 확인** — 에뮬레이터에서 홈 → 깨기 → 결과 → 홈(카드가 ② 상태) 스크린샷 3장을 pen 과 나란히 비교해 보고서에 붙인다.
- [ ] **Step 6: 커밋** — `feat(app): 포춘쿠키 깨기 · 결과 화면`

### Task 6: 문서 · 운영 반영 준비

**Files:**
- Modify: `docs/ERD.md`(표 2개 · 함수 1개 · enum 값), `docs/DESIGN.md`(홈 블록 순서 · 포춘쿠키 화면), `docs/DEPLOY.md`(이 기능의 운영 반영 순서), `docs/superpowers/plans/README.md`(이 계획서 한 줄)

- [ ] **Step 1: 문서 고치기** — 설계서 §4 · §6 · §8 내용을 각 문서 형식대로.
- [ ] **Step 2: 전체 시험 차례 받기** — 대장에게 차례를 받아 `flutter test`(전체) · `python -m pytest -q` · `supabase test db` 를 한 번씩. Expected: 전부 PASS.
- [ ] **Step 3: 커밋** — `docs: 포춘쿠키 ERD · 화면 · 배포 순서`
- [ ] **Step 4: 멈추고 사용자에게 묻기** — 운영 DB 마이그레이션 2개 적용 → 서버 0% → 100% → 앱 빌드 · 제출. 각 단계마다 따로 허락(설계서 §8).

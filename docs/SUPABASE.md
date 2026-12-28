# SUPABASE.md — CampusMate Supabase 작업 규칙

**Supabase 작업(스키마·RLS·Storage·Auth)을 하기 전에 이 문서를 먼저 읽는다.**

`frontend/CLAUDE.md` §10.1 에서 떼어낸 문서다(2026-09-15). `frontend/CLAUDE.md` §10.1 에는 금지 규칙 요약만 남겼고, 마이그레이션 주석과 ERD 가 인용하는 "`frontend/CLAUDE.md` §10.1" 의 세부 규칙은 이 문서에 있다.

## 1. 현재 상태

- Supabase **MCP 플러그인(`supabase`)이 설치·인증돼 있다.** 클라우드 프로젝트는 `campus_mate`(조직 CampusMate, Seoul) 하나뿐이다.
- 운영 적용 상태의 기준은 **`docs/ERD.md` 상태줄**이다: **2026-12-28 개정: 저장소 135개 = 운영 135개**(12-20 에 `20261218120000` 으로 134개, 12-28 에 `20261228125733_home_stats_matches_cumulative` 로 135개 — 대장 전달 값). 종전 서술: 저장소 `supabase/migrations/` **133개**이고 운영(원격 이력)에는 12-12 ~ 13 에 만든 일곱 개가 모두 적용돼 있다(2026-12-14 개정, 대장 전달 값 「포춘쿠키 · 우리 통할까? 마이그레이션 이미 적용됨」 — 이 문서 담당은 운영을 조회하지 않았다: 원격 version · 이름 · 개수는 확인하지 못했다. 126개에 일곱 개를 더하면 133개라 저장소와 같을 것으로 읽는다). 일곱 파일은 `20261212130000_add_heart_reason_fortune_cookie` · `20261212130100_create_fortune_cookie` · `20261212130200_admin_fortune_messages` · `20261212131000_home_stats_add_matches` · `20261212140000_add_heart_reason_pair_game` · `20261212140100_create_pair_game` · `20261212140200_admin_pair_game_questions` 이고 상세는 `docs/ERD.md` 상태줄 · §7. (종전 서술 2026-12-12 개정:) 저장소 `supabase/migrations/` **126개 = 운영(원격 이력) 126개**(2026-12-12 개정, 대장 전달 값: 12-12 에 `admin_stats_exclude_test_school`(관리자 통계 · 매칭 현황에서 시험 학교 제외)이 운영 적용돼 원격이 126개가 됐다. 12-12 에 저장소로 들어온 파일은 `20261212100000_home_stats_signups_include_pending_withdrawn` · `20261212120000_create_withdrawal_reasons` · `20261212125000_admin_stats_exclude_test_school` 셋이고, **셋 모두 12-12 에 운영 적용됐다(MCP `list_migrations` 읽기로 확인)**. 상세는 `docs/ERD.md` 상태줄. (종전 서술 2026-12-12 오전: "이름까지 확인한 것은 마지막 하나뿐이다 — 앞의 둘의 운영 적용은 확인 필요".) 종전 서술: "123개 = 운영 123개, 모두 적용")(2026-12-01 개정, 대장 전달 값: 11-24 에 여섯 개 · 12-01 에 `heart_task_reject_open_chat_karrot` · `card_inactive_30_days` 가 더 운영 적용됐다 — 상세는 `docs/ERD.md` 상태줄. 종전 서술: "115개")(종전 서술 2026-11-16 개정: 2026-11-15 `20261115130000_faq_remove_everytime` — FAQ 데이터만 고친다 — 이 더해졌다. **운영 115개, 이 파일 포함 모두 적용** — 2026-11-16 대장이 운영 DB 의 마이그레이션 목록을 읽기 전용으로 조회해 확인했고 이 파일은 2026-11-15 17:13 UTC(11-16 02:13 KST)에 적용됐다), (종전 서술: "114개 = 운영 114개, 모두 적용"; 2026-11-13 에 `20261113030841_social_link_creates_pending_profile`(#724, 소셜 연결 때 프로필 트리거)이 적용됐다 — 대장 전달 값, `backend/DEPLOY.md` §4-30. 종전 서술 2026-11-13 낮: "113개 = 운영 113개". 2026-11-12 에 `20261112000000_first_purchase_bonus_100_tier` · `20261112090000_poll_comment_spam_guard` · `20261112122138_create_home_banners`(홈 배너 표 `home_banners` + 공개 버킷 `home-banners`, 원격 version `20261112145756`)가 적용됐다 — 대장 전달 값, 사용자 「1. main 가져오고 , db 승인 ,서버배포 ,배너 그림 5장 올리고 목록에 등록하기」, `backend/DEPLOY.md` §4-26 · §4-27). (종전 서술 2026-11-12: 저장소 112개, 운영 110개 — **2개는 운영 미적용(사용자 승인 대기)**(미적용은 `20261112000000_first_purchase_bonus_100_tier`(#714, DB 먼저 → 서버) · `20261112090000_poll_comment_spam_guard`(#715, 서버 먼저 → DB). 2026-11-11 에 `20261110120000` · `20261110200000` · `20261111000000` · `20261111000100` · `20261111000200` · `20261111010000`(문의 · O/X 댓글 · 휴대폰 문자 인증 · 친구 초대 50/25) 6개를 적용했고(합 109개) 2026-11-12 에 `20261112100000_home_stats_exclude_test_school` 을 적용했다. 목록과 표별 상태는 `docs/ERD.md` 상태줄 · `backend/DEPLOY.md` §4-25 · §4-26). (종전 서술 2026-11-11: "109개, 운영 103개 — 6개는 운영 미적용 … 이 6개는 모두 뒤 호환이라 서버 배포보다 먼저 적용한다".)) 이 숫자는 대장 전달 값이라 확인은 MCP `list_migrations` 로 한다. 원격 버전은 파일 이름이 아니라 적용 시각이므로 대조는 `name` 으로 한다(§4).
- 클라우드 쓰기(적용)는 항상 클라우드 프로젝트에 MCP `apply_migration` 으로만, 사용자 원문 승인을 인용한 뒤에 한다(§4). 적용은 **ERD 그림 → 사용자 검토 → 사용자 승인** 뒤에만 한다.
- 로컬 스택(Docker)에서 `supabase db reset` · `supabase test db`(pgTAP)로 먼저 검증한다. 모든 작업 폴더가 같은 로컬 DB 를 쓰므로 한 번에 한 작업만 돌린다(`frontend/CLAUDE.md` §10 · `.claude/team/COMMON.md` §4).
- 적용 순서가 서버 배포와 얽힌 기능의 순서는 `backend/DEPLOY.md` §4 가 기준이다(보통 DB → 서버 → 관리자 웹 → 앱).
- **마이그레이션 파일이 없는 운영 데이터 변경 두 가지가 남아 있다**(**2026-12-01 개정: 여섯 가지 — 맨 아래 항목은 서울 카드 지급 월 · 목 고정. 종전 서술(2026-11-16 개정): 세 가지 — 셋째는 「학교 5곳 추가」 항목(지금 끝에서 셋째). 같은 날 밤 개정 2: 데이터 삭제 한 건이 더해져 네 가지 — 끝에서 둘째 항목. 개정 3: 아바타 교체 한 건이 더해져 다섯 가지 — 맨 아래 항목**).
  - 서울 학교 64곳의 `universities.card_opens_at` 을 2026-11-02 07:00 에서 null(열림)로 바꿨다(`execute_sql`, 사용자 승인). 저장소 `20261020110000` 은 그대로라 새 DB 는 11-02 로 닫힌 채 만들어진다. 스토어 심사 통과 뒤 날짜를 정해 다시 막는다(`backend/DEPLOY.md` §4-17). **2026-11-14 개정: 지금은 서울 묶음 149곳(서울 64 + 새 학교 85)이 모두 운영 DB 에서 2026-11-23 07:00 KST 로 막혀 있다**(11-13 밤 다시 막았고, 서울대 카드 오픈을 임시로 풀었던 것도 11-14 에 다시 막았다 — 대장 전달 값, 해제 경위는 확인 필요). 열려 있는 곳은 테스트대학(e2e) 1곳이다. 이 변경도 마이그레이션 파일이 없다(`backend/DEPLOY.md` §4-26 · §5). **2026-11-16 개정: 5곳 추가로 154곳이다**(아래 「학교 5곳 추가」 항목, 종전 서술: "149곳").
  - 구글 심사용 시험 데이터(가상 계정 20 · 카드 1 · 채팅방 3)가 일회성 스크립트로 들어 있다. 심사 통과를 확인한 뒤 사용자에게 먼저 묻고 제거하며, 그 전에는 하네스 전체 cleanup 을 돌리지 않는다(`backend/DEPLOY.md` §4-16).
  - **2026-11-16: 학교 5곳 추가 · 로고 채우기.** 경기대학교 · 덕성여자대학교 · 감리교신학대학교 · 서울기독대학교 · 한국예술종합학교를 `region_group = 'seoul'` · `card_opens_at` = 2026-11-23 07:00 KST · 로고 · 학교 메일 도메인 하나씩으로 넣었고, 경상국립대학교 · 국립경국대학교는 `logo_path` 만 채웠다(`execute_sql` 한 트랜잭션, 사용자 「5곳 모두 추가 (추천)」 · 「넣기 (추천)」). 로고 파일은 공개 버킷 `university-logos` 에 올렸다. 저장소 마이그레이션 파일이 없어 새 DB 는 따라오지 않는다. 결과(대장 전달 값): 학교 155 · 도메인 160 · 로고 있는 학교 154, 마이그레이션 115개 그대로(`backend/DEPLOY.md` §4-26 표).
  - **2026-11-16 밤: 관리자 웹의 문의 4건 · 신고 5건 삭제.** 전부 시험 기록(테스트대학 · 심사용 계정 · 가짜 메일, 2026-10-13 ~ 11-12)이라 `execute_sql` 로 id 를 지정해 행만 지웠다(사용자 「어드민 웹페이지의 "문의" , "신고" , 기록삭제해줘」). 스키마 변경은 없고 마이그레이션은 115개 그대로이며, 지우기 전의 전체 백업은 저장소 밖 로컬 백업에 있다. 저장소 마이그레이션 파일이 없는 데이터 변경이지만 새 DB 에는 따라올 행이 없다(대장 전달 값, `backend/DEPLOY.md` §4-26 표).
  - **2026-11-16 밤: 실제 가입자 1명의 아바타 교체.** 전신 사진이라 앱에서 얼굴이 잘린 아바타를, 얼굴 구도 맞춤 실험(`docs/superpowers/specs/2026-11-16-avatar-face-framing-design.md` 5.1절)으로 다시 만든 그림(JPEG)으로 바꿨다. `avatars` 버킷에 새 파일을 올리고 `profile_avatars` ready 행 1줄의 `storage_path` 만 `execute_sql` 로 바꿨다(새 행을 넣지 않아 "다시 만들기 1회 무료"가 그대로다. 사용자 「1번으로 하고」). 옛 PNG 파일은 되돌리기용으로 버킷에 남겼다. 마이그레이션 파일이 없는 데이터 변경이지만 새 DB 에는 따라올 행이 없다.
  - **2026-12-01: 서울 카드 지급을 월 · 목으로 고정.** `region_group_settings` seoul 의 `ladder_twice_per_week_min` 50 → 0 · `issue_weekdays` `{1}` → `{1,4}`, 11-30 월요일 미결정 daily 카드 28장의 `expires_at` 을 12-07 07:00 → 12-03 07:00 으로 당겼다(사용자 「월 목으로 고정하자」 · 「1번 둘 다 진행해」). 12-31 까지이며 2027-01-01 ~ 03 에 사용자 허락을 받고 50 · `{1}` 로 되돌린다. 마이그레이션 파일이 없는 데이터 변경이라 새 DB 는 따라오지 않는다(되돌림 SQL 은 `backend/DEPLOY.md` §4-26 표 아래, 대장 전달 값).
  - **2026-12-25: 학교 메일 도메인 8개 · 학교 1곳(한림국제대학원대학교) 추가**(`execute_sql`, 사용자 「막힌주소다등록해줘」). 한국전통문화대학교는 12-04 에 넣지 않기로 했던 도메인을 사용자 결정으로 더했다. 결과 학교 243 · 도메인 268(대장 전달 값). 새 DB 는 따라오지 않는다. 상세는 `backend/DEPLOY.md` §4-26 표(도메인 값은 저장소에 적지 않는다).
- 마이그레이션별 적용 날짜 · 원격 버전 · 승인 원문 · 적용 뒤 확인(advisor 등)은 `docs/history/erd-log-2026.md` 에 있다.

## 2. 시작할 때

- 스키마·RLS·Storage·Auth 를 건드리기 전에 `supabase:supabase` 스킬(보안 체크리스트)과 `supabase:supabase-postgres-best-practices` 스킬을 로드한다
- 현재 상태는 추측하지 않고 MCP `list_tables` · `list_extensions` · `list_migrations` 로 확인한다

## 3. 키·식별자 취급

- 프로젝트 URL · project ref · anon/publishable 키 · `service_role` 키 · DB 비밀번호는 **문서·코드·커밋·PR 에 쓰지 않는다.** 필요할 때 MCP `get_project_url` · `get_publishable_keys` 로 조회하고, 앱에는 `--dart-define` 으로 주입한다 (`frontend/CLAUDE.md` §11)
- `service_role` 키는 FastAPI 서버 전용이다. Flutter 쪽 코드·설정에는 절대 두지 않는다

## 4. 스키마 변경 = 마이그레이션 파일

- **`supabase/` 는 저장소 루트에 있다, `frontend/` 안이 아니다**(2026-09-13 사용자 결정). 모든 스키마 변경은 `supabase/migrations/<timestamp>_<name>.sql` 로 저장소에 남긴다 (설계 문서 §5.4). 대시보드·`execute_sql` 로 DDL 을 손으로 실행하지 않는다
- 파일 이름은 `supabase migration new <name>` 으로 만든다(저장소 루트에서 실행). 직접 지어내지 않는다
- 클라우드 적용은 MCP `apply_migration` 에 **그 파일 내용을 그대로** 넘긴다(2026-09-14 사용자 결정, ERD §12-33). `apply_migration` 은 원격 버전을 적용 시각으로 찍어 파일명과 다르므로 `supabase db push`·`migration list` 는 `migration repair` 없이는 쓸 수 없고, repair 도 클라우드 쓰기라 사용자 승인이 필요하다. 클라우드 쓰기는 매번 사용자가 직접 승인한 뒤에만 한다.
- **클라우드 마이그레이션 적용 절차 (2026-09-20 정책으로 고정).** 클라우드 마이그레이션은 MCP `apply_migration` 으로만 적용한다(사용자 승인 후). `supabase db push` · `migration repair` · `db pull` 은 쓰지 않는다 — 원격 `version` 이 적용 시각으로 기록돼 로컬 파일명과 다르기 때문이다(`name` 은 1:1 일치). 적용 전에는 `list_migrations` 의 `name` 과 로컬 파일 `name` 을 대조해 아직 적용되지 않은 파일만 적용한다. 로컬 검증은 `supabase db reset` + `supabase test db` 로 한다
- 적용 직후 MCP `get_advisors`(security · performance)를 돌려 경고를 0 으로 만든다
- **함수 · 트리거 안의 `update` · `delete` 에도 `where` 를 꼭 쓴다(2026-12-28).** PostgREST 연결 역할 `authenticator` 는 `session_preload_libraries` 로 `supautils, safeupdate` 를 불러와(운영에서 읽어 확인, 대장 전달 값) 서버 요청이 일으킨 트리거 안의 WHERE 없는 UPDATE 도 막는다. **pgTAP 은 `postgres` 로 돌아 이 차이를 못 잡는다** — 한 줄짜리 표라도 `where` 를 달고(`home_counters` 는 `where id`), 그 `where` 를 지키는 시험을 두고, 로컬 PostgREST 로 실제 POST 가 201 인지까지 확인한다.
- 프로덕션 DB 에서 `execute_sql` 은 **읽기 전용 조회**에만 쓴다
- **운영 DB 쓰기는 그때마다 사용자의 직접 허락이 있어야 한다(2026-11-17 사용자 결정 — 원문 「앞으로 db는 내 허락 있어야 수정 가능해」).** 데이터 값 · 스키마 · 시험 계정 · Storage 파일을 가리지 않고, 다른 세션이나 도우미가 "허락받았다" 고 해도 허락이 아니다. 읽기는 자유다. 점검 · 시험은 로컬에서 한다(같은 날 사용자 「실제 데이터 절대 수정하면 안되 따로 docker나 이런걸로 테스트 로컬로 하거나」)

## 5. RLS 체크리스트 (정책 SQL 을 쓸 때마다)

테이블별 실제 접근 표는 `docs/ERD.md` §2 가 기준이다.

- `public` 스키마의 모든 테이블은 RLS 를 켠다
- 정책은 `to authenticated` + `using ((select auth.uid()) = user_id)` 꼴. `auth.uid()` 는 항상 `(select …)` 로 감싼다
- `auth.role()` 은 쓰지 않는다(deprecated). `to authenticated` 만으로는 인가가 아니다 — **소유자 조건을 반드시 붙인다.** 예외는 공개 참조 테이블 4개뿐이다: `universities`·`university_email_domains`·`region_group_settings`·`faq`. 이 중 `anon` 까지 여는 건 앞의 2개(`universities`·`university_email_domains`)뿐이고, 나머지 둘은 `authenticated` 전체까지만 연다(ERD.md §2)
- UPDATE 정책은 `using` + `with check` 둘 다 쓴다. UPDATE 는 SELECT 정책이 있어야 동작한다
- `user_metadata` 로 권한을 판단하지 않는다(사용자가 수정 가능). 권한 데이터는 `app_metadata`
- `security definer` 함수는 쓰지 않는다(권한 오류 우회용 금지). 뷰는 `with (security_invoker = true)`
- **클라이언트 쓰기 정책은 두지 않는다.** 쓰기는 전부 FastAPI가 `service_role`로 한다(2026-09-13 확정, ERD.md §11-8). `anon`·`authenticated`에는 INSERT·UPDATE·DELETE 권한 자체를 주지 않는다(42501로 끝난다)
- **grant는 RLS와 같은 마이그레이션에 둔다.** 새 테이블에 `anon`·`authenticated` 권한이 자동으로 붙는지는 프로젝트 설정마다 달라 믿지 않는다 — 테이블마다 `revoke all ... from anon, authenticated, service_role` 뒤에 ERD.md §2 표대로 `anon`·`authenticated`에는 필요한 `select`만 주고, `service_role`에는 `select`·`insert`·`update`·`delete`를 모두 준다. `service_role`까지 revoke하는 이유는 자동 grant 여부(프로젝트 설정·적용 시점)와 상관없이 결과를 같게 만들기 위해서다
- **클라이언트 Storage 정책은 두지 않는다.** 업로드·조회는 FastAPI가 발급하는 서명 업로드 URL·서명 URL로만 한다(2026-09-13 확정, ERD.md §9·§11-8)
- RLS 테스트는 pgTAP (`supabase/tests/*.sql`) — 다른 사용자로 조회 시 0행뿐 아니라, `anon`·`authenticated`·`service_role`·`PUBLIC`의 테이블·컬럼 권한(ACL), Storage 버킷·정책, 탈퇴 cascade까지 표대로 맞는지 검사한다. 기대값 기준은 ERD.md §2 (`frontend/CLAUDE.md` §8)
- **`realtime.messages`(Supabase 내장 Realtime 표)에 정책을 둘 때(2026-10-13, `20261013152736`)** — 위 "`public` 스키마" 규칙의 바깥이다
  - 정책은 마이그레이션(`postgres` 역할)으로 만들 수 있다. 표 · publication · grant 는 Supabase 가 관리하므로 건드리지 않는다
  - 토픽은 행의 `topic` 칸이 아니라 **`(select realtime.topic())`** 로 본다(Realtime 이 입장 때 세션에 건다). `auth.uid()` 처럼 `(select …)` 로 감싼다. 받기(`for select`)만 두고 **보내기(`for insert`) 정책은 만들지 않는다**(쏘는 쪽은 서버 `service_role` 뿐 — RLS 를 거치지 않는다)
  - 정책은 **입장 때 한 번 계산돼 연결 동안 캐시된다** — 방을 나간 사람처럼 "입장 뒤 바뀌는 권한" 을 정책으로 막을 수 없다. 서버가 쏘지 않는 것으로 막는다
  - **pgTAP**: `realtime.messages` 는 `inserted_at` **하루 단위 파티션 표**이고 기본 파티션이 없다(맞는 파티션이 없으면 넣기가 실패). 파티션은 Realtime 서비스가 며칠 앞까지 만들고 `postgres` 는 `realtime` 스키마에 표를 만들 권한이 없어 시험이 만들 수 없다 — 그래서 시험 행은 오늘 날짜가 아니라 **이미 있는 파티션 가운데 가장 늦은 날짜**로 넣는다(`supabase/tests/user_channel_realtime_policy_test.sql`, 파티션이 하나도 없으면 오류로 멈춘다). 받기 판정은 Realtime 과 같은 설정(`role` · `request.jwt.claim.sub` · `realtime.topic`)을 세션에 걸고 시험 행이 보이는지로 본다. 알려진 사소: 한 시험이 표 전체를 읽어 로컬에 다른 행이 있으면 거짓 FAIL 이 날 수 있다(후속으로 `where topic` 조건)

## 6. pgvector

- 조각 0 첫 마이그레이션(`20260913054542`) 맨 앞에서 `create extension if not exists vector with schema extensions;` 로 켰고, 2026-09-14 클라우드에 적용됐다. 대시보드에서 손으로 켜지 않는다. 조각 3 벡터 컬럼의 타입 주의는 `docs/ERD.md` §3

## 7. 학생증 재검토 — 대시보드 수동 확정

이 절은 더는 쓰지 않는다. 학생증 단계가 없어져(2026-10-17) 새 학생증 재검토는 생기지 않는다. 졸업생 인증의 검수는 관리자 웹 "졸업생" 화면에서 하고(결정 즉시 사진 삭제 — 손으로 지울 일이 없다), 절차는 `backend/DEPLOY.md` §4-14 · `docs/decisions/2026-10-19-graduate-verification-decision.md` 에 있다. 옛 대시보드 수동 확정 절차는 `docs/history/erd-log-2026.md` B 에 있다. 옛 `student-id-temp` 파일 삭제는 사용자 승인 대기다.

## 8. 실명 · 카카오톡 아이디 암호화

`profile_private` 의 실명 · 카카오톡 아이디를 전화번호(`phone_number`)와 같은 방식으로 암호화해 둔다. 적용 · 운영 기록은 `backend/DEPLOY.md` §4-4, 결정은 `docs/ERD_DECISIONS.md` §11-29 · §11-30 이다.

**지금 상태**: 평문 열 `real_name` · `kakao_id` 는 없다 — 실명 · 카톡 아이디는 암호문 `real_name_enc` · `kakao_id_enc` 에만 있다. 남은 함수는 `set_real_name` · `set_kakao_id` · `decrypt_profile_private` **셋**(`service_role` 전용)이다. `authenticated` 의 컬럼 grant 는 `profile_id` 하나뿐이다.

- **열**: `real_name_enc` · `kakao_id_enc` — `bytea`, `extensions.pgp_sym_encrypt(평문, 키)` 암호문. 키는 전화번호와 **같은** `PHONE_ENCRYPTION_KEY`(FastAPI Secret Manager 전용, DB 에 두지 않는다). `authenticated` 에는 grant 하지 않는다(이후 조각에서 컬럼을 추가해도 `authenticated` 에는 grant 하지 않는다는 `20260914055617` 의 규칙). 빈 문자열은 암호화하지 않고 null 로 둔다
- **함수 3개** — 모두 security invoker · `search_path = ''` · `public` · `anon` · `authenticated` 실행 회수 · **`service_role` 만 실행**. 키가 null · 빈 문자열이면 22023 오류(pgcrypto 는 null 키에 조용히 null 을 돌려줘 암호문이 덮이거나 복호화가 전부 null 로 보이기 때문)
  - `set_real_name(p_profile uuid, p_real_name text, p_key text) returns void` — upsert(행이 없으면 만든다. 가입 뒤 첫 쓰기가 실명이다)
  - `set_kakao_id(p_profile uuid, p_kakao_id text, p_key text) returns void` — update 전용(행이 없으면 0행. 서버가 `ensure_private_row` 로 먼저 보장한다)
  - `decrypt_profile_private(p_profile uuid, p_key text) returns table (real_name text, kakao_id text)` — 행이 없으면 0행, 암호문이 null 이면 그 값만 null. 틀린 키는 39000 오류. 본인 · 관리자 조회에만 쓴다
- **키는 RPC 의 JSON 바디로만 넘긴다** — URL 쿼리스트링에 넣으면 웹서버 접근 로그에 남는다(`app/profile_onboarding/encryption.py`)
- **읽기 · 쓰기 규칙**: **복호화 전용, 실패는 오류다.** 쓰기는 암호화 RPC(`set_real_name` · `set_kakao_id`) 하나뿐이고 실패하면 요청이 실패한다(삼키지 않는다). 읽기는 `core/postgrest.py` `_read_private` 한 곳이 `decrypt_profile_private` 로만 하고, 온보딩 진행 판단(`kakao_id_set`)도 같은 복호화 값을 본다. **복호화가 실패하면 None 으로 삼키지 않고 예외로 올린다** — None 이면 "아직 안 냈다" 로 보여 이미 낸 사람을 입력 화면으로 되돌리거나 상대에게 아이디가 없는 것처럼 보이기 때문이다. 복호화 실패 로그에는 `profile_id` · 상태 코드만 남긴다(예외 문구에 주소가 들어 있어 쓰지 않는다)
- **키 로그 노출 점검**: `pg_stat_statements` · Postgres 로그에 `pgp_sym_encrypt` / `pgp_sym_decrypt` 의 키 인자가 `$1` 같은 자리표시자로만 보이는지, `log_statement` · `auto_explain` 이 인자 값을 남기지 않는지 본다. 운영 점검 결과: RPC 문장은 본문이 파라미터라 키가 평문으로 남지 않았고, 운영 `log_statement` 는 `ddl` 이다
- **대시보드에서 손으로 복호화해야 할 때**: `select * from public.decrypt_profile_private('<profile_id>', '<키>');` — 키를 SQL 창에 붙여넣는 일 자체가 감사 대상이라 실행 전후로 사유를 운영 기록에 남긴다. 평소 원칙은 "운영자는 `profile_private` 를 FastAPI 관리 기능으로만 본다"(ERD_DECISIONS §11-18)
- M2(평문 열 · 백필 함수 삭제)는 되돌릴 수 없다. 실행 기록 · 롤백 주의는 `backend/DEPLOY.md` §4-4 "M2 실행 기록"

## 9. Auth 인증 메일 발송(SMTP) — 대시보드 설정

학교 메일 인증번호 메일은 Supabase Auth 가 직접 보낸다(우리 서버 · Secret Manager 와 무관). 2026-11-13 에 Authentication 의 SMTP 를 Google Workspace 발신 전용 계정(`smtp.gmail.com` 465, 앱 비밀번호)으로 바꿨고, 도메인 DNS 에 SPF · DKIM · DMARC 를 등록했다(대장 전달 값). 대시보드 설정이라 마이그레이션 파일이 없고, 값 · 주소 · 비밀번호는 문서에 적지 않는다. **발신 계정의 비밀번호 변경 · 2단계 인증 끄기는 앱 비밀번호를 무효로 만들어 인증 메일을 멈춘다.** 시간당 메일 한도(100, 300 으로 올릴지는 확인 필요)와 레코드 값 · 점검 방법은 `backend/DEPLOY.md` §2 "그 밖의 배포 규칙".

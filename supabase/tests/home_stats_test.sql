-- 홈 09b 서비스 전체 집계 home_stats() 검증. 기대값은 아래 준비 데이터에서 손으로 센 값이다.
-- 로컬 스택에서 `supabase test db` 로 돌린다. 트랜잭션 안에서만 돌고 rollback 으로 흔적을 남기지 않는다.
-- seed.sql 은 학교·도메인만 넣고 프로필·카드·매칭은 넣지 않는다 — 그래서 전체 집계가 이 파일의 데이터와 같다.
begin;

create extension if not exists pgtap with schema extensions;

select plan(22);

-- 준비 --------------------------------------------------------------------
-- 시험 학교(region_group = 'e2e', 심사 · 시험 계정 소속)는 네 값 어디에도 세지 않는다(사용자 결정 2026-11-12).
-- 이 파일의 기대값은 seoul 학교 셋의 것이고, 아래 e2e 학교의 데이터는 있어도 값이 그대로여야 한다.
-- 로컬 region_group_settings 에는 'e2e' 가 없어 먼저 넣는다(운영에는 이미 있다).
insert into public.region_group_settings (region_group) values ('e2e') on conflict (region_group) do nothing;

-- 학교 셋. '나다' 를 '가나' 보다 먼저 넣는다 — 이름순 정렬을 빼면 5번이 깨진다.
-- '마바' 에는 pending 한 명만 있다 — active 조건을 빼면 5번이 깨진다.
insert into public.universities (id, name, region_group) values
  ('00000000-0000-0000-0000-00000000e001', '나다테스트대학교', 'seoul'),
  ('00000000-0000-0000-0000-00000000e002', '가나테스트대학교', 'seoul'),
  ('00000000-0000-0000-0000-00000000e003', '마바테스트대학교', 'seoul'),
  -- 이름이 가장 앞서는 e2e 학교 — 걸러지지 않으면 campuses 의 첫 칸에 나와 4 · 5번이 깨진다.
  ('00000000-0000-0000-0000-00000000e004', '가가시험대학교', 'e2e');

-- auth.users 트리거(handle_new_user_profile)가 pending 프로필을 만들고, 아래 update 가 이 도메인으로 학교를 채운다.
insert into public.university_email_domains (domain, university_id) values
  ('nd.home-test.ac.kr', '00000000-0000-0000-0000-00000000e001'),
  ('gn.home-test.ac.kr', '00000000-0000-0000-0000-00000000e002'),
  ('mb.home-test.ac.kr', '00000000-0000-0000-0000-00000000e003'),
  ('ex.home-test.ac.kr', '00000000-0000-0000-0000-00000000e004');

-- A(나다, active) · B(가나, active) · C(가나, active) · D(마바, pending) · E1 · E2 · E3(가가시험, e2e, active)
-- F(나다, withdrawn) · G(가나, suspended) · H(학교 없음, pending — 소셜 로그인 직후) · E4(e2e, pending) · E5(e2e, withdrawn)
-- E3 의 id(a1)는 일부러 seoul 사람 B(b0)보다 작게 잡았다 — matches 는 profile_a < profile_b 라 "e2e 가 profile_a, seoul 이 profile_b" 매칭을 만들려면 필요하다.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a0', 'hs-a@nd.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000b0', 'hs-b@gn.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000c0', 'hs-c@gn.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000d0', 'hs-d@mb.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000e1', 'hs-e1@ex.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000e2', 'hs-e2@ex.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000a1', 'hs-e3@ex.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000f0', 'hs-f@nd.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000f1', 'hs-g@gn.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000f2', 'hs-h@no-school.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000e4', 'hs-e4@ex.home-test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000e5', 'hs-e5@ex.home-test.ac.kr');

-- 20261008010000(소셜 로그인)부터 트리거가 학교를 비워 둔다 — 옛 트리거처럼 메일 도메인으로 학교를 채운다.
update public.profiles p set university_id = d.university_id
  from auth.users u
  join public.university_email_domains d on d.domain = split_part(u.email, '@', 2)
 where u.id = p.id and p.university_id is null;

-- profiles_active_requires_onboarding: 닉네임·성별·출생연도·키가 있어야 active 가 된다.
update public.profiles set nickname = '가나다', gender = 'male', birth_year = 2002, height_cm = 178, status = 'active'
where id = '00000000-0000-0000-0000-0000000000a0';
update public.profiles set nickname = '라마바', gender = 'female', birth_year = 2003, height_cm = 165, status = 'active'
where id = '00000000-0000-0000-0000-0000000000b0';
update public.profiles set nickname = '사아자', gender = 'female', birth_year = 2003, height_cm = 160, status = 'active'
where id = '00000000-0000-0000-0000-0000000000c0';
update public.profiles set nickname = '시험일', gender = 'male', birth_year = 2002, height_cm = 175, status = 'active'
where id = '00000000-0000-0000-0000-0000000000e1';
update public.profiles set nickname = '시험이', gender = 'female', birth_year = 2002, height_cm = 163, status = 'active'
where id = '00000000-0000-0000-0000-0000000000e2';
update public.profiles set nickname = '시험삼', gender = 'male', birth_year = 2002, height_cm = 180, status = 'active'
where id = '00000000-0000-0000-0000-0000000000a1';
-- 가입 수는 탈퇴 · 가입 중을 세고 정지만 뺀다(사용자 결정 2026-12-12). 탈퇴는 withdrawn_at 이 함께 있어야 한다(체크 제약).
update public.profiles set status = 'withdrawn', withdrawn_at = now()
where id in ('00000000-0000-0000-0000-0000000000f0', '00000000-0000-0000-0000-0000000000e5');
update public.profiles set status = 'suspended'
where id = '00000000-0000-0000-0000-0000000000f1';

-- 카드 3장. 결정·만료와 상관없이 "나간 카드" 전부를 센다.
insert into public.daily_cards (owner_id, target_id, source, expires_at) values
  ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000b0', 'daily', now() + interval '1 day'),
  ('00000000-0000-0000-0000-0000000000b0', '00000000-0000-0000-0000-0000000000a0', 'daily', now() - interval '1 day'),
  ('00000000-0000-0000-0000-0000000000c0', '00000000-0000-0000-0000-0000000000a0', 'purchased', null);
-- 받은 사람(owner_id)이 e2e 인 카드 셋 — 세면 1번이 7 이 된다. 마지막 하나는 대상이 seoul 사람이다(owner 기준이지 target 기준이 아님).
insert into public.daily_cards (owner_id, target_id, source, expires_at) values
  ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e2', 'daily', now() + interval '1 day'),
  ('00000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-0000000000e1', 'purchased', null),
  ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000b0', 'purchased', null);
-- 받은 사람이 seoul 이고 대상만 e2e 인 카드 하나 — 센다(1번이 4 가 되는 이유).
insert into public.daily_cards (owner_id, target_id, source, expires_at) values
  ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000e1', 'purchased', null);

-- 매칭 수는 누적 칸(home_counters)이다. 시작값은 마이그레이션 적용 때의 로컬 DB 에 따라 달라 0 에서 센다(rollback 으로 되돌아간다).
update public.home_counters set matches = 0;

-- 매칭 셋. profile_a < profile_b 라 uuid 가 작은 쪽이 앞이다.
insert into public.matches (id, profile_a, profile_b) values
  ('00000000-0000-0000-0000-00000000e501', '00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000b0'),
  ('00000000-0000-0000-0000-00000000e502', '00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000c0'),
  ('00000000-0000-0000-0000-00000000e503', '00000000-0000-0000-0000-0000000000b0', '00000000-0000-0000-0000-0000000000c0');
-- e2e 끼리 하나, 한쪽만 e2e 인 것 둘(profile_b 가 e2e · profile_a 가 e2e) — 셋 다 말풍선이 있어 세면 3번이 5 가 된다.
insert into public.matches (id, profile_a, profile_b) values
  ('00000000-0000-0000-0000-00000000e504', '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e2'),
  ('00000000-0000-0000-0000-00000000e505', '00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-00000000e506', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000b0');

-- A↔B 는 말풍선 2건(매칭 하나로 세야 한다 — 메시지 수로 세면 3번이 3 이 된다).
-- A↔C 는 시스템 줄만 있다(kind 조건을 빼면 3번이 3 이 된다). B↔C 는 말풍선 1건.
insert into public.messages (match_id, sender_id, kind, body) values
  ('00000000-0000-0000-0000-00000000e501', '00000000-0000-0000-0000-0000000000a0', 'text', '안녕하세요'),
  ('00000000-0000-0000-0000-00000000e501', '00000000-0000-0000-0000-0000000000b0', 'text', '반가워요'),
  ('00000000-0000-0000-0000-00000000e502', '00000000-0000-0000-0000-0000000000a0', 'trust_accept', '카톡 공유를 수락했어요'),
  ('00000000-0000-0000-0000-00000000e502', '00000000-0000-0000-0000-0000000000c0', 'left', '사아자님이 채팅방을 나갔어요'),
  ('00000000-0000-0000-0000-00000000e503', '00000000-0000-0000-0000-0000000000c0', 'text', '처음 뵙겠습니다'),
  ('00000000-0000-0000-0000-00000000e504', '00000000-0000-0000-0000-0000000000e1', 'text', '시험 대화'),
  ('00000000-0000-0000-0000-00000000e505', '00000000-0000-0000-0000-0000000000a0', 'text', '시험 계정에게 건 말'),
  ('00000000-0000-0000-0000-00000000e506', '00000000-0000-0000-0000-0000000000a1', 'text', '시험 계정이 먼저 건 말');

-- 지워진 매칭은 남은 사람의 match_made 알림(data.match_id)으로만 남는다 — 누적 시작값은 그것까지 센다.
-- x1 · x2 · x3 은 matches 에 없는 (지워진) 매칭 id 다.
insert into public.notifications (profile_id, kind, title, body, data) values
  -- x1 을 A · B 둘 다 받았다 — 매칭 하나로 센다(중복을 세면 5).
  ('00000000-0000-0000-0000-0000000000a0', 'match_made', 't', 'b', '{"route": "match", "match_id": "00000000-0000-0000-0000-00000000f001"}'),
  ('00000000-0000-0000-0000-0000000000b0', 'match_made', 't', 'b', '{"route": "chat", "match_id": "00000000-0000-0000-0000-00000000f001"}'),
  -- 받은 사람이 e2e — 세지 않는다(받는 사람 조건을 빼면 5).
  ('00000000-0000-0000-0000-0000000000e1', 'match_made', 't', 'b', '{"route": "match", "match_id": "00000000-0000-0000-0000-00000000f002"}'),
  -- 아직 있는 e2e 매칭(A↔E1)의 알림 — matches 쪽 판정이 이긴다(남은 매칭을 알림으로 다시 세면 5).
  ('00000000-0000-0000-0000-0000000000a0', 'match_made', 't', 'b', '{"route": "match", "match_id": "00000000-0000-0000-0000-00000000e505"}'),
  -- 다른 종류 알림 — 세지 않는다(kind 조건을 빼면 5).
  ('00000000-0000-0000-0000-0000000000a0', 'chat_request', 't', 'b', '{"match_id": "00000000-0000-0000-0000-00000000f003"}'),
  -- 아직 있는 seoul 매칭(A↔B)의 알림 — matches 쪽과 겹쳐 하나로 센다.
  ('00000000-0000-0000-0000-0000000000a0', 'match_made', 't', 'b', '{"route": "match", "match_id": "00000000-0000-0000-0000-00000000e501"}'),
  -- match_id 가 없는 알림 — null 을 하나로 세면 5.
  ('00000000-0000-0000-0000-0000000000c0', 'match_made', 't', 'b', '{"route": "match"}');

-- 0. 누적 시작값 (마이그레이션이 적용 때 한 번 부른다) ---------------------------
-- 남은 seoul 매칭 셋(e501 · e502 · e503) + 알림에만 남은 x1 = 4.
select is(public.home_matches_baseline(), 4::bigint,
  '누적 시작값은 시험 학교 사람이 없는 매칭 + 시험 학교 아닌 사람의 match_made 알림에만 남은 매칭의 개수다');

-- 1. 값 (service_role 로 부른다 — FastAPI 가 쓰는 역할) -------------------------
set local role service_role;

select is((select delivered_cards from public.home_stats()), 4::bigint,
  '누적 카드 수는 받은 사람(owner)이 e2e 학교가 아닌 daily_cards 행 수다(대상이 e2e 여도 센다)');

-- A · B · C(active) + D · H(pending) + F(withdrawn) = 6. G(suspended) · E1~E5(e2e 학교) 는 뺀다.
select is((select signups from public.home_stats()), 6::bigint,
  '가입 수는 active · pending · withdrawn 프로필을 센다(suspended · e2e 학교 제외)');

select is((select conversations_started from public.home_stats()), 2::bigint,
  '대화 시작 수는 말풍선(text)이 한 건이라도 있는 매칭 수다(e2e 사람이 낀 매칭 제외)');

select is((select cardinality(campuses) from public.home_stats()), 2,
  '캠퍼스는 active 프로필이 있는 학교만 나온다');

select is((select campuses from public.home_stats()), array['가나테스트대학교', '나다테스트대학교'],
  '캠퍼스 이름은 이름순이다');

select ok(not ((select campuses from public.home_stats()) @> array['가가시험대학교']),
  '시험 학교(region_group e2e)는 active 가입자가 있어도 캠퍼스에 나오지 않는다');

-- 누적 칸이 0 에서 매칭 여섯 개를 받았다: A↔B · A↔C · B↔C 는 +1(말풍선과 상관없다), E1↔E2(둘 다 e2e) · A↔E1(profile_b 가 e2e) ·
-- E3↔B(profile_a 가 e2e) 는 +0 — 한쪽 조건만 빠져도 4, 둘 다 빠지면 6 이 된다. 옛 정의(matches 행 수)로도 3 이다.
select is((select matches from public.home_stats()), 3::bigint,
  '매칭 수는 말풍선과 상관없이 이어진 매칭 수다(e2e 사람이 낀 매칭 제외)');

select ok(has_function_privilege('service_role', 'public.home_stats()', 'execute'),
  'service_role 은 home_stats 를 부를 수 있다');

select is((select proconfig from pg_proc where oid = 'public.home_stats()'::regprocedure),
  array['search_path=""'], 'home_stats 의 search_path 는 빈 값');

select ok(not (select prosecdef from pg_proc where oid = 'public.home_stats()'::regprocedure),
  'home_stats 는 security invoker(SUPABASE.md §5)');

-- 매칭 수는 줄지 않는 누적값이다(사용자 결정 2026-12-28). 서버가 쓰는 service_role 로 넣고 지운다.
insert into public.matches (profile_a, profile_b) values
  ('00000000-0000-0000-0000-0000000000a0', '00000000-0000-0000-0000-0000000000d0');
select is((select matches from public.home_stats()), 4::bigint,
  '새 매칭(두 사람 다 시험 학교가 아님)이 생기면 매칭 수가 1 늘어난다');

insert into public.matches (profile_a, profile_b) values
  ('00000000-0000-0000-0000-0000000000c0', '00000000-0000-0000-0000-0000000000e2');
select is((select matches from public.home_stats()), 4::bigint,
  '시험 학교 사람이 낀 새 매칭은 매칭 수를 늘리지 않는다');

-- 탈퇴 30일 뒤 계정 삭제가 profiles cascade 로 matches 를 지우는 것과 같은 일 — 행 수로 세면 2 가 된다.
delete from public.matches
 where id in ('00000000-0000-0000-0000-00000000e501', '00000000-0000-0000-0000-00000000e502');
select is((select matches from public.home_stats()), 4::bigint,
  '매칭 행이 지워져도 매칭 수는 줄지 않는다');

reset role;

-- 반환 모양이 그대로여야 서버(home/router.py) · 앱을 안 고친다.
select is(pg_get_function_result('public.home_stats()'::regprocedure),
  'TABLE(delivered_cards bigint, signups bigint, conversations_started bigint, campuses text[], matches bigint)',
  'home_stats 의 반환 칸 이름 · 순서 · 타입은 그대로다');

-- PostgREST(authenticator)는 safeupdate 를 불러 WHERE 없는 UPDATE · DELETE 를 막는다 — 서버의 POST matches 가 부르는
-- 트리거 안의 UPDATE 도 같아서, WHERE 가 빠지면 새 매칭이 전부 "UPDATE requires a WHERE clause" 로 막힌다.
-- 시험 역할(postgres)은 safeupdate 를 load 할 수 없어(supautils) 함수 본문에서 지킨다.
select ok((select prosrc ~* 'update\s+public\.home_counters\s+set[^;]*\swhere\s'
             from pg_proc where oid = 'public.count_home_match()'::regprocedure),
  'count_home_match 의 home_counters UPDATE 에는 WHERE 가 있다(PostgREST safeupdate)');

select ok((select relrowsecurity from pg_class where oid = 'public.home_counters'::regclass),
  'home_counters 는 RLS 가 켜져 있다');

select ok(not has_table_privilege('anon', 'public.home_counters', 'select')
          and not has_table_privilege('authenticated', 'public.home_counters', 'select')
          and not has_table_privilege('authenticated', 'public.home_counters', 'update'),
  'anon · authenticated 는 home_counters 를 읽거나 고치지 못한다');

select ok(not has_function_privilege('anon', 'public.home_matches_baseline()', 'execute')
          and not has_function_privilege('authenticated', 'public.home_matches_baseline()', 'execute'),
  'anon · authenticated 는 home_matches_baseline 을 부르지 못한다');

-- 2. 앱 역할은 못 부른다 --------------------------------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000a0", "role": "authenticated"}';

select throws_ok($$select * from public.home_stats()$$, '42501', null,
  'authenticated 는 home_stats 를 부르지 못한다');

set local role anon;
set local request.jwt.claims to '{"role": "anon"}';

select throws_ok($$select * from public.home_stats()$$, '42501', null,
  'anon 은 home_stats 를 부르지 못한다');

reset role;

select ok(not has_function_privilege('public', 'public.home_stats()', 'execute'),
  'PUBLIC 에도 실행 권한이 없다');

select * from finish();
rollback;

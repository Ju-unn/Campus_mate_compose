-- 포춘쿠키(12-12 설계서 §4): 문구 표 · 하루 기록 표 · 하루 첫 깨기에 하트 1개 원자 함수를 못박는다.
-- 로컬 스택에서 `supabase test db` 로 돈다. rollback 으로 흔적을 남기지 않는다.
begin;

create extension if not exists pgtap with schema extensions;

select plan(28);

-- 준비: 사람 A = ...fca1, 대학 = ...fc01
insert into public.universities (id, name, region_group)
values ('00000000-0000-0000-0000-00000000fc01', '쿠키테스트대학교', 'seoul');

insert into public.university_email_domains (domain, university_id)
values ('cookie.ac.kr', '00000000-0000-0000-0000-00000000fc01');

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000fca1', 'c-a@cookie.ac.kr');

insert into public.profiles (id, university_id) values
  ('00000000-0000-0000-0000-00000000fca1', '00000000-0000-0000-0000-00000000fc01')
on conflict (id) do nothing;

create temp table fc_before as
select coalesce((select heart_balance from public.entitlements
                  where profile_id = '00000000-0000-0000-0000-00000000fca1'), 0) as balance;

-- 1. 문구 시드 ---------------------------------------------------------------------
select is((select count(*) from public.fortune_messages), 120::bigint, '문구는 120쌍');                       -- 1
select set_eq($$select topic, count(*) from public.fortune_messages group by topic$$,
  $$values ('talk', 30::bigint), ('heart', 30::bigint), ('meet', 30::bigint), ('me', 30::bigint)$$,
  '주제마다 30쌍');                                                                                         -- 2
select is((select count(*) from public.fortune_messages where char_length(body) <= 60), 120::bigint,
  '설명은 모두 60자 이하');                                                                                 -- 3
select is((select count(*) from public.fortune_messages where active), 120::bigint, '처음엔 모두 쓰는 문구');  -- 4

-- 2. RLS · 권한 --------------------------------------------------------------------
select ok((select relrowsecurity from pg_class where oid = 'public.fortune_messages'::regclass),
  'fortune_messages RLS 켜짐');                                                                             -- 5
select ok((select relrowsecurity from pg_class where oid = 'public.fortune_openings'::regclass),
  'fortune_openings RLS 켜짐');                                                                             -- 6
select ok(not has_table_privilege('anon', 'public.fortune_messages', 'select'), 'anon 은 문구를 못 읽는다');        -- 7
select ok(not has_table_privilege('authenticated', 'public.fortune_messages', 'select'),
  'authenticated 는 문구를 못 읽는다(서버 전용)');                                                          -- 8
select ok(not has_table_privilege('anon', 'public.fortune_openings', 'select'), 'anon 은 기록을 못 읽는다');        -- 9
select ok(not has_table_privilege('authenticated', 'public.fortune_openings', 'select'),
  'authenticated 는 기록을 못 읽는다');                                                                     -- 10
select ok(not has_table_privilege('authenticated', 'public.fortune_openings', 'insert'),
  'authenticated 는 기록을 못 넣는다(하트를 앱이 만들 수 없다)');                                           -- 11

-- 3. 함수 모양 · 권한 ----------------------------------------------------------------
select ok(has_function_privilege('service_role',
  'public.open_fortune_cookie(uuid, date, smallint, text, text)', 'execute'), 'service_role 은 부를 수 있다'); -- 12
select ok(not has_function_privilege('anon',
  'public.open_fortune_cookie(uuid, date, smallint, text, text)', 'execute'), 'anon 은 못 부른다');           -- 13
select ok(not has_function_privilege('authenticated',
  'public.open_fortune_cookie(uuid, date, smallint, text, text)', 'execute'), 'authenticated 는 못 부른다');  -- 14
select is((select proconfig from pg_proc
            where oid = 'public.open_fortune_cookie(uuid, date, smallint, text, text)'::regprocedure),
  array['search_path=""'], 'search_path 는 빈 값');                                                         -- 15

-- 4. 첫 깨기 → 하트 1개 ---------------------------------------------------------------
-- 4~6 의 깨기는 서버가 쓰는 역할(service_role)로 부른다 — 좁힌 권한(select · insert)으로 실제로 도는지 본다.
set local role service_role;
select row_eq($$select * from public.open_fortune_cookie('00000000-0000-0000-0000-00000000fca1',
                  '2026-12-13', 101::smallint, '도서관', '오전 10시 10분')$$,
  row(101::smallint, '도서관'::text, '오전 10시 10분'::text, true),
  '첫 호출은 넘긴 값 그대로 · granted true');                                                               -- 16
reset role;
select is((select count(*) from public.heart_transactions
            where profile_id = '00000000-0000-0000-0000-00000000fca1' and amount = 1 and reason = 'fortune_cookie'),
  1::bigint, '원장 fortune_cookie 1줄');                                                                    -- 17
select is((select heart_balance from public.entitlements where profile_id = '00000000-0000-0000-0000-00000000fca1'),
  (select balance + 1 from fc_before), '잔액 +1');                                                          -- 18

-- 5. 같은 날 두 번째 → 첫 쪽지 그대로 · 하트 없음 ------------------------------------------
set local role service_role;
select row_eq($$select * from public.open_fortune_cookie('00000000-0000-0000-0000-00000000fca1',
                  '2026-12-13', 202::smallint, '공원', '밤 9시 50분')$$,
  row(101::smallint, '도서관'::text, '오전 10시 10분'::text, false),
  '두 번째 호출은 첫 호출 값 · granted false');                                                             -- 19
select throws_ok($$update public.fortune_openings set place = '공원'$$,
  '42501', null, 'service_role 도 기록을 고치지 못한다(읽기 · 넣기만)');                                    -- 20
reset role;
select is((select count(*) from public.heart_transactions
            where profile_id = '00000000-0000-0000-0000-00000000fca1' and reason = 'fortune_cookie'),
  1::bigint, '원장은 여전히 1줄');                                                                          -- 21
select is((select count(*) from public.fortune_openings where profile_id = '00000000-0000-0000-0000-00000000fca1'),
  1::bigint, '기록도 1줄');                                                                                 -- 22

-- 6. 다음 날 → 새 줄 · 하트 1개 --------------------------------------------------------
set local role service_role;
select row_eq($$select * from public.open_fortune_cookie('00000000-0000-0000-0000-00000000fca1',
                  '2026-12-14', 303::smallint, '공원', '밤 9시 50분')$$,
  row(303::smallint, '공원'::text, '밤 9시 50분'::text, true),
  '다음 날은 새 쪽지 · granted true');                                                                      -- 23
reset role;
select is((select count(*) from public.heart_transactions
            where profile_id = '00000000-0000-0000-0000-00000000fca1' and reason = 'fortune_cookie'),
  2::bigint, '원장 2줄');                                                                                   -- 24

-- 7. 값 검사 ---------------------------------------------------------------------------
select throws_ok($$insert into public.fortune_messages (id, topic, headline, body) values (999, 'love', '가', '나')$$,
  '23514', null, '모르는 주제는 막는다');                                                                   -- 25
select throws_ok($$insert into public.fortune_messages (id, topic, headline, body) values (998, 'talk', '가', repeat('나', 61))$$,
  '23514', null, '설명 61자는 막는다');                                                                     -- 26
select throws_ok($$select * from public.open_fortune_cookie('00000000-0000-0000-0000-00000000fca1',
                  '2026-12-15', 999::smallint, '공원', '밤 9시 50분')$$,
  '23503', null, '없는 문구 번호는 막는다');                                                                -- 27

select has_index('public', 'fortune_openings', 'fortune_openings_message_id_index',
  '문구 번호 외래키 인덱스');                                                                               -- 28

select * from finish();
rollback;

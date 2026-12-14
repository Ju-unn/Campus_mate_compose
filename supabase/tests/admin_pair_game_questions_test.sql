-- 관리자 「우리 통할까?」 질문(12-12): 넣기 · 끄기/켜기 함수와 권한을 못박는다. 마이그레이션 20261212140200_admin_pair_game_questions.
-- 표 권한(service_role 은 넣기 · active 칸만)은 pair_game_test.sql 7 · 7-1 이 본다.
-- 로컬 스택에서 `supabase test db` 로 돈다. rollback 으로 흔적을 남기지 않는다.
-- 시드(20261212140100): 주제마다 20개, date 101–120 · food 201–220 · rest 301–320 · habit 401–420 · love 501–520, 모두 켜짐.
begin;

create extension if not exists pgtap with schema extensions;

select plan(35);

-- 준비: AD = ...fe01(관리자) · NA = ...fe02(관리자 아님)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000fe01', 'pair-operator@example.com'),
  ('00000000-0000-0000-0000-00000000fe02', 'pair-someone@example.com');

insert into public.admin_users (user_id) values ('00000000-0000-0000-0000-00000000fe01');

-- 1. 함수 모양 · 권한 ----------------------------------------------------------------
select ok(
  has_function_privilege('service_role', 'public.admin_create_pair_game_question(uuid,text,text,text,inet)', 'execute')
  and has_function_privilege('service_role', 'public.admin_set_pair_game_question_active(uuid,smallint,boolean,inet)', 'execute'),
  'service_role 은 두 함수를 부를 수 있다');                                                                  -- 1
select ok(
  not has_function_privilege('anon', 'public.admin_create_pair_game_question(uuid,text,text,text,inet)', 'execute')
  and not has_function_privilege('anon', 'public.admin_set_pair_game_question_active(uuid,smallint,boolean,inet)', 'execute')
  and not has_function_privilege('authenticated', 'public.admin_create_pair_game_question(uuid,text,text,text,inet)', 'execute')
  and not has_function_privilege('authenticated', 'public.admin_set_pair_game_question_active(uuid,smallint,boolean,inet)', 'execute'),
  'anon · authenticated 는 두 함수를 부를 수 없다');                                                          -- 2
select is(
  (select count(*) from pg_proc
    where pronamespace = 'public'::regnamespace
      and proname in ('admin_create_pair_game_question', 'admin_set_pair_game_question_active')
      and not prosecdef
      and proconfig = array['search_path=""']),
  2::bigint, '두 함수는 security invoker 이고 search_path 가 빈 값이다');                                     -- 3
-- 동시성: 두 관리자가 같은 번호를 고르거나 같은 주제를 동시에 꺼 바닥 아래로 내려가지 않게 주제 단위로 줄 세운다.
select is(
  (select count(*) from pg_proc
    where pronamespace = 'public'::regnamespace
      and proname in ('admin_create_pair_game_question', 'admin_set_pair_game_question_active')
      and prosrc like '%pg_advisory_xact_lock%'),
  2::bigint, '두 함수 모두 advisory lock 으로 관리자 쓰기를 줄 세운다');                                      -- 4

-- 2. 관리자 아님 · 직접 부르기 ----------------------------------------------------------
select throws_ok(
  $$select public.admin_create_pair_game_question('00000000-0000-0000-0000-00000000fe02', 'date', '가', '나', null)$$,
  '42501', 'not admin', '관리자가 아니면 질문을 넣을 수 없다');                                               -- 5
select throws_ok(
  $$select public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe02', 101::smallint, false, null)$$,
  '42501', 'not admin', '관리자가 아니면 질문을 끌 수 없다');                                                 -- 6

set local role authenticated;
select throws_ok(
  $$select public.admin_create_pair_game_question('00000000-0000-0000-0000-00000000fe01', 'date', '가', '나', null)$$,
  '42501', null, 'authenticated 는 관리자 id 를 넣어도 직접 부를 수 없다');                                  -- 7
set local role anon;
select throws_ok(
  $$select public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 101::smallint, false, null)$$,
  '42501', null, 'anon 은 직접 부를 수 없다');                                                                -- 8
reset role;

-- 3. 넣기 — 서버가 쓰는 역할(service_role)로 불러 좁힌 권한으로 실제로 도는지 본다 ---------------------
-- 120 을 꺼 둔다: 꺼진 번호도 다시 쓰지 않는다(지난 게임이 번호로 이어져 있다).
update public.pair_game_questions set active = false where id = 120;

set local role service_role;
select is(
  public.admin_create_pair_game_question('00000000-0000-0000-0000-00000000fe01', 'date', '산책', '영화', '203.0.113.7'),
  '{"id": 121, "topic": "date", "option_a": "산책", "option_b": "영화", "active": true}'::jsonb,
  '데이트 주제의 다음 번호는 121(꺼진 120 도 건너뛴다), 넣은 줄을 돌려준다');                                 -- 9
reset role;

select results_eq(
  $$select id, topic, option_a, option_b, active from public.pair_game_questions where id = 121$$,
  $$values (121::smallint, 'date'::text, '산책'::text, '영화'::text, true)$$,
  '넣은 질문은 켜진 채로 들어간다');                                                                          -- 10
select results_eq(
  $$select admin_user_id, target_type, before is null, after, reason is null, host(ip)
      from public.admin_actions where action = 'pair_game_question_create' and target_id = '121'$$,
  $$values ('00000000-0000-0000-0000-00000000fe01'::uuid, 'pair_game_question'::text, true,
            '{"topic": "date", "option_a": "산책", "option_b": "영화"}'::jsonb, true, '203.0.113.7'::text)$$,
  '넣기는 admin_actions 에 pair_game_question_create 로 남는다');                                             -- 11

-- 빈 주제의 첫 질문은 01 번 — 사랑 주제를 비운다(로컬에 손으로 해 본 답 줄이 있어도 지울 수 있게 답부터, rollback 으로 돌아온다).
delete from public.pair_game_answers where question_id between 501 and 599;
delete from public.pair_game_questions where topic = 'love';

set local role service_role;
select is(
  public.admin_create_pair_game_question('00000000-0000-0000-0000-00000000fe01', 'love', '먼저 연락', '기다리기', null) ->> 'id',
  '501', '빈 주제의 첫 번호는 501');                                                                          -- 12

-- 값 검사(글 다듬기 · A ≠ B 는 서버가 한다 — DB 는 주제와 길이만 막는다)
select throws_ok(
  $$select public.admin_create_pair_game_question('00000000-0000-0000-0000-00000000fe01', 'sports', '가', '나', null)$$,
  '22023', null, '모르는 주제는 막는다');                                                                     -- 13
select throws_ok(
  $$select public.admin_create_pair_game_question('00000000-0000-0000-0000-00000000fe01', 'date', repeat('가', 21), '나', null)$$,
  '23514', null, 'A 21자는 막는다');                                                                          -- 14
reset role;

select is((select count(*) from public.admin_actions where action = 'pair_game_question_create'), 2::bigint,
  '넣기 두 번 = 기록 두 줄(막힌 넣기는 기록이 없다)');                                                        -- 15

-- 4. 주제 꽉 참 — 데이트(101–199)를 199 까지 채운다 ------------------------------------------
insert into public.pair_game_questions (id, topic, option_a, option_b)
select g, 'date', '가', '나' from generate_series(122, 199) g;

set local role service_role;
select throws_ok(
  $$select public.admin_create_pair_game_question('00000000-0000-0000-0000-00000000fe01', 'date', '가', '나', null)$$,
  'CM409', 'topic full', '주제 칸 99개가 차면 더 넣지 못한다');                                               -- 16
reset role;
select is((select count(*) from public.pair_game_questions where topic = 'date'), 99::bigint,
  '데이트 질문은 99개 그대로(다른 주제 칸으로 넘치지 않는다)');                                               -- 17

-- 5. 끄기 · 켜기 -----------------------------------------------------------------------
set local role service_role;
select is(
  public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 101::smallint, false, '203.0.113.7'),
  '{"id": 101, "topic": "date", "option_a": "첫 데이트 밥", "option_b": "카페", "active": false}'::jsonb,
  '끄기는 그 질문의 새 상태를 돌려준다');                                                                     -- 18
reset role;
select is((select active from public.pair_game_questions where id = 101), false, '101 이 꺼졌다');                -- 19
select results_eq(
  $$select action, before, after, host(ip) from public.admin_actions
     where target_type = 'pair_game_question' and target_id = '101'$$,
  $$values ('pair_game_question_deactivate'::text, '{"active": true}'::jsonb, '{"active": false}'::jsonb, '203.0.113.7'::text)$$,
  '끄기는 pair_game_question_deactivate 로 앞뒤 상태가 남는다');                                              -- 20

set local role service_role;
select is(
  public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 101::smallint, false, null),
  '{"id": 101, "topic": "date", "option_a": "첫 데이트 밥", "option_b": "카페", "active": false}'::jsonb,
  '이미 꺼진 것을 또 끄면 그대로 돌려준다');                                                                  -- 21
select is(
  public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 101::smallint, true, null),
  '{"id": 101, "topic": "date", "option_a": "첫 데이트 밥", "option_b": "카페", "active": true}'::jsonb,
  '켜기');                                                                                                    -- 22
select is(
  public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 101::smallint, true, null),
  '{"id": 101, "topic": "date", "option_a": "첫 데이트 밥", "option_b": "카페", "active": true}'::jsonb,
  '이미 켜진 것을 또 켜면 그대로 돌려준다');                                                                  -- 23
select throws_ok(
  $$select public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 999::smallint, false, null)$$,
  'CM404', 'not found', '없는 번호는 404');                                                                   -- 24
reset role;

select results_eq(
  $$select action, before, after from public.admin_actions
     where target_type = 'pair_game_question' and target_id = '101' order by action$$,
  $$values ('pair_game_question_activate'::text, '{"active": false}'::jsonb, '{"active": true}'::jsonb),
           ('pair_game_question_deactivate'::text, '{"active": true}'::jsonb, '{"active": false}'::jsonb)$$,
  '기록은 실제로 바뀐 두 번뿐(같은 상태 다시 보내기는 기록 없음)');                                           -- 25

-- 6. 바닥 5 — 음식 주제의 켜진 질문을 201–206(6개)만 남긴다. 다른 주제는 켜진 질문이 많다(바닥은 주제마다 센다) ---------
update public.pair_game_questions set active = (id between 201 and 206) where topic = 'food';

set local role service_role;
select is(
  public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 201::smallint, false, null),
  '{"id": 201, "topic": "food", "option_a": "짜장면", "option_b": "짬뽕", "active": false}'::jsonb,
  '켜진 6개에서 하나 끄기는 된다');                                                                           -- 26
select throws_ok(
  $$select public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 202::smallint, false, null)$$,
  'CM409', 'too few active', '켜진 5개에서 하나 더 끄면 막는다(다른 주제에 켜진 질문이 많아도)');             -- 27
select is(
  public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 220::smallint, false, null),
  '{"id": 220, "topic": "food", "option_a": "배달", "option_b": "포장", "active": false}'::jsonb,
  '이미 꺼진 것을 다시 끄는 건 바닥에서도 그대로 된다');                                                       -- 28
select is(
  public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 201::smallint, true, null),
  '{"id": 201, "topic": "food", "option_a": "짜장면", "option_b": "짬뽕", "active": true}'::jsonb,
  '바닥에서도 켜기는 된다');                                                                                  -- 29
reset role;

select is((select count(*) from public.pair_game_questions where topic = 'food' and active), 6::bigint,
  '음식 주제 켜진 질문 6개(201 끔 · 다시 켬)');                                                               -- 30
select ok((select active from public.pair_game_questions where id = 202), '막힌 끄기는 202 를 바꾸지 않았다');     -- 31

-- 7. 기록을 못 남기면 바꾸기도 없다(한 트랜잭션) — admin_actions 가 질문 기록을 받지 않게 잠깐 막는다(rollback 으로 사라진다) ---
alter table public.admin_actions
  add constraint pgtap_no_pair_game_question_log check (action not like 'pair_game_question%') not valid;

set local role service_role;
select throws_ok(
  $$select public.admin_create_pair_game_question('00000000-0000-0000-0000-00000000fe01', 'habit', '가', '나', null)$$,
  '23514', null, '기록이 실패하면 넣기도 실패한다');                                                          -- 32
select throws_ok(
  $$select public.admin_set_pair_game_question_active('00000000-0000-0000-0000-00000000fe01', 401::smallint, false, null)$$,
  '23514', null, '기록이 실패하면 끄기도 실패한다');                                                          -- 33
reset role;

select is((select count(*) from public.pair_game_questions where topic = 'habit'), 20::bigint,
  '기록이 실패한 넣기는 질문을 남기지 않았다');                                                               -- 34
select ok((select active from public.pair_game_questions where id = 401), '기록이 실패한 끄기는 401 을 바꾸지 않았다'); -- 35

select * from finish();
rollback;

-- 관리자 「포춘쿠키 쪽지」(12-12): 넣기 · 끄기/켜기 함수와 권한을 못박는다. 마이그레이션 20261212130200_admin_fortune_messages.
-- 로컬 스택에서 `supabase test db` 로 돈다. rollback 으로 흔적을 남기지 않는다.
begin;

create extension if not exists pgtap with schema extensions;

select plan(37);

-- 준비: AD = ...fd01(관리자) · NA = ...fd02(관리자 아님)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000fd01', 'fortune-operator@example.com'),
  ('00000000-0000-0000-0000-00000000fd02', 'fortune-someone@example.com');

insert into public.admin_users (user_id) values ('00000000-0000-0000-0000-00000000fd01');

-- 1. 함수 모양 · 권한 ----------------------------------------------------------------
select ok(
  has_function_privilege('service_role', 'public.admin_create_fortune_message(uuid,text,text,text,inet)', 'execute')
  and has_function_privilege('service_role', 'public.admin_set_fortune_message_active(uuid,smallint,boolean,inet)', 'execute'),
  'service_role 은 두 함수를 부를 수 있다');                                                                  -- 1
select ok(
  not has_function_privilege('anon', 'public.admin_create_fortune_message(uuid,text,text,text,inet)', 'execute')
  and not has_function_privilege('anon', 'public.admin_set_fortune_message_active(uuid,smallint,boolean,inet)', 'execute')
  and not has_function_privilege('authenticated', 'public.admin_create_fortune_message(uuid,text,text,text,inet)', 'execute')
  and not has_function_privilege('authenticated', 'public.admin_set_fortune_message_active(uuid,smallint,boolean,inet)', 'execute'),
  'anon · authenticated 는 두 함수를 부를 수 없다');                                                          -- 2
select is(
  (select count(*) from pg_proc
    where pronamespace = 'public'::regnamespace
      and proname in ('admin_create_fortune_message', 'admin_set_fortune_message_active')
      and not prosecdef
      and proconfig = array['search_path=""']),
  2::bigint, '두 함수는 security invoker 이고 search_path 가 빈 값이다');                                     -- 3
select ok(has_table_privilege('service_role', 'public.fortune_messages', 'insert'), 'service_role 은 쪽지를 넣을 수 있다'); -- 4
select ok(has_column_privilege('service_role', 'public.fortune_messages', 'active', 'update'),
  'service_role 은 active 칸을 바꿀 수 있다');                                                                -- 5
select ok(
  not has_table_privilege('service_role', 'public.fortune_messages', 'update')
  and not has_table_privilege('service_role', 'public.fortune_messages', 'delete')
  and not has_column_privilege('service_role', 'public.fortune_messages', 'headline', 'update')
  and not has_column_privilege('service_role', 'public.fortune_messages', 'body', 'update')
  and not has_column_privilege('service_role', 'public.fortune_messages', 'topic', 'update')
  and not has_column_privilege('service_role', 'public.fortune_messages', 'id', 'update'),
  'service_role 은 글 · 주제 · 번호를 고치거나 지우지 못한다');                                                -- 6

-- 2. 관리자 아님 · 직접 부르기 ----------------------------------------------------------
select throws_ok(
  $$select public.admin_create_fortune_message('00000000-0000-0000-0000-00000000fd02', 'talk', '가', '나', null)$$,
  '42501', 'not admin', '관리자가 아니면 쪽지를 넣을 수 없다');                                               -- 7
select throws_ok(
  $$select public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd02', 101::smallint, false, null)$$,
  '42501', 'not admin', '관리자가 아니면 쪽지를 끌 수 없다');                                                 -- 8

set local role authenticated;
select throws_ok(
  $$select public.admin_create_fortune_message('00000000-0000-0000-0000-00000000fd01', 'talk', '가', '나', null)$$,
  '42501', null, 'authenticated 는 관리자 id 를 넣어도 직접 부를 수 없다');                                  -- 9
set local role anon;
select throws_ok(
  $$select public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 101::smallint, false, null)$$,
  '42501', null, 'anon 은 직접 부를 수 없다');                                                                -- 10
reset role;

-- 3. 넣기 — 서버가 쓰는 역할(service_role)로 불러 좁힌 권한으로 실제로 도는지 본다 ---------------------
set local role service_role;
select is(
  public.admin_create_fortune_message('00000000-0000-0000-0000-00000000fd01', 'talk', '새 한마디', '새 설명', '203.0.113.7'),
  '{"id": 131}'::jsonb, '대화 주제의 다음 번호는 131');                                                       -- 11
select is(
  public.admin_create_fortune_message('00000000-0000-0000-0000-00000000fd01', 'me', '나의 한마디', '나의 설명', null),
  '{"id": 431}'::jsonb, '나 주제의 다음 번호는 431');                                                         -- 12
select throws_ok($$update public.fortune_messages set headline = '바꿈' where id = 101$$,
  '42501', null, 'service_role 도 한마디를 고치지 못한다');                                                   -- 13
reset role;

select results_eq(
  $$select id, topic, headline, body, active from public.fortune_messages where id in (131, 431) order by id$$,
  $$values (131::smallint, 'talk'::text, '새 한마디'::text, '새 설명'::text, true),
           (431::smallint, 'me'::text, '나의 한마디'::text, '나의 설명'::text, true)$$,
  '넣은 쪽지는 켜진 채로 들어간다');                                                                          -- 14
select results_eq(
  $$select admin_user_id, target_type, before is null, after, reason is null, host(ip)
      from public.admin_actions where action = 'fortune_message_create' and target_id = '131'$$,
  $$values ('00000000-0000-0000-0000-00000000fd01'::uuid, 'fortune_message'::text, true,
            '{"topic": "talk", "headline": "새 한마디", "body": "새 설명"}'::jsonb, true, '203.0.113.7'::text)$$,
  '넣기는 admin_actions 에 fortune_message_create 로 남는다');                                                -- 15
select is((select count(*) from public.admin_actions where action = 'fortune_message_create'), 2::bigint,
  '넣기 두 번 = 기록 두 줄');                                                                                 -- 16

-- 4. 값 검사 ---------------------------------------------------------------------------
select throws_ok(
  $$select public.admin_create_fortune_message('00000000-0000-0000-0000-00000000fd01', 'love', '가', '나', null)$$,
  '22023', null, '모르는 주제는 막는다');                                                                     -- 17
select throws_ok(
  $$select public.admin_create_fortune_message('00000000-0000-0000-0000-00000000fd01', 'talk', repeat('가', 41), '나', null)$$,
  '23514', null, '한마디 41자는 막는다');                                                                     -- 18
select throws_ok(
  $$select public.admin_create_fortune_message('00000000-0000-0000-0000-00000000fd01', 'talk', '가', repeat('나', 61), null)$$,
  '23514', null, '설명 61자는 막는다');                                                                       -- 19

-- 5. 주제 꽉 참 — 마음(201–299)을 299 까지 채운다 ------------------------------------------
insert into public.fortune_messages (id, topic, headline, body)
select g, 'heart', '가', '나' from generate_series(231, 299) g;

set local role service_role;
select throws_ok(
  $$select public.admin_create_fortune_message('00000000-0000-0000-0000-00000000fd01', 'heart', '가', '나', null)$$,
  'CM409', 'topic full', '주제 칸 99개가 차면 더 넣지 못한다');                                               -- 20
reset role;
select is((select count(*) from public.fortune_messages where topic = 'heart'), 99::bigint,
  '마음 쪽지는 99개 그대로(다른 주제 칸으로 넘치지 않는다)');                                                 -- 21

-- 6. 끄기 · 켜기 -----------------------------------------------------------------------
set local role service_role;
select is(
  public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 101::smallint, false, '203.0.113.7'),
  '{"id": 101, "active": false}'::jsonb, '끄기는 번호와 새 상태를 돌려준다');                                 -- 22
reset role;
select is((select active from public.fortune_messages where id = 101), false, '101 이 꺼졌다');                -- 23
select results_eq(
  $$select action, before, after, host(ip) from public.admin_actions
     where target_type = 'fortune_message' and target_id = '101'$$,
  $$values ('fortune_message_disable'::text, '{"active": true}'::jsonb, '{"active": false}'::jsonb, '203.0.113.7'::text)$$,
  '끄기는 fortune_message_disable 로 앞뒤 상태가 남는다');                                                    -- 24

set local role service_role;
select is(
  public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 101::smallint, false, null),
  '{"id": 101, "active": false}'::jsonb, '이미 꺼진 것을 또 끄면 그대로 돌려준다');                           -- 25
select is(
  public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 101::smallint, true, null),
  '{"id": 101, "active": true}'::jsonb, '켜기');                                                              -- 26
select is(
  public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 101::smallint, true, null),
  '{"id": 101, "active": true}'::jsonb, '이미 켜진 것을 또 켜면 그대로 돌려준다');                            -- 27
select throws_ok(
  $$select public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 499::smallint, false, null)$$,
  'CM404', 'not found', '없는 번호는 404');                                                                   -- 28
reset role;

select results_eq(
  $$select action, before, after from public.admin_actions
     where target_type = 'fortune_message' and target_id = '101' order by action$$,
  $$values ('fortune_message_disable'::text, '{"active": true}'::jsonb, '{"active": false}'::jsonb),
           ('fortune_message_enable'::text, '{"active": false}'::jsonb, '{"active": true}'::jsonb)$$,
  '기록은 실제로 바뀐 두 번뿐(같은 상태 다시 보내기는 기록 없음)');                                           -- 29
select is((select active from public.fortune_messages where id = 101), true, '101 이 다시 켜졌다');             -- 30

-- 7. 바닥 30 — 켜진 쪽지를 대화 101–131(31개)만 남긴다 ---------------------------------------
update public.fortune_messages set active = (id between 101 and 131);
select is((select count(*) from public.fortune_messages where active), 31::bigint, '켜진 쪽지 31개로 맞췄다'); -- 31

set local role service_role;
select is(
  public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 101::smallint, false, null),
  '{"id": 101, "active": false}'::jsonb, '31개에서 하나 끄기는 된다');                                        -- 32
select throws_ok(
  $$select public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 102::smallint, false, null)$$,
  'CM409', 'too few active', '30개에서 하나 더 끄면 막는다');                                                 -- 33
select is(
  public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 202::smallint, false, null),
  '{"id": 202, "active": false}'::jsonb, '이미 꺼진 것을 다시 끄는 건 바닥에서도 그대로 된다');               -- 34
select is(
  public.admin_set_fortune_message_active('00000000-0000-0000-0000-00000000fd01', 201::smallint, true, null),
  '{"id": 201, "active": true}'::jsonb, '바닥에서도 켜기는 된다');                                            -- 35
reset role;

select is((select count(*) from public.fortune_messages where active), 31::bigint, '켜진 쪽지 31개(101 끔 · 201 켬)'); -- 36
select ok((select active from public.fortune_messages where id = 102), '막힌 끄기는 102 를 바꾸지 않았다');     -- 37

select * from finish();
rollback;

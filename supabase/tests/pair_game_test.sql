-- 우리 통할까?(12-12 설계서 2026-12-12-pair-game-design.md §3 · §4) 검증.
-- 마이그레이션 20261212140000_add_heart_reason_pair_game · 20261212140100_create_pair_game
-- (질문 넣기 · active 칸 권한은 20261212140200_admin_pair_game_questions — 함수는 admin_pair_game_questions_test.sql).
-- 로컬 스택에서 `supabase test db` 로 돌린다. 트랜잭션 안에서만 돌고 rollback 으로 흔적을 남기지 않는다.
--
-- 시각은 지난 주(2026-11-02 월 ~ 11-08 일, 한국 시간)로 고정한다. 함수 안 grant_hearts 의 원장 시각은 now()(시험을 돈 날)라
-- 그 주 하트 횟수에 섞이지 않는다 — 하트 한도는 그 주 시각으로 미리 넣은 원장 줄로만 확인한다(9).
begin;

create extension if not exists pgtap with schema extensions;

select plan(59);

-- 준비 (postgres) -------------------------------------------------------------
-- A = ...a001 이 가장 작아 matches(profile_a < profile_b) 다섯 방 모두 A 가 앞이다.
-- m1 A↔B · m2 A↔C · m3 A↔D · m4 A↔E · m5 A↔F
insert into public.universities (id, name, region_group)
values ('00000000-0000-0000-0000-000000000001', '테스트대학교', 'seoul');

insert into public.university_email_domains (domain, university_id)
values ('test.ac.kr', '00000000-0000-0000-0000-000000000001');

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000a001', 'pg-a@test.ac.kr'),
  ('00000000-0000-0000-0000-00000000a002', 'pg-b@test.ac.kr'),
  ('00000000-0000-0000-0000-00000000a003', 'pg-c@test.ac.kr'),
  ('00000000-0000-0000-0000-00000000a004', 'pg-d@test.ac.kr'),
  ('00000000-0000-0000-0000-00000000a005', 'pg-e@test.ac.kr'),
  ('00000000-0000-0000-0000-00000000a006', 'pg-f@test.ac.kr');

insert into public.profiles (id, university_id)
select id, '00000000-0000-0000-0000-000000000001' from auth.users where email like 'pg-_@test.ac.kr'
on conflict (id) do nothing;

insert into public.matches (id, profile_a, profile_b)
select ('00000000-0000-0000-0000-00000000b00' || n)::uuid,
       '00000000-0000-0000-0000-00000000a001',
       ('00000000-0000-0000-0000-00000000a00' || (n + 1))::uuid
  from generate_series(1, 5) n;
-- m6 B↔C: 게임이 없는 방(참여자 아닌 사람의 시작을 막는지 본다, 10).
insert into public.matches (id, profile_a, profile_b)
values ('00000000-0000-0000-0000-00000000b006', '00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-00000000a003');

insert into public.match_participants (match_id, profile_id)
select m.id, p.id
  from public.matches m
  cross join lateral (values (m.profile_a), (m.profile_b)) as p(id)
 where m.id::text like '00000000-0000-0000-0000-00000000b00_';

-- 1. 표 모양 · 권한 ------------------------------------------------------------
select has_table('public', 'pair_game_questions', '질문 표가 있다');                                       -- 1
select has_table('public', 'pair_games', '게임 표가 있다');                                                 -- 2
select has_table('public', 'pair_game_answers', '답 표가 있다');                                            -- 3
select is((select count(*) from pg_class
            where oid in ('public.pair_game_questions'::regclass, 'public.pair_games'::regclass,
                          'public.pair_game_answers'::regclass)
              and relrowsecurity),
  3::bigint, '세 표 모두 RLS 켜짐');                                                                       -- 4
select is_empty($$select policyname from pg_policies
                   where schemaname = 'public' and tablename in ('pair_game_questions', 'pair_games', 'pair_game_answers')$$,
  '정책 없음 = 앱은 읽지도 쓰지도 못한다');                                                                 -- 5
-- 답은 서버만 읽는다: 앱 역할은 세 표 어디에도 권한이 없다(PUBLIC 에 준 권한도 여기서 잡힌다).
select is_empty($$select r, t, p
                   from unnest(array['anon', 'authenticated']) r
                  cross join unnest(array['pair_game_questions', 'pair_games', 'pair_game_answers']) t
                  cross join unnest(array['select', 'insert', 'update', 'delete']) p
                  where has_table_privilege(r, 'public.' || t, p)$$,
  'anon · authenticated 는 세 표 권한이 없다');                                                             -- 6
select table_privs_are('public', 'pair_game_questions', 'service_role', array['SELECT', 'INSERT'],
  'service_role 은 질문을 읽기 · 넣기(관리자 질문 넣기)만 한다 — 고치기는 아래 칸 단위, 지우기 없음');     -- 7
-- 칸 단위 권한은 table_privs_are 가 못 본다(표 단위만 본다) — 고칠 수 있는 칸을 직접 센다. 7 · 7-1 의 넣기 · active 는 20261212140200.
select results_eq($$select attname::text collate "C" from pg_attribute
                     where attrelid = 'public.pair_game_questions'::regclass and attnum > 0 and not attisdropped
                       and has_column_privilege('service_role', attrelid, attnum, 'UPDATE')$$,
  $$values ('active'::text collate "C")$$,
  'service_role 은 질문의 active 칸만 고친다(끄기 · 켜기 — 글 고치기 없음, 12-12 사용자 결정)');            -- 7-1
select table_privs_are('public', 'pair_games', 'service_role', array['SELECT', 'INSERT', 'UPDATE'],
  'service_role 은 게임을 읽기 · 넣기 · 고치기(finished_at · reminded_at)만 한다');                         -- 8
select table_privs_are('public', 'pair_game_answers', 'service_role', array['SELECT', 'INSERT'],
  'service_role 은 답을 읽기 · 넣기만 한다(답은 고치지 않는다)');                                           -- 9
select is_empty($$select tablename from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename like 'pair_game%'$$,
  '세 표는 Realtime 발행에 없다(답이 실시간으로 나가지 않는다)');                                           -- 10
select has_index('public', 'pair_games', 'pair_games_started_by_index', '외래키 started_by 인덱스(주간 시작 횟수도 탄다)'); -- 11
select has_index('public', 'pair_game_answers', 'pair_game_answers_profile_id_index', '외래키 profile_id 인덱스');  -- 12
select has_index('public', 'pair_game_answers', 'pair_game_answers_question_id_index', '외래키 question_id 인덱스'); -- 13
-- 탈퇴 · 계정 정리가 profiles 를 지울 때 게임 · 답이 막지 않는다.
select is_empty($$select conname from pg_constraint
                   where contype = 'f' and confrelid = 'public.profiles'::regclass and confdeltype <> 'c'
                     and conrelid in ('public.pair_games'::regclass, 'public.pair_game_answers'::regclass)$$,
  'profiles 를 가리키는 외래키는 모두 on delete cascade');                                                  -- 14
select col_is_pk('public', 'pair_game_answers', array['game_id', 'profile_id', 'question_id'],
  '답 PK = (게임, 사람, 질문) — 한 사람이 한 게임에 두 번 답하지 못한다');                                  -- 15

-- 2. 질문 시드 -------------------------------------------------------------------
select is((select count(*) from public.pair_game_questions), 100::bigint, '질문 100개');                    -- 16
select results_eq($$select topic, count(*) from public.pair_game_questions group by topic order by topic$$,
  $$values ('date'::text, 20::bigint), ('food', 20), ('habit', 20), ('love', 20), ('rest', 20)$$,
  '주제마다 20개');                                                                                         -- 17
select is_empty($$select id from public.pair_game_questions
                   where id / 100 <> case topic when 'date' then 1 when 'food' then 2 when 'rest' then 3
                                                when 'habit' then 4 else 5 end
                      or id % 100 not between 1 and 20$$,
  '번호 = 주제 번호 × 100 + 1~20');                                                                          -- 18
-- 설계서 부록 마지막 문단: B 가 짧은 줄은 B 도 혼자 읽히게(결과 카드에 B 만 나올 수 있다).
select results_eq($$select id, option_a, option_b from public.pair_game_questions where id in (101, 203) order by id$$,
  $$values (101::smallint, '첫 데이트 밥'::text, '카페'::text), (203::smallint, '민트초코 좋다', '민트초코 싫다')$$,
  '「A vs B」 를 둘로 나누고, 「좋다 vs 싫다」 줄은 B 에도 주어를 붙인다');                                  -- 19
select throws_ok($$insert into public.pair_game_questions (id, topic, option_a, option_b)
                   values (199, 'date', repeat('가', 21), '나')$$,
  '23514', null, '보기는 20자까지');                                                                         -- 20

-- 3. messages kind ----------------------------------------------------------------
select lives_ok($$insert into public.messages (match_id, sender_id, kind, body)
                  values ('00000000-0000-0000-0000-00000000b004', '00000000-0000-0000-0000-00000000a001',
                          'pair_game', '우리 통할까? 게임을 시작했어요')$$,
  'kind pair_game(시작 줄)이 들어간다');                                                                     -- 21
select lives_ok($$insert into public.messages (match_id, sender_id, kind, body)
                  values ('00000000-0000-0000-0000-00000000b004', '00000000-0000-0000-0000-00000000a001',
                          'pair_game_result', '우리 통할까? 결과가 나왔어요')$$,
  'kind pair_game_result(결과 줄)가 들어간다');                                                              -- 22
select throws_ok($$insert into public.messages (match_id, sender_id, kind, body)
                   values ('00000000-0000-0000-0000-00000000b004', '00000000-0000-0000-0000-00000000a001',
                           'foo', '모르는 줄')$$,
  '23514', null, '모르는 kind 는 여전히 막는다');                                                            -- 23

-- 4. 함수 모양 · 권한 ----------------------------------------------------------------
select has_function('public', 'start_pair_game',
  array['uuid', 'uuid', 'smallint[]', 'text[]', 'timestamp with time zone'],
  'start_pair_game(방, 사람, 질문 5, 답 5, 시각) — 서버 chat/repository.py 와 같은 인자');                   -- 24
select has_function('public', 'finish_pair_game',
  array['uuid', 'uuid', 'text[]', 'timestamp with time zone'],
  'finish_pair_game(게임, 사람, 답 5, 시각)');                                                               -- 25
select ok(has_function_privilege('service_role', 'public.start_pair_game(uuid, uuid, smallint[], text[], timestamptz)', 'execute')
      and has_function_privilege('service_role', 'public.finish_pair_game(uuid, uuid, text[], timestamptz)', 'execute'),
  'service_role 은 두 함수를 부를 수 있다');                                                                 -- 26
select is_empty($$select r, f
                   from unnest(array['anon', 'authenticated']) r
                  cross join unnest(array['public.start_pair_game(uuid, uuid, smallint[], text[], timestamptz)',
                                          'public.finish_pair_game(uuid, uuid, text[], timestamptz)']) f
                  where has_function_privilege(r, f, 'execute')$$,
  'anon · authenticated 는 두 함수를 못 부른다');                                                            -- 27
select results_eq($$select proname::text, proconfig::text, prosecdef from pg_proc
                    where pronamespace = 'public'::regnamespace and proname in ('finish_pair_game', 'start_pair_game')
                    order by proname$$,
  $$values ('finish_pair_game'::text collate "C", array['search_path=""']::text collate "C", false),
           ('start_pair_game', array['search_path=""']::text, false)$$,
  '두 함수 모두 search_path 빈 값 · security invoker');                                                      -- 28

-- 5. 시작 ---------------------------------------------------------------------------
-- 함수는 모두 서버가 쓰는 역할(service_role)로 부른다 — 좁힌 표 권한으로 실제로 도는지 본다.
-- A 가 m1 에서 수요일 낮 12시(한국 시간)에 시작한다. 돌려받은 id 는 pair_test.g1 에 둔다.
set local role service_role;
select isnt(set_config('pair_test.g1',
              public.start_pair_game('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-00000000a001',
                                     array[101, 201, 301, 401, 501]::smallint[], array['a', 'a', 'a', 'b', 'b'],
                                     '2026-11-04 12:00+09')::text, true),
  null, 'A 가 m1 에서 시작하면 id 를 돌려준다');                                                            -- 29
select throws_ok($$select public.start_pair_game('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-00000000a002',
                     array[102, 202, 302, 402, 502]::smallint[], array['a', 'a', 'a', 'a', 'a'], '2026-11-04 12:00:01+09')$$,
  '23505', null, '같은 방 두 번째 시작(거의 동시에 누른 B)은 23505 — 한 방 한 판');                          -- 30
reset role;
select is(current_setting('pair_test.g1')::uuid,
  (select id from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b001'),
  '돌려준 값은 m1 게임 id');                                                                                -- 31
select results_eq($$select started_by, question_ids, created_at, expires_at, finished_at from public.pair_games
                    where match_id = '00000000-0000-0000-0000-00000000b001'$$,
  $$values ('00000000-0000-0000-0000-00000000a001'::uuid, array[101, 201, 301, 401, 501]::smallint[],
            '2026-11-04 12:00+09'::timestamptz, '2026-11-07 12:00+09'::timestamptz, null::timestamptz)$$,
  '게임 한 줄 — 시작한 사람 · 질문 5개 · 시작 시각 · 3일 뒤 만료 · 아직 안 끝남');                          -- 32
select results_eq($$select profile_id, question_id::int, choice from public.pair_game_answers
                    where game_id = current_setting('pair_test.g1')::uuid order by question_id$$,
  $$values ('00000000-0000-0000-0000-00000000a001'::uuid, 101, 'a'::text),
           ('00000000-0000-0000-0000-00000000a001', 201, 'a'), ('00000000-0000-0000-0000-00000000a001', 301, 'a'),
           ('00000000-0000-0000-0000-00000000a001', 401, 'b'), ('00000000-0000-0000-0000-00000000a001', 501, 'b')$$,
  'A 의 답 5줄');                                                                                           -- 33
select results_eq($$select sender_id, kind, body from public.messages
                    where match_id = '00000000-0000-0000-0000-00000000b001'$$,
  $$values ('00000000-0000-0000-0000-00000000a001'::uuid, 'pair_game'::text, '우리 통할까? 게임을 시작했어요'::text)$$,
  '시작 줄 하나(보낸이 = 시작한 사람, 옛 앱도 읽는 글자)');                                                 -- 34

-- 6. 시작은 한 사람 한 주 3번 ------------------------------------------------------------
set local role service_role;
select lives_ok($$select public.start_pair_game('00000000-0000-0000-0000-00000000b002', '00000000-0000-0000-0000-00000000a001',
                    array[102, 202, 302, 402, 502]::smallint[], array['a', 'a', 'a', 'a', 'a'], '2026-11-04 13:00+09')$$,
  'A 의 이번 주 두 번째 시작(m2)');                                                                          -- 35
select lives_ok($$select public.start_pair_game('00000000-0000-0000-0000-00000000b003', '00000000-0000-0000-0000-00000000a001',
                    array[103, 203, 303, 403, 503]::smallint[], array['a', 'b', 'a', 'b', 'a'], '2026-11-04 14:00+09')$$,
  'A 의 이번 주 세 번째 시작(m3)');                                                                          -- 36
select throws_ok($$select public.start_pair_game('00000000-0000-0000-0000-00000000b004', '00000000-0000-0000-0000-00000000a001',
                     array[104, 204, 304, 404, 504]::smallint[], array['a', 'a', 'a', 'a', 'a'], '2026-11-08 23:59:59+09')$$,
  'P0001', 'pair_game_weekly_limit', '일요일 밤 11:59:59 네 번째 시작은 막는다');                             -- 37
reset role;
select is_empty($$select id from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b004'$$,
  '막힌 시작은 게임을 남기지 않는다');                                                                       -- 38
set local role service_role;
select lives_ok($$select public.start_pair_game('00000000-0000-0000-0000-00000000b004', '00000000-0000-0000-0000-00000000a001',
                    array[104, 204, 304, 404, 504]::smallint[], array['a', 'a', 'a', 'a', 'a'], '2026-11-09 00:00+09')$$,
  '다음 주 월요일 0시(한국 시간)면 다시 시작할 수 있다');                                                    -- 39

-- 7. 「나도 하기」는 막지 않는다 -----------------------------------------------------------
-- A 는 이번 주 시작 3번을 다 썼지만, F 가 시작한 게임에 답하는 것은 시작이 아니다.
select lives_ok($$select public.start_pair_game('00000000-0000-0000-0000-00000000b005', '00000000-0000-0000-0000-00000000a006',
                    array[105, 205, 305, 405, 505]::smallint[], array['a', 'a', 'a', 'a', 'a'], '2026-11-04 15:00+09')$$,
  'F 가 m5 에서 시작');                                                                                       -- 40
select lives_ok($$select public.finish_pair_game(
                    (select id from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b005'),
                    '00000000-0000-0000-0000-00000000a001', array['a', 'a', 'a', 'a', 'a'], '2026-11-04 16:00+09')$$,
  '시작 3번을 다 쓴 A 도 상대 게임에는 답할 수 있다');                                                       -- 41

-- 8. 끝내기 ---------------------------------------------------------------------------
-- A = a a a b b, B = a b a b a → 101 · 301 · 401 이 같다.
select row_eq($$select * from public.finish_pair_game(current_setting('pair_test.g1')::uuid,
                  '00000000-0000-0000-0000-00000000a002', array['a', 'b', 'a', 'b', 'a'], '2026-11-05 12:00+09')$$,
  row(3, 5, 5), 'B 가 끝내면 같은 답 3 · 하트 A 5 · B 5');                                                   -- 42
select throws_ok($$select public.finish_pair_game(current_setting('pair_test.g1')::uuid,
                     '00000000-0000-0000-0000-00000000a002', array['b', 'b', 'b', 'b', 'b'], '2026-11-05 12:01+09')$$,
  '23505', null, 'B 의 두 번째 답은 23505');                                                                 -- 43
select throws_ok($$select public.finish_pair_game(current_setting('pair_test.g1')::uuid,
                     '00000000-0000-0000-0000-00000000a001', array['b', 'b', 'b', 'b', 'b'], '2026-11-05 12:01+09')$$,
  '23505', null, '이미 답한 시작한 사람(A)도 23505');                                                         -- 44
reset role;
select results_eq($$select question_id::int, choice from public.pair_game_answers
                    where game_id = current_setting('pair_test.g1')::uuid
                      and profile_id = '00000000-0000-0000-0000-00000000a002' order by question_id$$,
  $$values (101, 'a'::text), (201, 'b'), (301, 'a'), (401, 'b'), (501, 'a')$$,
  'B 의 답 5줄(게임의 질문 순서대로)');                                                                     -- 45
select is((select finished_at from public.pair_games where id = current_setting('pair_test.g1')::uuid),
  '2026-11-05 12:00+09'::timestamptz, 'finished_at = 끝낸 시각');                                           -- 46
select results_eq($$select sender_id, body from public.messages
                    where match_id = '00000000-0000-0000-0000-00000000b001' and kind = 'pair_game_result'$$,
  $$values ('00000000-0000-0000-0000-00000000a002'::uuid, '우리 통할까? 결과가 나왔어요'::text)$$,
  '결과 줄 하나(보낸이 = 끝낸 사람)');                                                                       -- 47
select results_eq($$select profile_id, amount from public.heart_transactions
                    where reason = 'pair_game' and ref_id = current_setting('pair_test.g1')::uuid order by profile_id$$,
  $$values ('00000000-0000-0000-0000-00000000a001'::uuid, 5), ('00000000-0000-0000-0000-00000000a002', 5)$$,
  '둘 다 원장 pair_game 5하트, ref = 게임 id');                                                              -- 48

-- 9. 만료 · 하트 주간 한도 -------------------------------------------------------------
-- m2(A↔C)는 11-04 13:00 에 시작 → 11-07 13:00 만료. 만료 시각 그 순간부터 닫힌다.
set local role service_role;
select throws_ok($$select public.finish_pair_game(
                     (select id from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b002'),
                     '00000000-0000-0000-0000-00000000a003', array['a', 'a', 'a', 'a', 'a'], '2026-11-07 13:00+09')$$,
  'P0001', 'pair_game_closed', '3일이 지난 게임에 답하면 pair_game_closed');                                  -- 49
reset role;
select is_empty($$select 'answer' from public.pair_game_answers a join public.pair_games g on g.id = a.game_id
                   where g.match_id = '00000000-0000-0000-0000-00000000b002' and a.profile_id = '00000000-0000-0000-0000-00000000a003'
                  union all
                  select 'heart' from public.heart_transactions t join public.pair_games g on g.id = t.ref_id
                   where g.match_id = '00000000-0000-0000-0000-00000000b002'
                  union all
                  select 'finished' from public.pair_games
                   where match_id = '00000000-0000-0000-0000-00000000b002' and finished_at is not null
                  union all
                  select 'result' from public.messages
                   where match_id = '00000000-0000-0000-0000-00000000b002' and kind = 'pair_game_result'$$,
  '닫힌 게임: 답 · 하트 · 끝난 시각 · 결과 줄 모두 남지 않는다');                                            -- 50

-- D 는 이번 주(11-02 월 ~) 이미 pair_game 하트를 3판 받았다. m3(A↔D, 11-07 14:00 만료) 를 만료 1초 전에 끝낸다.
-- A = a b a b a, D = a b a a a → 101 아닌 103 · 203 · 303 · 503 이 같다(4개).
insert into public.heart_transactions (profile_id, amount, reason, ref_id, created_at)
select '00000000-0000-0000-0000-00000000a004', 5, 'pair_game', gen_random_uuid(), '2026-11-03 10:00+09'
  from generate_series(1, 3);
set local role service_role;
select row_eq($$select * from public.finish_pair_game(
                  (select id from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b003'),
                  '00000000-0000-0000-0000-00000000a004', array['a', 'b', 'a', 'a', 'a'], '2026-11-07 13:59:59+09')$$,
  row(4, 5, 0), '만료 1초 전에는 끝난다 · 이번 주 3판을 받은 D 만 하트 0, A 는 5');                          -- 51
reset role;
select results_eq($$select t.profile_id from public.heart_transactions t join public.pair_games g on g.id = t.ref_id
                    where g.match_id = '00000000-0000-0000-0000-00000000b003' and t.reason = 'pair_game'$$,
  $$values ('00000000-0000-0000-0000-00000000a001'::uuid)$$,
  '원장도 A 한 줄뿐 — 한도에 걸린 D 는 줄이 없다');                                                          -- 52

-- 10. 방어 · 경계 ---------------------------------------------------------------------
set local role service_role;
select throws_ok($$select public.finish_pair_game('00000000-0000-0000-0000-00000000dead', '00000000-0000-0000-0000-00000000a002',
                     array['a', 'a', 'a', 'a', 'a'], '2026-11-05 12:00+09')$$,
  'P0001', 'pair_game_closed', '없는 게임 id 는 pair_game_closed');                                           -- 53
select throws_ok($$select public.finish_pair_game(
                     (select id from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b002'),
                     '00000000-0000-0000-0000-00000000a001', array['b', 'b', 'b', 'b', 'b'], '2026-11-08 12:00+09')$$,
  '23505', null, '만료 뒤라도 이미 답한 사람(m2 를 시작한 A)은 23505 — 「이미 답을 골랐어요」');               -- 54
-- C 는 m4(A↔E) 참여자가 아니다. 서버가 먼저 막지만 하트가 걸린 함수라 한 겹 더 막는다.
select throws_ok($$select public.finish_pair_game(
                     (select id from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b004'),
                     '00000000-0000-0000-0000-00000000a003', array['a', 'a', 'a', 'a', 'a'], '2026-11-09 00:00:01+09')$$,
  'P0001', 'pair_game_closed', '방 참여자가 아니면 답 · 하트 없이 pair_game_closed');                       -- 55
reset role;

-- E 는 지난주 일요일 밤 11:59:59(한국 시간)에 pair_game 하트를 3판 받았다. 월요일 0시부터는 새 주라 다시 5개다.
-- m4 는 A 가 11-09(월) 00:00 에 a a a a a 로 시작했다. E = a b a b a → 104 · 304 · 504 가 같다.
insert into public.heart_transactions (profile_id, amount, reason, ref_id, created_at)
select '00000000-0000-0000-0000-00000000a005', 5, 'pair_game', gen_random_uuid(), '2026-11-08 23:59:59+09'
  from generate_series(1, 3);
set local role service_role;
select row_eq($$select * from public.finish_pair_game(
                  (select id from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b004'),
                  '00000000-0000-0000-0000-00000000a005', array['a', 'b', 'a', 'b', 'a'], '2026-11-09 00:00:01+09')$$,
  row(3, 5, 5), '지난주 일요일 23:59:59 에 받은 3판은 이번 주(월 0시~) 하트 한도에 세지 않는다');            -- 56

-- D 는 m6(B↔C) 참여자가 아니다. 남의 방에 게임 줄 · 시작 줄을 쓰지 못한다.
select throws_ok($$select public.start_pair_game('00000000-0000-0000-0000-00000000b006', '00000000-0000-0000-0000-00000000a004',
                     array[106, 206, 306, 406, 506]::smallint[], array['a', 'a', 'a', 'a', 'a'], '2026-11-04 12:00+09')$$,
  'P0001', 'pair_game_closed', '방 참여자가 아니면 시작하지 못한다');                                       -- 57
reset role;
select is_empty($$select 'game' from public.pair_games where match_id = '00000000-0000-0000-0000-00000000b006'
                  union all
                  select 'answer' from public.pair_game_answers where profile_id = '00000000-0000-0000-0000-00000000a004'
                     and question_id = 106
                  union all
                  select 'message' from public.messages where match_id = '00000000-0000-0000-0000-00000000b006'$$,
  '막힌 시작은 게임 · 답 · 시작 줄을 남기지 않는다');                                                      -- 58

select * from finish();
rollback;

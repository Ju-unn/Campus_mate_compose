-- 탈퇴 사유(12-12) 검증. 마이그레이션 20261212120000_create_withdrawal_reasons.
-- 로컬 스택에서 `supabase test db` 로 돌린다. 트랜잭션 안에서만 돌고 rollback 으로 흔적을 남기지 않는다.
begin;

create extension if not exists pgtap with schema extensions;

select plan(16);

-- 1. 표 모양 · 권한 ------------------------------------------------------------------

select columns_are('public', 'withdrawal_reasons',
  array['id', 'reason', 'other_text', 'withdrawn_on'],
  '칸은 id · 사유 · 기타 글 · 날짜 넷뿐이다 — 사람을 가리킬 칸 · 시각 칸이 없다');                         -- 1
select col_type_is('public', 'withdrawal_reasons', 'id', 'uuid', 'id 는 순번이 아닌 무작위 uuid 다');    -- 2
select col_type_is('public', 'withdrawal_reasons', 'withdrawn_on', 'date', '날짜만 둔다');               -- 3
select ok((select relrowsecurity from pg_class where oid = 'public.withdrawal_reasons'::regclass),
  'RLS 가 켜져 있다');                                                                                 -- 4
select is((select count(*) from pg_policies where schemaname = 'public' and tablename = 'withdrawal_reasons'),
  0::bigint, '정책 없음 = 앱은 읽지도 쓰지도 못한다');                                                 -- 5
select table_privs_are('public', 'withdrawal_reasons', 'service_role', array['SELECT', 'INSERT'],
  'service_role 은 읽기 · 넣기만 한다(고치거나 지우지 않는다)');                                      -- 6
select table_privs_are('public', 'withdrawal_reasons', 'authenticated', array[]::text[],
  'authenticated 는 표 권한이 없다');                                                                  -- 7
select table_privs_are('public', 'withdrawal_reasons', 'anon', array[]::text[], 'anon 은 표 권한이 없다'); -- 8

-- 2. 값 검사 --------------------------------------------------------------------------

select lives_ok($$insert into public.withdrawal_reasons (reason) values (null)$$,
  '건너뜀(사유 null)은 들어간다');                                                                     -- 9
select lives_ok($$insert into public.withdrawal_reasons (reason, other_text) values ('other', repeat('가', 200))$$,
  '기타 글 200자는 들어간다');                                                                         -- 10
select is((select withdrawn_on from public.withdrawal_reasons order by withdrawn_on desc limit 1),
  (now() at time zone 'Asia/Seoul')::date, '날짜를 안 주면 한국 날짜다');                              -- 11
select throws_ok($$insert into public.withdrawal_reasons (reason) values ('bored')$$,
  '23514', null, '모르는 사유 코드는 막는다');                                                         -- 12
select throws_ok($$insert into public.withdrawal_reasons (reason, other_text) values ('cost', '글')$$,
  '23514', null, '기타가 아닌 사유에 글은 막는다');                                                    -- 13
select throws_ok($$insert into public.withdrawal_reasons (reason, other_text) values ('other', repeat('가', 201))$$,
  '23514', null, '201자는 막는다');                                                                    -- 14
select throws_ok($$insert into public.withdrawal_reasons (reason, other_text) values ('other', '')$$,
  '23514', null, '빈 글은 null 로 넣어야 한다');                                                       -- 15
select throws_ok($$insert into public.withdrawal_reasons (reason, other_text) values ('other', ' 글 ')$$,
  '23514', null, '앞뒤 공백은 서버가 걷고 넣는다');                                                    -- 16

select * from finish();
rollback;

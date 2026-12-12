-- 관리자 웹 숫자 · 그래프에서 시험 학교(region_group = 'e2e')를 뺀다 — 마이그레이션 20261212125000_admin_stats_exclude_test_school.
-- 사용자 결정(2026-12-12): 「테스트대학은 집계 빼줘」 → 「숫자 · 그래프 전부에서」. 열린 신고 · 검수 대기 · 한 줄 목록은 그대로.
-- 시험 사람 둘(t1 · t2) · 진짜 사람 둘(r1 · r2) · 학교 없는 가입 중(n1)을 넣고 "넣기 전과 뒤의 차이"로 단정한다.
-- 로컬 region_group_settings 에는 'e2e' 가 없어 먼저 넣는다(운영에는 이미 있다).
begin;

create extension if not exists pgtap with schema extensions;

select plan(8);

create temp table k as
  select (date_trunc('day', now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul') as t0,
         (now() at time zone 'Asia/Seoul')::date as today;
create temp table b_o as select * from public.admin_stats_overview();
create temp table b_d as select * from public.admin_stats_daily(1);
create temp table b_s as select * from public.admin_matching_summary();
create temp table b_md as select * from public.admin_matching_daily(1);
grant select on k, b_o, b_d, b_s, b_md to service_role;

insert into public.region_group_settings (region_group) values ('e2e'), ('tx_real') on conflict (region_group) do nothing;
insert into public.universities (id, name, region_group) values
  ('00000000-0000-0000-0000-e2e000000a01', '텍스시험대학교', 'e2e'),
  ('00000000-0000-0000-0000-e2e000000a02', '텍스진짜대학교', 'tx_real');

-- 1 t1 남(시험) · 2 t2 여(시험) · 3 r1 남(진짜) · 4 r2 여(진짜) · 5 n1 학교 · 성별 없음(가입 중). 모두 오늘 00:30 가입.
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-e2e00000000' || i)::uuid, 'tx-' || i || '@example.com' from generate_series(1, 5) as i;
insert into public.profiles (id)
select u.id from auth.users u where u.email like 'tx-%@example.com'
on conflict (id) do nothing;
update public.profiles p set
  university_id = (case when right(p.id::text, 1) in ('1', '2') then '00000000-0000-0000-0000-e2e000000a01'
                        when right(p.id::text, 1) in ('3', '4') then '00000000-0000-0000-0000-e2e000000a02' end)::uuid,
  gender = (case right(p.id::text, 1) when '5' then null when '1' then 'male' when '3' then 'male' else 'female' end)::public.gender,
  status = (case right(p.id::text, 1) when '5' then 'pending' else 'active' end)::public.profile_status,
  birth_year = case when right(p.id::text, 1) = '5' then null else 2002 end,
  height_cm = case when right(p.id::text, 1) = '5' then null else 170 end,
  nickname = case when right(p.id::text, 1) = '5' then null else '텍스' || chr(96 + right(p.id::text, 1)::int) end,
  created_at = (select t0 + interval '30 minutes' from k), last_active_at = now()
where p.id::text like '00000000-0000-0000-0000-e2e0000000%';

-- 카드 · 수락: t1 → t2(시험) · r1 → r2(진짜) · r2 → t1(진짜가 시험 사람 카드를 수락 — owner 기준이면 센다), 모두 오늘 00:30 수락.
insert into public.daily_cards (id, owner_id, target_id, source, issued_at, expires_at) values
  ('00000000-0000-0000-0000-e2e000000c01', '00000000-0000-0000-0000-e2e000000001', '00000000-0000-0000-0000-e2e000000002',
   'daily', now(), now() + interval '3 days'),
  ('00000000-0000-0000-0000-e2e000000c02', '00000000-0000-0000-0000-e2e000000003', '00000000-0000-0000-0000-e2e000000004',
   'daily', now(), now() + interval '3 days'),
  ('00000000-0000-0000-0000-e2e000000c03', '00000000-0000-0000-0000-e2e000000004', '00000000-0000-0000-0000-e2e000000001',
   'daily', now(), now() + interval '3 days');
insert into public.card_decisions (card_id, decision, decided_at)
select v.id::uuid, 'accept', k.t0 + interval '30 minutes'
  from k, (values ('00000000-0000-0000-0000-e2e000000c01'), ('00000000-0000-0000-0000-e2e000000c02'),
                  ('00000000-0000-0000-0000-e2e000000c03')) as v(id);

-- 처리할 일: 시험 사람 t1 이 낸 열린 신고 하나 · 검수 대기 인증샷 하나 — 이것은 빼지 않고 센다.
insert into public.reports (reporter_id, target_type, target_id, target_profile_id, target_snapshot, reason, status, created_at)
select '00000000-0000-0000-0000-e2e000000001', 'profile', '00000000-0000-0000-0000-e2e000000003',
       '00000000-0000-0000-0000-e2e000000003', '{}', 'abuse', 'open', k.t0 + interval '30 minutes' from k;
insert into public.heart_task_submissions (profile_id, task, storage_paths, status, reward_hearts, created_at)
select '00000000-0000-0000-0000-e2e000000001', 'everytime_post', array['tx/s1.jpg'], 'submitted', 40, k.t0 + interval '30 minutes' from k;

-- 매칭 셋, 모두 오늘 00:40 매칭 · 00:50 공유: (t1, t2) 시험끼리 · (r1, r2) 진짜끼리 · (t1, r2) 한쪽만 시험.
insert into public.matches (profile_a, profile_b, created_at, trust_passed_at)
select ('00000000-0000-0000-0000-e2e00000000' || v.a)::uuid, ('00000000-0000-0000-0000-e2e00000000' || v.b)::uuid,
       k.t0 + interval '40 minutes', k.t0 + interval '50 minutes'
  from k, (values (1, 2), (3, 4), (1, 4)) as v(a, b);

set local role service_role;

-- 대시보드 첫 화면 ------------------------------------------------------------------------
select results_eq(
  $$select a.pending_count - b.pending_count, a.active_count - b.active_count
      from public.admin_stats_overview() a, b_o b$$,
  $$values (1, 2)$$,
  'overview skips test school people — 활성은 진짜 둘(r1 · r2)만, 학교 없는 가입 중(n1)은 센다'
);
select results_eq(
  $$select a.signups_today - b.signups_today, a.signups_7d - b.signups_7d from public.admin_stats_overview() a, b_o b$$,
  $$values (2, 2)$$,
  'overview signups skip test school people — 오늘 가입 r1 · r2 둘(t1 · t2 는 빠지고 n1 은 성별이 없어 원래 안 센다)'
);
select results_eq(
  $$select a.open_reports - b.open_reports, a.pending_proofs - b.pending_proofs from public.admin_stats_overview() a, b_o b$$,
  $$values (1, 1)$$,
  'overview work counts keep test school people — t1 의 열린 신고 · 검수 대기 인증샷을 센다'
);
select results_eq(
  $$select d.male_signups - b.male_signups, d.female_signups - b.female_signups,
           d.report_count - b.report_count, d.proof_count - b.proof_count
      from public.admin_stats_daily(1) d join b_d b using (day)$$,
  $$values (1, 1, 1, 1)$$,
  'daily signups skip test school people — 오늘 남 r1 · 여 r2 한 명씩, 신고 · 인증샷 줄은 t1 것도 센다'
);

-- 매칭 현황 -------------------------------------------------------------------------------
select results_eq(
  $$select a.accepts_today - b.accepts_today, a.accepts_total - b.accepts_total, a.accepters_total - b.accepters_total
      from public.admin_matching_summary() a, b_s b$$,
  $$values (2, 2::bigint, 2::bigint)$$,
  'matching summary accepts skip cards owned by test school people — r1 · r2 의 수락(r2 → t1 은 센다), t1 의 수락은 빠진다'
);
select results_eq(
  $$select a.matches_total - b.matches_total, a.shared_total - b.shared_total from public.admin_matching_summary() a, b_s b$$,
  $$values (1::bigint, 1::bigint)$$,
  'matching summary skips a match when either side is a test school person — (r1, r2) 만, (t1, t2) · (t1, r2) 는 빠진다'
);
select results_eq(
  $$select d.accept_count - b.accept_count, d.match_count - b.match_count, d.share_count - b.share_count
      from public.admin_matching_daily(1) d join b_md b using (day)$$,
  $$values (2, 1, 1)$$,
  'matching daily uses the same rule — 오늘 수락 2 · 매칭 1 · 공유 1'
);

-- 권한은 그대로 ---------------------------------------------------------------------------
reset role;
select is(
  (select count(*) from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('admin_stats_overview', 'admin_stats_daily', 'admin_matching_summary', 'admin_matching_daily')
      and not p.prosecdef and p.proconfig = array['search_path=""']
      and has_function_privilege('service_role', p.oid, 'execute')
      and not has_function_privilege('authenticated', p.oid, 'execute')
      and not has_function_privilege('anon', p.oid, 'execute')),
  4::bigint, '네 함수 모두 invoker · search_path 빈 값 · service_role 만 실행'
);

select * from finish();
rollback;

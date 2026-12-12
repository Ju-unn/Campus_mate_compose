-- 관리자 웹 숫자 · 그래프에서 시험 학교(region_group = 'e2e', 테스트대학 · 심사 계정 소속)를 뺀다.
-- 사용자 결정(2026-12-12): 「테스트대학은 집계 빼줘」 → 범위 「숫자 · 그래프 전부에서」(대시보드 첫 화면 + 매칭 현황).
-- 홈 숫자(20261112100000) · 사용자 화면 합계(서버, 2026-11-17)와 같은 기준이다. 20261018150000 의 네 함수를 같은 시그니처로 다시 정의한다.
--
-- 규칙: e2e 학교 소속 프로필 = "시험 사람".
--   - admin_stats_overview   : 상태별 인원 · 오늘 / 7일 가입에서 시험 사람을 뺀다. 열린 신고 · 검수 대기는 처리할 일의 양이라 그대로 센다.
--   - admin_stats_daily      : 가입(남 / 여)에서 뺀다. 신고 · 인증샷 줄은 그대로(같은 이유).
--   - admin_matching_summary : 수락은 카드를 받은 사람(owner_id)이 시험 사람이면 뺀다. 매칭 · 카톡 공유는 두 사람 중 한 명이라도
--                              시험 사람이면 뺀다(매칭은 같은 지역끼리라 실제로는 e2e 끼리뿐이지만 안전한 쪽, 홈 숫자와 같다).
--   - admin_matching_daily   : 요약과 같은 기준으로 날짜별.
-- 학교가 아직 없는 프로필(소셜 로그인 직후)은 시험 사람이 아니라 종전처럼 센다 — not exists 로 거른다.
-- 한 줄씩 보는 목록(admin_matching_pairs · admin_universities_status)은 그대로 둔다(학교 필터로 시험 학교를 볼 수 있다).
-- 되돌리기: 20261018150000_admin_stats_matching.sql 의 네 함수 본문을 create or replace 로 다시 적용한다.

create or replace function public.admin_stats_overview()
returns table (
  pending_count integer, active_count integer, suspended_count integer, withdrawn_count integer,
  open_reports integer, pending_proofs integer, signups_today integer, signups_7d integer
)
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_start timestamptz := (v_today::timestamp at time zone 'Asia/Seoul');
  v_from timestamptz := ((v_today - 6)::timestamp at time zone 'Asia/Seoul');
begin
  return query
  select (count(*) filter (where p.status = 'pending'))::integer,
         (count(*) filter (where p.status = 'active'))::integer,
         (count(*) filter (where p.status = 'suspended'))::integer,
         (count(*) filter (where p.status = 'withdrawn'))::integer,
         (select count(*) from public.reports r where r.status = 'open')::integer,
         (select count(*) from public.heart_task_submissions s where s.status = 'submitted')::integer,
         (count(*) filter (where p.gender is not null and p.created_at >= v_start))::integer,
         (count(*) filter (where p.gender is not null and p.created_at >= v_from))::integer
    from public.profiles p
   where not exists (select 1 from public.admin_users a where a.user_id = p.id)
     and not exists (select 1 from public.universities u where u.id = p.university_id and u.region_group = 'e2e');
end;
$$;

create or replace function public.admin_stats_daily(p_days integer)
returns table (day date, male_signups integer, female_signups integer, report_count integer, proof_count integer)
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_from timestamptz;
begin
  if p_days is null or p_days < 1 or p_days > 90 then
    raise exception 'p_days must be between 1 and 90' using errcode = '22023';
  end if;
  v_from := ((v_today - (p_days - 1))::timestamp at time zone 'Asia/Seoul');

  return query
  with signups as (
    select (p.created_at at time zone 'Asia/Seoul')::date as d,
           (count(*) filter (where p.gender = 'male'))::integer as m,
           (count(*) filter (where p.gender = 'female'))::integer as f
      from public.profiles p
     where p.gender is not null
       and p.created_at >= v_from
       and not exists (select 1 from public.admin_users a where a.user_id = p.id)
       and not exists (select 1 from public.universities u where u.id = p.university_id and u.region_group = 'e2e')
     group by 1
  ), filed as (
    select (r.created_at at time zone 'Asia/Seoul')::date as d, count(*)::integer as n
      from public.reports r
     where r.created_at >= v_from
       and not exists (select 1 from public.admin_users a where a.user_id = r.reporter_id)
     group by 1
  ), proofs as (
    select (s.created_at at time zone 'Asia/Seoul')::date as d, count(*)::integer as n
      from public.heart_task_submissions s
     where s.created_at >= v_from
       and not exists (select 1 from public.admin_users a where a.user_id = s.profile_id)
     group by 1
  )
  select v_today - (p_days - 1) + g.i, coalesce(su.m, 0), coalesce(su.f, 0), coalesce(fi.n, 0), coalesce(pr.n, 0)
    from generate_series(0, p_days - 1) as g(i)
    left join signups su on su.d = v_today - (p_days - 1) + g.i
    left join filed fi on fi.d = v_today - (p_days - 1) + g.i
    left join proofs pr on pr.d = v_today - (p_days - 1) + g.i
   order by 1;
end;
$$;

-- 시험 사람은 수십 명뿐이라 한 번 모아(materialized) 큰 표(card_decisions · matches)에 anti join 만 더한다.
-- shortcut: accept 전체를 훑어 daily_cards pk 로 조인한다(종전 accepters_total 과 같음) — 수락이 수십만 건을 넘으면 집계 표로 옮긴다.
create or replace function public.admin_matching_summary()
returns table (
  accepts_today integer, accepts_yesterday integer, accepts_total bigint, accepters_total bigint,
  matches_total bigint, shared_total bigint
)
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_start timestamptz := (v_today::timestamp at time zone 'Asia/Seoul');
  v_yesterday timestamptz := ((v_today - 1)::timestamp at time zone 'Asia/Seoul');
begin
  return query
  with test_people as materialized (
    select p.id from public.universities u join public.profiles p on p.university_id = u.id where u.region_group = 'e2e'
  ), acc as (
    select cd.decided_at, dc.owner_id
      from public.card_decisions cd
      join public.daily_cards dc on dc.id = cd.card_id
     where cd.decision = 'accept'
       and not exists (select 1 from test_people t where t.id = dc.owner_id)
  ), mt as (
    select m.trust_passed_at
      from public.matches m
     where not exists (select 1 from test_people t where t.id = m.profile_a)
       and not exists (select 1 from test_people t where t.id = m.profile_b)
  )
  select (select count(*) from acc where acc.decided_at >= v_start)::integer,
         (select count(*) from acc where acc.decided_at >= v_yesterday and acc.decided_at < v_start)::integer,
         (select count(*) from acc),
         (select count(distinct acc.owner_id) from acc),
         (select count(*) from mt),
         (select count(*) from mt where mt.trust_passed_at is not null);
end;
$$;

create or replace function public.admin_matching_daily(p_days integer)
returns table (day date, accept_count integer, match_count integer, share_count integer)
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_from timestamptz;
begin
  if p_days is null or p_days < 1 or p_days > 90 then
    raise exception 'p_days must be between 1 and 90' using errcode = '22023';
  end if;
  v_from := ((v_today - (p_days - 1))::timestamp at time zone 'Asia/Seoul');

  return query
  with test_people as materialized (
    select p.id from public.universities u join public.profiles p on p.university_id = u.id where u.region_group = 'e2e'
  ), accepted as (
    select (cd.decided_at at time zone 'Asia/Seoul')::date as d, count(*)::integer as n
      from public.card_decisions cd
      join public.daily_cards dc on dc.id = cd.card_id
     where cd.decision = 'accept' and cd.decided_at >= v_from
       and not exists (select 1 from test_people t where t.id = dc.owner_id)
     group by 1
  ), matched as (
    select (m.created_at at time zone 'Asia/Seoul')::date as d, count(*)::integer as n
      from public.matches m
     where m.created_at >= v_from
       and not exists (select 1 from test_people t where t.id = m.profile_a)
       and not exists (select 1 from test_people t where t.id = m.profile_b)
     group by 1
  ), shared as (
    select (m.trust_passed_at at time zone 'Asia/Seoul')::date as d, count(*)::integer as n
      from public.matches m
     where m.trust_passed_at >= v_from
       and not exists (select 1 from test_people t where t.id = m.profile_a)
       and not exists (select 1 from test_people t where t.id = m.profile_b)
     group by 1
  )
  select v_today - (p_days - 1) + g.i, coalesce(ac.n, 0), coalesce(ma.n, 0), coalesce(sh.n, 0)
    from generate_series(0, p_days - 1) as g(i)
    left join accepted ac on ac.d = v_today - (p_days - 1) + g.i
    left join matched ma on ma.d = v_today - (p_days - 1) + g.i
    left join shared sh on sh.d = v_today - (p_days - 1) + g.i
   order by 1;
end;
$$;

-- create or replace 는 권한을 그대로 두지만, 이 넷이 service_role 전용이라는 것을 여기서도 못 박는다.
revoke all on function public.admin_stats_overview() from public, anon, authenticated;
grant execute on function public.admin_stats_overview() to service_role;
revoke all on function public.admin_stats_daily(integer) from public, anon, authenticated;
grant execute on function public.admin_stats_daily(integer) to service_role;
revoke all on function public.admin_matching_summary() from public, anon, authenticated;
grant execute on function public.admin_matching_summary() to service_role;
revoke all on function public.admin_matching_daily(integer) from public, anon, authenticated;
grant execute on function public.admin_matching_daily(integer) to service_role;

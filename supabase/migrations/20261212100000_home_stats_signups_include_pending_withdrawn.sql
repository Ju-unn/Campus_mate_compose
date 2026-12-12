-- 홈 09b 메인 숫자 "가입 수"(home_stats().signups)의 범위를 넓힌다: active 만 → active · pending · withdrawn.
-- 사용자 결정(2026-12-12): 「탈퇴한사람 , 아직 가입하는 중 은 넣어줘」 + 「정지는 빼기」 — suspended 만 뺀다.
-- 시험 학교(region_group = 'e2e') 사람은 지금처럼 뺀다. 학교가 아직 없는 pending(소셜 로그인 직후)은 시험 사람이 아니라 센다.
-- 20261112100000 의 home_stats 를 같은 시그니처로 다시 정의한다(create or replace — 호출 쪽 · 권한 그대로).
-- signups 조건만 바꾸고 delivered_cards · conversations_started · campuses 쿼리는 글자 그대로다(campuses 는 여전히 active 학교만).
-- 서버 GET /home/summary 의 HOME_STATS_MIN_SIGNUPS(300) 비교도 이 값으로 하므로, 같은 DB 에서 숫자가 더 일찍 보이게 된다.
-- 탈퇴는 행을 지우지 않고 status 만 바꾸므로(withdraw_account) 탈퇴한 사람도 profiles 에 남아 세어진다.
create or replace function public.home_stats()
returns table (
  delivered_cards bigint,
  signups bigint,
  conversations_started bigint,
  campuses text[]
)
language sql
stable
security invoker
set search_path = ''
as $$
  with test_people as materialized (
    select p.id
      from public.universities u
      join public.profiles p on p.university_id = u.id
     where u.region_group = 'e2e'
  )
  select
    (select count(*)
       from public.daily_cards c
      where not exists (select 1 from test_people t where t.id = c.owner_id)),
    (select count(*)
       from public.profiles p
      where p.status in ('active', 'pending', 'withdrawn')
        and not exists (select 1 from test_people t where t.id = p.id)),
    -- 카톡 공유 완료(trust_passed_at)가 아니라 "사람이 쓴 말풍선이 한 건이라도 오간 매칭"이다.
    -- exists 가 messages_match_created_index 의 match_id 앞머리를 탄다.
    (select count(*)
       from public.matches m
      where not exists (select 1 from test_people t where t.id = m.profile_a)
        and not exists (select 1 from test_people t where t.id = m.profile_b)
        and exists (
          select 1 from public.messages msg
           where msg.match_id = m.id and msg.kind = 'text'
        )),
    (select coalesce(array_agg(u.name order by u.name), '{}')
       from public.universities u
      where u.region_group <> 'e2e'
        and exists (
          select 1 from public.profiles p
           where p.university_id = u.id and p.status = 'active'
        ));
$$;

comment on function public.home_stats() is
  '홈 09b 서비스 전체 집계: 누적 카드·가입 수(active·pending·withdrawn, suspended 제외 — 사용자 결정 2026-12-12)·말풍선이 오간 매칭·active 학교 이름(이름순). 시험 학교(region_group e2e) 제외. FastAPI 전용';

-- create or replace 는 권한을 그대로 두지만, 처음 정의와 같은 모양으로 다시 못 박아 둔다(멱등).
revoke execute on function public.home_stats() from public, anon, authenticated;
grant execute on function public.home_stats() to service_role;

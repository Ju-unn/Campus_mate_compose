-- 홈 09b 숫자 줄에 "이어진 매칭 수"(matches)를 더한다. 반환 열 맨 끝에 bigint 하나를 붙이는 것만 한다.
-- matches 는 관리자 통계 admin_matching_summary().matches_total 과 같은 정의다: matches 전체 행 수, 두 사람 다 시험 학교
-- (region_group = 'e2e') 사람이 아닌 것. 말풍선 여부와 상관없이 센다(conversations_started 와 다르다).
-- 기준은 20261212100000(가입 수 active · pending · withdrawn) — 나머지 네 값의 쿼리는 그 판 글자 그대로다.
-- 반환 열이 바뀌면 create or replace 가 안 되므로 같은 파일(한 트랜잭션) 안에서 drop 뒤 create 한다 — 사이에 부르는 쪽이
-- 빈 함수를 보는 틈이 없다. 기대는 DB 객체는 없다(뷰 · 다른 함수가 부르지 않는다, FastAPI GET /home/summary 만 부른다).
-- 옛 서버는 행을 칸 이름으로 골라 읽어(home/router.py) 칸이 하나 늘어도 그대로 돈다 — DB 를 먼저 내보내도 된다.
-- drop 이 권한 · 설명을 같이 지우므로 아래에서 처음 정의와 같은 모양으로 다시 준다.
drop function public.home_stats();

create function public.home_stats()
returns table (
  delivered_cards bigint,
  signups bigint,
  conversations_started bigint,
  campuses text[],
  matches bigint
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
        )),
    -- 이어진 매칭 전부(말풍선 없어도 센다). 관리자 통계 matches_total 과 같은 조건.
    (select count(*)
       from public.matches m
      where not exists (select 1 from test_people t where t.id = m.profile_a)
        and not exists (select 1 from test_people t where t.id = m.profile_b));
$$;

comment on function public.home_stats() is
  '홈 09b 서비스 전체 집계: 누적 카드·가입 수(active·pending·withdrawn, suspended 제외 — 사용자 결정 2026-12-12)·말풍선이 오간 매칭·active 학교 이름(이름순)·이어진 매칭 수(말풍선 무관, 관리자 matches_total 과 같은 정의 — 2026-12-12). 시험 학교(region_group e2e) 제외. FastAPI 전용';

-- drop 으로 권한이 기본값(PUBLIC 실행)으로 돌아갔다 — 처음 정의와 같게 다시 막는다.
revoke execute on function public.home_stats() from public, anon, authenticated;
grant execute on function public.home_stats() to service_role;

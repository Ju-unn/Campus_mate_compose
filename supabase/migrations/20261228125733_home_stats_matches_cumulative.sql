-- 홈 09b "매칭 수"(home_stats().matches)를 줄지 않는 누적값으로 바꾼다(사용자 결정 2026-12-28 「103부터 1증가 해야할거같은데」).
-- 왜: matches.profile_a/b 가 profiles 에 on delete cascade 라, 탈퇴 30일 뒤 계정 삭제(서버 run_cleanup)가 매칭 행을 지워
-- 행 수로 세던 숫자가 줄었다. 이제 한 줄짜리 누적 칸을 두고, 새 매칭이 들어올 때만 1 늘린다(지워져도 줄이지 않는다).
-- 시작값은 하드코딩하지 않고 적용하는 순간에 센다(home_matches_baseline) — 운영에서 2026-12-28 에 세면 103 이 나와야 한다.
-- home_stats 는 반환 모양(칸 이름 · 순서 · 타입) · security invoker · search_path '' · 권한이 그대로라 서버 · 앱은 안 바뀐다.
-- 관리자 통계 admin_matching_summary().matches_total(지금 있는 행 수)은 그대로 둔다.

-- 1. 누적 칸 ------------------------------------------------------------------
-- id 는 늘 true 인 한 줄짜리 표다(두 번째 줄이 생기지 않는다).
create table public.home_counters (
  id boolean primary key default true check (id),
  matches bigint not null check (matches >= 0)
);

comment on table public.home_counters is
  '홈 09b 누적 숫자 한 줄. matches = 시험 학교(region_group e2e) 사람이 없는 매칭이 생긴 누적 횟수 — 매칭 행이 지워져도 줄지 않는다(2026-12-28). FastAPI 가 home_stats() 로만 읽는다';

-- RLS: 정책 없음 = 클라이언트는 읽지 못한다. home_stats 는 security invoker 를 service_role 이 부르므로 service_role 만 읽는다.
-- update 는 matches 에 넣는 쪽(서버 service_role)의 트리거가 쓴다. insert · delete 는 주지 않는다 — 줄은 아래에서 한 번만 만든다.
alter table public.home_counters enable row level security;
revoke all on table public.home_counters from anon, authenticated, service_role;
grant select, update on table public.home_counters to service_role;

-- 2. 시작값 계산 ----------------------------------------------------------------
-- (지금 있는, 시험 학교 사람이 없는 매칭) ∪ (지워진 매칭 가운데 남은 사람이 받은 match_made 알림의 match_id)의 개수.
-- 알림은 90일 보관이라 그보다 오래전에 지워진 매칭은 못 센다(최솟값이다). 지워진 매칭의 상대가 시험 학교였는지는 알 수 없어
-- 받는 사람만 본다. 아직 있는 매칭은 matches 쪽 판정만 쓴다 — 시험 학교 사람과의 매칭 알림을 다시 세지 않게.
-- match_id 는 text 로 비교한다(알림 data 의 글자를 uuid 로 바꾸다 실패할 일이 없게). count(id) 라 match_id 없는 알림은 안 센다.
create function public.home_matches_baseline()
returns bigint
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
  select count(s.id)
    from (
      select m.id::text as id
        from public.matches m
       where not exists (select 1 from test_people t where t.id = m.profile_a)
         and not exists (select 1 from test_people t where t.id = m.profile_b)
      union
      select n.data->>'match_id'
        from public.notifications n
       where n.kind = 'match_made'
         and not exists (select 1 from test_people t where t.id = n.profile_id)
         and not exists (select 1 from public.matches m where m.id::text = n.data->>'match_id')
    ) s;
$$;

comment on function public.home_matches_baseline() is
  'home_counters.matches 시작값: 시험 학교 사람이 없는 지금 매칭 + 시험 학교 아닌 사람의 match_made 알림에만 남은(지워진) 매칭. 마이그레이션 · 확인용(2026-12-28)';

revoke execute on function public.home_matches_baseline() from public, anon, authenticated;

-- 3. 새 매칭마다 +1 -------------------------------------------------------------
-- security invoker: 넣는 쪽(서버 service_role)이 home_counters update 권한을 가진다. on conflict do nothing 으로
-- 실제로 안 들어간 행에는 after insert 행 트리거가 돌지 않는다. delete 트리거는 두지 않는다(줄지 않는다).
create function public.count_home_match()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if not exists (
    select 1
      from public.profiles p
      join public.universities u on u.id = p.university_id
     where p.id in (new.profile_a, new.profile_b)
       and u.region_group = 'e2e'
  ) then
    -- where 가 꼭 있어야 한다: PostgREST(authenticator)가 부르는 safeupdate 는 트리거 안의 WHERE 없는 UPDATE 도 막는다.
    update public.home_counters set matches = matches + 1 where id;
  end if;
  return null;
end;
$$;

comment on function public.count_home_match() is
  'matches after insert: 두 사람 다 시험 학교(e2e)가 아니면 home_counters.matches 를 1 늘린다(2026-12-28)';

-- 트리거만 부른다 — 기본 public 실행 권한을 걷는다(트리거 실행은 이 권한을 보지 않는다).
revoke execute on function public.count_home_match() from public, anon, authenticated;

-- create trigger 가 matches 에 share row exclusive 잠금을 잡아 이 트랜잭션이 끝날 때까지 새 매칭이 기다린다 —
-- 그래서 아래 시작값과 트리거 사이에 빠지거나 두 번 세는 매칭이 없다.
create trigger on_match_created_count_home
  after insert on public.matches
  for each row
  execute function public.count_home_match();

insert into public.home_counters (matches) select public.home_matches_baseline();

-- 4. home_stats 의 matches 칸만 누적값으로 -------------------------------------------
-- 반환 모양이 같아 create or replace 로 바꾼다 — 권한(service_role 만) · 소유자가 그대로 남는다.
-- 앞 네 칸은 20261212131000 판 글자 그대로다.
create or replace function public.home_stats()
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
    -- 이어진 매칭 누적 수(말풍선 무관, 지워져도 줄지 않는다) — home_counters 한 줄.
    (select hc.matches from public.home_counters hc);
$$;

comment on function public.home_stats() is
  '홈 09b 서비스 전체 집계: 누적 카드·가입 수(active·pending·withdrawn, suspended 제외 — 사용자 결정 2026-12-12)·말풍선이 오간 매칭·active 학교 이름(이름순)·이어진 매칭 누적 수(home_counters, 매칭이 지워져도 줄지 않음 — 2026-12-28). 시험 학교(region_group e2e) 제외. FastAPI 전용';

-- 되돌리기 순서(home_stats 가 home_counters 를 읽으므로 먼저 옛 판으로):
-- 1) 20261212131000 의 home_stats 본문을 create or replace 로 다시 만들고 그 comment 도 다시 단다(반환 모양이 같아 권한은 남는다)
-- 2) drop trigger on_match_created_count_home on public.matches;
-- 3) drop function public.count_home_match();
-- 4) drop function public.home_matches_baseline();
-- 5) drop table public.home_counters;

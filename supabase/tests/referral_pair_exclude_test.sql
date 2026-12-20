-- 추천 관계인 두 사람은 서로의 후보(match_candidates)에 행 자체가 없다(2026-12-18 사용자 「양쪽 다」).
-- 지인이 내 추천 코드로 가입했는데 서로 카드에 떠서 불만이 나왔다. 차단처럼 양방향이고, 추천 관계가 없는 사람은 그대로 나온다.
-- 로컬 스택에서 `supabase test db` 로 돌린다. 트랜잭션 안에서만 돌고 rollback 으로 흔적을 남기지 않는다.
begin;

create extension if not exists pgtap with schema extensions;

select plan(7);

insert into public.region_group_settings (region_group) values ('refpair_test');
insert into public.universities (id, name, region_group) values
  ('00000000-0000-0000-0000-000000002301', '추천쌍테스트대학교', 'refpair_test');

-- 2311 OWNER(남)
--   2312 CTRL     여, 추천 관계 없음                       → 나온다
--   2313 MYREFEREE 여, 내 코드로 가입(referee=2313, referrer=2311) → 없다
--   2314 MYREFERRER 여, 나는 이 사람 코드로 가입(referee=2311, referrer=2314) → 없다
--   2315 OTHERREF 여, 남(2316)의 코드로 가입 — 나와는 무관  → 나온다
--   2316 OTHERMAN 남, 2315 의 추천인 — 나와는 무관
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-00000000' || n)::uuid, 'rp-' || n || '@refpair.ac.kr'
from unnest(array['2311','2312','2313','2314','2315','2316']) as n;

update public.profiles set
  university_id = '00000000-0000-0000-0000-000000002301',
  gender = (case when id in ('00000000-0000-0000-0000-000000002311', '00000000-0000-0000-0000-000000002316')
                 then 'male' else 'female' end)::public.gender,
  status = 'active', birth_year = 2002, height_cm = 170, last_active_at = now(),
  interest_tags = array['카페가기'], my_traits = array['다정한'], ideal_traits = array['다정한'],
  nickname = 'r' || translate(right(id::text, 3), '0123456789', 'abcdefghij')
where id::text like '00000000-0000-0000-0000-0000000023%';

insert into public.profile_vectors (profile_id, self_survey, self_embedding, want_embedding)
select id, '[1,0,0,0,0,0,0,0]',
       ('[' || 1 || repeat(',0', 511) || ']')::extensions.vector,
       ('[' || 1 || repeat(',0', 511) || ']')::extensions.vector
from public.profiles where id::text like '00000000-0000-0000-0000-0000000023%';

insert into public.referrals (referee_id, referrer_id) values
  ('00000000-0000-0000-0000-000000002313', '00000000-0000-0000-0000-000000002311'),
  ('00000000-0000-0000-0000-000000002311', '00000000-0000-0000-0000-000000002314'),
  ('00000000-0000-0000-0000-000000002315', '00000000-0000-0000-0000-000000002316');

-- p_owner 의 후보에 p_candidate 행이 있는가.
create function pg_temp.has_cand(p_owner uuid, p_candidate uuid) returns boolean
language sql stable as $$
  select exists (
    select 1 from jsonb_array_elements(public.match_candidates(p_owner)) e
    where (e ->> 'candidate_id')::uuid = p_candidate
  )
$$;

set local role service_role;

select ok(pg_temp.has_cand('00000000-0000-0000-0000-000000002311', '00000000-0000-0000-0000-000000002312'),
  '추천 관계 없는 사람은 후보에 나온다');
select ok(not pg_temp.has_cand('00000000-0000-0000-0000-000000002311', '00000000-0000-0000-0000-000000002313'),
  '내 코드로 가입한 사람은 내 후보에 없다');
select ok(not pg_temp.has_cand('00000000-0000-0000-0000-000000002313', '00000000-0000-0000-0000-000000002311'),
  '내 코드로 가입한 사람의 후보에도 나는 없다');
select ok(not pg_temp.has_cand('00000000-0000-0000-0000-000000002311', '00000000-0000-0000-0000-000000002314'),
  '내가 코드를 받아 가입한 추천인은 내 후보에 없다');
select ok(not pg_temp.has_cand('00000000-0000-0000-0000-000000002314', '00000000-0000-0000-0000-000000002311'),
  '추천인의 후보에도 나는 없다');
select ok(pg_temp.has_cand('00000000-0000-0000-0000-000000002311', '00000000-0000-0000-0000-000000002315'),
  '다른 사람의 추천으로 가입한 사람은 나와 무관해 후보에 나온다');
select ok(pg_temp.has_cand('00000000-0000-0000-0000-000000002313', '00000000-0000-0000-0000-000000002316'),
  '내 추천 상대도 추천 관계 없는 다른 사람은 그대로 후보로 받는다');

select * from finish();
rollback;

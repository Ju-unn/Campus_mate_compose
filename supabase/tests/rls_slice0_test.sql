-- 조각 0 RLS · 권한 회귀 검증. 기대값 기준은 docs/ERD.md §2 "사이클 B pgTAP 기대값의 기준".
-- RLS 는 틀려도 앱이 정상 동작하므로 남의 행과 클라이언트 쓰기가 실제로 막히는지 여기서 증명한다.
-- 로컬 스택에서 `supabase test db` 로 돌린다.
-- 트랜잭션 안에서만 돌고 rollback 으로 흔적을 남기지 않는다.
begin;

create extension if not exists pgtap with schema extensions;

select plan(22);

-- 준비 (postgres) -------------------------------------------------------------
-- 사용자 A = ...aa, 사용자 B = ...bb, 테스트 대학 = ...01

-- on_auth_user_created 트리거(조각 1a, handle_new_user_profile)가 auth.users insert 직후 도메인으로
-- university_email_domains 를 찾으므로, 그 행이 auth.users 보다 먼저 있어야 한다(2026-09-20 분석담당 리뷰).
insert into public.universities (id, name, region_group)
values ('00000000-0000-0000-0000-000000000001', '테스트대학교', 'seoul');

insert into public.university_email_domains (domain, university_id)
values ('test.ac.kr', '00000000-0000-0000-0000-000000000001');

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000aa', 'rls-a@test.ac.kr'),
  ('00000000-0000-0000-0000-0000000000bb', 'rls-b@test.ac.kr');

-- 1. profiles 제약 (ERD §3) ------------------------------------------------------

-- on_auth_user_created 트리거가 위 auth.users insert 때 이미 pending 행 2개를 만들어 뒀다
-- (2026-09-20 분석담당 리뷰 — 수동 insert 는 트리거 행과 PK 충돌해 on conflict do nothing 으로 바꾼다).
select lives_ok(
  $$insert into public.profiles (id, university_id) values
      ('00000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-000000000001'),
      ('00000000-0000-0000-0000-0000000000bb', '00000000-0000-0000-0000-000000000001')
    on conflict (id) do nothing$$,
  '온보딩 컬럼이 비어 있는 pending 프로필은 트리거가 만든다'
);

select throws_ok(
  $$update public.profiles set status = 'active'
     where id = '00000000-0000-0000-0000-0000000000aa'$$,
  '23514', null,
  '필수값 없이 active 로 바꾸면 check 위반이다'
);

select lives_ok(
  $$update public.profiles
       set nickname = '가나', gender = 'male',
           birth_year = 2002, height_cm = 178, status = 'active'
     where id = '00000000-0000-0000-0000-0000000000aa'$$,
  '필수값을 채우면 active 로 바꿀 수 있다'
);

update public.profiles set nickname = 'Abc'
 where id = '00000000-0000-0000-0000-0000000000bb';

select throws_ok(
  $$update public.profiles set nickname = 'aBC'
     where id = '00000000-0000-0000-0000-0000000000aa'$$,
  '23505', null,
  '대소문자만 다른 닉네임은 쓸 수 없다'
);

insert into public.profile_photos (profile_id, storage_path, position) values
  ('00000000-0000-0000-0000-0000000000aa', 'aa/0.jpg', 0),
  ('00000000-0000-0000-0000-0000000000aa', 'aa/1.jpg', 1),
  ('00000000-0000-0000-0000-0000000000bb', 'bb/0.jpg', 0);

-- 2. RLS · 권한 · Storage 의 모양 (ERD §2 · §9) -----------------------------------

select is_empty(
  $$select relname from pg_class
     where relnamespace = 'public'::regnamespace
       and relkind in ('r', 'p')
       and not relrowsecurity$$,
  'public 의 모든 테이블은 RLS 가 켜져 있다'
);

-- 함수 실행 권한 전수. 앱 역할(anon · authenticated)은 public 의 함수를 하나도 부를 수 없다 — PostgREST 가
-- public 함수를 /rpc 로 내놓으므로 revoke 를 빠뜨린 함수는 곧 앱에서 부를 수 있는 함수다(PUBLIC 에 준 권한도 잡힌다).
-- 새 함수의 revoke 를 빠뜨리면 여기서 그 함수 이름이 찍힌다. 일부러 여는 함수가 생기면 아래 빈 배열(허용 목록)에
-- 이 조회가 찍는 글자 그대로(예: 'some_function(uuid, text)') 적는다.
select is_empty(
  $$select p.oid::regprocedure::text
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and (has_function_privilege('anon', p.oid, 'execute')
            or has_function_privilege('authenticated', p.oid, 'execute'))
       and p.oid::regprocedure::text <> all (array[]::text[])
     order by 1$$,
  'anon · authenticated 가 실행할 수 있는 public 함수는 없다'
);

-- 표에 없는 권한(특히 anon · authenticated 의 insert · update · delete)이 붙거나
-- service_role 의 select · insert · update · delete 가 하나라도 빠지면 여기서 깨진다.
-- 테이블 · 시퀀스 단위(relacl)와 컬럼 단위(attacl, "테이블.컬럼" 으로 표시), PUBLIC 에 준 권한까지 본다.
-- 시퀀스(조각 1 student_verification_attempts_id_seq)는 권한을 모두 걷어 기대 행이 없다.
-- 모든 테이블의 anon · authenticated 쓰기 42501 은 이 검사로 보장하고, 아래 3 · 4 에서 대표로 확인한다.
-- 테이블이나 컬럼 grant 를 추가하면 이 기대값도 ERD §2 표대로 함께 고친다.
-- `supabase test db` 는 모든 조각의 마이그레이션이 올라간 DB 에서 도므로 조각 1 의 profile_private · student_verification_attempts 도 여기 들어간다.
select results_eq(
  $$select g.object_name collate "C" as object_name,
           g.grantee collate "C" as grantee,
           g.privilege_type collate "C" as privilege_type
      from (
        select c.relname::text as object_name,
               coalesce(r.rolname::text, 'PUBLIC') as grantee,
               a.privilege_type::text as privilege_type
          from pg_class c
          cross join lateral aclexplode(c.relacl) a
          left join pg_roles r on r.oid = a.grantee
         where c.relnamespace = 'public'::regnamespace
           and c.relkind in ('r', 'p', 'S')
        union all
        select c.relname::text || '.' || att.attname::text,
               coalesce(r.rolname::text, 'PUBLIC'),
               a.privilege_type::text
          from pg_class c
          join pg_attribute att on att.attrelid = c.oid and att.attnum > 0 and not att.attisdropped
          cross join lateral aclexplode(att.attacl) a
          left join pg_roles r on r.oid = a.grantee
         where c.relnamespace = 'public'::regnamespace
           and c.relkind in ('r', 'p', 'S')
      ) g
     where g.grantee in ('anon', 'authenticated', 'service_role', 'PUBLIC')
     order by g.object_name collate "C", g.grantee collate "C", g.privilege_type collate "C"$$,
  $$values
      ('acceptance_responses'::text collate "C", 'service_role'::text collate "C", 'DELETE'::text collate "C"),
      ('acceptance_responses', 'service_role', 'INSERT'),
      ('acceptance_responses', 'service_role', 'SELECT'),
      ('acceptance_responses', 'service_role', 'UPDATE'),
      ('admin_actions', 'service_role', 'INSERT'),
      ('admin_actions', 'service_role', 'SELECT'),
      ('admin_users', 'service_role', 'SELECT'),
      ('blocks', 'service_role', 'DELETE'),
      ('blocks', 'service_role', 'INSERT'),
      ('blocks', 'service_role', 'SELECT'),
      ('blocks', 'service_role', 'UPDATE'),
      ('card_decisions', 'service_role', 'DELETE'),
      ('card_decisions', 'service_role', 'INSERT'),
      ('card_decisions', 'service_role', 'SELECT'),
      ('card_decisions', 'service_role', 'UPDATE'),
      ('contact_blocks', 'service_role', 'DELETE'),
      ('contact_blocks', 'service_role', 'INSERT'),
      ('contact_blocks', 'service_role', 'SELECT'),
      ('contact_blocks', 'service_role', 'UPDATE'),
      ('daily_cards', 'service_role', 'DELETE'),
      ('daily_cards', 'service_role', 'INSERT'),
      ('daily_cards', 'service_role', 'SELECT'),
      ('daily_cards', 'service_role', 'UPDATE'),
      ('entitlements', 'authenticated', 'SELECT'),
      ('entitlements', 'service_role', 'DELETE'),
      ('entitlements', 'service_role', 'INSERT'),
      ('entitlements', 'service_role', 'SELECT'),
      ('entitlements', 'service_role', 'UPDATE'),
      ('faq', 'authenticated', 'SELECT'),
      ('faq', 'service_role', 'DELETE'),
      ('faq', 'service_role', 'INSERT'),
      ('faq', 'service_role', 'SELECT'),
      ('faq', 'service_role', 'UPDATE'),
      ('fortune_messages', 'service_role', 'INSERT'),
      ('fortune_messages', 'service_role', 'SELECT'),
      ('fortune_messages.active', 'service_role', 'UPDATE'),
      ('fortune_openings', 'service_role', 'INSERT'),
      ('fortune_openings', 'service_role', 'SELECT'),
      ('friend_reviews', 'service_role', 'DELETE'),
      ('friend_reviews', 'service_role', 'INSERT'),
      ('friend_reviews', 'service_role', 'SELECT'),
      ('friend_reviews', 'service_role', 'UPDATE'),
      ('graduate_verification_requests', 'service_role', 'DELETE'),
      ('graduate_verification_requests', 'service_role', 'INSERT'),
      ('graduate_verification_requests', 'service_role', 'SELECT'),
      ('graduate_verification_requests', 'service_role', 'UPDATE'),
      ('heart_task_submissions', 'authenticated', 'SELECT'),
      ('heart_task_submissions', 'service_role', 'DELETE'),
      ('heart_task_submissions', 'service_role', 'INSERT'),
      ('heart_task_submissions', 'service_role', 'SELECT'),
      ('heart_task_submissions', 'service_role', 'UPDATE'),
      ('heart_transactions', 'authenticated', 'SELECT'),
      ('heart_transactions', 'service_role', 'DELETE'),
      ('heart_transactions', 'service_role', 'INSERT'),
      ('heart_transactions', 'service_role', 'SELECT'),
      ('heart_transactions', 'service_role', 'UPDATE'),
      ('home_banners', 'service_role', 'DELETE'),
      ('home_banners', 'service_role', 'INSERT'),
      ('home_banners', 'service_role', 'SELECT'),
      ('home_banners', 'service_role', 'UPDATE'),
      -- 홈 매칭 누적 칸(2026-12-28): 읽기(home_stats) · 늘리기(matches 트리거)만. 줄은 마이그레이션이 한 번 만든다.
      ('home_counters', 'service_role', 'SELECT'),
      ('home_counters', 'service_role', 'UPDATE'),
      ('inquiries', 'service_role', 'DELETE'),
      ('inquiries', 'service_role', 'INSERT'),
      ('inquiries', 'service_role', 'SELECT'),
      ('inquiries', 'service_role', 'UPDATE'),
      ('match_participants', 'authenticated', 'SELECT'),
      ('match_participants', 'service_role', 'DELETE'),
      ('match_participants', 'service_role', 'INSERT'),
      ('match_participants', 'service_role', 'SELECT'),
      ('match_participants', 'service_role', 'UPDATE'),
      ('matches', 'authenticated', 'SELECT'),
      ('matches', 'service_role', 'DELETE'),
      ('matches', 'service_role', 'INSERT'),
      ('matches', 'service_role', 'SELECT'),
      ('matches', 'service_role', 'UPDATE'),
      ('messages', 'authenticated', 'SELECT'),
      ('messages', 'service_role', 'DELETE'),
      ('messages', 'service_role', 'INSERT'),
      ('messages', 'service_role', 'SELECT'),
      ('messages', 'service_role', 'UPDATE'),
      ('notification_settings', 'authenticated', 'SELECT'),
      ('notification_settings', 'service_role', 'DELETE'),
      ('notification_settings', 'service_role', 'INSERT'),
      ('notification_settings', 'service_role', 'SELECT'),
      ('notification_settings', 'service_role', 'UPDATE'),
      ('notifications', 'service_role', 'DELETE'),
      ('notifications', 'service_role', 'INSERT'),
      ('notifications', 'service_role', 'SELECT'),
      ('notifications', 'service_role', 'UPDATE'),
      ('paid_card_offers', 'service_role', 'DELETE'),
      ('paid_card_offers', 'service_role', 'INSERT'),
      ('paid_card_offers', 'service_role', 'SELECT'),
      ('paid_card_offers', 'service_role', 'UPDATE'),
      ('pair_game_answers', 'service_role', 'INSERT'),
      ('pair_game_answers', 'service_role', 'SELECT'),
      ('pair_game_questions', 'service_role', 'INSERT'),
      ('pair_game_questions', 'service_role', 'SELECT'),
      ('pair_game_questions.active', 'service_role', 'UPDATE'),
      ('pair_games', 'service_role', 'INSERT'),
      ('pair_games', 'service_role', 'SELECT'),
      ('pair_games', 'service_role', 'UPDATE'),
      ('pending_pushes', 'service_role', 'DELETE'),
      ('pending_pushes', 'service_role', 'INSERT'),
      ('pending_pushes', 'service_role', 'SELECT'),
      ('phone_verifications', 'service_role', 'DELETE'),
      ('phone_verifications', 'service_role', 'INSERT'),
      ('phone_verifications', 'service_role', 'SELECT'),
      ('phone_verifications', 'service_role', 'UPDATE'),
      ('poll_comment_aliases', 'service_role', 'DELETE'),
      ('poll_comment_aliases', 'service_role', 'INSERT'),
      ('poll_comment_aliases', 'service_role', 'SELECT'),
      ('poll_comment_aliases', 'service_role', 'UPDATE'),
      ('poll_comments', 'service_role', 'DELETE'),
      ('poll_comments', 'service_role', 'INSERT'),
      ('poll_comments', 'service_role', 'SELECT'),
      ('poll_comments', 'service_role', 'UPDATE'),
      ('poll_votes', 'service_role', 'DELETE'),
      ('poll_votes', 'service_role', 'INSERT'),
      ('poll_votes', 'service_role', 'SELECT'),
      ('poll_votes', 'service_role', 'UPDATE'),
      ('polls', 'service_role', 'DELETE'),
      ('polls', 'service_role', 'INSERT'),
      ('polls', 'service_role', 'SELECT'),
      ('polls', 'service_role', 'UPDATE'),
      ('profile_avatars', 'authenticated', 'SELECT'),
      ('profile_avatars', 'service_role', 'DELETE'),
      ('profile_avatars', 'service_role', 'INSERT'),
      ('profile_avatars', 'service_role', 'SELECT'),
      ('profile_avatars', 'service_role', 'UPDATE'),
      ('profile_photos', 'authenticated', 'SELECT'),
      ('profile_photos', 'service_role', 'DELETE'),
      ('profile_photos', 'service_role', 'INSERT'),
      ('profile_photos', 'service_role', 'SELECT'),
      ('profile_photos', 'service_role', 'UPDATE'),
      ('profile_private', 'service_role', 'DELETE'),
      ('profile_private', 'service_role', 'INSERT'),
      ('profile_private', 'service_role', 'SELECT'),
      ('profile_private', 'service_role', 'UPDATE'),
      ('profile_private.profile_id', 'authenticated', 'SELECT'),
      ('profile_vectors', 'service_role', 'DELETE'),
      ('profile_vectors', 'service_role', 'INSERT'),
      ('profile_vectors', 'service_role', 'SELECT'),
      ('profile_vectors', 'service_role', 'UPDATE'),
      ('profiles', 'authenticated', 'SELECT'),
      ('profiles', 'service_role', 'DELETE'),
      ('profiles', 'service_role', 'INSERT'),
      ('profiles', 'service_role', 'SELECT'),
      ('profiles', 'service_role', 'UPDATE'),
      ('purchases', 'authenticated', 'SELECT'),
      ('purchases', 'service_role', 'DELETE'),
      ('purchases', 'service_role', 'INSERT'),
      ('purchases', 'service_role', 'SELECT'),
      ('purchases', 'service_role', 'UPDATE'),
      ('push_tokens', 'service_role', 'DELETE'),
      ('push_tokens', 'service_role', 'INSERT'),
      ('push_tokens', 'service_role', 'SELECT'),
      ('push_tokens', 'service_role', 'UPDATE'),
      ('referrals', 'service_role', 'DELETE'),
      ('referrals', 'service_role', 'INSERT'),
      ('referrals', 'service_role', 'SELECT'),
      ('referrals', 'service_role', 'UPDATE'),
      ('region_group_settings', 'authenticated', 'SELECT'),
      ('region_group_settings', 'service_role', 'DELETE'),
      ('region_group_settings', 'service_role', 'INSERT'),
      ('region_group_settings', 'service_role', 'SELECT'),
      ('region_group_settings', 'service_role', 'UPDATE'),
      ('reports', 'service_role', 'DELETE'),
      ('reports', 'service_role', 'INSERT'),
      ('reports', 'service_role', 'SELECT'),
      ('reports', 'service_role', 'UPDATE'),
      ('school_email_claims', 'service_role', 'DELETE'),
      ('school_email_claims', 'service_role', 'INSERT'),
      ('school_email_claims', 'service_role', 'SELECT'),
      ('school_email_claims', 'service_role', 'UPDATE'),
      ('signup_blocks', 'service_role', 'DELETE'),
      ('signup_blocks', 'service_role', 'INSERT'),
      ('signup_blocks', 'service_role', 'SELECT'),
      ('signup_blocks', 'service_role', 'UPDATE'),
      ('student_verification_attempts', 'service_role', 'DELETE'),
      ('student_verification_attempts', 'service_role', 'INSERT'),
      ('student_verification_attempts', 'service_role', 'SELECT'),
      ('student_verification_attempts', 'service_role', 'UPDATE'),
      ('survey_answers', 'authenticated', 'SELECT'),
      ('survey_answers', 'service_role', 'DELETE'),
      ('survey_answers', 'service_role', 'INSERT'),
      ('survey_answers', 'service_role', 'SELECT'),
      ('survey_answers', 'service_role', 'UPDATE'),
      ('taste_words', 'service_role', 'INSERT'),
      ('taste_words', 'service_role', 'SELECT'),
      ('universities', 'anon', 'SELECT'),
      ('universities', 'authenticated', 'SELECT'),
      ('universities', 'service_role', 'DELETE'),
      ('universities', 'service_role', 'INSERT'),
      ('universities', 'service_role', 'SELECT'),
      ('universities', 'service_role', 'UPDATE'),
      ('university_email_domains', 'anon', 'SELECT'),
      ('university_email_domains', 'authenticated', 'SELECT'),
      ('university_email_domains', 'service_role', 'DELETE'),
      ('university_email_domains', 'service_role', 'INSERT'),
      ('university_email_domains', 'service_role', 'SELECT'),
      ('university_email_domains', 'service_role', 'UPDATE'),
      ('unknown_email_domain_attempts', 'service_role', 'DELETE'),
      ('unknown_email_domain_attempts', 'service_role', 'INSERT'),
      ('unknown_email_domain_attempts', 'service_role', 'SELECT'),
      ('unknown_email_domain_attempts', 'service_role', 'UPDATE'),
      ('user_consents', 'service_role', 'INSERT'),
      ('user_consents', 'service_role', 'SELECT'),
      ('withdrawal_reasons', 'service_role', 'INSERT'),
      ('withdrawal_reasons', 'service_role', 'SELECT')$$,
  'anon · authenticated · service_role 권한은 ERD §2 표대로다(조각2 신규 테이블 포함)'
);

-- 사진 업로드 · 조회는 서명 URL 로만 한다. 버킷이 늘어도 storage.objects 정책은 두지 않는다(ERD §9).
select is(
  (select public from storage.buckets where id = 'profile-photos'),
  false,
  'profile-photos 버킷은 비공개다'
);

select is_empty(
  $$select policyname from pg_policies
     where schemaname = 'storage'
       and tablename = 'objects'$$,
  'storage.objects 에는 정책이 없다'
);

-- 3. authenticated (사용자 A) --------------------------------------------------

set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000aa", "role": "authenticated"}';

select results_eq(
  $$select id from public.profiles$$,
  $$values ('00000000-0000-0000-0000-0000000000aa'::uuid)$$,
  'A 는 profiles 에서 본인 행만 본다'
);

select results_eq(
  $$select storage_path from public.profile_photos order by position$$,
  $$values ('aa/0.jpg'), ('aa/1.jpg')$$,
  'A 는 profile_photos 에서 본인 사진만 본다'
);

select isnt_empty(
  $$select 1 from public.universities$$,
  'authenticated 는 학교 목록을 읽는다'
);

select throws_ok(
  $$insert into public.profile_photos (profile_id, storage_path, position)
    values ('00000000-0000-0000-0000-0000000000aa', 'aa/2.jpg', 2)$$,
  '42501', null,
  'A 도 본인 사진 행을 직접 insert 할 수 없다'
);

select throws_ok(
  $$update public.profiles set status = 'suspended'
     where id = '00000000-0000-0000-0000-0000000000aa'$$,
  '42501', null,
  'A 도 본인 프로필을 직접 update 할 수 없다 (status 우회 차단)'
);

select throws_ok(
  $$delete from public.profile_photos
     where profile_id = '00000000-0000-0000-0000-0000000000aa'$$,
  '42501', null,
  'A 도 본인 사진 행을 직접 delete 할 수 없다'
);

-- 4. anon (로그인 전) ---------------------------------------------------------

set local role anon;
set local request.jwt.claims to '{"role": "anon"}';

select isnt_empty(
  $$select 1 from public.universities$$,
  'anon 은 학교 목록을 읽는다'
);

select isnt_empty(
  $$select 1 from public.university_email_domains$$,
  'anon 은 메일 도메인을 읽는다'
);

select throws_ok(
  $$select 1 from public.profiles$$,
  '42501', null,
  'anon 은 profiles 를 읽을 수 없다'
);

select throws_ok(
  $$select 1 from public.profile_photos$$,
  '42501', null,
  'anon 은 profile_photos 를 읽을 수 없다'
);

select throws_ok(
  $$insert into public.university_email_domains (domain, university_id)
    values ('evil.ac.kr', '00000000-0000-0000-0000-000000000001')$$,
  '42501', null,
  'anon 은 메일 도메인 화이트리스트에 쓸 수 없다'
);

-- 5. 탈퇴 cascade (postgres) ----------------------------------------------------

reset role;

delete from auth.users where id = '00000000-0000-0000-0000-0000000000aa';

select is_empty(
  $$select 1 from public.profiles where id = '00000000-0000-0000-0000-0000000000aa'$$,
  '계정을 지우면 프로필도 지워진다'
);

-- Storage 파일은 cascade 로 지워지지 않는다. 파일 삭제는 FastAPI 몫이다(ERD §3).
select is_empty(
  $$select 1 from public.profile_photos where profile_id = '00000000-0000-0000-0000-0000000000aa'$$,
  '계정을 지우면 사진 행도 지워진다'
);

select * from finish();
rollback;

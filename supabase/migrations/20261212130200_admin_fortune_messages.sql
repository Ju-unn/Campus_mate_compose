-- 관리자 「포춘쿠키 쪽지」(12-12 사용자 결정: 넣기 + 끄기/켜기만, 지우기 · 글 고치기 없음).
-- 바꾸기와 작업 기록(admin_actions)을 한 함수 · 한 트랜잭션에서 한다(admin_create_notice 와 같은 방식).
-- 서버: backend/app/admin/fortune_messages.py · 시험: supabase/tests/admin_fortune_messages_test.sql · rls_slice0_test.sql(권한 목록)

-- 서버가 쓰는 만큼만 더한다: 넣기와 active 칸 바꾸기. 번호 · 주제 · 한마디 · 설명은 고치지 못한다.
grant insert on table public.fortune_messages to service_role;
grant update (active) on table public.fortune_messages to service_role;

-- 관리자 쓰기끼리 줄 세우는 열쇠(두 함수가 같이 쓴다). 두 관리자가 같은 번호를 고르거나, 동시에 꺼서 바닥 아래로 내려가지 않게 한다.
-- lock table(share row exclusive) 대신 advisory lock 을 쓴다: lock table 은 표 단위 update · delete · truncate 권한이 있어야
-- 잡히는데(칸 단위 update (active) 는 치지 않는다) service_role 에 표 단위 update 를 주면 글까지 고칠 수 있게 된다.
-- advisory lock 은 표를 잠그지 않으니 깨기의 FK 확인 · 읽기도 막지 않는다.
-- READ COMMITTED 라 기다린 쪽은 먼저 온 쪽이 커밋한 뒤의 새 스냅샷으로 번호 · 켜진 수를 본다.

create function public.admin_create_fortune_message(
  p_admin uuid, p_topic text, p_headline text, p_body text, p_ip inet
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_floor smallint;
  v_id smallint;
begin
  perform public.admin_assert(p_admin);

  -- 주제마다 번호 칸 바닥+1 ~ 바닥+99(설계서 부록 A 의 1xx · 2xx · 3xx · 4xx 를 잇는다).
  v_floor := case p_topic when 'talk' then 100 when 'heart' then 200 when 'meet' then 300 when 'me' then 400 end;
  if v_floor is null then
    raise exception 'unknown topic' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('fortune_messages:admin_write', 0));

  select coalesce(max(m.id), v_floor) + 1 into v_id
    from public.fortune_messages m
   where m.id between v_floor + 1 and v_floor + 99;
  if v_id > v_floor + 99 then
    raise exception 'topic full' using errcode = 'CM409';
  end if;

  insert into public.fortune_messages (id, topic, headline, body)
  values (v_id, p_topic, p_headline, p_body);

  insert into public.admin_actions (admin_user_id, action, target_type, target_id, before, after, reason, ip)
  values (p_admin, 'fortune_message_create', 'fortune_message', v_id::text, null,
          jsonb_build_object('topic', p_topic, 'headline', p_headline, 'body', p_body), null, p_ip);

  return jsonb_build_object('id', v_id);
end;
$$;

comment on function public.admin_create_fortune_message(uuid, text, text, text, inet) is
  '관리자 쪽지 넣기(켜진 채로) + 작업 기록(fortune_message_create). 번호는 주제 칸의 다음 번호, 칸이 차면 CM409 topic full';

create function public.admin_set_fortune_message_active(p_admin uuid, p_id smallint, p_active boolean, p_ip inet)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  -- 켜진 쪽지가 이 수 이하면 더 끄지 못한다. 깨기(backend/app/fortune/picker.py)는 내 최근 (켜진 수 − 1)번을 피하므로
  -- 30개면 한 사람에게 29일(약 한 달) 동안 같은 쪽지가 안 나온다. 0개가 되면 깨기가 500 이다. 이 값은 여기 한 곳에만 둔다.
  c_min_active constant integer := 30;
  v_before boolean;
begin
  perform public.admin_assert(p_admin);
  perform pg_advisory_xact_lock(hashtextextended('fortune_messages:admin_write', 0));

  select m.active into v_before from public.fortune_messages m where m.id = p_id;
  if not found then
    raise exception 'not found' using errcode = 'CM404';
  end if;

  -- 이미 그 상태면 바꾸지도 기록하지도 않는다(두 번 눌러도 안전).
  if v_before = p_active then
    return jsonb_build_object('id', p_id, 'active', p_active);
  end if;

  if not p_active and (select count(*) from public.fortune_messages m where m.active) <= c_min_active then
    raise exception 'too few active' using errcode = 'CM409';
  end if;

  update public.fortune_messages set active = p_active where id = p_id;

  insert into public.admin_actions (admin_user_id, action, target_type, target_id, before, after, reason, ip)
  values (p_admin, case when p_active then 'fortune_message_enable' else 'fortune_message_disable' end,
          'fortune_message', p_id::text, jsonb_build_object('active', v_before), jsonb_build_object('active', p_active),
          null, p_ip);

  return jsonb_build_object('id', p_id, 'active', p_active);
end;
$$;

comment on function public.admin_set_fortune_message_active(uuid, smallint, boolean, inet) is
  '관리자 쪽지 끄기 · 켜기 + 작업 기록(fortune_message_disable · enable). 같은 상태면 그대로, 켜진 수 30 이하에서 끄면 CM409 too few active';

revoke all on function public.admin_create_fortune_message(uuid, text, text, text, inet) from public, anon, authenticated;
revoke all on function public.admin_set_fortune_message_active(uuid, smallint, boolean, inet) from public, anon, authenticated;
grant execute on function public.admin_create_fortune_message(uuid, text, text, text, inet) to service_role;
grant execute on function public.admin_set_fortune_message_active(uuid, smallint, boolean, inet) to service_role;

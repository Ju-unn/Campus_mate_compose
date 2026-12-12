-- 관리자 「우리 통할까?」 질문(12-12 사용자 결정: 넣기 + 끄기/켜기만, 지우기 · 글 고치기 없음).
-- 바꾸기와 작업 기록(admin_actions)을 한 함수 · 한 트랜잭션에서 한다(admin_create_fortune_message 와 같은 방식).
-- 서버: backend/app/admin/pair_game_questions.py · 시험: supabase/tests/admin_pair_game_questions_test.sql
--   · pair_game_test.sql(표 권한 7 · 7-1) · rls_slice0_test.sql(권한 목록)

-- 서버가 쓰는 만큼만 더한다: 넣기와 active 칸 바꾸기. 번호 · 주제 · A · B 는 고치지 못한다(20261212140100 은 읽기만 준다).
grant insert on table public.pair_game_questions to service_role;
grant update (active) on table public.pair_game_questions to service_role;

-- 관리자 쓰기끼리 주제 단위로 줄 세우는 열쇠(두 함수가 같이 쓴다). 두 관리자가 같은 번호를 고르거나, 같은 주제를 동시에 꺼서
-- 바닥 아래로 내려가지 않게 한다. lock table 대신 advisory lock 인 이유는 20261212130200(포춘쿠키 쪽지)과 같다 —
-- lock table 은 표 단위 update 권한이 있어야 잡히는데, 그걸 service_role 에 주면 글까지 고칠 수 있게 된다.
-- 열쇠 앞 숫자는 start_pair_game 의 hashtext('pair_game') 와 다른 이름으로 나눈다.
-- READ COMMITTED 라 기다린 쪽은 먼저 온 쪽이 커밋한 뒤의 새 스냅샷으로 번호 · 켜진 수를 본다.

create function public.admin_create_pair_game_question(
  p_admin uuid, p_topic text, p_option_a text, p_option_b text, p_ip inet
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

  -- 주제마다 번호 칸 바닥+1 ~ 바닥+99(20261212140100 의 주제 번호 × 100 + 순번, 서버 chat/pair_game.TOPICS 순서).
  v_floor := case p_topic when 'date' then 100 when 'food' then 200 when 'rest' then 300 when 'habit' then 400
                          when 'love' then 500 end;
  if v_floor is null then
    raise exception 'unknown topic' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext('pair_game_question_admin'), hashtext(p_topic));

  -- 꺼진 질문 번호도 다시 쓰지 않는다(지난 게임이 번호로 이어져 있다).
  select coalesce(max(q.id), v_floor) + 1 into v_id
    from public.pair_game_questions q
   where q.id between v_floor + 1 and v_floor + 99;
  if v_id > v_floor + 99 then
    raise exception 'topic full' using errcode = 'CM409';
  end if;

  insert into public.pair_game_questions (id, topic, option_a, option_b)
  values (v_id, p_topic, p_option_a, p_option_b);

  insert into public.admin_actions (admin_user_id, action, target_type, target_id, before, after, reason, ip)
  values (p_admin, 'pair_game_question_create', 'pair_game_question', v_id::text, null,
          jsonb_build_object('topic', p_topic, 'option_a', p_option_a, 'option_b', p_option_b), null, p_ip);

  return jsonb_build_object('id', v_id, 'topic', p_topic, 'option_a', p_option_a, 'option_b', p_option_b, 'active', true);
end;
$$;

comment on function public.admin_create_pair_game_question(uuid, text, text, text, inet) is
  '관리자 질문 넣기(켜진 채로) + 작업 기록(pair_game_question_create). 번호는 주제 칸의 다음 번호, 칸이 차면 CM409 topic full';

create function public.admin_set_pair_game_question_active(p_admin uuid, p_id smallint, p_active boolean, p_ip inet)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  -- 주제의 켜진 질문이 이 수 이하면 더 끄지 못한다(12-12 사용자 결정 5). 게임은 주제마다 켜진 질문 하나를 고르고
  -- (backend/app/chat/pair_game.pick_questions) 최근에 본 질문을 피하므로, 주제마다 몇 개는 남겨 둔다. 이 값은 여기 한 곳에만 둔다.
  c_min_active constant integer := 5;
  v_topic text;
  v_before boolean;
  v_option_a text;
  v_option_b text;
begin
  perform public.admin_assert(p_admin);

  -- 주제는 바뀌지 않는다(service_role 은 active 칸만 고친다) — 먼저 읽어 그 주제 열쇠로 줄 세운다.
  select q.topic into v_topic from public.pair_game_questions q where q.id = p_id;
  if not found then
    raise exception 'not found' using errcode = 'CM404';
  end if;

  perform pg_advisory_xact_lock(hashtext('pair_game_question_admin'), hashtext(v_topic));

  -- 줄을 선 뒤 새 문장으로 다시 읽는다 — 기다리는 동안 다른 관리자가 바꾼 상태를 본다.
  select q.active, q.option_a, q.option_b into v_before, v_option_a, v_option_b
    from public.pair_game_questions q where q.id = p_id;

  -- 이미 그 상태면 바꾸지도 기록하지도 않는다(두 번 눌러도 안전, 12-12 대장 결정 — 포춘쿠키 쪽지와 같다).
  if v_before <> p_active then
    if not p_active and (select count(*) from public.pair_game_questions q
                          where q.topic = v_topic and q.active) <= c_min_active then
      raise exception 'too few active' using errcode = 'CM409';
    end if;

    update public.pair_game_questions set active = p_active where id = p_id;

    insert into public.admin_actions (admin_user_id, action, target_type, target_id, before, after, reason, ip)
    values (p_admin, case when p_active then 'pair_game_question_activate' else 'pair_game_question_deactivate' end,
            'pair_game_question', p_id::text, jsonb_build_object('active', v_before), jsonb_build_object('active', p_active),
            null, p_ip);
  end if;

  return jsonb_build_object('id', p_id, 'topic', v_topic, 'option_a', v_option_a, 'option_b', v_option_b, 'active', p_active);
end;
$$;

comment on function public.admin_set_pair_game_question_active(uuid, smallint, boolean, inet) is
  '관리자 질문 끄기 · 켜기 + 작업 기록(pair_game_question_deactivate · activate). 같은 상태면 그대로, 주제의 켜진 수 5 이하에서 끄면 CM409 too few active';

revoke all on function public.admin_create_pair_game_question(uuid, text, text, text, inet) from public, anon, authenticated;
revoke all on function public.admin_set_pair_game_question_active(uuid, smallint, boolean, inet) from public, anon, authenticated;
grant execute on function public.admin_create_pair_game_question(uuid, text, text, text, inet) to service_role;
grant execute on function public.admin_set_pair_game_question_active(uuid, smallint, boolean, inet) to service_role;

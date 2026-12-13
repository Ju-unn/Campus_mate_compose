-- 우리 통할까?(12-12 설계서 2026-12-12-pair-game-design.md §3 · §4): 매칭된 두 사람이 채팅방에서 질문 5개에 각자 답하고,
-- 둘 다 끝나면 같은 답만 모은 결과와 하트 5개씩. 규칙 4개(한 방 한 판 · 하트 한 주 3판 · 시작 한 주 3번 · 참여는 안 막음)는
-- 12-12 사용자 확정.
-- 세 표 모두 FastAPI(service_role) 전용 — 답은 서버만 읽는다(RLS 켜고 정책 없음, Realtime 발행에 넣지 않는다).
-- 시작 · 끝내기는 아래 함수 2개가 게임 · 답 · 시스템 줄 · 하트를 한 트랜잭션에서 한다(cast_poll_vote 방식).
-- 나감 · 차단 · 대화 닫힘 확인은 서버가 함수를 부르기 전에 한다(backend/app/chat/router.py _guard_writable).
-- 시험: supabase/tests/pair_game_test.sql

create table public.pair_game_questions (
  -- 주제 번호 × 100 + 순번: date 101–120 · food 201–220 · rest 301–320 · habit 401–420 · love 501–520(설계서 부록).
  id smallint primary key,
  topic text not null check (topic in ('date', 'food', 'rest', 'habit', 'love')),
  option_a text not null check (char_length(option_a) between 1 and 20),
  option_b text not null check (char_length(option_b) between 1 and 20),
  -- 끄면 새로 고를 후보에서만 빠진다. 지난 게임은 번호로 이어져 그대로 읽힌다.
  active boolean not null default true
);

comment on table public.pair_game_questions is '우리 통할까? 질문(A vs B). FastAPI 전용, 클라이언트 접근 없음';

create table public.pair_games (
  id uuid primary key default gen_random_uuid(),
  -- unique = 한 방 한 판. 같은 방 두 번째 시작은 23505 → 서버 409(PAIR_GAME_STARTED).
  match_id uuid not null unique references public.matches (id) on delete cascade,
  -- 탈퇴 · 계정 정리가 profiles 를 지울 때 막지 않게 cascade(match_participants 와 같다).
  started_by uuid not null references public.profiles (id) on delete cascade,
  question_ids smallint[] not null check (cardinality(question_ids) = 5),
  created_at timestamptz not null default now(),
  -- created_at + 3일. 지나면 닫힌 게임 — 상태는 서버가 계산하고 따로 저장하지 않는다.
  expires_at timestamptz not null,
  finished_at timestamptz,
  -- 24시간 알림을 보낸 시각(/batch/chat-gate 가 한 번만 보낸다).
  reminded_at timestamptz
);

-- 외래키 인덱스 겸 한 주 시작 횟수(start_pair_game)를 센다.
create index pair_games_started_by_index on public.pair_games (started_by, created_at);

comment on table public.pair_games is '우리 통할까? 게임(방당 한 판). FastAPI 전용, 클라이언트 접근 없음';

create table public.pair_game_answers (
  game_id uuid not null references public.pair_games (id) on delete cascade,
  profile_id uuid not null references public.profiles (id) on delete cascade,
  question_id smallint not null references public.pair_game_questions (id),
  choice text not null check (choice in ('a', 'b')),
  created_at timestamptz not null default now(),
  -- 한 사람이 한 게임에 두 번 답하지 못한다(23505 → 서버 409 PAIR_GAME_ALREADY_ANSWERED).
  primary key (game_id, profile_id, question_id)
);

-- 외래키 인덱스 겸 「본 질문」을 최근 순으로 읽는다(서버 fetch_pair_game_seen).
create index pair_game_answers_profile_id_index on public.pair_game_answers (profile_id, created_at desc);
-- 외래키 인덱스. 질문을 지울 일이 생기면 이 인덱스로 참조를 찾는다.
create index pair_game_answers_question_id_index on public.pair_game_answers (question_id);

comment on table public.pair_game_answers is
  '우리 통할까? 답. 서버만 읽는다 — 방 응답에는 같은 답만 싣는다. 매칭 · 추천 · 통계에 쓰지 않는다';

alter table public.pair_game_questions enable row level security;
alter table public.pair_games enable row level security;
alter table public.pair_game_answers enable row level security;

-- 정책 없음 = 앱(anon · authenticated)은 존재도 모른다. service_role 은 필요한 만큼만.
revoke all on table public.pair_game_questions from anon, authenticated, service_role;
revoke all on table public.pair_games from anon, authenticated, service_role;
revoke all on table public.pair_game_answers from anon, authenticated, service_role;
-- 관리자 질문 넣기 · 끄기/켜기 권한(insert · update (active))은 그 함수와 함께 20261212140200 이 더한다.
grant select on table public.pair_game_questions to service_role;
-- update = finished_at(함수) · reminded_at(배치 알림).
grant select, insert, update on table public.pair_games to service_role;
grant select, insert on table public.pair_game_answers to service_role;

-- 시작 줄 · 결과 줄. 옛 앱은 모르는 kind 를 건너뛴다(MessageKind.fromWire → null).
-- check 는 drop + add 한 문장이라 사이에 빈틈이 없다. 기존 줄 검사로 표가 잠깐 잠기므로 잠금은 오래 기다리지 않는다
-- (lock_timeout 5초, 20261123170000 과 같은 이유 — 못 잡으면 아무것도 안 바뀐 채 실패하니 다시 적용하면 된다).
do $$
begin
  perform set_config('lock_timeout', '5s', true);

  alter table public.messages
    drop constraint messages_kind_check,
    add constraint messages_kind_check check (kind in ('text', 'left', 'trust_accept', 'pair_game', 'pair_game_result'));
end;
$$;

comment on column public.messages.kind is
  'text=사람이 쓴 말풍선 / left=나감 / trust_accept=한쪽 수락 / pair_game=우리 통할까? 시작 / pair_game_result=우리 통할까? 결과. sender_id 는 그 일을 한 사람';

-- 질문 100개 — 설계서 부록 초안 그대로(사용자 검토 전). 「X 좋다 vs 싫다」 처럼 B 가 짧은 줄은 B 도 혼자 읽히게 쓴다
-- (부록 마지막 문단: 116 · 203 · 211 · 315 · 509 · 511 · 519 · 520).
insert into public.pair_game_questions (id, topic, option_a, option_b) values
  (101, 'date', '첫 데이트 밥', '카페'),
  (102, 'date', '영화관', '전시회'),
  (103, 'date', '낮 데이트', '밤 데이트'),
  (104, 'date', '공원 산책', '놀이공원'),
  (105, 'date', '맛집 줄 서기', '근처 아무 데나'),
  (106, 'date', '사진 많이 찍기', '눈으로 담기'),
  (107, 'date', '코스 짜 오기', '만나서 정하기'),
  (108, 'date', '방탈출', '보드게임 카페'),
  (109, 'date', '실내 데이트', '바깥 데이트'),
  (110, 'date', '새로운 곳', '단골집'),
  (111, 'date', '공연 보기', '공방 체험'),
  (112, 'date', '기념일 챙기기', '평소에 잘하기'),
  (113, 'date', '깜짝 선물', '물어보고 선물'),
  (114, 'date', '손편지', '긴 메시지'),
  (115, 'date', '동네 데이트', '멀리 나들이'),
  (116, 'date', '커플템 좋다', '커플템 부끄럽다'),
  (117, 'date', '데이트 비용 번갈아', '함께 모아서'),
  (118, 'date', '비 오는 날 실내', '우산 쓰고 산책'),
  (119, 'date', '야경 보기', '일출 보기'),
  (120, 'date', '노래방 데이트', '볼링 데이트'),
  (201, 'food', '짜장면', '짬뽕'),
  (202, 'food', '부먹', '찍먹'),
  (203, 'food', '민트초코 좋다', '민트초코 싫다'),
  (204, 'food', '치킨', '피자'),
  (205, 'food', '아침밥 꼭', '건너뛰기'),
  (206, 'food', '매운맛', '순한 맛'),
  (207, 'food', '라면에 계란 넣기', '안 넣기'),
  (208, 'food', '학식', '학교 앞 식당'),
  (209, 'food', '아메리카노', '달달한 라떼'),
  (210, 'food', '떡볶이', '김밥'),
  (211, 'food', '디저트 배 따로 있다', '디저트 배 따로 없다'),
  (212, 'food', '회', '고기'),
  (213, 'food', '야식 먹기', '참기'),
  (214, 'food', '새 메뉴 도전', '늘 먹던 것'),
  (215, 'food', '혼밥 괜찮다', '같이 먹어야 맛'),
  (216, 'food', '콜라', '사이다'),
  (217, 'food', '붕어빵 팥', '슈크림'),
  (218, 'food', '국물 요리', '볶음 요리'),
  (219, 'food', '빵', '떡'),
  (220, 'food', '배달', '포장'),
  (301, 'rest', '바다', '산'),
  (302, 'rest', '여행은 계획', '즉흥'),
  (303, 'rest', '쉬는 날 집', '밖'),
  (304, 'rest', '국내 여행', '해외 여행'),
  (305, 'rest', '호텔', '감성 숙소'),
  (306, 'rest', '기차 여행', '비행기 여행'),
  (307, 'rest', '늦잠', '일찍 일어나 놀기'),
  (308, 'rest', '여름', '겨울'),
  (309, 'rest', '봄', '가을'),
  (310, 'rest', '축제', '조용한 곳'),
  (311, 'rest', '캠핑', '호캉스'),
  (312, 'rest', '혼자 여행', '같이 여행'),
  (313, 'rest', '유명한 곳', '숨은 곳'),
  (314, 'rest', '사진 남기기', '기념품 사기'),
  (315, 'rest', '비 오는 날 좋다', '비 오는 날 싫다'),
  (316, 'rest', '노래방', 'PC방'),
  (317, 'rest', '운동하며 쉬기', '누워서 쉬기'),
  (318, 'rest', '드라마 정주행', '영화 한 편'),
  (319, 'rest', '시험 끝난 날 놀기', '푹 자기'),
  (320, 'rest', '눈 오는 날 나가기', '창밖 구경'),
  (401, 'habit', '아침형', '저녁형'),
  (402, 'habit', '답장은 바로', '천천히'),
  (403, 'habit', '전화', '메시지'),
  (404, 'habit', '알람 한 번', '여러 번'),
  (405, 'habit', '방 정리 바로', '몰아서'),
  (406, 'habit', '약속 10분 일찍', '딱 맞춰'),
  (407, 'habit', '과제 미리', '마감 직전'),
  (408, 'habit', '고양이', '강아지'),
  (409, 'habit', '샤워 아침', '밤'),
  (410, 'habit', '메모 꼼꼼히', '머리로 기억'),
  (411, 'habit', '단톡방 알림 켜기', '끄기'),
  (412, 'habit', '도서관 공부', '카페 공부'),
  (413, 'habit', '가까운 거리 걷기', '타기'),
  (414, 'habit', '겨울에도 아이스', '따뜻한 음료'),
  (415, 'habit', '새 물건 바로 쓰기', '아껴 두기'),
  (416, 'habit', '사진첩 정리', '그냥 쌓기'),
  (417, 'habit', '운동은 아침', '저녁'),
  (418, 'habit', '자기 전 폰', '책'),
  (419, 'habit', '장보기 목록', '그때그때'),
  (420, 'habit', '이어폰 늘 끼기', '가끔'),
  (501, 'love', '먼저 연락하는 편', '기다리는 편'),
  (502, 'love', '말로 표현', '행동으로 표현'),
  (503, 'love', '다투면 바로 풀기', '시간 두고 풀기'),
  (504, 'love', '친구 같은 연인', '설레는 연인'),
  (505, 'love', '주말마다 만나기', '하루는 각자'),
  (506, 'love', '연애 공개', '조용히'),
  (507, 'love', '애칭 부르기', '이름 부르기'),
  (508, 'love', '고민 털어놓기', '혼자 정리하기'),
  (509, 'love', '깜짝 이벤트 좋다', '이벤트는 미리 알고 싶다'),
  (510, 'love', '첫인상', '알아 가는 매력'),
  (511, 'love', '칭찬받을 때 더 좋다', '칭찬할 때 더 좋다'),
  (512, 'love', '연락 횟수 맞추기', '각자 편하게'),
  (513, 'love', '100일 챙기기', '1년만 챙기기'),
  (514, 'love', '데이트 코스 짜는 쪽', '따라가는 쪽'),
  (515, 'love', '같은 취미', '서로 다른 취미'),
  (516, 'love', '길게 통화', '짧게 자주'),
  (517, 'love', '친구들에게 소개 빨리', '천천히'),
  (518, 'love', '고백은 얼굴 보고', '글로'),
  (519, 'love', '질투 조금은 좋다', '질투는 싫다'),
  (520, 'love', '같이 공부하기 좋다', '공부는 따로가 낫다');

-- 시작: 시작한 사람이 5개를 다 고른 순간 게임 + 내 답 5줄 + 시작 줄(kind pair_game)을 한 번에.
-- 이 방에 이미 게임이 있으면 match_id unique 가 23505(→ 409 PAIR_GAME_STARTED).
-- 이번 주(한국 시간 월요일 0시~) 이미 3번 시작했으면 P0001 pair_game_weekly_limit(→ 409). 「나도 하기」(finish)는 세지 않는다.
-- 그 방 참여자가 아니면 P0001 pair_game_closed.
-- p_now 를 받는 이유: pgTAP 이 고정 시각으로 주 경계 · 만료를 확인하려고(poll_vote_reward_due 와 같다). 서버는 지금 시각을 넘긴다.
create function public.start_pair_game(
  p_match_id uuid, p_profile_id uuid, p_question_ids smallint[], p_choices text[], p_now timestamptz
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_game_id uuid;
  v_week_start timestamptz := date_trunc('week', p_now at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
begin
  -- 같은 방 동시 시작을 줄 세운다 — 늦은 쪽은 앞 트랜잭션이 끝난 뒤 unique 에 걸린다.
  perform pg_advisory_xact_lock(hashtext('pair_game'), hashtext(p_match_id::text));
  -- 한 사람이 다른 방 두 곳에서 동시에 시작해도 한 주 4번째가 생기지 않게 사람도 줄 세운다.
  perform pg_advisory_xact_lock(hashtext('pair_game_profile'), hashtext(p_profile_id::text));

  -- 서버가 먼저 막지만(_guard_writable) 남의 방에 게임 줄 · 메시지를 쓰는 함수라 한 겹 더: 그 방 참여자만 시작한다.
  if not exists (select 1 from public.match_participants mp
                  where mp.match_id = p_match_id and mp.profile_id = p_profile_id) then
    raise exception 'pair_game_closed';
  end if;

  insert into public.pair_games (match_id, started_by, question_ids, created_at, expires_at)
  values (p_match_id, p_profile_id, p_question_ids, p_now, p_now + interval '3 days')
  returning id into v_game_id;

  -- 방금 넣은 줄까지 세어 3 을 넘으면 막는다. raise 가 위 insert 까지 되돌린다.
  if (select count(*) from public.pair_games g
       where g.started_by = p_profile_id
         and g.created_at >= v_week_start and g.created_at < v_week_start + interval '7 days') > 3 then
    raise exception 'pair_game_weekly_limit';
  end if;

  insert into public.pair_game_answers (game_id, profile_id, question_id, choice, created_at)
  select v_game_id, p_profile_id, a.question_id, a.choice, p_now
    from unnest(p_question_ids, p_choices) as a (question_id, choice);

  insert into public.messages (match_id, sender_id, kind, body)
  values (p_match_id, p_profile_id, 'pair_game', '우리 통할까? 게임을 시작했어요');

  return v_game_id;
end;
$$;

-- 끝내기(「나도 하기」): 답 5줄 + finished_at + 결과 줄(kind pair_game_result) + 하트를 한 번에.
-- 이미 답했으면 PK 가 23505(→ 409 PAIR_GAME_ALREADY_ANSWERED). 만료(expires_at <= p_now)면 P0001 pair_game_closed(→ 409), 하트 없음.
-- 없는 게임 · 그 방 참여자가 아닌 사람도 pair_game_closed.
-- 하트: 두 사람 각자 이번 주(한국 시간 월요일 0시~) pair_game 적립이 3줄 미만이면 5개, 아니면 0(결과는 그대로 보인다).
-- 돌려주는 값: 같은 답 수, 받은 하트 0 또는 5(a = 시작한 사람, b = 끝낸 사람).
create function public.finish_pair_game(p_game_id uuid, p_profile_id uuid, p_choices text[], p_now timestamptz)
returns table (same_count int, hearts_a int, hearts_b int)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_game public.pair_games;
  v_people uuid[];
  v_hearts int[] := array[0, 0];
  v_same int;
  v_week_start timestamptz := date_trunc('week', p_now at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
begin
  select * into v_game from public.pair_games g where g.id = p_game_id;
  if not found then
    raise exception 'pair_game_closed';
  end if;

  perform pg_advisory_xact_lock(hashtext('pair_game'), hashtext(v_game.match_id::text));
  -- 두 사람의 한 주 하트 횟수를 줄 세운다(다른 방에서 동시에 끝나도 4판째 하트가 나가지 않게).
  -- 실제 잠금 키(hashtext) 가 작은 쪽부터 잡아야 서로 기다리다 멈추지 않는다(해시가 겹치는 드문 경우까지).
  v_people := array[v_game.started_by, p_profile_id];
  perform pg_advisory_xact_lock(hashtext('pair_game_profile'),
                                least(hashtext(v_people[1]::text), hashtext(v_people[2]::text)));
  perform pg_advisory_xact_lock(hashtext('pair_game_profile'),
                                greatest(hashtext(v_people[1]::text), hashtext(v_people[2]::text)));

  -- 서버가 먼저 막지만(_guard_writable) 하트가 걸린 함수라 한 겹 더: 그 방 참여자만 답한다.
  if not exists (select 1 from public.match_participants mp
                  where mp.match_id = v_game.match_id and mp.profile_id = p_profile_id) then
    raise exception 'pair_game_closed';
  end if;

  insert into public.pair_game_answers (game_id, profile_id, question_id, choice, created_at)
  select p_game_id, p_profile_id, a.question_id, a.choice, p_now
    from unnest(v_game.question_ids, p_choices) as a (question_id, choice);

  -- 답부터 넣는 이유: 이미 답한 사람은 만료와 상관없이 「이미 답을 골랐어요」(23505)를 받는다. raise 는 위 insert 까지 되돌린다.
  if v_game.expires_at <= p_now then
    raise exception 'pair_game_closed';
  end if;

  update public.pair_games set finished_at = p_now where id = p_game_id;

  insert into public.messages (match_id, sender_id, kind, body)
  values (v_game.match_id, p_profile_id, 'pair_game_result', '우리 통할까? 결과가 나왔어요');

  select count(*) into v_same
    from public.pair_game_answers a
    join public.pair_game_answers b
      on b.game_id = a.game_id and b.question_id = a.question_id and b.choice = a.choice
   where a.game_id = p_game_id and a.profile_id = v_game.started_by and b.profile_id = p_profile_id;

  for i in 1..2 loop
    if (select count(*) from public.heart_transactions t
         where t.profile_id = v_people[i] and t.reason = 'pair_game'
           and t.created_at >= v_week_start and t.created_at < v_week_start + interval '7 days') < 3 then
      perform public.grant_hearts(v_people[i], 5, 'pair_game', p_game_id);
      v_hearts[i] := 5;
    end if;
  end loop;

  return query select v_same, v_hearts[1], v_hearts[2];
end;
$$;

comment on function public.start_pair_game(uuid, uuid, smallint[], text[], timestamptz) is
  '우리 통할까? 시작 — 게임 + 답 5줄 + 시작 줄. 방에 게임이 있으면 23505, 한 주 3번이면 P0001 pair_game_weekly_limit, 참여자 아니면 pair_game_closed';
comment on function public.finish_pair_game(uuid, uuid, text[], timestamptz) is
  '우리 통할까? 끝내기 — 답 5줄 + finished_at + 결과 줄 + 하트(한 주 3판까지 5개). 이미 답했으면 23505, 만료 · 없는 게임 · 참여자 아님이면 P0001 pair_game_closed';

revoke execute on function public.start_pair_game(uuid, uuid, smallint[], text[], timestamptz) from public, anon, authenticated;
revoke execute on function public.finish_pair_game(uuid, uuid, text[], timestamptz) from public, anon, authenticated;
grant execute on function public.start_pair_game(uuid, uuid, smallint[], text[], timestamptz) to service_role;
grant execute on function public.finish_pair_game(uuid, uuid, text[], timestamptz) to service_role;

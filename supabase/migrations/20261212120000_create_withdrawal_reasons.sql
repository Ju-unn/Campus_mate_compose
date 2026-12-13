-- 탈퇴 사유(12-12 사용자 결정, pen 28-B): 앱 탈퇴 때 고른 사유(7개 중 하나 · 건너뛰기)와 「기타」 직접 쓴 글(200자까지).
-- 익명으로 계속 보관한다 — 누가 썼는지 남기지 않고, 30일 계정 정리 배치와 상관없다. 관리자 웹이 집계해 본다(GET /admin/leave-reasons).
--
-- 사람을 가리킬 칸(profile id · 학교 · 성별 …)은 두지 않는다. 시각도 한국 날짜만 둔다 — 정확한 시각은 profiles.withdrawn_at 과
-- 맞춰 보면 누군지 알 수 있어서다. id 도 같은 까닭으로 순번이 아니라 무작위 uuid 다(순번이면 그날 탈퇴한 순서가 드러난다).
-- 클라이언트는 존재 자체를 몰라도 된다(default deny) — FastAPI(account/router.py 쓰기 · admin/leave_reasons.py 읽기)만 다룬다.

create table public.withdrawal_reasons (
  id uuid primary key default gen_random_uuid(),
  -- null = 사유 고르기를 건너뛴 사람. 코드 순서는 앱 문구 순서다.
  reason text,
  -- reason = 'other' 일 때만. 서버가 앞뒤 공백을 걷고 빈 글은 null 로 넣는다.
  other_text text,
  -- 한국 날짜(서버가 넣는다).
  withdrawn_on date not null default ((now() at time zone 'Asia/Seoul')::date),
  constraint withdrawal_reasons_reason_known check (
    reason in ('not_met', 'poor_matching', 'found_partner', 'hard_to_use', 'cost', 'privacy', 'other')
  ),
  constraint withdrawal_reasons_other_text_shape check (
    other_text is null
    or (reason = 'other' and char_length(other_text) between 1 and 200 and other_text = btrim(other_text))
  )
);

comment on table public.withdrawal_reasons is
  '탈퇴 사유. 익명(사람을 가리킬 칸 없음 · 날짜만), 계속 보관. FastAPI 전용, 클라이언트 접근 없음';

-- 관리자 집계의 기간(최근 30 · 90일) 거르기.
create index withdrawal_reasons_withdrawn_on_index on public.withdrawal_reasons (withdrawn_on);

alter table public.withdrawal_reasons enable row level security;

revoke all on table public.withdrawal_reasons from anon, authenticated, service_role;
grant select, insert on table public.withdrawal_reasons to service_role;

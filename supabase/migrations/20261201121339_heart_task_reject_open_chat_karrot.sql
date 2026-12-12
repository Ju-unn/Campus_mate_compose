-- 인증샷 검수 반려 사유 하나 더: open_chat_karrot "오픈채팅 및 당근 공유 금지".
-- 2026-12-01 사용자 원문 「웹사이트 인증샷검수 반려에 "오픈채팅 및 당근 공유 금지" 사항 만들어줘」, 글자는 「말씀하신 그대로」.
-- 쓰는 쪽(admin_review_heart_task · heart_task_status · 검수 트리거)은 값 목록을 따로 들고 있지 않아 함수는 그대로 둔다.
-- enum 값은 추가한 같은 트랜잭션에서 쓸 수 없어 이 한 줄만 둔다. 서버(RejectBody · REASON_TEXT)가 이 값을 쓰기 전에 적용한다 — 서버 배포보다 먼저.
alter type public.heart_task_reject_reason add value if not exists 'open_chat_karrot';

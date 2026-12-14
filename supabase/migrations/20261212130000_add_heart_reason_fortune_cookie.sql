-- 포춘쿠키(12-12 설계서 §4): 하루 첫 깨기에 주는 하트 1개의 원장 사유.
-- enum 값 추가는 같은 트랜잭션에서 바로 쓸 수 없어(Postgres 제약) 쓰는 마이그레이션(20261212130100_create_fortune_cookie)과
-- 파일을 나눈다(20261013010000 과 같은 이유).
alter type public.heart_reason add value if not exists 'fortune_cookie';

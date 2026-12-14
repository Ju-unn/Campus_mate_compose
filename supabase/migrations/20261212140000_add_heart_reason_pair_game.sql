-- 우리 통할까?(12-12 설계서 2026-12-12-pair-game-design.md §4): 둘 다 끝낸 게임에 주는 하트 5개의 원장 사유.
-- enum 값 추가는 같은 트랜잭션에서 바로 쓸 수 없어(Postgres 제약) 쓰는 마이그레이션(20261212140100_create_pair_game)과
-- 파일을 나눈다(20261013010000 과 같은 이유).
alter type public.heart_reason add value if not exists 'pair_game';

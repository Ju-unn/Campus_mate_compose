# admin_web — CampusMate 관리자 웹

운영자 전용 대시보드(Flutter 웹). 앱(`../frontend/`)과 **따로 빌드**하고 서로 import 하지 않는다.
설계: 관리자 대시보드 설계서(10-18) §4~§10. 화면 기준은 pen 웹 시안(영역 WOjcG · 컴포넌트 보드 UUkLx).

## 실행 · 시험

```sh
flutter pub get
flutter analyze
flutter test
# 로컬 실행 — 이 주소(http://localhost:3000)가 Supabase Redirect URLs 에 있어야 구글 로그인이 돌아온다
flutter run -d chrome --web-port 3000 \
  --dart-define=SUPABASE_URL=<주소> \
  --dart-define=SUPABASE_ANON_KEY=<anon 키> \
  --dart-define=API_BASE_URL=<서버 주소>
```

값은 코드 · 문서 · 커밋에 쓰지 않는다. 하나라도 비면 첫 화면이 "설정 누락"이다.

## 배포

`.github/workflows/admin-web.yml` — main 반영 때 `flutter build web --release` 뒤 Vercel 로 올린다.
GitHub 저장소 변수 `ADMIN_SUPABASE_URL` · `ADMIN_API_BASE_URL`, 비밀값 `ADMIN_SUPABASE_ANON_KEY` ·
`VERCEL_TOKEN` · `VERCEL_ORG_ID` · `VERCEL_PROJECT_ID` 를 쓴다. `VERCEL_TOKEN` 이 없으면 배포 단계만 건너뛴다.
`web/vercel.json` 이 빌드 결과에 같이 들어가 모든 주소를 `index.html` 로 돌리고 검색 제외 · 액자 금지 헤더를 단다.

## 구조

| 폴더 | 내용 |
| --- | --- |
| `lib/theme/` | 웹 전용 토큰(앱 토큰 사본에서 시작, pen 웹 변수로 맞춤 — 앱과 따로 바뀐다) |
| `lib/widgets/` | pen `Web/` 컴포넌트와 1:1 부품(단추 · 코드 칸 · SideNav · TopBar · 관문 카드 · 칩 · 상태 배지 · 빈 목록 틀 · 대화상자) |
| `lib/auth/` · `lib/gate/` · `lib/router/` | 구글 로그인 → 2단계(TOTP) → `GET /admin/me` 관문과 go_router 가드 |
| `lib/api/` | 관리자 서버 클라이언트(Bearer 토큰 · JSON · 403 이유) |
| `lib/screens/` · `lib/shell/` | 관문 화면들 · 메뉴 틀(메뉴 11개 모두 실제 화면에 연결 — `lib/shell/admin_section.dart`. 2026-11-18 개정, 종전 서술: "메뉴 9개" — 문의 · 서버 상태가 더해졌다) |
| `lib/heart_tasks/` | A3 인증샷 검수(`/heart-tasks`, 디스코드 링크 `/heart-tasks/{id}`) — 모델 · 컨트롤러 · 화면 · 사진 보기 |
| `lib/home/` · `lib/matching/` · `lib/unknown_domains/` · `lib/actions/` | A2 홈(통계 카드 · 그래프 셋 · 학교별 표 · 운영 상태판) · A9 매칭 현황 · A6 미등록 학교 메일 · A7 작업 기록 — 모두 읽기 전용(서버 D4 · D3). **A9 는 맨 아래에 "누가 누구에게 대화를 신청했나" 목록이 더해졌다**(2026-10-27, `MatchRequest` 모델 · `matchingRequestsProvider` · 서버 `GET /admin/matching/requests`, 상태 칩 5개) |
| `lib/reports/` · `lib/users/` · `lib/billing/` · `lib/graduate/` | A4 신고 · A5 사용자 · A8 결제 · A10 졸업생 검수 — 읽기와 함께 조치(승인 · 반려 · 정지 · 하트 조정 등)가 있고, 조치는 서버가 작업 기록(`admin_actions`)에 한 줄을 남긴다. **A5 에는 pen 에 없는 성별 · 들어온 경로가 더해졌다**(찾기 표 끝 두 칸 · 상세 메타 줄 끝, 칩 줄 오른쪽 합계 한 줄 — `UserTotals` · `userTotalsProvider` · 서버 `GET /admin/users/totals`, 관리자 · 테스트대학 제외(줄 끝 "(테스트대학 제외)"), 성별은 탈퇴를 빼고 탈퇴는 따로 "탈퇴 N명"(2026-12-01) · 들어온 경로는 모든 상태 기준, `backend/DEPLOY.md` §4-32) |
| `lib/server_status/` · `lib/shell/nav_badges.dart` · `lib/widgets/count_badge.dart` · `lib/platform/confirm_store*.dart` | A11 서버 상태(서버 `GET /admin/server-status` — 최근 3시간 5분 칸 · 이상 목록 · 숫자 카드 4 · 그래프 2 · Crashlytics 링크, **[새로고침] 수동 · 자동 새로고침 없음**) · 왼쪽 메뉴 빨간 숫자 배지 (`CountBadge`, 서버 `GET /admin/pending-counts` 의 대기 건수 + 서버 상태의 새 이상 수. 0 이면 숨기고 100 이상은 "99+"). [확인]한 이상은 열쇠(칸 시각 · 종류)로 브라우저 저장소(`cm_admin_server_seen`)에 둬 PC · 휴대폰이 따로 센다 — 로그인한 관리자가 바뀌면 숫자는 처음부터 다시 읽는다. 설계 `../docs/superpowers/specs/2026-11-17-admin-server-status-design.md` · 서버 `../backend/DEPLOY.md` §4-33 |
| `lib/charts/` · `lib/state/` | 직접 그린 그래프(선 · 묶음 막대 · 가로 막대 — 새 부품 없이 CustomPaint, 결제 그래프와 같은 눈금 계산) · 커서 쪽 나누기 목록 틀 |

첫 운영 배포: 2026-10-18(서버 DB 마이그레이션 11개 · 서버 `00086` 적용 뒤, GitHub 자동 배포가 Vercel 프로젝트 `campusmate-admin` 과 주소 `admin.campus-mates.com` 을 만든다).

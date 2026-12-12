/// 앱의 화면 경로.
/// 문자열을 화면마다 적지 않고 여기서만 관리한다.
abstract final class AppRoutes {
  /// 앱 진입 직후의 대기 화면
  static const String splash = '/';

  /// 인증 관문을 처음부터 못 물어봤을 때의 인터넷 없음 화면(01-1, pen `NWGuf`).
  static const String offline = '/offline';

  /// 로그인·가입 화면
  static const String login = '/login';

  /// 인증코드 입력 화면 (로그인 화면에서 이메일과 함께 이동)
  static const String verifyCode = '/verify-code';

  /// 약관 동의 화면(화면 02-c · 재동의 02-c-4). 로그인 직후 첫 관문이다.
  static const String consent = '/consent';

  /// 졸업생 인증(졸업증명서) 관문 세 화면 — 서버 플래그가 켜져 있을 때만 나온다. 동의 다음, 학교 메일(02) 앞이다.
  /// 인증 방법 고르기 · 졸업증명서 신청 폼(반려 뒤 다시 신청 포함) · 심사 대기. 계획서 2026-10-19-graduate-verification.md.
  static const String verificationMethod = '/verification-method';
  static const String graduateApplication = '/graduate/application';
  static const String graduateWaiting = '/graduate/waiting';

  /// 학과·학번 입력 화면 (화면 3c)
  static const String schoolInfo = '/school-info';

  /// 로그인 후 첫 화면
  static const String home = '/home';

  /// 조각 2 온보딩 화면(04-1~06-3). 순서는 DESIGN.md §9, 서버 `next-step` 응답과 1:1 대응.
  static const String onboardingBasicInfo = '/onboarding/basic-info';
  static const String onboardingKakaoId = '/onboarding/kakao-id';
  static const String onboardingPhotos = '/onboarding/photos';

  /// 04-3 아바타 사진 고르기. 서버 단계로는 여전히 `photos` 라 04-2 아래 경로에 둔다.
  static const String onboardingAvatarSource = '/onboarding/photos/avatar-source';
  static const String onboardingAvatar = '/onboarding/avatar';
  static const String onboardingAppearanceType = '/onboarding/appearance-type';
  static const String onboardingInterests = '/onboarding/interests';
  static const String onboardingMyTraits = '/onboarding/my-traits';
  static const String onboardingSurvey = '/onboarding/survey';
  static const String onboardingIdealConditions = '/onboarding/ideal-conditions';
  static const String onboardingIdealTraits = '/onboarding/ideal-traits';
  static const String onboardingIdealNote = '/onboarding/ideal-note';
  static const String onboardingBio = '/onboarding/bio';

  /// 20 추천 코드 · 20d 유입경로. 06-3 뒤 앱에서만 잇는다(서버 next-step 단계 아님, 2026-09-28 대장 D2).
  static const String onboardingReferral = '/onboarding/referral';
  static const String onboardingAcquisition = '/onboarding/acquisition';

  /// 06-4 지인 차단(가입 마지막, 결정 8 ①) · 거기서 여는 8d. 20d 뒤 앱에서만 잇는다 — 20 · 20d 와 같은 이유로 서버 단계가 아니다.
  static const String onboardingContactBlock = '/onboarding/contact-block';
  static const String onboardingContactPicker = '/onboarding/contact-block/pick';

  /// 조각 4 — 오늘의 카드(화면 10), 카드 상세(10b), 매칭 성사(12), 대화(13), 설정(16)·알림(16d)
  static const String today = '/today';
  static const String cardDetail = '/cards'; // `/cards/:cardId`
  static const String matchMade = '/match-made';
  static const String conversations = '/conversations';

  /// 받은 신청 · 프로필 보기(pen `o4QqYR`, 2026-10-16) — 대화 탭 받은 신청 행의 "프로필 보기" 가 push 로 연다. `/acceptances/:cardId`
  static const String acceptanceDetail = '/acceptances';

  /// 보낸 신청 · 프로필 보기(읽기 전용, pen ig7i2, 1.0.7 #16) — 대화 탭 보낸 신청 줄의 [프로필 보기] 가 push 로 연다. `/sent-requests/:cardId`
  static const String sentRequestProfile = '/sent-requests';

  /// 거절한 카드 · 프로필 보기(읽기 전용 + 다시 신청, pen hhlWE, 1.0.7 #20) — 대화 탭 [거절한 카드] 줄의 [프로필 보기] 가 push 로 연다.
  /// `/rejected-cards/:cardId`, 받은 신청을 거절한 줄이면 `?source=acceptance`(읽는 길 · 아래 버튼이 다르다).
  static const String rejectedCardProfile = '/rejected-cards';

  /// 카드 대기 화면의 [거절한 카드 다시 보기] — 대화 탭을 [거절한 카드] 탭으로 연다.
  static const String conversationsRejected = '$conversations?tab=rejected';
  static const String settings = '/settings';
  static const String notificationSettings = '/settings/notifications';

  /// 조각 6 A6 — 16e-1 카카오톡 아이디 변경(pen `bWrnD`). 16e 계정 줄과 14f "변경" 이 연다(flat 경로, 프로필탭 합의).
  static const String kakaoIdSettings = '/settings/account/kakao-id';

  /// 09c 홈 종 알림함(pen `WiGM2`) — 홈 앱바의 종이 push 로 연다. 하단 내비가 없는 하위 화면이다.
  static const String notifications = '/notifications';

  /// 9b-1 이벤트(출시 예정, pen `q2mpPW`) — 홈 6칸 그리드의 이벤트 칸이 push 로 연다. 하단 내비가 없는 하위 화면이다.
  static const String events = '/events';

  /// 포춘쿠키 깨기 · 결과(12-12 설계서 §6) — 홈 포춘쿠키 카드가 push 로 연다. 하단 내비가 없는 하위 화면이다.
  static const String fortune = '/fortune';

  /// 조각 5 — 채팅방(화면 14). `/chat/:matchId`
  static const String chatRoom = '/chat';

  /// 우리 통할까? 문제 화면(pen `Tg3Yz`) — 채팅방 아래 경로 `/chat/:matchId/pair-game`. 상대 닉네임은 extra 로 받는다.
  static const String pairGame = '/pair-game';

  /// 조각 6 — 차단 목록(화면 16f), 상대 프로필 상세(14c). `/profiles/:profileId`
  static const String blockList = '/settings/blocks';
  static const String partnerProfile = '/profiles';

  /// 조각 6 — 연락처(지인) 차단 관리(화면 16b)와 차단할 연락처 선택(8d)
  static const String contactBlocks = '/settings/contact-blocks';
  static const String contactPicker = '/settings/contact-blocks/pick';

  /// 조각 6 A4 — 정지 안내(pen `e7QaDh`). 정지된 계정은 어느 화면에서든 여기로 간다.
  static const String accountSuspended = '/account-suspended';

  /// 16e 계정(설정 "계정" 줄에서 들어간다).
  static const String account = '/settings/account';

  /// 21 자주 묻는 질문(설정 "자주 묻는 질문" 줄이 연다, 계획서 2026-09-29-faq.md).
  static const String faq = '/settings/faq';

  /// 문의하기(11-08 회의 할 일 6번, pen 21a ~ 21c). 설정 "문의하기" 줄과 FAQ 검색 결과 없음 화면이 push 로 연다.
  static const String inquiry = '/settings/inquiry';

  /// 지인 리뷰 — 20c 받은 리뷰, 20e 내가 쓴 리뷰, 20b 리뷰 쓰기(`/home/friend-reviews/write/:profileId` — 푸시로 와도 홈 위에 시트)
  static const String friendReviews = '/friend-reviews';
  static const String friendReviewsWritten = '/friend-reviews/written';
  static const String friendReviewWrite = '/home/friend-reviews/write';
  /// 20f 친구 코드로 리뷰 쓰기(15 지인 리뷰 칸 "리뷰 쓰기" 줄이 push 로 연다).
  static const String friendReviewCode = '/friend-reviews/code';

  /// 아직 화면이 없는 탭 — 자리 화면으로 보낸다(커뮤니티 조각 6, 내 프로필 후속)
  static const String community = '/community';
  static const String communityNew = '/community/new';
  static const String communityPoll = '/community/polls'; // `/community/polls/:pollId`
  /// 공지(할 일 21) — 17g 목록, 17h 상세는 `/community/notices/:noticeId`.
  static const String communityNotices = '/community/notices';
  static const String myProfile = '/me';

  /// 나 탭 편집(계획서 2026-09-27-me-edit.md) — 15c 자기소개·태그, 그리고 온보딩 화면을 편집 모드로 다시 띄우는 자리.
  /// `/onboarding/...` 은 완료한 사람을 홈으로 돌려보내므로(AuthRedirect) 경로를 따로 둔다.
  static const String myProfileEdit = '/me/edit';
  static const String myIdealConditions = '/me/ideal-conditions';
  static const String myTags = '/me/edit/tags'; // `/me/edit/tags/:kind` — TagPickerKind.endpoint

  /// 18 하트 스토어 — 보유 하트 · 번들 구매 · 무료로 모으기. 15b 시트의 "하트 충전하기"와 홈 하트 칩의 "+"가 연다.
  static const String heartStore = '/hearts/store';

  /// 무료로 하트 모으기 — 18a 목록, 18b 인증샷 제출(`/heart-tasks/submit/:task`, 반려 뒤면 `?reason=`), 18c 검수 대기
  static const String heartTasks = '/heart-tasks';
  static const String heartTaskSubmit = '/heart-tasks/submit';
  static const String heartTaskPending = '/heart-tasks/pending';

  /// 화면 15 개편(계획서 2026-09-28-me-profile.md) — 15 의 입구 "프로필 편집"(`sC8BR`)이 여는 15-5(`rrJ27`).
  static const String myProfileManage = '/me/manage';

  /// 15 히어로 "다시 만들기 · 20"(`R5Quru`)이 여는 15b-4 · 15b-5 아바타 다시 만들기 · 사진 고르기(`nN9EC` · `J4qtZj`).
  static const String myAvatarRegen = '/me/avatar-regen';

  /// 화면 15 입구 "남이 보는 내 프로필 카드"(`k3r5C`)가 여는 15-4(`gnEwq`) — 상대에게 보이는 내 카드 미리보기.
  static const String myCardPreview = '/me/preview';

  /// 15-5 "실제 사진 교체"(`E7Cv2`)가 여는 15-7 사진 수정(`szJ79`, 계획서 2026-09-28-me-profile.md A15).
  static const String myPhotos = '/me/photos';

  /// 15-5 [내 프로필 수정] 줄(`oaIwg`, 1.0.7 #17 — 옛 "수정 ›" `A8LX2`)이 여는 15-6 기본 정보 수정(`mhdYA`, 계획서 2026-09-28-me-profile.md A16) — 닉네임 · 키.
  static const String myBasicInfo = '/me/basic-info';
}

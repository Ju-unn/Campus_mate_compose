"""HTTPException 에 실어 보내는 detail 문구를 한 곳에 모은다.

앱이 문구를 그대로 화면에 띄우는 곳이 있어서 문구를 바꾸면 화면이 바뀐다 —
고칠 일이 생기면 여기서만 고친다. 상태코드는 문구를 쓰는 쪽에 그대로 둔다
(같은 문구가 400 과 422 로 나가는 자리가 있어 한 쌍으로 묶으면 오히려 헷갈린다).
"""

# 로그인 · 게이트(student_verification/current_user.py)
LOGIN_REQUIRED = "로그인이 필요해요"
SESSION_EXPIRED = "세션이 만료됐어요, 다시 로그인해 주세요"
# Supabase 인증이 잠깐 못 받을 때(5xx · 429 · 연결 실패). 401 이 아니다 — 앱이 로그아웃시키지 않게.
AUTH_UNAVAILABLE = "잠시 후 다시 시도해 주세요"
# 소셜 로그인 전환: 학교 메일 확인(POST /school-email/verify) 전. 임시 문구 — 최종은 디자인에서 정한다.
SCHOOL_EMAIL_REQUIRED = "학교 메일 인증을 먼저 끝내 주세요"
STUDENT_VERIFICATION_REQUIRED = "학생증 인증을 먼저 끝내 주세요"
DEPARTMENT_REQUIRED = "학과 정보를 먼저 입력해 주세요"

# 가입 동의(consents, 화면 02-c)
CONSENT_REQUIRED = "약관 동의를 먼저 해 주세요"
CONSENT_INCOMPLETE = "필수 항목에 모두 동의해 주세요"

# 학교 메일 확인(school_email, 소셜 로그인 전환). 최종 문구는 디자인에서 정한다 — 지금은 임시 문구.
SCHOOL_EMAIL_UNKNOWN_DOMAIN = "등록되지 않은 학교 메일이에요"
SCHOOL_EMAIL_BLOCKED = "재가입이 제한된 메일이에요"
# 메일 앞부분의 + 별칭(hong+2@…) — 한 메일함으로 계정을 여럿 만드는 길이라 막는다(10-18 보안 점검). 훅 · verify 가 같은 문구다.
SCHOOL_EMAIL_ALIAS = "학교 메일 원래 주소로 인증해 주세요"
# {provider} 에는 SCHOOL_EMAIL_PROVIDER_LABELS 의 이름이 들어간다. 앱은 문구가 아니라 응답의 provider 로 가른다.
SCHOOL_EMAIL_TAKEN = "이 메일은 {provider}로 가입돼 있어요"
SCHOOL_EMAIL_PROVIDER_LABELS = {"kakao": "카카오", "google": "구글", "apple": "애플"}
# provider=email(소셜 로그인 전에 이 학교 메일로 가입한 옛 계정)일 때의 409 문구.
SCHOOL_EMAIL_TAKEN_BY_EMAIL_ACCOUNT = "이 학교 메일로 이미 가입된 계정이 있어요. 문의해 주세요"
# POST /school-email/verify: 임시 이메일 계정 토큰이 거절됐거나 확인된 이메일 계정 하나가 아니다.
SCHOOL_EMAIL_NOT_CONFIRMED = "학교 메일 인증이 끝나지 않았어요"
SCHOOL_EMAIL_ALREADY_VERIFIED = "이미 학교 메일 인증이 끝났어요"
# 소셜(카카오 · 구글 · 애플) 계정만 부른다 — 임시 이메일 계정 자신은 못 쓴다.
SCHOOL_EMAIL_SOCIAL_ONLY = "소셜 로그인 계정만 학교 메일을 인증할 수 있어요"

# 가입 직전 훅(auth_hooks). 앱이 GoTrue 오류 문구로 그대로 받는다.
# 등록 안 된 도메인 · 재가입 제한은 서버 전체가 SCHOOL_EMAIL_UNKNOWN_DOMAIN · SCHOOL_EMAIL_BLOCKED 한 문구씩 쓴다
# (사용자 결정, 지시문 12-5 · 14-2). 앱이 문구를 글자 그대로 비교하는 길이 있어 하나여야 한다.
HOOK_UNKNOWN_PROVIDER = "가입할 수 없는 계정이에요"

# 기계가 읽는 오류 code(POST /school-email/verify). 앱은 문구가 아니라 이 값으로 가른다 — 문구는 바뀔 수 있다.
# 응답 모양: {"detail": <문구>, "code": <아래 값>} (409 는 "provider" 가 더 붙는다).
CODE_SCHOOL_EMAIL_NOT_CONFIRMED = "SCHOOL_EMAIL_NOT_CONFIRMED"
CODE_SCHOOL_EMAIL_ALREADY_VERIFIED = "SCHOOL_EMAIL_ALREADY_VERIFIED"
CODE_SCHOOL_EMAIL_SOCIAL_ONLY = "SCHOOL_EMAIL_SOCIAL_ONLY"
CODE_SCHOOL_EMAIL_DOMAIN_NOT_ALLOWED = "SCHOOL_EMAIL_DOMAIN_NOT_ALLOWED"
CODE_SCHOOL_EMAIL_REJOIN_BLOCKED = "SCHOOL_EMAIL_REJOIN_BLOCKED"
CODE_SCHOOL_EMAIL_ALIAS_NOT_ALLOWED = "SCHOOL_EMAIL_ALIAS_NOT_ALLOWED"
CODE_SCHOOL_EMAIL_TAKEN = "SCHOOL_EMAIL_TAKEN"
CODE_PROFILE_NOT_FOUND = "PROFILE_NOT_FOUND"
CODE_AUTH_UNAVAILABLE = "AUTH_UNAVAILABLE"

# 기계가 보는 응답(훅·배치). 사람에게 보이지 않아 한국어가 아니다.
INVALID_SIGNATURE = "invalid signature"
UNAUTHORIZED = "unauthorized"

# PostgREST 제약 위반 변환(core/http.py)
ALREADY_REGISTERED = "이미 등록된 정보예요"
INVALID_INPUT = "입력한 값을 다시 확인해 주세요"

# 학생증 인증
VERIFICATION_IN_REVIEW = "이미 검토 중이에요, 결과를 기다려 주세요"
VERIFICATION_ALREADY_DONE = "이미 인증이 완료됐어요"
REAL_NAME_REQUIRED = "실명을 입력해 주세요"
REAL_NAME_INVALID = "이름은 한글이나 영문으로만 적어 주세요"
STUDENT_NUMBER_INVALID = "숫자를 입력해 주세요"  # 학번 칸 아래에 뜬다. 글자 · 4자리 이상 모두 이 한 문구(10-29 사용자)

# 프로필 · 사진 · 아바타
PROFILE_NOT_FOUND = "프로필을 찾을 수 없어요"
PROFILE_INCOMPLETE = "프로필을 먼저 완성해 주세요"
NICKNAME_TAKEN = "이미 있는 닉네임이에요"
NICKNAME_CHANGE_TOO_SOON = "닉네임은 30일에 한 번 바꿀 수 있어요"
# 금지어 · 연속 글자 닉네임의 기계용 값 — detail 은 NICKNAME_TAKEN 그대로 두고 옆에 붙인다(가입 확인 reason · 저장 422 code).
CODE_NICKNAME_NOT_ALLOWED = "NICKNAME_NOT_ALLOWED"
# 온보딩을 마친 뒤 POST /profile-onboarding/basic-info 를 다시 부름(409) — 성별 · 출생연도 잠금 · 닉네임 30일 규칙 우회 차단.
BASIC_INFO_LOCKED = "가입을 마친 뒤에는 내 프로필에서 고쳐 주세요"
PHONE_NUMBER_INVALID = "올바른 휴대폰 번호를 입력해 주세요"
CODE_PHONE_NUMBER_INVALID = "phone_number_invalid"
# 휴대폰 문자 인증(phone_verification/router.py · 기본 정보 저장). 응답 {"detail": <문구>, "code": <아래 값>} — 앱은 code 로 가른다.
# 429 는 retry_after_seconds(와 Retry-After 헤더)가, 틀린 인증번호는 remaining_attempts 가 더 붙는다.
PHONE_NUMBER_IN_USE = "이미 다른 계정에서 쓰는 번호예요"
PHONE_VERIFICATION_RATE_LIMITED = "인증번호를 너무 많이 요청했어요, 잠시 후 다시 시도해 주세요"
SMS_UNAVAILABLE = "잠시 후 다시 시도해 주세요"
PHONE_CODE_MISMATCH = "인증번호가 맞지 않아요"
PHONE_CODE_EXPIRED = "인증번호를 다시 받아 주세요"
PHONE_CODE_LOCKED = "5번 틀렸어요, 인증번호를 다시 받아 주세요"
PHONE_NOT_VERIFIED = "휴대폰 번호 인증을 먼저 해 주세요"
CODE_PHONE_NUMBER_IN_USE = "phone_number_in_use"
CODE_PHONE_VERIFICATION_RATE_LIMITED = "phone_verification_rate_limited"
CODE_SMS_UNAVAILABLE = "sms_unavailable"
CODE_PHONE_CODE_MISMATCH = "phone_code_mismatch"
CODE_PHONE_CODE_EXPIRED = "phone_code_expired"
CODE_PHONE_CODE_LOCKED = "phone_code_locked"
CODE_PHONE_NOT_VERIFIED = "phone_not_verified"
# 읽을 수 없는 사진(학생증 제출·프로필 사진 업로드가 같은 문구를 쓴다).
PHOTO_UNREADABLE = "사진을 다시 확인해 주세요"
PHOTO_NOT_SAFE = "부적절한 사진은 올릴 수 없어요"
# 프로필 사진에 학생증 · 신분증처럼 글자가 많다(422, profile_onboarding/photos.py). 임시 문구 — 앱 연결 때 최종 문구를 정한다.
# 응답 {"detail": <문구>, "code": CODE_PHOTO_LOOKS_LIKE_DOCUMENT} — 앱은 code 로 가른다.
PHOTO_LOOKS_LIKE_DOCUMENT = "학생증 · 신분증처럼 글자가 많은 사진은 올릴 수 없어요"
CODE_PHOTO_LOOKS_LIKE_DOCUMENT = "photo_looks_like_document"
# 사진 검사(Vision) 사람당 하루 상한(429, profile_onboarding/photos.py PHOTO_CHECKS). 앱은 429 에 detail 문자열이 있으면 그 문구를 보인다.
PHOTO_CHECK_DAILY_LIMIT = "오늘은 사진을 더 올릴 수 없어요, 내일 다시 시도해 주세요"
PHOTO_NOT_FOUND = "지울 사진이 없어요"
PHOTOS_CHANGED = "사진이 바뀌었어요, 다시 열어 주세요"
AVATAR_ALREADY_CREATED = "아바타는 한 번만 만들 수 있어요"
AVATAR_SOURCE_REQUIRED = "아바타 원본 사진을 먼저 골라 주세요"
AVATAR_NOT_CREATED = "아바타를 먼저 만들어 주세요"
# 앱(frontend/lib/matching/model/data/paid_card.dart)이 구매 402 를 이 문구 글자 그대로도 비교한다 — 바꾸면 앱이 일반 실패로 떨어진다. 기계용 code 는 CODE_HEARTS_NOT_ENOUGH.
HEARTS_NOT_ENOUGH = "하트가 모자라요"
# 큐 설정이 비었거나(503) 작업 등록이 실패했을 때(502). 둘 다 사용자가 할 일은 같다 — 잠시 후 다시.
AVATAR_QUEUE_UNAVAILABLE = "지금은 아바타를 만들 수 없어요, 잠시 후 다시 시도해 주세요"
# 추천 코드(화면 20) — pen 값이 오면 문구를 맞춘다
REFERRAL_CODE_NOT_FOUND = "없는 코드예요, 다시 확인해 주세요"
REFERRAL_CODE_NOT_ALLOWED = "이 코드는 쓸 수 없어요"
REFERRAL_ALREADY_REDEEMED = "추천 코드는 한 번만 입력할 수 있어요"

# 카드 · 수락함
CARD_NOT_FOUND = "카드를 찾을 수 없어요"
CARD_ALREADY_DECIDED = "이미 결정한 카드예요"
CARD_EXPIRED = "지난 카드예요"
ACCEPTANCE_NOT_FOUND = "수락을 찾을 수 없어요"
ACCEPTANCE_ALREADY_ANSWERED = "이미 답한 수락이에요"
ACCEPTANCE_EXPIRED = "기한이 지났어요"
UNKNOWN_NOTIFICATION_SETTING = "알 수 없는 알림 설정이에요"
# 유료 카드(지시문 22): 제안이 offered 가 아니거나 대상이 자격을 잃었다(409). 앱은 화면을 새로 읽는다.
# 앱(paid_card.dart)이 구매 409 를 이 문구 글자 그대로도 비교한다 — 바꾸면 앱이 일반 실패로 떨어진다. 기계용 code 는 CODE_PAID_OFFER_GONE.
PAID_OFFER_GONE = "지금은 열 수 없는 카드예요"
# 유료 카드 구매 오류(POST /cards/paid/{offer_id}/purchase)의 기계용 code. 응답 {"detail": <문구>, "code": <아래 값>} — detail 은 그대로다.
CODE_HEARTS_NOT_ENOUGH = "hearts_not_enough"
CODE_PAID_OFFER_GONE = "paid_offer_gone"
MATCH_CONFLICT = "매칭 정보를 다시 확인해 주세요"

# 채팅 · 신뢰 확인 게이트
CHAT_NOT_FOUND = "대화를 찾을 수 없어요"
CHAT_CLOSED = "종료된 대화예요"
CHAT_LEFT = "이미 나간 대화예요"
CHAT_PARTNER_LEFT = "상대가 대화를 나갔어요"
TRUST_ALREADY_ANSWERED = "이미 수락했어요"
TRUST_DEADLINE_PASSED = "응답 기한이 지났어요"
# 우리 통할까?(설계 2026-12-12 §5). 글자는 12-12 사용자 확정. WEEKLY_LIMIT · STARTED 는 앱 chat_errors.dart 가 글자로 알아본다(바꾸면 둘 다).
PAIR_GAME_WEEKLY_LIMIT = "이번 주에는 3번 모두 시작했어요. 상대가 시작한 게임은 함께할 수 있어요"
PAIR_GAME_CLOSED = "시간이 지나 사라진 게임이에요"
PAIR_GAME_ALREADY_ANSWERED = "이미 답을 골랐어요"
PAIR_GAME_STARTED = "상대가 먼저 시작했어요"

# 신고 · 차단 · 정지(조각 6)
# 대상 종류(프로필 · 메시지 · 리뷰 · 투표 글)와 상관없는 한 문구(사용자 10-04). 앱이 글자 그대로 비교한다(safety_errors.dart).
ALREADY_REPORTED = "이미 신고를 완료했어요"
REPORT_DAILY_LIMIT = "오늘은 더 신고할 수 없어요"
MESSAGE_NOT_FOUND = "메시지를 찾을 수 없어요"
ACCOUNT_SUSPENDED = "이용이 제한된 계정이에요"
ACCOUNT_WITHDRAWN = "탈퇴한 계정이에요"

# 문의하기: 한 사람 하루(한국 시간) 5건. 429. 앱은 detail 문구를 그대로 보인다.
INQUIRY_DAILY_LIMIT = "오늘은 더 문의할 수 없어요"

# 커뮤니티
POLL_NOT_FOUND = "질문을 찾을 수 없어요"
POLL_ALREADY_VOTED = "이미 투표했어요"
POLL_DAILY_LIMIT = "오늘은 글을 더 올릴 수 없어요"
POLL_COMMENT_NOT_FOUND = "댓글을 찾을 수 없어요"
POLL_COMMENT_DAILY_LIMIT = "오늘은 댓글을 더 달 수 없어요"
# 도배 막기(11-12 사용자 결정): 최근 1분 안 5개 넘으면 429, 같은 글에서 바로 전 댓글과 같은 본문이면 409.
# 앱은 둘 다 detail 을 글자 그대로 입력칸 위 토스트로 보인다(앱 수정 없음).
POLL_COMMENT_TOO_FAST = "댓글을 너무 빨리 달고 있어요. 잠시 후 다시 달아 주세요"
POLL_COMMENT_SAME_AS_LAST = "방금 단 댓글과 같은 내용이에요"
# 게시물 + 카테고리(할 일 19) 새 길(/community/feed · /items · /posts)만 쓴다. 옛 길(/community/polls)은 위 문구 그대로.
# 문구는 사용자 확정(2026-11-24).
COMMUNITY_ITEM_NOT_FOUND = "글을 찾을 수 없어요"
# 하루 10개는 투표 + 게시물 합산이다(DB create_community_item).
COMMUNITY_DAILY_LIMIT = "오늘은 글을 더 올릴 수 없어요"
# 공지(할 일 21) 상세 — 가려진 공지. 문구는 사용자 확정(2026-11-24).
COMMUNITY_NOTICE_NOT_FOUND = "공지를 찾을 수 없어요"

# 지인 리뷰
FRIEND_REVIEW_NOT_FOUND = "리뷰를 찾을 수 없어요"
FRIEND_REVIEW_ALREADY_WRITTEN = "이미 리뷰를 남겼어요"

# 무료로 하트 모으기
HEART_TASK_IN_REVIEW = "이미 확인 중이에요, 결과를 기다려 주세요"
HEART_TASK_MONTHLY_LIMIT = "이번 달에는 더 인증할 수 없어요"

# 인앱결제(billing/router.py, 인앱결제 계획서 7-2 초안 — pen 확정 뒤 같은 글자로). 응답 {"detail": <문구>, "code": <아래 값>},
# 앱은 code 로 가른다.
BILLING_UNAVAILABLE = "하트 지급이 늦어지고 있어요. 앱을 다시 열면 이어서 들어와요"
PURCHASE_INVALID = "결제를 확인하지 못했어요. 문제가 계속되면 문의해 주세요"
PURCHASE_OTHER_ACCOUNT = "다른 계정으로 결제한 하트예요. 결제한 계정으로 로그인하면 들어와요"
PURCHASE_TOKEN_USED = "이미 처리된 결제예요"
# 애플이 환불한(revocationDate) 거래(apple_router.py). 다시 보내도 하트가 들어갈 길이 없어 앱은 이 code 에서만 거래를 끝낸다
# (하트 없음) — 남겨 두면 같은 Apple ID 가 같은 상품을 다시 못 산다. 상태는 PURCHASE_INVALID 와 같은 422 다.
PURCHASE_REVOKED = "환불된 결제예요"
CODE_BILLING_UNAVAILABLE = "billing_unavailable"
CODE_PURCHASE_INVALID = "purchase_invalid"
CODE_PURCHASE_OTHER_ACCOUNT = "purchase_other_account"
CODE_PURCHASE_TOKEN_USED = "purchase_token_used"
CODE_PURCHASE_REVOKED = "purchase_revoked"
# 아이폰 결제 확인 키(apple_iap_*)가 아직 없다 — 문구는 BILLING_UNAVAILABLE 그대로, 앱은 모르는 코드라 '지급 지연'으로 둔다.
CODE_APPLE_NOT_CONFIGURED = "apple_not_configured"

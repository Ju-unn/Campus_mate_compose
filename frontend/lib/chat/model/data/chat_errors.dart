import 'package:campus_mate/common/failure.dart';

/// 서버가 409 로 돌려주는 채팅 쪽 문구(backend `app/core/errors.py` CHAT_CLOSED · CHAT_LEFT · CHAT_PARTNER_LEFT · TRUST_DEADLINE_PASSED · TRUST_ALREADY_ANSWERED · PAIR_GAME_STARTED · PAIR_GAME_WEEKLY_LIMIT · PAIR_GAME_CLOSED · PAIR_GAME_ALREADY_ANSWERED).
/// 앱은 상태코드를 못 보고 문구만 받으므로, **동작이 달라져야 하는 것들만** 여기서 알아본다.
// l10n-ignore-start(server-text): 서버 errors.py 문구와 글자까지 같아야 하는 비교 상수 — ARB 로 옮기면 분기가 조용히 죽는다
const String _chatClosed = '종료된 대화예요';
const String _chatLeft = '이미 나간 대화예요';
const String _chatPartnerLeft = '상대가 대화를 나갔어요';
const String _trustDeadlinePassed = '응답 기한이 지났어요';
const String _trustAlreadyAnswered = '이미 수락했어요';
const String _pairGameStarted = '상대가 먼저 시작했어요';
const String _pairGameWeeklyLimit = '이번 주에는 3번 모두 시작했어요. 상대가 시작한 게임은 함께할 수 있어요';
const String _pairGameClosed = '시간이 지나 사라진 게임이에요';
const String _pairGameAlreadyAnswered = '이미 답을 골랐어요';
// l10n-ignore-end

bool _isServerText(Failure failure, String text) => failure is ServerRejectedFailure && failure.serverMessage == text;

/// 화면에 띄울 실패. 기한이 지난 것과 이미 닫힌 것은 **사용자에게 같은 상황**이라 앱이 정한 하나의 종류
/// ([AppError.chatGateOver])로 묶고, 나머지는 그대로 돌려준다(서버 문구는 서버가 준 대로 보인다).
Failure chatFailure(Failure failure) => _isServerText(failure, _chatClosed) || _isServerText(failure, _trustDeadlinePassed)
    ? const AppErrorFailure(AppError.chatGateOver)
    : failure;

/// 나가기를 두 번 눌렀거나 재시도한 경우. **이미 나갔다면 원하던 결과가 이미 났다** —
/// 실패로 다루면 목록으로 못 돌아가고 방에 갇힌다.
bool isAlreadyLeft(Failure failure) => _isServerText(failure, _chatLeft);

/// 이 방에 더 쓸 수 없다(서버 `_guard_writable`: 닫힘 · 내가 나감 · 상대가 나감 · 정지). 우리 통할까? 답을 고르는 사이 이렇게 됐으면
/// 답은 하나도 저장되지 않았고 다시 보내도 같은 409 다 — 닫힌 게임처럼 방으로 돌아가 머리말을 다시 읽는다.
bool isChatUnwritable(Failure failure) =>
    _isServerText(failure, _chatClosed) || isAlreadyLeft(failure) || _isServerText(failure, _chatPartnerLeft);

/// 수락을 두 번 보냈다. **이미 수락돼 있으면 원하던 결과가 이미 났다** —
/// 오류로 띄우면 수락해 놓고 실패한 것처럼 보인다.
bool isTrustAlreadyAnswered(Failure failure) => _isServerText(failure, _trustAlreadyAnswered);

/// 우리 통할까? 둘이 거의 동시에 시작해 내 시작이 늦었다(PAIR_GAME_STARTED). **오류가 아니라 상대 게임에 낄 차례다** —
/// 방을 다시 읽어 「나도 하기」로 간다. 내가 고른 5개는 버린다(설계 §5).
bool isPairGameStarted(Failure failure) => _isServerText(failure, _pairGameStarted);

/// 우리 통할까? 이번 주 시작 3번을 다 썼다(PAIR_GAME_WEEKLY_LIMIT, 「시작하기」 로 질문을 받을 때). **오류 화면이 아니라
/// 시트 위 알림 한 번이다** — 상대가 시작한 게임에 「나도 하기」는 그대로 된다.
bool isPairGameWeeklyLimit(Failure failure) => _isServerText(failure, _pairGameWeeklyLimit);

/// 우리 통할까? 답을 보냈더니 그새 만료됐다(PAIR_GAME_CLOSED). 문제 화면에 남아 봐야 다시 보낼 수 없다 —
/// 방을 다시 읽어 닫힌 카드로 간다.
bool isPairGameClosed(Failure failure) => _isServerText(failure, _pairGameClosed);

/// 우리 통할까? 이미 보낸 답이 있다(PAIR_GAME_ALREADY_ANSWERED, 다른 기기 · 재시도). **원하던 결과가 이미 났다** —
/// 방을 다시 읽어 기다림 · 결과 카드로 간다.
bool isPairGameAlreadyAnswered(Failure failure) => _isServerText(failure, _pairGameAlreadyAnswered);

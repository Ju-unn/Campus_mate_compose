import 'dart:async';

import 'package:campus_mate/chat/model/data/chat_room.dart';
import 'package:campus_mate/chat/model/data/conversation.dart';
import 'package:campus_mate/chat/model/data/message.dart';
import 'package:campus_mate/chat/model/data/message_page.dart';
import 'package:campus_mate/chat/model/data/user_event.dart';
import 'package:campus_mate/chat/model/repository/chat_repository.dart';
import 'package:campus_mate/chat/model/repository/message_stream.dart';
import 'package:campus_mate/chat/model/repository/user_event_stream.dart';
import 'package:campus_mate/chat/viewmodel/user_channel.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_question.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';

/// 화면·ViewModel 테스트용 가짜 저장소. 돌려줄 값을 필드로 바꿔 끼운다.
class FakeChatRepository implements ChatRepository {
  Result<List<Conversation>> conversations = const Success([]);
  Result<ChatRoom>? room;
  Result<MessagePage> messages = const Success(MessagePage(messages: [], hasMore: false));
  Result<Message?> sendResult = const Success(null);
  Result<void> writeResult = const Success(null);
  Result<TrustAcceptOutcome> trustResult = const Success(TrustAcceptOutcome(passed: false));

  final List<String> sent = [];

  /// 보낼 때마다 실린 client id — 다시 보낸 같은 글이 같은 id 를 싣는지 볼 때 쓴다.
  final List<String> sentClientIds = [];
  final List<({DateTime? before, String? beforeId})> pages = [];
  int readCount = 0;
  int leaveCount = 0;
  int trustCount = 0;

  /// 방 머리말을 읽은 횟수. 구독 줄 하나로 머리말을 다시 읽는지 볼 때 쓴다.
  int roomFetchCount = 0;

  /// 응답을 읽다 터지는 경우. `Result` 로 감싸지지 않고 그대로 올라온다.
  bool throwOnTrust = false;

  /// 조회 중에 구독 줄이 들어오는 상황을 만들 때 쓴다.
  void Function()? onFetchMessages;

  /// 대화 목록을 읽은 횟수. 차단 뒤 목록을 새로 읽는지 볼 때 쓴다.
  int conversationsFetchCount = 0;

  @override
  Future<Result<List<Conversation>>> fetchConversations() async {
    conversationsFetchCount += 1;
    if (holdConversations case final hold?) {
      await hold.future;
    }
    return conversations;
  }

  /// 채워 두면 대화 목록 조회가 이것이 끝날 때까지 멈춘다 — 읽는 도중에 또 읽으려는 상황용.
  Completer<void>? holdConversations;

  @override
  Future<Result<ChatRoom>> fetchRoom(String matchId) async {
    roomFetchCount += 1;
    await holdRoom?.future;
    return room!;
  }

  /// 채워 두면 머리말 조회가 이것이 끝날 때까지 멈춘다 — 조회 도중에 다른 일이 일어나는 상황용.
  Completer<void>? holdRoom;

  @override
  Future<Result<MessagePage>> fetchMessages(
    String matchId, {
    DateTime? before,
    String? beforeId,
  }) async {
    pages.add((before: before, beforeId: beforeId));
    onFetchMessages?.call();
    return messages;
  }

  /// 상대 읽음 확인(메시지 1건 조회)이 돌려줄 값과 부른 횟수.
  Result<PartnerRead> partnerReadResult = const Success(PartnerRead.unknown());
  int partnerReadFetchCount = 0;

  /// 채워 두면 상대 읽음 확인이 이것이 끝날 때까지 멈춘다 — 확인이 겹쳐 불리는지 볼 때 쓴다.
  Completer<void>? holdPartnerRead;

  @override
  Future<Result<PartnerRead>> fetchPartnerRead(String matchId) async {
    partnerReadFetchCount += 1;
    await holdPartnerRead?.future;
    return partnerReadResult;
  }

  @override
  Future<Result<Message?>> sendMessage(String matchId, String body, {required String clientId}) async {
    sent.add(body);
    sentClientIds.add(clientId);
    await holdSend?.future;
    return sendResult;
  }

  /// 채워 두면 보내기가 이것이 끝날 때까지 멈춘다 — 보내는 동안 입력칸에 새로 쓰는 상황용.
  Completer<void>? holdSend;

  @override
  Future<Result<void>> markRead(String matchId) async {
    readCount += 1;
    return writeResult;
  }

  @override
  Future<Result<void>> leave(String matchId) async {
    leaveCount += 1;
    await holdLeave?.future;
    return writeResult;
  }

  /// 채워 두면 나가기 응답이 이것이 끝날 때까지 멈춘다 — 응답 전에 버려지는 상황용.
  Completer<void>? holdLeave;

  @override
  Future<Result<TrustAcceptOutcome>> acceptTrust(String matchId) async {
    trustCount += 1;
    if (throwOnTrust) {
      throw StateError('boom');
    }
    return trustResult;
  }

  Result<List<PairGameQuestion>> pairGameQuestions = const Success([]);
  Result<PairGameState>? pairGameSubmitResult;
  final List<({List<int> questionIds, List<String> choices})> pairGameSubmits = [];

  /// 채워 두면 답 보내기가 이것이 끝날 때까지 멈춘다 — 보내는 중에 다시 누르는 상황용.
  Completer<void>? holdPairGameSubmit;

  @override
  Future<Result<List<PairGameQuestion>>> fetchPairGameQuestions(String matchId) async => pairGameQuestions;

  @override
  Future<Result<PairGameState>> submitPairGameAnswers(
    String matchId,
    List<int> questionIds,
    List<String> choices,
  ) async {
    pairGameSubmits.add((questionIds: questionIds, choices: choices));
    await holdPairGameSubmit?.future;
    return pairGameSubmitResult!;
  }
}

const String partnerId = 'p2';
const String myId = 'p1';

/// 방 하나. 기본은 **매칭한 지 얼마 안 된 · 아무도 수락하지 않은** 상태다.
ChatRoom roomFixture({
  DateTime? createdAt,
  String? myResponse,
  bool passed = false,
  DateTime? passedAt,
  bool partnerLeft = false,
  String? kakaoId,
  String? myKakaoId,
  List<String> photoUrls = const [],
  PartnerRead partnerRead = const PartnerRead.unknown(),
  // 실제 라우터로 14c 를 여는 시험은 UUID 상대가 필요하다(경로 id 검사).
  String partnerProfileId = partnerId,
  String? avatarUrl,
  // 매칭 → 응답 기한 길이. 앱은 이 값을 갖지 않고 서버 두 시각에서 읽는다 — 시험만 방을 만들 때 고른다.
  Duration gateDeadline = const Duration(hours: 48),
  // 매칭 → 확인 시트 시각(서버 prompt_at). 비우면 키가 없는 옛 서버 — 앱이 매칭 + 24시간으로 대신한다.
  Duration? promptAfter,
  PairGameState? pairGame,
}) {
  final created = createdAt ?? DateTime.now();
  return ChatRoom(
    matchId: 'm1',
    partner: ChatPartner(profileId: partnerProfileId, nickname: '여우비', avatarUrl: avatarUrl),
    createdAt: created,
    gate: TrustGate(
      passed: passed,
      passedAt: passedAt,
      partnerLeft: partnerLeft,
      deadlineAt: created.add(gateDeadline),
      promptAt: promptAfter == null ? null : created.add(promptAfter),
      myResponse: myResponse,
    ),
    kakaoId: kakaoId,
    myKakaoId: myKakaoId,
    photoUrls: photoUrls,
    partnerRead: partnerRead,
    pairGame: pairGame,
  );
}

Message messageFixture({
  String id = 'msg-1',
  String senderId = partnerId,
  MessageKind kind = MessageKind.text,
  String body = '안녕하세요',
  DateTime? createdAt,
}) {
  return Message(
    id: id,
    senderId: senderId,
    body: body,
    kind: kind,
    createdAt: createdAt ?? DateTime(2026, 9, 22, 14, 10),
  );
}

Conversation conversationFixture({
  String matchId = 'm1',
  String nickname = '여우비',
  String? lastMessage = '내일 시간 괜찮으세요?',
  MessageKind? lastMessageKind = MessageKind.text,
  int unreadCount = 0,
  DateTime? lastMessageAt,
}) {
  return Conversation(
    matchId: matchId,
    partner: ChatPartner(profileId: partnerId, nickname: nickname),
    lastMessageAt: lastMessageAt ?? DateTime(2026, 9, 22, 14, 14),
    unreadCount: unreadCount,
    trustPassed: false,
    remainingSeconds: 3600,
    lastMessage: lastMessage,
    lastMessageKind: lastMessageKind,
  );
}

/// Supabase Realtime 자리에 끼우는 가짜. [push] 로 새 메시지가 온 것처럼 만든다.
class FakeMessageStream implements MessageStream {
  final StreamController<Message> _controller = StreamController<Message>.broadcast();
  final List<String> subscribed = [];
  bool isClosed = false;
  /// 구독마다 받은 "다시 붙음" 콜백. 옛 구독 것도 남겨 늦게 오는 신호를 흉내 낸다.
  final List<void Function()?> _onRejoined = [];
  /// 구독마다 받은 "글을 밀어 줄 준비됨" 콜백. [_onRejoined] 와 같은 방식으로 옛 구독 것도 남긴다.
  final List<void Function()?> _onReady = [];

  @override
  Stream<Message> subscribe(String matchId, {void Function()? onRejoined, void Function()? onReady}) {
    subscribed.add(matchId);
    _onRejoined.add(onRejoined);
    _onReady.add(onReady);
    return _controller.stream.doOnCancel(() => isClosed = true);
  }

  void push(Message message) => _controller.add(message);

  /// 통로가 끊긴 상황(백로그 19). 실제 구현은 Realtime 의 channelError·timedOut 을 이렇게 올린다.
  void pushError() => _controller.addError(StateError('realtime channelError'));

  /// 끊겼던 통로가 스스로 다시 붙은 상황(결함 A12) — 기본은 마지막 구독, [subscription] 으로 옛 구독(0부터).
  void rejoin({int? subscription}) => _onRejoined[subscription ?? _onRejoined.length - 1]?.call();

  /// 서버가 이 구독의 글을 실제로 밀어 줄 준비가 됐을 수 있는 순간(E-CHAT-67) — 처음 붙음이거나 postgres_changes
  /// 구독이 만들어졌다는 system 이벤트. 기본은 마지막 구독, [subscription] 으로 옛 구독(0부터).
  void ready({int? subscription}) => _onReady[subscription ?? _onReady.length - 1]?.call();
}

/// 사용자 채널(`user:<내 id>`) 자리에 끼우는 가짜. 구독마다 통로를 따로 만든다 — 옛 구독이 늦게 뱉는 신호도 흉내 낼 수 있다.
class FakeUserEventStream implements UserEventStream {
  final List<String> subscribed = [];
  final List<StreamController<UserEvent>> _channels = [];
  final List<void Function()?> _onSubscribed = [];

  /// 받는 쪽이 끊은(채널을 닫은) 구독 수.
  int closedCount = 0;

  @override
  Stream<UserEvent> subscribe(String profileId, {void Function()? onSubscribed}) {
    subscribed.add(profileId);
    _onSubscribed.add(onSubscribed);
    final channel = StreamController<UserEvent>(onCancel: () => closedCount++);
    _channels.add(channel);
    return channel.stream;
  }

  /// 지금 열려 있는 구독 수.
  int get openCount => subscribed.length - closedCount;

  int _pick(int? subscription) => subscription ?? _channels.length - 1;

  /// 서버가 입장을 받아 줬다(SUBSCRIBED). 기본은 마지막 구독, [subscription] 으로 옛 구독(0부터).
  void connect({int? subscription}) => _onSubscribed[_pick(subscription)]?.call();

  void push(UserEvent event, {int? subscription}) => _channels[_pick(subscription)].add(event);

  /// 입장 거부(정책 없음) · 끊김 · 타임아웃. 진짜 구현은 이것들을 스트림 오류로 올린다.
  void fail({int? subscription}) => _channels[_pick(subscription)].addError(StateError('realtime channelError'));
}

/// 사용자 채널의 연결 상태만 정해 두는 가짜 — 방 · 목록 폴링 간격 시험용. [setLive] 로 붙음 · 끊김을 바꾼다.
class FakeUserChannel extends UserChannel {
  FakeUserChannel({this.initiallyLive = false});

  final bool initiallyLive;

  @override
  bool build() => initiallyLive;

  void setLive(bool live) => state = live;
}

extension _CancelHook<T> on Stream<T> {
  /// 구독이 끊겼는지 보려고 쓴다 — `StreamController.broadcast` 는 onCancel 이 늦게 불려서
  /// 화면이 닫혔는지 확인하려면 구독 쪽에 걸어야 한다.
  Stream<T> doOnCancel(void Function() onCancel) {
    // 구독 취소가 이 감싸개의 끝이라 닫지 않는다(원본 통로도 닫히지 않는다) — lib 의 RealtimeMessageStream 과 같다.
    // ignore: close_sinks
    late StreamController<T> controller;
    StreamSubscription<T>? subscription;
    controller = StreamController<T>(
      onListen: () => subscription = listen(controller.add, onError: controller.addError),
      onCancel: () {
        onCancel();
        return subscription?.cancel();
      },
    );
    return controller.stream;
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:campus_mate/chat/model/data/message.dart';
import 'package:campus_mate/chat/model/repository/http_chat_repository.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/core/http/api_client.dart';
import 'package:campus_mate/core/http/http_send.dart';
import 'package:campus_mate/core/l10n/error_text.dart';
import 'package:campus_mate/l10n/app_localizations_ko.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockGoTrueClient extends Mock implements GoTrueClient {}

class MockSession extends Mock implements Session {}

void main() {
  late MockGoTrueClient auth;

  setUp(() {
    auth = MockGoTrueClient();
    final session = MockSession();
    when(() => session.accessToken).thenReturn('token-abc');
    when(() => auth.currentSession).thenReturn(session);
  });

  HttpChatRepository buildRepository(http.Client client) {
    return HttpChatRepository(ApiClient('https://api.test', client, auth));
  }

  http.Response jsonResponse(Object body, [int status = 200]) {
    return http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  test('대화 목록을 읽는다', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://api.test/chat/conversations');
      expect(request.headers['Authorization'], 'Bearer token-abc');
      return jsonResponse({
        'conversations': [
          {
            'match_id': 'm1',
            'partner': {'profile_id': 'p2', 'nickname': '여우비', 'avatar_url': null},
            'last_message': '내일 시간 괜찮으세요?',
            'last_message_kind': 'text',
            'last_message_at': '2026-09-22T14:14:00+09:00',
            'unread_count': 2,
            'trust_passed': false,
            'my_trust_response': null,
            'remaining_seconds': 3600,
          },
        ],
      });
    });

    final result = await buildRepository(client).fetchConversations();

    final conversations = result.when(onSuccess: (value) => value, onFailure: (_) => null);
    expect(conversations!.single.partner.nickname, '여우비');
    expect(conversations.single.unreadCount, 2);
    expect(conversations.single.hasAccepted, isFalse);
  });

  test('첫 페이지에는 커서를 붙이지 않는다', () async {
    late Uri seen;
    final client = MockClient((request) async {
      seen = request.url;
      return jsonResponse({'messages': [], 'has_more': false});
    });

    await buildRepository(client).fetchMessages('m1');

    expect(seen.path, '/chat/matches/m1/messages');
    expect(seen.queryParameters['limit'], '50');
    expect(seen.queryParameters.containsKey('before'), isFalse);
    expect(seen.queryParameters.containsKey('before_id'), isFalse);
  });

  test('더 불러올 때는 시각과 id 를 함께 보낸다', () async {
    late Uri seen;
    final client = MockClient((request) async {
      seen = request.url;
      return jsonResponse({'messages': [], 'has_more': false});
    });

    await buildRepository(client).fetchMessages(
      'm1',
      before: DateTime.utc(2026, 9, 22, 5),
      beforeId: 'msg-9',
    );

    // 시각만 보내면 같은 시각에 들어간 두 줄 중 하나가 페이지 경계에서 빠진다.
    expect(seen.queryParameters['before'], '2026-09-22T05:00:00.000Z');
    expect(seen.queryParameters['before_id'], 'msg-9');
  });

  test('메시지 목록은 오래된 것부터 담아 준다', () async {
    final client = MockClient((request) async {
      // 서버는 최신순으로 준다.
      return jsonResponse({
        'messages': [
          {
            'id': 'm2', 'sender_id': 'p1', 'kind': 'text', 'body': '두 번째',
            'created_at': '2026-09-22T14:20:00+09:00',
          },
          {
            'id': 'm1', 'sender_id': 'p2', 'kind': 'text', 'body': '첫 번째',
            'created_at': '2026-09-22T14:10:00+09:00',
          },
        ],
        'has_more': true,
      });
    });

    final result = await buildRepository(client).fetchMessages('m1');

    final page = result.when(onSuccess: (value) => value, onFailure: (_) => null);
    expect(page!.messages.map((m) => m.body), ['첫 번째', '두 번째']);
    expect(page.hasMore, isTrue);
  });

  test('상대 읽음 확인은 메시지 1건만 묻고 partner_last_read_at 만 읽는다', () async {
    // 방 머리말을 묻지 않는다 — 부를 때마다 실사진 서명 URL 이 새로 만들어져 앱바 아바타가 깜박인다.
    late http.Request seen;
    final client = MockClient((request) async {
      seen = request;
      return jsonResponse({
        'messages': [
          {
            'id': 'm2', 'sender_id': 'p1', 'kind': 'text', 'body': '두 번째',
            'created_at': '2026-09-22T14:20:00+09:00',
          },
        ],
        'has_more': true,
        'partner_last_read_at': '2026-09-22T14:15:00+09:00',
      });
    });

    final result = await buildRepository(client).fetchPartnerRead('m1');

    expect((seen.method, seen.url.path), ('GET', '/chat/matches/m1/messages'));
    expect(seen.url.queryParameters, {'limit': '1'});
    final read = result.when(onSuccess: (value) => value, onFailure: (_) => null)!;
    expect(read.hasNotRead(DateTime.parse('2026-09-22T14:14:59+09:00')), isFalse);
    expect(read.hasNotRead(DateTime.parse('2026-09-22T14:15:01+09:00')), isTrue);
  });

  test('메시지 목록 응답의 partner_last_read_at 도 페이지에 담는다', () async {
    final client = MockClient((request) async =>
        jsonResponse({'messages': [], 'has_more': false, 'partner_last_read_at': null}));

    final result = await buildRepository(client).fetchMessages('m1');

    final page = result.when(onSuccess: (value) => value, onFailure: (_) => null)!;
    // null = 상대가 한 번도 안 읽음 → 내 줄은 전부 안 읽음이다.
    expect(page.partnerRead.hasNotRead(DateTime.utc(2000)), isTrue);
  });

  test('모르는 종류의 줄은 건너뛰고 나머지를 보여준다', () async {
    final client = MockClient((request) async {
      return jsonResponse({
        'messages': [
          {
            'id': 'm2', 'sender_id': 'p1', 'kind': 'sticker', 'body': '??',
            'created_at': '2026-09-22T14:20:00+09:00',
          },
          {
            'id': 'm1', 'sender_id': 'p2', 'kind': 'text', 'body': '안녕하세요',
            'created_at': '2026-09-22T14:10:00+09:00',
          },
        ],
        'has_more': false,
      });
    });

    final result = await buildRepository(client).fetchMessages('m1');

    // 한 줄 때문에 대화 전체가 안 보이면 그게 더 큰 사고다.
    final page = result.when(onSuccess: (value) => value, onFailure: (_) => null);
    expect(page!.messages.map((m) => m.body), ['안녕하세요']);
  });

  test('보낸 줄을 그대로 돌려받는다', () async {
    const clientId = '3f1c2d4e-5a6b-4c7d-8e9f-0a1b2c3d4e5f';
    late String body;
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://api.test/chat/matches/m1/messages');
      body = request.body;
      return jsonResponse({
        'message': {
          'id': 'm9', 'sender_id': 'p1', 'kind': 'text', 'body': '안녕하세요',
          'created_at': '2026-09-22T14:30:00+09:00',
        },
      }, 201);
    });

    final result = await buildRepository(client).sendMessage('m1', '안녕하세요', clientId: clientId);

    // client_id 는 다시 보낸 같은 글을 서버가 한 줄로 알아보는 표다(1.0.7 #8).
    expect(jsonDecode(body), {'body': '안녕하세요', 'client_id': clientId});
    expect(result.when(onSuccess: (m) => m?.kind, onFailure: (_) => null), MessageKind.text);
  });

  test('신뢰 확인 수락은 바디 없이 보낸다', () async {
    late http.Request seen;
    final client = MockClient((request) async {
      seen = request;
      return jsonResponse({'passed': true, 'kakao_id': 'fox_rain'});
    });

    final result = await buildRepository(client).acceptTrust('m1');

    // 결정 11 로 고를 것이 없어졌다 — 바디가 붙으면 그 자체가 설계 착오다.
    expect(seen.body, isEmpty);
    expect(result.when(onSuccess: (o) => o.kakaoId, onFailure: (_) => null), 'fox_rain');
  });

  test('우리 통할까? 질문 5개를 읽는다', () async {
    final client = MockClient((request) async {
      expect((request.method, request.url.toString()), ('GET', 'https://api.test/chat/matches/m1/pair-game/questions'));
      return jsonResponse({
        'questions': [
          {'id': 301, 'topic': 'rest', 'option_a': '바다', 'option_b': '산'},
        ],
      });
    });

    final result = await buildRepository(client).fetchPairGameQuestions('m1');

    final questions = result.when(onSuccess: (value) => value, onFailure: (_) => null)!;
    expect(questions.map((q) => (q.id, q.optionA, q.optionB)), [(301, '바다', '산')]);
  });

  test('우리 통할까? 답은 질문 id · 고른 답을 같은 순서로 보내고 게임 상태를 돌려받는다', () async {
    late http.Request seen;
    final client = MockClient((request) async {
      seen = request;
      return jsonResponse({
        'pair_game': {
          'status': 'waiting_partner',
          'started_by_me': true,
          'expires_at': '2026-12-15T05:00:00Z',
          'result': null,
        },
      });
    });

    final result = await buildRepository(client)
        .submitPairGameAnswers('m1', [101, 201, 301, 401, 501], ['a', 'b', 'a', 'b', 'a']);

    expect((seen.method, seen.url.toString()), ('POST', 'https://api.test/chat/matches/m1/pair-game/answers'));
    expect(jsonDecode(seen.body), {
      'question_ids': [101, 201, 301, 401, 501],
      'choices': ['a', 'b', 'a', 'b', 'a'],
    });
    expect(result.when(onSuccess: (s) => s.status, onFailure: (_) => null), PairGameStatus.waitingPartner);
  });

  test('409 는 서버가 준 문구를 그대로 실어 온다', () async {
    final client = MockClient((request) async => jsonResponse({'detail': '이미 나간 대화예요'}, 409));

    final result = await buildRepository(client).leave('m1');

    final failure = result.when(onSuccess: (_) => null, onFailure: (value) => value);
    expect(failure, isA<ServerRejectedFailure>());
    expect(failureText(AppLocalizationsKo(), failure!), '이미 나간 대화예요');
  });

  test('통과 전에는 방 응답에 카카오톡 아이디가 없다', () async {
    final client = MockClient((request) async {
      return jsonResponse({
        'match_id': 'm1',
        'created_at': '2026-09-22T10:00:00+09:00',
        'chat_closed_at': null,
        'my_last_read_at': null,
        'partner': {'profile_id': 'p2', 'nickname': '여우비', 'avatar_url': null},
        'gate': {
          'my_response': null,
          'passed': false,
          'partner_left': false,
          'deadline_at': '2026-09-24T10:00:00+09:00',
          'remaining_seconds': 172800,
        },
      });
    });

    final result = await buildRepository(client).fetchRoom('m1');

    final room = result.when(onSuccess: (value) => value, onFailure: (_) => null);
    expect(room!.kakaoId, isNull);
    expect(room.photoUrls, isEmpty);
    expect(room.gate.accepted, isFalse);
    // 서버가 passed_at 을 내려주기 전 응답과도 호환된다(백로그 20).
    expect(room.gate.passedAt, isNull);
  });

  test('통과 시각을 읽어 14b 카드 자리를 정한다', () async {
    final client = MockClient((request) async {
      return jsonResponse({
        'match_id': 'm1',
        'created_at': '2026-09-22T10:00:00+09:00',
        'partner': {'profile_id': 'p2', 'nickname': '여우비', 'avatar_url': null},
        'gate': {
          'my_response': 'accept',
          'passed': true,
          'passed_at': '2026-09-22T12:30:00+09:00',
          'partner_left': false,
          'deadline_at': '2026-09-24T10:00:00+09:00',
        },
        'kakao_id': 'fox_rain',
      });
    });

    final result = await buildRepository(client).fetchRoom('m1');

    final room = result.when(onSuccess: (value) => value, onFailure: (_) => null);
    expect(room!.gate.passedAt, DateTime.parse('2026-09-22T03:30:00Z').toLocal());
  });

  // 10-13 아이폰: 와이파이 ↔ LTE 전환 중 나간 요청이 끝내 안 돌아왔다. 방에 들어올 때 찍는 읽음이 걸리면
  // 방 안 상대 읽음 확인이 시작되지 않는다 — 다시 찍어도 해가 없는 이 쓰기만 조회와 같은 시간에 끊는다(대장 결정 10-13).
  group('응답이 끝내 오지 않는 쓰기', () {
    testWidgets('읽음 찍기(PATCH /read)는 시간 제한이 지나면 NetworkFailure 로 끝난다', (tester) async {
      final client = MockClient((request) => Completer<http.Response>().future);
      Object? outcome;
      unawaited(buildRepository(client)
          .markRead('m1')
          .then((result) => outcome = result.when(onSuccess: (_) => 'success', onFailure: (f) => f)));

      await tester.pump(readTimeout - const Duration(milliseconds: 1));
      expect(outcome, isNull);

      await tester.pump(const Duration(milliseconds: 1));
      expect(outcome, isA<NetworkFailure>());
    });

    // 11-13 출시 전 점검: 보내기도 쓰기 기본 상한(30초)에 끊는다 — 끊기면 실패로 돌아가 글이 입력칸으로 돌아온다
    // (chat_input_bar: send 가 false 면 비웠던 글을 되돌린다). 서버가 뒤늦게 받았다면 다시 보낸 글이 두 번 갈 수 있다.
    testWidgets('보내기(POST)는 30초가 지나면 NetworkFailure 로 끝난다', (tester) async {
      final client = MockClient((request) => Completer<http.Response>().future);
      Object? outcome;
      unawaited(buildRepository(client)
          .sendMessage('m1', '안녕하세요', clientId: '3f1c2d4e-5a6b-4c7d-8e9f-0a1b2c3d4e5f')
          .then((result) => outcome = result.when(onSuccess: (m) => m?.body, onFailure: (f) => f)));

      await tester.pump(writeTimeout - const Duration(milliseconds: 1));
      expect(outcome, isNull);

      await tester.pump(const Duration(milliseconds: 1));
      expect(outcome, isA<NetworkFailure>());
    });
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:campus_mate_admin/auth/admin_auth.dart';
import 'package:campus_mate_admin/widgets/admin_button.dart';
import 'package:campus_mate_admin/widgets/admin_toast.dart';
import 'package:campus_mate_admin/widgets/status_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes.dart';
import '../helpers/fortune_message_fakes.dart';

/// 포춘쿠키 쪽지(`/fortune-messages`) — pen 에 화면이 없어 공지사항 틀을 따른다: 머리 줄 [쪽지 넣기] → 표 → 안내.
/// 넣기 + 켜기/끄기만(지우기 · 글 고치기 없음, 사용자 결정 12-12).
void main() {
  const aal2 = MfaState(aal2: true, factorId: 'f');
  const failedText = '처리하지 못했어요. 다시 시도해 주세요.';
  const topicFullText = '이 주제는 쪽지가 99개로 꽉 차서 더 넣을 수 없어요';
  const tooFewActiveText = '켜진 쪽지가 30개뿐이라 더 끌 수 없어요. 다른 쪽지를 먼저 켜 주세요';

  Future<FakeFortuneServer> open(
    WidgetTester tester, {
    FakeFortuneServer? server,
    String path = '/fortune-messages',
    Size size = const Size(1440, 900),
  }) async {
    final fake = server ?? FakeFortuneServer(rows: [fortuneRow(101, headline: '말 걸어 볼까요'), fortuneRow(401, topic: 'me', active: false)]);
    await pumpAdminApp(tester, auth: FakeAdminAuth(mfa: aal2), api: fake.api(), initialPath: path, size: size);
    return fake;
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder button(String label) => find.widgetWithText(AdminButton, label);
  Finder inDialog(Finder f) => find.descendant(of: key('fortune-dialog'), matching: f);
  Finder inRow(int id, Finder f) => find.descendant(of: key('fortune-row-$id'), matching: f);
  StatusBadge badgeOf(WidgetTester tester, int id) => tester.widget<StatusBadge>(inRow(id, find.byType(StatusBadge)));
  bool sendable(WidgetTester tester) => tester.widget<AdminButton>(inDialog(button('넣기'))).onPressed != null;

  Future<void> letToastGo(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String field, String text) async {
    await tester.enterText(find.descendant(of: key(field), matching: find.byType(TextField)), text);
    await tester.pump();
  }

  Future<void> fillForm(WidgetTester tester) async {
    await tester.tap(button('쪽지 넣기'));
    await tester.pumpAndSettle();
    await tester.tap(key('fortune-topic-heart'));
    await tester.pump();
    await type(tester, 'fortune-headline', '  마음이 먼저예요 ');
    await type(tester, 'fortune-body', ' 오늘은 내 마음을 먼저 들어 봐요  ');
  }

  testWidgets('사이드 메뉴 "포춘쿠키 쪽지"를 누르면 /fortune-messages, TopBar 도 "포춘쿠키 쪽지"', (tester) async {
    await open(tester, path: '/');

    await tester.tap(key('nav-fortuneMessages'));
    await tester.pumpAndSettle();

    expect(locationOf(tester), '/fortune-messages');
    expect(find.text('포춘쿠키 쪽지'), findsNWidgets(2)); // 메뉴 + TopBar
  });

  testWidgets('목록: 번호 · 주제 글자 · 한마디 · 설명, 꺼진 쪽지도 보이고 배지(켜짐 · 꺼짐)와 단추([끄기] · [켜기])로 가른다', (tester) async {
    await open(tester);

    for (final text in ['101', '대화', '말 걸어 볼까요', '쪽지 설명']) {
      expect(inRow(101, find.text(text)), findsOneWidget, reason: text);
    }
    expect(inRow(401, find.text('나')), findsOneWidget);
    expect((badgeOf(tester, 101).label, badgeOf(tester, 101).tone), ('켜짐', StatusTone.success));
    expect((badgeOf(tester, 401).label, badgeOf(tester, 401).tone), ('꺼짐', StatusTone.neutral));
    expect(inRow(101, button('끄기')), findsOneWidget);
    expect(inRow(401, button('켜기')), findsOneWidget);
    expect(find.text('번호 순 · 꺼진 쪽지도 보여요 · 켜진 쪽지 1개'), findsOneWidget);
  });

  testWidgets('주제 글자: talk 대화 · heart 마음 · meet 만남 · me 나', (tester) async {
    await open(
      tester,
      server: FakeFortuneServer(rows: [fortuneRow(101), fortuneRow(201, topic: 'heart'), fortuneRow(301, topic: 'meet'), fortuneRow(401, topic: 'me')]),
    );

    for (final (id, label) in [(101, '대화'), (201, '마음'), (301, '만남'), (401, '나')]) {
      expect(inRow(id, find.text(label)), findsOneWidget, reason: '$id');
    }
  });

  testWidgets('가장 좁은 창(1280)에서도 표 줄이 넘치지 않는다(40자 한마디 · 60자 설명 · 배지 · 단추)', (tester) async {
    await open(
      tester,
      size: const Size(1280, 720),
      server: FakeFortuneServer(rows: [fortuneRow(130, headline: '가' * 40, body: '나' * 60), fortuneRow(431, topic: 'me', active: false)]),
    );

    expect(tester.takeException(), isNull);
    expect(inRow(130, button('끄기')), findsOneWidget);
    expect(inRow(431, button('켜기')), findsOneWidget);
  });

  testWidgets('쪽지가 없으면 빈 안내', (tester) async {
    await open(tester, server: FakeFortuneServer());

    expect(find.text('넣은 쪽지가 없어요'), findsOneWidget);
  });

  testWidgets('목록을 못 받으면 오류 + [다시 시도]', (tester) async {
    final server = FakeFortuneServer(rows: [fortuneRow(101)])..listFailure = 500;
    await open(tester, server: server);
    expect(find.text('쪽지를 불러오지 못했어요'), findsOneWidget);

    server.listFailure = null;
    await tester.tap(button('다시 시도'));
    await tester.pumpAndSettle();

    expect(key('fortune-row-101'), findsOneWidget);
  });

  testWidgets('목록 모양이 틀리면(모르는 주제) 못 받음과 같다', (tester) async {
    await open(tester, server: FakeFortuneServer(rows: [fortuneRow(101, topic: 'zzz')]));

    expect(find.text('쪽지를 불러오지 못했어요'), findsOneWidget);
  });

  for (final (status, what) in [(401, '토큰 거절'), (403, '권한 없음')]) {
    testWidgets('목록이 $status($what)이면 관문이 다시 판정한다 — /admin/me 를 한 번 더 부른다', (tester) async {
      final server = FakeFortuneServer()..listFailure = status;
      await open(tester, server: server, path: '/');
      final before = server.gateChecks.length;

      await tester.tap(key('nav-fortuneMessages'));
      await tester.pumpAndSettle();

      expect(server.gateChecks.length, before + 1);
    });
  }

  testWidgets('넣기: 주제 · 한마디 · 설명이 다 차야 [넣기]가 열리고, 보내면 공백 뗀 글자(번호 없음) → 토스트 + 목록 새로', (tester) async {
    final server = await open(tester);
    await tester.tap(button('쪽지 넣기'));
    await tester.pumpAndSettle();
    expect(sendable(tester), isFalse);
    await tester.tap(key('fortune-topic-heart'));
    await tester.pump();
    expect(sendable(tester), isFalse);
    await type(tester, 'fortune-headline', '마음이 먼저예요');
    expect(sendable(tester), isFalse);
    await type(tester, 'fortune-body', '   ');
    expect(sendable(tester), isFalse);
    await tester.tap(inDialog(button('취소')));
    await tester.pumpAndSettle();

    await fillForm(tester);
    expect(sendable(tester), isTrue);
    await tester.tap(inDialog(button('넣기')));
    await tester.pumpAndSettle();

    final sent = server.creates.single;
    expect(sent.headers['content-type'], startsWith('application/json'));
    expect(jsonDecode(sent.body), {'topic': 'heart', 'headline': '마음이 먼저예요', 'body': '오늘은 내 마음을 먼저 들어 봐요'});
    expect(key('fortune-dialog'), findsNothing);
    expect(find.widgetWithText(AdminToast, '쪽지를 넣었어요'), findsOneWidget);
    expect(server.lists.length, 2);
    expect(inRow(201, find.text('마음이 먼저예요')), findsOneWidget);
    await letToastGo(tester);
  });

  testWidgets('넣기: 그 주제가 꽉 찼으면(409 topic_full) 대화상자에 남아 꽉 참 실패 줄', (tester) async {
    final server = FakeFortuneServer(rows: [fortuneRow(101)])
      ..createFailure = 409
      ..createReason = 'topic_full';
    await open(tester, server: server);
    await fillForm(tester);

    await tester.tap(inDialog(button('넣기')));
    await tester.pumpAndSettle();

    expect(key('fortune-dialog'), findsOneWidget);
    expect(inDialog(find.text(topicFullText)), findsOneWidget);
    expect(server.lists.length, 1);
  });

  testWidgets('넣기: 그 밖의 실패(500)는 대화상자에 남아 일반 실패 줄', (tester) async {
    final server = FakeFortuneServer(rows: [fortuneRow(101)])..createFailure = 500;
    await open(tester, server: server);
    await fillForm(tester);

    await tester.tap(inDialog(button('넣기')));
    await tester.pumpAndSettle();

    expect(key('fortune-dialog'), findsOneWidget);
    expect(inDialog(find.text(failedText)), findsOneWidget);
    expect(server.lists.length, 1);
  });

  testWidgets('끄기: 확인 없이 PATCH {"active": false} → 토스트 + 목록 새로(꺼짐 배지 · [켜기])', (tester) async {
    final server = await open(tester);

    await tester.tap(inRow(101, button('끄기')));
    await tester.pumpAndSettle();

    final sent = server.patches.single;
    expect(sent.url.path, '/admin/fortune-messages/101');
    expect(jsonDecode(sent.body), {'active': false});
    expect(find.widgetWithText(AdminToast, '쪽지를 껐어요'), findsOneWidget);
    expect(server.lists.length, 2);
    expect(badgeOf(tester, 101).label, '꺼짐');
    expect(inRow(101, button('켜기')), findsOneWidget);
    await letToastGo(tester);
  });

  testWidgets('켜기: PATCH {"active": true} → 토스트 + 목록 새로(켜짐 배지)', (tester) async {
    final server = await open(tester);

    await tester.tap(inRow(401, button('켜기')));
    await tester.pumpAndSettle();

    expect(jsonDecode(server.patches.single.body), {'active': true});
    expect(find.widgetWithText(AdminToast, '쪽지를 켰어요'), findsOneWidget);
    expect(badgeOf(tester, 401).label, '켜짐');
    expect(find.text('번호 순 · 꺼진 쪽지도 보여요 · 켜진 쪽지 2개'), findsOneWidget);
    await letToastGo(tester);
  });

  testWidgets('끄기: 켜진 쪽지가 너무 적으면(409 too_few_active) 바닥 실패 줄, 토스트 없이 줄은 그대로', (tester) async {
    final server = await open(tester);
    server
      ..patchFailure = 409
      ..patchReason = 'too_few_active';

    await tester.tap(inRow(101, button('끄기')));
    await tester.pumpAndSettle();

    expect(find.text(tooFewActiveText), findsOneWidget);
    expect(find.byType(AdminToast), findsNothing);
    expect(badgeOf(tester, 101).label, '켜짐');
    expect(inRow(101, button('끄기')), findsOneWidget);
  });

  testWidgets('끄기 실패 줄이 떠 있어도 넣기에 성공하면 그 줄을 지운다', (tester) async {
    final server = await open(tester);
    server.patchFailure = 409;
    await tester.tap(inRow(101, button('끄기')));
    await tester.pumpAndSettle();
    expect(find.text(failedText), findsOneWidget);

    await fillForm(tester);
    await tester.tap(inDialog(button('넣기')));
    await tester.pumpAndSettle();

    expect(key('fortune-dialog'), findsNothing);
    expect(find.text(failedText), findsNothing);
    await letToastGo(tester);
  });

  testWidgets('늦게 온 목록 응답은 버린다 — 앞 끄기 뒤 목록이 뒤 끄기 뒤 목록보다 늦게 와도 뒤 것이 남는다', (tester) async {
    final server = FakeFortuneServer(rows: [fortuneRow(101), fortuneRow(102), fortuneRow(401, topic: 'me')]);
    await open(tester, server: server);
    final held = Completer<void>();
    server.holdNextList = held;

    await tester.tap(inRow(101, button('끄기')));
    await tester.pumpAndSettle(); // 끄기는 끝났고 그 뒤 목록은 붙잡혀 있다
    expect(server.lists.length, 2);
    await tester.tap(inRow(102, button('끄기')));
    await tester.pumpAndSettle();
    expect(badgeOf(tester, 102).label, '꺼짐');

    held.complete(); // 101 만 꺼진 때의 목록(102 켜짐)
    await tester.pumpAndSettle();

    expect(server.activeOf(102), isFalse);
    expect(badgeOf(tester, 102).label, '꺼짐');
    await letToastGo(tester);
  });
}

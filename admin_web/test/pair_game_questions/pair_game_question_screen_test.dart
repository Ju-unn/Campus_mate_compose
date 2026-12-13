import 'dart:convert';

import 'package:campus_mate_admin/auth/admin_auth.dart';
import 'package:campus_mate_admin/widgets/admin_button.dart';
import 'package:campus_mate_admin/widgets/admin_toast.dart';
import 'package:campus_mate_admin/widgets/status_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes.dart';
import 'pair_game_question_fakes.dart';

/// 우리 통할까 질문(`/pair-game-questions`) — pen 에 화면이 없어 공지 화면 틀을 따른다: 머리 줄 [질문 넣기] → 표.
void main() {
  const aal2 = MfaState(aal2: true, factorId: 'f');

  Future<FakePairGameQuestionServer> open(
    WidgetTester tester, {
    FakePairGameQuestionServer? server,
    String path = '/pair-game-questions',
    Size size = const Size(1440, 900),
  }) async {
    final fake = server ??
        FakePairGameQuestionServer(rows: [
          questionRow(101, 'date', a: '첫 데이트 밥', b: '카페'),
          questionRow(102, 'date', active: false),
          questionRow(201, 'food'),
        ]);
    await pumpAdminApp(tester, auth: FakeAdminAuth(mfa: aal2), api: fake.api(), initialPath: path, size: size);
    return fake;
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder button(String label) => find.widgetWithText(AdminButton, label);
  Finder inCreate(Finder f) => find.descendant(of: key('pair-game-question-dialog'), matching: f);
  Finder inToggle(Finder f) => find.descendant(of: key('pair-game-toggle-dialog'), matching: f);
  Finder inRow(int id, Finder f) => find.descendant(of: key('pair-game-question-row-$id'), matching: f);

  Future<void> letToastGo(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  Future<void> fillForm(WidgetTester tester, {String topicOption = 'topic-select-option-4', String a = '산책', String b = '영화'}) async {
    await tester.tap(button('질문 넣기'));
    await tester.pumpAndSettle();
    await tester.tap(inCreate(key('topic-select')));
    await tester.pumpAndSettle();
    await tester.tap(key(topicOption));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: key('pair-game-option-a'), matching: find.byType(TextField)), a);
    await tester.enterText(find.descendant(of: key('pair-game-option-b'), matching: find.byType(TextField)), b);
    await tester.pump();
  }

  Future<void> toggle(WidgetTester tester, int id, String label) async {
    await tester.tap(inRow(id, button(label)));
    await tester.pumpAndSettle();
    await tester.tap(inToggle(button(label)));
    await tester.pumpAndSettle();
  }

  testWidgets('사이드 메뉴 "우리 통할까 질문"(맨 끝)을 누르면 /pair-game-questions, TopBar 도 같은 이름', (tester) async {
    await open(tester, path: '/');

    await tester.tap(key('nav-pairGameQuestions'));
    await tester.pumpAndSettle();

    expect(locationOf(tester), '/pair-game-questions');
    expect(find.text('우리 통할까 질문'), findsNWidgets(2)); // 메뉴 + TopBar
  });

  testWidgets('목록: 번호 · 주제 이름 · A · B · 상태 배지(켜짐 · 꺼짐) · 줄마다 [끄기]/[켜기]', (tester) async {
    await open(tester);

    for (final text in ['101', '데이트', '첫 데이트 밥', '카페']) {
      expect(inRow(101, find.text(text)), findsOneWidget, reason: text);
    }
    expect(inRow(201, find.text('음식')), findsOneWidget);
    final on = tester.widget<StatusBadge>(inRow(101, find.byType(StatusBadge)));
    final off = tester.widget<StatusBadge>(inRow(102, find.byType(StatusBadge)));
    expect((on.label, on.tone), ('켜짐', StatusTone.success));
    expect((off.label, off.tone), ('꺼짐', StatusTone.neutral));
    expect(inRow(101, button('끄기')), findsOneWidget);
    expect(inRow(102, button('켜기')), findsOneWidget);
    expect(find.text('번호 순 · 꺼진 질문도 보여요 · 주제마다 켜진 질문이 5개는 있어야 해요'), findsOneWidget);
  });

  testWidgets('주제 이름은 설계 문서 이름(쉬는 날·여행 · 생활 습관 · 연애 생각), 모르는 코드는 그대로', (tester) async {
    await open(tester, server: FakePairGameQuestionServer(rows: [
      questionRow(301, 'rest'), questionRow(401, 'habit'), questionRow(501, 'love'), questionRow(601, 'zzz'),
    ]));

    expect(inRow(301, find.text('쉬는 날·여행')), findsOneWidget);
    expect(inRow(401, find.text('생활 습관')), findsOneWidget);
    expect(inRow(501, find.text('연애 생각')), findsOneWidget);
    expect(inRow(601, find.text('zzz')), findsOneWidget);
  });

  testWidgets('가장 좁은 창(1280)에서도 표 줄이 넘치지 않는다', (tester) async {
    await open(tester, size: const Size(1280, 720));

    expect(tester.takeException(), isNull);
    expect(inRow(102, button('켜기')), findsOneWidget);
  });

  testWidgets('질문이 없으면 빈 안내', (tester) async {
    await open(tester, server: FakePairGameQuestionServer());

    expect(find.text('넣은 질문이 없어요'), findsOneWidget);
  });

  testWidgets('목록을 못 받으면 오류 + [다시 시도]', (tester) async {
    final server = FakePairGameQuestionServer(rows: [questionRow(101, 'date')])..listFailure = 500;
    await open(tester, server: server);
    expect(find.text('질문을 불러오지 못했어요'), findsOneWidget);

    server.listFailure = null;
    await tester.tap(button('다시 시도'));
    await tester.pumpAndSettle();

    expect(key('pair-game-question-row-101'), findsOneWidget);
  });

  testWidgets('넣기: A · B 가 차야 [넣기]가 열리고, 고른 주제 · 깎은 글로 보내면 → 토스트 + 목록 새로', (tester) async {
    final server = await open(tester);
    await tester.tap(button('질문 넣기'));
    await tester.pumpAndSettle();
    expect(tester.widget<AdminButton>(inCreate(button('넣기'))).onPressed, isNull);
    await tester.tap(inCreate(button('취소')));
    await tester.pumpAndSettle();

    await fillForm(tester, a: '  산책 ', b: '영화');
    await tester.tap(inCreate(button('넣기')));
    await tester.pumpAndSettle();

    expect(jsonDecode(server.creates.single.body), {'topic': 'love', 'option_a': '산책', 'option_b': '영화'});
    expect(key('pair-game-question-dialog'), findsNothing);
    expect(find.widgetWithText(AdminToast, '질문을 넣었어요'), findsOneWidget);
    expect(server.lists.length, 2);
    expect(inRow(501, find.text('산책')), findsOneWidget);
    await letToastGo(tester);
  });

  testWidgets('넣기: 주제를 안 고르면 첫 주제(데이트)로 보낸다', (tester) async {
    final server = await open(tester);
    await tester.tap(button('질문 넣기'));
    await tester.pumpAndSettle();
    expect(inCreate(find.text('데이트')), findsOneWidget);
    await tester.enterText(find.descendant(of: key('pair-game-option-a'), matching: find.byType(TextField)), '산책');
    await tester.enterText(find.descendant(of: key('pair-game-option-b'), matching: find.byType(TextField)), '영화');
    await tester.pump();

    await tester.tap(inCreate(button('넣기')));
    await tester.pumpAndSettle();

    expect((jsonDecode(server.creates.single.body) as Map)['topic'], 'date');
    await letToastGo(tester);
  });

  testWidgets('넣기: 공백만 적으면 [넣기]가 잠겨 있다', (tester) async {
    await open(tester);
    await fillForm(tester, a: '   ');

    expect(tester.widget<AdminButton>(inCreate(button('넣기'))).onPressed, isNull);
  });

  for (final (status, reason, text) in [
    (409, 'topic_full', '이 주제는 질문이 99개로 꽉 차서 더 넣을 수 없어요'),
    (422, 'invalid_input', '넣을 수 없는 글이에요. A · B 를 한 줄로, 서로 다르게 적어 주세요.'),
    (500, 'failed', '처리하지 못했어요. 다시 시도해 주세요.'),
  ]) {
    testWidgets('넣기 실패 $status $reason: 대화상자에 남아 오류 줄 "$text"', (tester) async {
      final server = FakePairGameQuestionServer(rows: [questionRow(101, 'date')])
        ..createFailure = status
        ..failureReason = reason;
      await open(tester, server: server);
      await fillForm(tester);

      await tester.tap(inCreate(button('넣기')));
      await tester.pumpAndSettle();

      expect(key('pair-game-question-dialog'), findsOneWidget);
      expect(inCreate(find.text(text)), findsOneWidget);
    });
  }

  testWidgets('끄기: 확인 대화상자 → PATCH {active: false} → 토스트 + 그 줄이 꺼짐', (tester) async {
    final server = await open(tester);

    await tester.tap(inRow(101, button('끄기')));
    await tester.pumpAndSettle();
    expect(find.text('질문을 끌까요?'), findsOneWidget);
    await tester.tap(inToggle(button('끄기')));
    await tester.pumpAndSettle();

    final request = server.toggles.single;
    expect(request.url.path, '/admin/pair-game-questions/101');
    expect(jsonDecode(request.body), {'active': false});
    expect(find.widgetWithText(AdminToast, '질문을 껐어요'), findsOneWidget);
    expect(tester.widget<StatusBadge>(inRow(101, find.byType(StatusBadge))).label, '꺼짐');
    expect(inRow(101, button('켜기')), findsOneWidget);
    await letToastGo(tester);
  });

  testWidgets('켜기: 확인 대화상자 → PATCH {active: true} → 토스트 + 그 줄이 켜짐', (tester) async {
    final server = await open(tester);

    await toggle(tester, 102, '켜기');

    expect(jsonDecode(server.toggles.single.body), {'active': true});
    expect(find.widgetWithText(AdminToast, '질문을 켰어요'), findsOneWidget);
    expect(tester.widget<StatusBadge>(inRow(102, find.byType(StatusBadge))).label, '켜짐');
    await letToastGo(tester);
  });

  testWidgets('끄기: 주제의 켜진 질문이 바닥 5개(409 too_few_active)면 대화상자에 남아 알맞은 오류 줄', (tester) async {
    final server = await open(tester);
    server
      ..toggleFailure = 409
      ..failureReason = 'too_few_active';

    await toggle(tester, 201, '끄기');

    expect(inToggle(find.text('이 주제에 켜진 질문이 5개뿐이라 더 끌 수 없어요. 다른 질문을 먼저 켜 주세요')), findsOneWidget);
    expect(server.lists.length, 1);
  });

  testWidgets('끄기 실패 404 not_found: 오류 줄 + 목록을 다시 받는다', (tester) async {
    final server = await open(tester);
    server
      ..toggleFailure = 404
      ..failureReason = 'not_found';

    await toggle(tester, 101, '끄기');

    expect(inToggle(find.text('질문을 찾지 못했어요. 목록을 새로 불러왔어요.')), findsOneWidget);
    expect(server.lists.length, 2);
  });

  testWidgets('다른 관리자가 이미 끈 질문을 또 끄면 서버는 그대로 200 — 성공 토스트 + 그 줄이 꺼짐', (tester) async {
    final server = await open(tester);
    server.rows[0] = {...server.rows[0], 'active': false}; // 화면은 아직 켜짐으로 본다

    await toggle(tester, 101, '끄기');

    expect(find.byKey(const ValueKey('pair-game-toggle-dialog')), findsNothing);
    expect(find.widgetWithText(AdminToast, '질문을 껐어요'), findsOneWidget);
    expect(tester.widget<StatusBadge>(inRow(101, find.byType(StatusBadge))).label, '꺼짐');
    expect(server.lists.length, 1);
    await letToastGo(tester);
  });

  testWidgets('끄기가 500 으로 실패하면 일반 실패 줄, 줄은 그대로 켜짐', (tester) async {
    final server = await open(tester);
    server.toggleFailure = 500;

    await toggle(tester, 101, '끄기');

    expect(inToggle(find.text('처리하지 못했어요. 다시 시도해 주세요.')), findsOneWidget);
    await tester.tap(inToggle(button('취소')));
    await tester.pumpAndSettle();
    expect(tester.widget<StatusBadge>(inRow(101, find.byType(StatusBadge))).label, '켜짐');
  });

  for (final (status, what) in [(401, '토큰 거절'), (403, '권한 없음')]) {
    testWidgets('끄기 중 $status($what)이 나면 관문이 다시 판정한다 — /admin/me 를 한 번 더 부른다', (tester) async {
      final server = await open(tester);
      final before = server.gateChecks.length;
      server.toggleFailure = status;

      await toggle(tester, 101, '끄기');

      expect(server.gateChecks.length, before + 1);
    });

    testWidgets('넣기 중 $status($what)이 나면 관문이 다시 판정한다', (tester) async {
      final server = await open(tester);
      final before = server.gateChecks.length;
      server.createFailure = status;
      await fillForm(tester);

      await tester.tap(inCreate(button('넣기')));
      await tester.pumpAndSettle();

      expect(server.gateChecks.length, before + 1);
    });
  }

  testWidgets('목록이 403 이면 관문이 다시 판정한다', (tester) async {
    final server = FakePairGameQuestionServer(rows: [questionRow(101, 'date')])..listFailure = 403;
    await open(tester, server: server);

    expect(server.gateChecks.length, greaterThanOrEqualTo(2));
  });

  testWidgets('끄기가 500 이면 관문은 다시 판정하지 않는다', (tester) async {
    final server = await open(tester);
    final before = server.gateChecks.length;
    server.toggleFailure = 500;

    await toggle(tester, 101, '끄기');

    expect(server.gateChecks.length, before);
  });
}

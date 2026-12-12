import 'dart:io';

import 'package:campus_mate/chat/model/data/chat_errors.dart';
import 'package:campus_mate/chat/model/repository/chat_repository_provider.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/common/widgets/alert_sheet.dart';
import 'package:campus_mate/common/widgets/app_bottom_sheet.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/app_toast.dart';
import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/l10n/app_localizations_ko.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_question.dart';
import 'package:campus_mate/pair_game/view/pair_game_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../chat/model/repository/fake_chat_repository.dart';

/// 시트(pen `h11om`, 화면 29-C ② `D0D1c`)와 한 주 3번 막힘 토스트(31-⑤ `lLt5G` → 대장 결정 4: 시트 위).
void main() {
  const weeklyLimit = '이번 주에는 3번 모두 시작했어요. 상대가 시작한 게임은 함께할 수 있어요';
  const questions = [
    PairGameQuestion(id: 101, topic: 'date', optionA: '밥', optionB: '카페'),
    PairGameQuestion(id: 201, topic: 'food', optionA: '부먹', optionB: '찍먹'),
    PairGameQuestion(id: 301, topic: 'rest', optionA: '바다', optionB: '산'),
    PairGameQuestion(id: 401, topic: 'habit', optionA: '아침형', optionB: '저녁형'),
    PairGameQuestion(id: 501, topic: 'love', optionA: '연애 공개', optionB: '조용히'),
  ];

  late FakeChatRepository repository;
  // 시트가 닫히며 돌려준 값. 아직 안 닫혔으면 'open'.
  late Object? popped;

  setUp(() {
    repository = FakeChatRepository()..pairGameQuestions = const Success(questions);
    popped = 'open';
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [chatRepositoryProvider.overrideWithValue(repository)]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              popped = await showAppBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const PairGameSheet(matchId: 'm1'),
              );
            },
            child: const Text('열기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  testWidgets('그림 · 제목 · 설명 · 안내 세 줄 · 「시작하기」 · 「다음에 할게요」', (tester) async {
    await open(tester);

    for (final text in [
      '우리 통할까?',
      '질문 5개에 내 답만 골라요.\n둘 다 끝나면 같은 답을 모아 보여 드려요.',
      '둘 다 끝내면 하트 5개씩 받아요',
      '결과는 이 채팅방에만 보여요',
      '한 상대와 1번 · 한 주에 3번까지',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.widgetWithText(AppButton, '시작하기'), findsOneWidget);
    expect(find.text('다음에 할게요'), findsOneWidget);
    // 틀은 공용 AlertSheet(pen D0TvG 와 같은 손잡이 · 위 모서리 24 · 안쪽 [8,16,32,16]).
    expect(find.byType(AlertSheet), findsOneWidget);
  });

  testWidgets('3D 그림: 투표 48 · 하트 · 대화 · 일정 20', (tester) async {
    await open(tester);

    final icons = {for (final icon in tester.widgetList<Icon3d>(find.byType(Icon3d))) icon.icon: icon.size};
    expect(icons, {
      AppIcon3d.voteCoral: 48,
      AppIcon3d.heart: 20,
      AppIcon3d.chat: 20,
      AppIcon3d.calendar: 20,
    });
  });

  testWidgets('글자 값: 제목 20/700 ink · 설명 14/400 muted 1.55 · 안내 14/400 body 1.5', (tester) async {
    await open(tester);

    final title = tester.widget<Text>(find.text('우리 통할까?')).style!;
    expect((title.fontSize, title.fontWeight, title.color, title.height), (20, FontWeight.w700, AppColors.ink, 1.5));
    final body = tester.widget<Text>(find.text('질문 5개에 내 답만 골라요.\n둘 다 끝나면 같은 답을 모아 보여 드려요.')).style!;
    expect((body.fontSize, body.fontWeight, body.color, body.height), (14, FontWeight.w400, AppColors.muted, 1.55));
    final row = tester.widget<Text>(find.text('결과는 이 채팅방에만 보여요')).style!;
    expect((row.fontSize, row.fontWeight, row.color, row.height), (14, FontWeight.w400, AppColors.body, 1.5));
  });

  testWidgets('안내 상자: surface-soft · 모서리 14 · 안쪽 16 · 줄 사이 10, 버튼 52 와 글자 버튼 48 사이 8', (tester) async {
    await open(tester);

    final box = find.ancestor(of: find.text('결과는 이 채팅방에만 보여요'), matching: find.byType(Container)).first;
    final decoration = tester.widget<Container>(box).decoration! as BoxDecoration;
    expect((decoration.color, decoration.borderRadius), (AppColors.surfaceSoft, BorderRadius.circular(14)));
    expect(tester.widget<Container>(box).padding, const EdgeInsets.all(16));
    final first = tester.getRect(find.ancestor(of: find.text('둘 다 끝내면 하트 5개씩 받아요'), matching: find.byType(Row)).first);
    final second = tester.getRect(find.ancestor(of: find.text('결과는 이 채팅방에만 보여요'), matching: find.byType(Row)).first);
    expect(second.top - first.bottom, 10);

    final start = tester.getRect(find.widgetWithText(AppButton, '시작하기'));
    final later = tester.getRect(find.ancestor(of: find.text('다음에 할게요'), matching: find.byType(InkWell)).first);
    expect((start.width, start.height, later.height, later.top - start.bottom), (328, 52, 48, 8));
  });

  testWidgets('「다음에 할게요」 → 시트가 false 로 닫힌다', (tester) async {
    await open(tester);

    await tester.tap(find.text('다음에 할게요'));
    await tester.pumpAndSettle();

    expect(popped, isFalse);
    expect(find.byType(PairGameSheet), findsNothing);
  });

  testWidgets('「시작하기」 → 질문을 받으면 true 로 닫힌다(문제 화면은 채팅방이 연다)', (tester) async {
    await open(tester);

    await tester.tap(find.widgetWithText(AppButton, '시작하기'));
    await tester.pumpAndSettle();

    expect(popped, isTrue);
  });

  testWidgets('한 주 3번 409 → 시트는 그대로, 시트 위(「시작하기」 15 위)에 경고 토스트', (tester) async {
    repository.pairGameQuestions = const FailureResult(ServerRejectedFailure(weeklyLimit));
    await open(tester);

    await tester.tap(find.widgetWithText(AppButton, '시작하기'));
    await tester.pumpAndSettle();

    expect(popped, 'open');
    expect(find.byType(PairGameSheet), findsOneWidget);
    final toast = find.byType(AppToast);
    expect(tester.widget<AppToast>(toast).label, weeklyLimit);
    expect(find.descendant(of: toast, matching: find.byIcon(AppIcons.alertTriangle)), findsOneWidget);
    // pen 31-⑤ Toast 래퍼: 버튼 위 15 · 가로 가운데.
    final button = tester.getRect(find.widgetWithText(AppButton, '시작하기'));
    expect(button.top - tester.getRect(toast).bottom, 15);
    expect(tester.getCenter(toast).dx, moreOrLessEquals(button.center.dx, epsilon: 0.5));

    // 3초 뒤 사라진다(다른 화면 토스트와 같은 시간).
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(AppToast), findsNothing);
  });

  testWidgets('인터넷이 끊겨 질문을 못 받으면 같은 자리에 오류 토스트(31-③ 과 같은 모양)', (tester) async {
    repository.pairGameQuestions = const FailureResult(NetworkFailure());
    await open(tester);

    await tester.tap(find.widgetWithText(AppButton, '시작하기'));
    await tester.pumpAndSettle();

    expect(popped, 'open');
    expect(tester.widget<AppToast>(find.byType(AppToast)).label, '네트워크 연결을 확인해 주세요');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  test('토스트 글자는 서버 PAIR_GAME_WEEKLY_LIMIT 와 한 글자도 다르지 않다(띄어쓰기 · 마침표 포함)', () {
    final toast = AppLocalizationsKo().pairGameWeeklyLimit;
    // 서버(backend/app/core/errors.py)가 보내는 글자 — 앱은 이 글자로 막힘을 알아보고(chat_errors.dart), 시트는 ARB 로 그린다.
    final server = RegExp(r'^PAIR_GAME_WEEKLY_LIMIT = "(.*)"$', multiLine: true)
        .firstMatch(File('../backend/app/core/errors.py').readAsStringSync())!
        .group(1);

    expect(toast, server);
    expect(isPairGameWeeklyLimit(ServerRejectedFailure(toast)), isTrue);
  });
}

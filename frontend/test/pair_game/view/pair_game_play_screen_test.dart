import 'dart:async';

import 'package:campus_mate/chat/model/repository/chat_repository_provider.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/app_toast.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_question.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';
import 'package:campus_mate/pair_game/view/pair_game_play_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../chat/model/repository/fake_chat_repository.dart';

/// 문제 화면(pen `Tg3Yz` 29-C ③ 2/5, 5/5 와 실패 토스트는 31-③ `DFFm3`). 값은 값표 3, 글자 13 → 14(대장 결정 1).
void main() {
  const questions = [
    PairGameQuestion(id: 101, topic: 'date', optionA: '밥', optionB: '카페'),
    PairGameQuestion(id: 201, topic: 'food', optionA: '부먹', optionB: '찍먹'),
    PairGameQuestion(id: 301, topic: 'rest', optionA: '바다', optionB: '산'),
    PairGameQuestion(id: 401, topic: 'habit', optionA: '아침형', optionB: '저녁형'),
    PairGameQuestion(id: 501, topic: 'love', optionA: '연애 공개', optionB: '조용히'),
  ];

  late FakeChatRepository repository;
  // 문제 화면이 닫히며 돌려준 값. 아직 안 닫혔으면 'open'.
  late Object? popped;

  setUp(() {
    popped = 'open';
    repository = FakeChatRepository()
      ..pairGameQuestions = const Success(questions)
      ..pairGameSubmitResult = Success(PairGameState(
        status: PairGameStatus.waitingPartner,
        startedByMe: true,
        expiresAt: DateTime.utc(2026, 12, 15),
      ));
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
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                popped = await Navigator.of(context).push<bool>(MaterialPageRoute(
                  builder: (_) => const PairGamePlayScreen(matchId: 'm1', partnerNickname: '오렌지'),
                ));
              },
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Finder nextButton() => find.byType(AppButton);
  bool nextEnabled(WidgetTester tester) => tester.widget<AppButton>(nextButton()).onPressed != null;

  Future<void> answer(WidgetTester tester, String option) async {
    await tester.tap(find.text(option));
    await tester.pump();
    await tester.tap(nextButton());
    await tester.pumpAndSettle();
  }

  testWidgets('첫 문제: 앱바 「우리 통할까?」 · Q1 · 데이트 · 「밥 vs 카페」 · 「내 답은?」 · 힌트에 상대 닉네임', (tester) async {
    await open(tester);

    expect(find.descendant(of: find.byType(AppBar), matching: find.text('우리 통할까?')), findsOneWidget);
    expect(find.text('1 / 5'), findsOneWidget);
    expect(find.text('Q1 · 데이트'), findsOneWidget);
    expect(find.text('밥 vs 카페'), findsOneWidget);
    expect(find.text('하나만 고른다면?'), findsOneWidget);
    expect(find.text('내 답은?'), findsOneWidget);
    expect(find.text('오렌지 님도 같은 질문에 답해요.\n둘 다 끝나면 같은 답만 모아 보여 드려요.'), findsOneWidget);
    expect(find.widgetWithText(AppButton, '다음'), findsOneWidget);
  });

  testWidgets('고르기 전에는 「다음」이 꺼져 있고, 고르면 켜진다', (tester) async {
    await open(tester);

    expect(nextEnabled(tester), isFalse);
    await tester.tap(find.text('카페'));
    await tester.pump();
    expect(nextEnabled(tester), isTrue);
  });

  testWidgets('진행 점은 가운데: 점 묶음 + 「n / 5」 한 줄이 화면 가운데, 지난 문제까지 primary', (tester) async {
    await open(tester);
    await answer(tester, '카페');

    final dots = tester.getRect(find.byType(PairGameDots));
    final count = tester.getRect(find.text('2 / 5'));
    expect(dots.size, const Size(72, 8));
    expect(count.left - dots.right, 12);
    expect((dots.left + count.right) / 2, moreOrLessEquals(180, epsilon: 0.5));
    final colors = [
      for (final dot in tester.widgetList<Container>(
        find.descendant(of: find.byType(PairGameDots), matching: find.byType(Container)),
      ))
        (dot.decoration! as BoxDecoration).color,
    ];
    expect(colors, [AppColors.primary, AppColors.primary, AppColors.hairline, AppColors.hairline, AppColors.hairline]);
    final style = tester.widget<Text>(find.text('2 / 5')).style!;
    expect((style.fontSize, style.fontWeight, style.color), (14, FontWeight.w600, AppColors.muted));
  });

  testWidgets('질문 카드: primary-wash · 모서리 24 · 안쪽 20, 눈썹 12/700 primary-text · 질문 24/700 ink · 부제 14 muted', (tester) async {
    await open(tester);

    final card = find.ancestor(of: find.text('밥 vs 카페'), matching: find.byType(Container)).first;
    final box = tester.widget<Container>(card);
    final decoration = box.decoration! as BoxDecoration;
    expect((decoration.color, decoration.borderRadius, box.padding), (AppColors.primaryWash, BorderRadius.circular(24), const EdgeInsets.all(20)));
    expect(tester.getRect(card).width, 328);
    final eyebrow = tester.widget<Text>(find.text('Q1 · 데이트')).style!;
    expect((eyebrow.fontSize, eyebrow.fontWeight, eyebrow.color), (12, FontWeight.w700, AppColors.primaryText));
    final question = tester.widget<Text>(find.text('밥 vs 카페')).style!;
    expect((question.fontSize, question.fontWeight, question.color), (24, FontWeight.w700, AppColors.ink));
    final subtitle = tester.widget<Text>(find.text('하나만 고른다면?')).style!;
    expect((subtitle.fontSize, subtitle.fontWeight, subtitle.color), (14, FontWeight.w400, AppColors.muted));
    final label = tester.widget<Text>(find.text('내 답은?')).style!;
    expect((label.fontSize, label.fontWeight, label.color), (16, FontWeight.w700, AppColors.ink));
  });

  testWidgets('선택지: 160×56 두 개 사이 8, 꺼짐 = 흰 바탕 hairline 1 · 16/600 ink, 켜짐 = primary-wash · primary 2 · 체크 16 · 16/700 primary-text', (tester) async {
    await open(tester);

    Finder option(String label) => find.ancestor(of: find.text(label), matching: find.byType(Material)).first;
    final off = tester.getRect(option('밥'));
    final on = tester.getRect(option('카페'));
    expect((off.size, on.size, on.left - off.right), (const Size(160, 56), const Size(160, 56), 8));

    await tester.tap(find.text('카페'));
    await tester.pump();

    final offMaterial = tester.widget<Material>(option('밥'));
    expect(offMaterial.color, AppColors.canvas);
    expect(
      offMaterial.shape,
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.hairline)),
    );
    final onMaterial = tester.widget<Material>(option('카페'));
    expect(onMaterial.color, AppColors.primaryWash);
    expect(
      onMaterial.shape,
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.primary, width: 2),
      ),
    );
    final check = tester.widget<Icon>(find.descendant(of: option('카페'), matching: find.byIcon(AppIcons.check)));
    expect((check.size, check.color), (16, AppColors.primary));
    expect(find.descendant(of: option('밥'), matching: find.byIcon(AppIcons.check)), findsNothing);
    final offStyle = tester.widget<Text>(find.text('밥')).style!;
    expect((offStyle.fontSize, offStyle.fontWeight, offStyle.color), (16, FontWeight.w600, AppColors.ink));
    final onStyle = tester.widget<Text>(find.text('카페')).style!;
    expect((onStyle.fontSize, onStyle.fontWeight, onStyle.color), (16, FontWeight.w700, AppColors.primaryText));
  });

  testWidgets('하단 버튼은 화면 맨 아래 — 본문 아래 24, 좌우 16, 52', (tester) async {
    await open(tester);

    final button = tester.getRect(nextButton());
    expect((button.left, 360 - button.right, 780 - button.bottom, button.height), (16, 16, 24, 52));
    // 앱바 56 아래 본문 위쪽 8 → 메타 줄.
    expect(tester.getRect(find.text('1 / 5')).top, greaterThanOrEqualTo(56 + 8));
  });

  testWidgets('5번째 문제에서 「다 골랐어요」 → 저장소에 한 번 보내고 채팅방으로 돌아간다', (tester) async {
    await open(tester);
    await answer(tester, '카페');
    await answer(tester, '찍먹');
    await answer(tester, '바다');
    await answer(tester, '저녁형');

    expect(find.text('5 / 5'), findsOneWidget);
    expect(find.text('Q5 · 연애 생각'), findsOneWidget);
    expect(find.widgetWithText(AppButton, '다 골랐어요'), findsOneWidget);
    await answer(tester, '조용히');

    expect(repository.pairGameSubmits, hasLength(1));
    expect(repository.pairGameSubmits.single.choices, ['b', 'b', 'a', 'b', 'b']);
    expect(popped, isTrue);
    expect(find.byType(PairGamePlayScreen), findsNothing);
  });

  testWidgets('back from questions saves nothing — 중간에 뒤로 가면 저장소를 부르지 않는다', (tester) async {
    await open(tester);
    await answer(tester, '카페');
    await tester.tap(find.text('찍먹'));
    await tester.pump();

    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();

    expect(find.byType(PairGamePlayScreen), findsNothing);
    expect(repository.pairGameSubmits, isEmpty);
    expect(popped, isNull);
  });

  testWidgets('상대가 먼저 시작했어요(409) → 내 답은 버리고 채팅방으로 돌아간다(방을 다시 읽게 true)', (tester) async {
    repository.pairGameSubmitResult = const FailureResult(ServerRejectedFailure('상대가 먼저 시작했어요'));
    await open(tester);
    for (final option in ['카페', '찍먹', '바다', '저녁형', '조용히']) {
      await answer(tester, option);
    }

    expect(popped, isTrue);
  });

  testWidgets('인터넷이 끊겨 「다 골랐어요」가 실패하면(31-③) 화면에 남고 버튼 15 위에 경고 토스트', (tester) async {
    repository.pairGameSubmitResult = const FailureResult(NetworkFailure());
    await open(tester);
    for (final option in ['카페', '찍먹', '바다', '저녁형', '조용히']) {
      await answer(tester, option);
    }

    expect(popped, 'open');
    final toast = find.byType(AppToast);
    expect(tester.widget<AppToast>(toast).label, '네트워크 연결을 확인해 주세요');
    expect(find.descendant(of: toast, matching: find.byIcon(AppIcons.alertTriangle)), findsOneWidget);
    expect(tester.getRect(nextButton()).top - tester.getRect(toast).bottom, 15);
    expect(tester.getCenter(toast).dx, moreOrLessEquals(180, epsilon: 0.5));
    // 다시 누를 수 있다.
    expect(nextEnabled(tester), isTrue);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(AppToast), findsNothing);
  });

  testWidgets('보내는 중에는 버튼이 도는 표시로 바뀌고 다시 눌리지 않는다', (tester) async {
    final hold = Completer<void>();
    repository.holdPairGameSubmit = hold;
    await open(tester);
    for (final option in ['카페', '찍먹', '바다', '저녁형']) {
      await answer(tester, option);
    }
    await tester.tap(find.text('조용히'));
    await tester.pump();
    await tester.tap(nextButton());
    await tester.pump();

    expect(tester.widget<AppButton>(nextButton()).isLoading, isTrue);
    // 도는 동안 한 번 더 누른다 — 두 번째가 가면 서버는 「이미 답을 골랐어요」 409 다.
    await tester.tap(nextButton(), warnIfMissed: false);
    await tester.pump();
    expect(repository.pairGameSubmits, hasLength(1));
    hold.complete();
    await tester.pumpAndSettle();
    expect(repository.pairGameSubmits, hasLength(1));
  });

  testWidgets('질문을 못 읽으면 기존 방식(다시 시도) — 누르면 다시 읽는다', (tester) async {
    repository.pairGameQuestions = const FailureResult(NetworkFailure());
    await open(tester);

    expect(find.text('네트워크 연결을 확인해 주세요'), findsOneWidget);
    repository.pairGameQuestions = const Success(questions);
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();

    expect(find.text('밥 vs 카페'), findsOneWidget);
  });
}

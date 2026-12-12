import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';
import 'package:campus_mate/pair_game/view/pair_game_card_frame.dart';
import 'package:campus_mate/pair_game/view/pair_game_result_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 결과 카드(pen `SKUHJ`, 같은 답 0개는 31-① `Esdbq` `krv2v`). 값은 값표 4-3 + 대장 결정 11(Body 가운데 정렬).
void main() {
  const sea = PairGameSame(questionId: 301, optionA: '바다', optionB: '산', choice: 'a');
  const dip = PairGameSame(questionId: 201, optionA: '부먹', optionB: '찍먹', choice: 'b');
  const cafe = PairGameSame(questionId: 101, optionA: '밥', optionB: '카페', choice: 'b');

  Future<void> pump(WidgetTester tester, PairGameResult result) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: Center(child: PairGameResultCard(result: result)))),
    ));
  }

  TextStyle styleOf(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style!;

  testWidgets('같은 답 3개: 제목 · 부제 · 같은 답 줄 3개 · 다른 답 2개 · 보상 알약', (tester) async {
    await pump(tester, const PairGameResult(sameCount: 3, same: [sea, dip, cafe], myHearts: 5));

    expect(find.text('우리 통할까? 결과'), findsOneWidget);
    expect(find.text('5개 중 3개 같았어요'), findsOneWidget);
    expect(find.text('둘이 같은 답만 모았어요'), findsOneWidget);
    expect(find.byType(PairGameSameRow), findsNWidgets(3));
    expect(find.text('바다 vs 산'), findsOneWidget);
    expect(find.text('둘 다 바다'), findsOneWidget);
    expect(find.text('둘 다 찍먹'), findsOneWidget);
    expect(find.text('둘 다 카페'), findsOneWidget);
    expect(find.text('다른 답 2개는 대화로 물어보세요'), findsOneWidget);
    expect(find.text('하트 5개를 받았어요'), findsOneWidget);
  });

  testWidgets('같은 답 줄 수는 same 길이다', (tester) async {
    await pump(tester, const PairGameResult(sameCount: 1, same: [sea], myHearts: 5));

    expect(find.byType(PairGameSameRow), findsOneWidget);
    expect(find.text('다른 답 4개는 대화로 물어보세요'), findsOneWidget);
  });

  testWidgets('내 하트 0 이면 하트 줄(보상 알약)이 없다', (tester) async {
    await pump(tester, const PairGameResult(sameCount: 3, same: [sea, dip, cafe], myHearts: 0));

    expect(find.textContaining('하트'), findsNothing);
  });

  testWidgets('같은 답 0개(31-①): 부제가 바뀌고 같은 답 줄이 없다', (tester) async {
    await pump(tester, const PairGameResult(sameCount: 0, same: [], myHearts: 5));

    expect(find.text('5개 중 0개 같았어요'), findsOneWidget);
    expect(find.text('서로 달라서 더 궁금해지네요'), findsOneWidget);
    expect(find.text('둘이 같은 답만 모았어요'), findsNothing);
    expect(find.byType(PairGameSameRow), findsNothing);
    expect(find.text('다른 답 5개는 대화로 물어보세요'), findsOneWidget);
  });

  testWidgets('5개 다 같으면 「다른 답 0개」 줄을 그리지 않는다', (tester) async {
    await pump(
      tester,
      const PairGameResult(sameCount: 5, same: [sea, dip, cafe, sea, dip], myHearts: 5),
    );

    expect(find.textContaining('다른 답'), findsNothing);
  });

  testWidgets('Hero: 반짝임 그림은 상수 한 곳 · 52, 제목 18/700 ink(pen 17 → 18), 머리 12/700 primary-text', (tester) async {
    await pump(tester, const PairGameResult(sameCount: 3, same: [sea, dip, cafe], myHearts: 5));

    final hero = find.byType(PairGameCardHero);
    expect(tester.getSize(hero).width, 280);
    expect(
      tester.widget<Padding>(find.descendant(of: hero, matching: find.byType(Padding)).first).padding,
      const EdgeInsets.fromLTRB(16, 16, 16, 14),
    );
    final art = tester.widget<Icon3d>(find.descendant(of: hero, matching: find.byType(Icon3d)));
    expect((art.icon, art.size), (AppIcon3d.sparklesCoral, 52));
    final title = styleOf(tester, '5개 중 3개 같았어요');
    expect((title.fontSize, title.fontWeight, title.color), (18, FontWeight.w700, AppColors.ink));
    final eyebrow = styleOf(tester, '우리 통할까? 결과');
    expect((eyebrow.fontSize, eyebrow.fontWeight, eyebrow.color), (12, FontWeight.w700, AppColors.primaryText));
  });

  testWidgets('Body 가운데 정렬(대장 결정 11): 부제 · 다른 답 줄 · 보상 알약은 가운데, 같은 답 줄은 248 꽉 참', (tester) async {
    await pump(tester, const PairGameResult(sameCount: 3, same: [sea, dip, cafe], myHearts: 5));

    final cardCenter = tester.getCenter(find.byType(PairGameResultCard)).dx;
    for (final text in ['둘이 같은 답만 모았어요', '다른 답 2개는 대화로 물어보세요', '하트 5개를 받았어요']) {
      final row = find.ancestor(of: find.text(text), matching: find.byType(Container));
      final target = text.contains('하트') ? row.first : find.text(text);
      expect(tester.getCenter(target).dx, moreOrLessEquals(cardCenter, epsilon: 0.5), reason: text);
    }
    final rows = tester.getRect(find.byType(PairGameSameRow).first);
    expect(rows.width, 248);
    expect(rows.left - tester.getRect(find.byType(PairGameResultCard)).left, 16);
  });

  testWidgets('같은 답 줄: surface-soft · 모서리 14 · [10,12] · 하트 20 · 질문 12 muted · 답 16/700 ink(pen 15 → 16)', (tester) async {
    await pump(tester, const PairGameResult(sameCount: 1, same: [sea], myHearts: 5));

    final row = find.byType(PairGameSameRow);
    final box = tester.widget<Container>(find.descendant(of: row, matching: find.byType(Container)).first);
    final decoration = box.decoration! as BoxDecoration;
    expect((decoration.color, decoration.borderRadius), (AppColors.surfaceSoft, BorderRadius.circular(14)));
    expect(box.padding, const EdgeInsets.symmetric(horizontal: 12, vertical: 10));
    final heart = tester.widget<Icon3d>(find.descendant(of: row, matching: find.byType(Icon3d)));
    expect((heart.icon, heart.size), (AppIcon3d.heart, 20));
    final question = styleOf(tester, '바다 vs 산');
    expect((question.fontSize, question.color), (12, AppColors.muted));
    final answer = styleOf(tester, '둘 다 바다');
    expect((answer.fontSize, answer.fontWeight, answer.color), (16, FontWeight.w700, AppColors.ink));
  });

  testWidgets('부제 14 body(pen 13 → 14) · 다른 답 12 muted · 보상 알약 28 primary-wash + 하트 14 · 12/700 primary-text', (tester) async {
    await pump(tester, const PairGameResult(sameCount: 3, same: [sea, dip, cafe], myHearts: 5));

    final subtitle = styleOf(tester, '둘이 같은 답만 모았어요');
    expect((subtitle.fontSize, subtitle.color), (14, AppColors.body));
    final others = styleOf(tester, '다른 답 2개는 대화로 물어보세요');
    expect((others.fontSize, others.color), (12, AppColors.muted));
    final pill = find.ancestor(of: find.text('하트 5개를 받았어요'), matching: find.byType(Container)).first;
    expect(tester.getSize(pill).height, 28);
    expect((tester.widget<Container>(pill).decoration! as BoxDecoration).color, AppColors.primaryWash);
    final heart = tester.widget<Icon3d>(find.descendant(of: pill, matching: find.byType(Icon3d)));
    expect((heart.icon, heart.size), (AppIcon3d.heart, 14));
    final label = styleOf(tester, '하트 5개를 받았어요');
    expect((label.fontSize, label.fontWeight, label.color), (12, FontWeight.w700, AppColors.primaryText));
  });
}

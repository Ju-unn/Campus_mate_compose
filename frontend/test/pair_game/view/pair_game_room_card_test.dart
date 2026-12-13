import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/pair_game/view/pair_game_card_frame.dart';
import 'package:campus_mate/pair_game/view/pair_game_room_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 방 안 카드 3종(pen `q8RHiG` 기다리는 중 · `ZVO6F` 나도 하기 · `p8Zft` 닫힘). 값은 값표 4-1 · 4-2 · 4-4,
/// 글자 크기는 대장 결정 1(13 → 14 · 15 → 16 · 17 → 18).
void main() {
  Future<void> pump(WidgetTester tester, Widget card) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Center(child: card)),
    ));
  }

  TextStyle styleOf(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style!;

  group('기다리는 중 q8RHiG', () {
    testWidgets('글자: 머리 · 제목 · 칩 둘 · 보조 글 · 안내 줄', (tester) async {
      await pump(tester, const PairGameWaitingCard(partnerNickname: '여우비'));

      for (final text in [
        '우리 통할까?',
        '내 답을 다 골랐어요',
        '나 완료',
        '여우비 고르는 중',
        '여우비 님이 고르면\n둘이 같은 답이 여기에 떠요',
        '3일 안에 둘 다 고르지 않으면 사라져요',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    });

    testWidgets('껍데기 280 · 모서리 24 · 흰 바탕 · hairline 1, Hero 82 primary-wash · 그림 52', (tester) async {
      await pump(tester, const PairGameWaitingCard(partnerNickname: '여우비'));

      final card = tester.getRect(find.byType(PairGameWaitingCard));
      expect(card.width, 280);
      final frame = tester.widget<Container>(
        find.descendant(of: find.byType(PairGameCardFrame), matching: find.byType(Container)).first,
      );
      final decoration = frame.decoration! as BoxDecoration;
      expect((decoration.color, decoration.borderRadius), (AppColors.canvas, BorderRadius.circular(24)));
      expect((frame.foregroundDecoration! as BoxDecoration).border, Border.all(color: AppColors.hairline));

      final hero = find.byType(PairGameCardHero);
      expect(tester.getRect(hero).width, 280);
      // 높이 82 = 안쪽 [16,16,14,16] + 그림 52(시험 글꼴은 한글이 넓어 제목이 접히므로 크기 대신 안쪽 값을 본다).
      expect(
        tester.widget<Padding>(find.descendant(of: hero, matching: find.byType(Padding)).first).padding,
        const EdgeInsets.fromLTRB(16, 16, 16, 14),
      );
      expect(tester.widget<ColoredBox>(find.descendant(of: hero, matching: find.byType(ColoredBox)).first).color, AppColors.primaryWash);
      final art = tester.widget<Icon3d>(find.descendant(of: hero, matching: find.byType(Icon3d)).first);
      expect((art.icon, art.size), (AppIcon3d.voteCoral, 52));
    });

    testWidgets('제목 18/700 ink 1.3(pen 17 → 18) · 머리 12/700 primary-text · 반짝임 16', (tester) async {
      await pump(tester, const PairGameWaitingCard(partnerNickname: '여우비'));

      final title = styleOf(tester, '내 답을 다 골랐어요');
      expect((title.fontSize, title.fontWeight, title.color, title.height), (18, FontWeight.w700, AppColors.ink, 1.3));
      final eyebrow = styleOf(tester, '우리 통할까?');
      expect((eyebrow.fontSize, eyebrow.fontWeight, eyebrow.color), (12, FontWeight.w700, AppColors.primaryText));
      final sparkle = tester.widget<Icon3d>(find.byWidgetPredicate((w) => w is Icon3d && w.icon == AppIcon3d.sparkles));
      expect(sparkle.size, 16);
    });

    testWidgets('칩: 높이 28, 나 완료 = primary-wash · 인증 16 · 12/700 primary-text, 상대 = surface-soft · 시간 16 · muted', (tester) async {
      await pump(tester, const PairGameWaitingCard(partnerNickname: '여우비'));

      final done = find.ancestor(of: find.text('나 완료'), matching: find.byType(Container)).first;
      expect(tester.getRect(done).height, 28);
      expect((tester.widget<Container>(done).decoration! as BoxDecoration).color, AppColors.primaryWash);
      expect(
        tester.widget<Icon3d>(find.descendant(of: done, matching: find.byType(Icon3d))).icon,
        AppIcon3d.badgeCheck,
      );
      final doneStyle = styleOf(tester, '나 완료');
      expect((doneStyle.fontSize, doneStyle.fontWeight, doneStyle.color), (12, FontWeight.w700, AppColors.primaryText));

      final choosing = find.ancestor(of: find.text('여우비 고르는 중'), matching: find.byType(Container)).first;
      expect((tester.widget<Container>(choosing).decoration! as BoxDecoration).color, AppColors.surfaceSoft);
      expect(
        tester.widget<Icon3d>(find.descendant(of: choosing, matching: find.byType(Icon3d))).icon,
        AppIcon3d.clock,
      );
      expect(styleOf(tester, '여우비 고르는 중').color, AppColors.muted);
    });

    testWidgets('보조 글 14/400 body 1.4(pen 13 → 14) · 안내 줄 12 muted + 시간 14', (tester) async {
      await pump(tester, const PairGameWaitingCard(partnerNickname: '여우비'));

      final body = styleOf(tester, '여우비 님이 고르면\n둘이 같은 답이 여기에 떠요');
      expect((body.fontSize, body.fontWeight, body.color, body.height), (14, FontWeight.w400, AppColors.body, 1.4));
      final note = styleOf(tester, '3일 안에 둘 다 고르지 않으면 사라져요');
      expect((note.fontSize, note.color), (12, AppColors.muted));
      final noteRow = find.ancestor(of: find.text('3일 안에 둘 다 고르지 않으면 사라져요'), matching: find.byType(Row)).first;
      expect(tester.widget<Icon3d>(find.descendant(of: noteRow, matching: find.byType(Icon3d))).size, 14);
    });
  });

  group('나도 하기 ZVO6F', () {
    testWidgets('글자와 「나도 하기」 버튼 — 누르면 onJoin 한 번', (tester) async {
      var joined = 0;
      await pump(tester, PairGameJoinCard(partnerNickname: '토끼', onJoin: () => joined++));

      for (final text in [
        '토끼 님이 답을 골랐어요',
        '토끼 완료',
        '나 아직',
        '나도 고르면 같은 답이 몇 개인지 바로 떠요',
        '둘 다 끝내면 하트 5개씩 받아요',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      final button = find.widgetWithText(AppButton, '나도 하기');
      // Body 안쪽 16 → 248 폭 · 52.
      expect(tester.getSize(button), const Size(248, 52));

      await tester.tap(button);
      expect(joined, 1);
    });

    testWidgets('Hero 그림은 기다리는 중과 같은 상수 · 안내 줄 하트 14', (tester) async {
      await pump(tester, PairGameJoinCard(partnerNickname: '토끼', onJoin: () {}));

      final hero = find.byType(PairGameCardHero);
      expect(tester.widget<Icon3d>(find.descendant(of: hero, matching: find.byType(Icon3d)).first).icon, pairGameCardArt);
      final footer = find.ancestor(of: find.text('둘 다 끝내면 하트 5개씩 받아요'), matching: find.byType(Row)).first;
      final heart = tester.widget<Icon3d>(find.descendant(of: footer, matching: find.byType(Icon3d)));
      expect((heart.icon, heart.size), (AppIcon3d.heart, 14));
      final chip = find.ancestor(of: find.text('토끼 완료'), matching: find.byType(Container)).first;
      expect((tester.widget<Container>(chip).decoration! as BoxDecoration).color, AppColors.primaryWash);
    });
  });

  group('닫힘 p8Zft', () {
    testWidgets('280 · surface-soft · hairline · 시간 36, 머리 12/700 muted, 제목 16/700 body 1.3(pen 15 → 16)', (tester) async {
      await pump(tester, const PairGameClosedCard());

      expect(tester.getSize(find.byType(PairGameClosedCard)).width, 280);
      final frame = tester.widget<Container>(
        find.descendant(of: find.byType(PairGameClosedCard), matching: find.byType(Container)).first,
      );
      final decoration = frame.decoration! as BoxDecoration;
      expect((decoration.color, decoration.borderRadius), (AppColors.surfaceSoft, BorderRadius.circular(24)));
      expect((frame.foregroundDecoration! as BoxDecoration).border, Border.all(color: AppColors.hairline));
      final clock = tester.widget<Icon3d>(find.byType(Icon3d));
      expect((clock.icon, clock.size), (AppIcon3d.clock, 36));
      // 안쪽 16.
      expect(tester.getTopLeft(find.byType(Icon3d)).dx - tester.getTopLeft(find.byType(PairGameClosedCard)).dx, 16);

      final eyebrow = styleOf(tester, '우리 통할까?');
      expect((eyebrow.fontSize, eyebrow.fontWeight, eyebrow.color), (12, FontWeight.w700, AppColors.muted));
      final title = styleOf(tester, '시간이 지나 사라졌어요');
      expect((title.fontSize, title.fontWeight, title.color, title.height), (16, FontWeight.w700, AppColors.body, 1.3));
    });
  });
}

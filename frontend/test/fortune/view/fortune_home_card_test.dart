import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/common/widgets/pressable.dart';
import 'package:campus_mate/core/router/app_routes.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/fortune/model/repository/fortune_repository_provider.dart';
import 'package:campus_mate/fortune/view/fortune_home_card.dart';
import 'package:campus_mate/fortune/view/fortune_images.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../model/repository/fake_fortune_repository.dart';

void main() {
  Future<void> pump(WidgetTester tester, FakeFortuneRepository repository) async {
    final router = GoRouter(
      initialLocation: AppRoutes.home,
      routes: [
        GoRoute(
          path: AppRoutes.home,
          builder: (context, state) => const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: FortuneHomeCard())),
        ),
        GoRoute(path: AppRoutes.fortune, builder: (context, state) => const Text('포춘 화면')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fortuneRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
  }

  ImageProvider imageIn(WidgetTester tester) =>
      tester.widget<Image>(find.descendant(of: find.byKey(fortuneHomeCardKey), matching: find.byType(Image))).image;

  testWidgets('fortune card before open — 닫힌 쿠키 · 「오늘의 포춘쿠키」 · 「톡톡 깨고 하트 1개 받기」 · 「깨기」(primary 채움)', (tester) async {
    await pump(tester, FakeFortuneRepository());

    expect(find.text('오늘의 포춘쿠키'), findsOneWidget);
    expect(find.text('톡톡 깨고 하트 1개 받기'), findsOneWidget);
    expect(find.text('깨기'), findsOneWidget);
    expect(imageIn(tester), const AssetImage(fortuneCookieClosedAsset));
    final card = tester.widget<Container>(find.byKey(fortuneHomeCardKey)).decoration! as BoxDecoration;
    expect((card.color, card.borderRadius), (AppColors.canvas, BorderRadius.circular(24)));
    expect(tester.getSize(find.byKey(fortuneHomeCardKey)).height, 78);
    final pill = tester.widget<Text>(find.text('깨기')).style!;
    // pen `OzLD9` 13 — 글자 크기 짝수 기준(DESIGN §3.2 13 → 14)으로 14.
    expect((pill.fontSize, pill.fontWeight, pill.color), (14, FontWeight.w700, AppColors.onPrimary));
  });

  testWidgets('pen MFVjq — 글 묶음 사이 2 · 부제 14/400 muted · 알약 높이 34 · 좌우 14 · 카드 전체가 누름 칸', (tester) async {
    await pump(tester, FakeFortuneRepository());

    final title = tester.getRect(find.text('오늘의 포춘쿠키'));
    final sub = find.text('톡톡 깨고 하트 1개 받기');
    expect(tester.getRect(sub).top - title.bottom, closeTo(2, 0.01));
    final subStyle = tester.widget<Text>(sub).style!;
    // pen `XHRsk` 13 — 짝수 기준으로 14.
    expect((subStyle.fontSize, subStyle.fontWeight, subStyle.color), (14, FontWeight.w400, AppColors.muted));
    final pill = find.ancestor(of: find.text('깨기'), matching: find.byType(Container)).first;
    expect(tester.getSize(pill).height, 34);
    expect(tester.getRect(find.text('깨기')).left - tester.getRect(pill).left, 14);
    expect(tester.getRect(find.byType(Pressable)), tester.getRect(find.byKey(fortuneHomeCardKey)));
  });

  testWidgets('fortune card after open — 열린 쿠키 · 「오늘의 쪽지」 · 「내일 0시에 새 쿠키」 · 「보기」, 높이는 깨기 전과 같다', (tester) async {
    await pump(tester, FakeFortuneRepository(today: Success(openedToday(heartsGranted: 0))));

    expect(find.text('오늘의 쪽지'), findsOneWidget);
    expect(find.text('내일 0시에 새 쿠키'), findsOneWidget);
    expect(find.text('보기'), findsOneWidget);
    expect(find.text('깨기'), findsNothing);
    expect(imageIn(tester), const AssetImage(fortuneCookieOpenAsset));
    expect(tester.getSize(find.byKey(fortuneHomeCardKey)).height, 78);
    expect(tester.widget<Text>(find.text('보기')).style!.color, AppColors.primaryText);
  });

  testWidgets('fortune card hides on failure', (tester) async {
    await pump(tester, FakeFortuneRepository(today: const FailureResult(ServerUnavailableFailure())));

    expect(find.byKey(fortuneHomeCardKey), findsNothing);
    expect(find.text('오늘의 포춘쿠키'), findsNothing);
  });

  testWidgets('카드 어디를 눌러도 포춘쿠키 화면으로 간다', (tester) async {
    await pump(tester, FakeFortuneRepository());

    await tester.tap(find.text('톡톡 깨고 하트 1개 받기'));
    await tester.pumpAndSettle();

    expect(find.text('포춘 화면'), findsOneWidget);
  });
}

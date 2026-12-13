import 'dart:async';
import 'dart:math' as math;

import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/haptics/haptics_gateway.dart';
import 'package:campus_mate/core/router/app_routes.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/fortune/model/data/fortune_today.dart';
import 'package:campus_mate/fortune/model/repository/fortune_repository_provider.dart';
import 'package:campus_mate/fortune/view/fortune_cookie_tapper.dart';
import 'package:campus_mate/fortune/view/fortune_images.dart';
import 'package:campus_mate/fortune/view/fortune_note_card.dart';
import 'package:campus_mate/fortune/view/fortune_screen.dart';
import 'package:campus_mate/fortune/viewmodel/fortune_view_model.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../core/haptics/fake_haptics_gateway.dart';
import '../model/repository/fake_fortune_repository.dart';

void main() {
  late FakeHapticsGateway haptics;

  setUp(() => haptics = FakeHapticsGateway());

  // 쿠키는 기다리는 동안 계속 숨 쉬어 pumpAndSettle 이 끝나지 않는다 — 시간을 정해 넘긴다.
  Future<void> pump(WidgetTester tester, FakeFortuneRepository repository, {bool reduceMotion = false}) async {
    final router = GoRouter(
      initialLocation: AppRoutes.fortune,
      routes: [
        GoRoute(path: AppRoutes.fortune, builder: (context, state) => const FortuneScreen()),
        GoRoute(path: AppRoutes.today, builder: (context, state) => const Text('오늘 탭')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fortuneRepositoryProvider.overrideWithValue(repository),
          hapticsGatewayProvider.overrideWithValue(haptics),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion), child: child!),
        ),
      ),
    );
    await tester.pump();
  }

  final cookie = find.byKey(fortuneCookieKey);

  Future<void> tapCookie(WidgetTester tester) async {
    await tester.tap(cookie);
    await tester.pump();
  }

  /// 흔들고(0.3초) 다시 눌러 깨고, 갈라짐(0.4초) · 떠오름(0.6초)까지 넘긴다.
  Future<void> breakCookie(WidgetTester tester) async {
    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 700));
  }

  testWidgets('first tap shakes and vibrates once — 쿠키가 좌우로 흔들리고 진동 1번, 아직 깨지 않는다', (tester) async {
    final repository = FakeFortuneRepository();
    await pump(tester, repository);
    // 누름 칸은 그대로 있고 안의 그림이 흔들린다.
    final picture = find.descendant(of: cookie, matching: find.byType(Image));
    final rest = tester.getCenter(picture).dx;

    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 25));

    expect(tester.getCenter(picture).dx, isNot(closeTo(rest, 1)));
    expect(haptics.selectionClicks, 1);
    expect(repository.openCalls, 0);

    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getCenter(picture).dx, closeTo(rest, 0.01));
  });

  testWidgets('second tap sends once — 응답 전에 더 눌러도 깨기 요청은 한 번', (tester) async {
    final repository = FakeFortuneRepository()..holdOpen = Completer<void>();
    await pump(tester, repository);

    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 4; i++) {
      await tapCookie(tester);
    }

    expect(repository.openCalls, 1);
    repository.holdOpen!.complete();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 700));
  });

  testWidgets('shows note after open — 갈라진 뒤 쪽지(한마디 · 설명 · 행운 장소 · 시간) · 받은 하트 알약', (tester) async {
    await pump(tester, FakeFortuneRepository(opened: Success(openedToday(heartsGranted: 1))));

    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tapCookie(tester);
    expect(find.text(sampleNote.headline), findsNothing, reason: '갈라짐(0.4초)이 끝나야 결과로 바뀐다');
    expect(find.image(const AssetImage(fortuneCookieOpenAsset)), findsOneWidget, reason: '갈라지며 열린 그림으로 바뀐다');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 700));

    for (final text in [
      '오늘의 쪽지',
      sampleNote.headline,
      sampleNote.body,
      '행운',
      sampleNote.place,
      sampleNote.timeLabel,
      '재미로 보는 운세예요',
      '하트 1개를 받았어요',
      '오늘 카드 보러 가기',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(cookie, findsNothing);
  });

  testWidgets('shows note after open — 하트를 안 받았으면(0) 알약이 없다', (tester) async {
    await pump(tester, FakeFortuneRepository(opened: Success(openedToday(heartsGranted: 0))));

    await breakCookie(tester);

    expect(find.text(sampleNote.headline), findsOneWidget);
    expect(find.text('하트 1개를 받았어요'), findsNothing);
  });

  testWidgets('already opened skips cookie — 오늘 이미 깼으면 바로 결과, 하트 알약은 없다', (tester) async {
    await pump(tester, FakeFortuneRepository(today: Success(openedToday(heartsGranted: 1))));
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text(sampleNote.headline), findsOneWidget);
    expect(cookie, findsNothing);
    expect(find.text('하트 1개를 받았어요'), findsNothing);
  });

  testWidgets('cracked then new day reloads closed — 깬 뒤 0시를 넘겨 다시 읽으면 터지지 않고 닫힌 쿠키', (tester) async {
    final repository = FakeFortuneRepository();
    await pump(tester, repository);
    await breakCookie(tester);
    expect(find.text(sampleNote.headline), findsOneWidget);

    // 앱이 돌아오면 홈이 load() 를 다시 부른다 — 다음 날은 아직 안 깬 날이다.
    repository.todayResult = Success(FortuneToday(day: DateTime(2026, 12, 14), streakDays: 1, note: null));
    await ProviderScope.containerOf(tester.element(find.byType(FortuneScreen)))
        .read(fortuneViewModelProvider.notifier)
        .load();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(cookie, findsOneWidget);
    expect(find.image(const AssetImage(fortuneCookieClosedAsset)), findsOneWidget);
    expect(find.text('12월 14일 · 하루 한 개'), findsOneWidget);
  });

  testWidgets('new day cookie cracks again — 새 날 쿠키를 다시 깨면 갈라짐(0.4초)이 끝난 뒤에야 결과', (tester) async {
    final repository = FakeFortuneRepository();
    await pump(tester, repository);
    await breakCookie(tester);

    repository.todayResult = Success(FortuneToday(day: DateTime(2026, 12, 14), streakDays: 1, note: null));
    repository.openResult = Success(
      FortuneToday(day: DateTime(2026, 12, 14), streakDays: 2, note: sampleNote, heartsGranted: 1),
    );
    await ProviderScope.containerOf(tester.element(find.byType(FortuneScreen)))
        .read(fortuneViewModelProvider.notifier)
        .load();
    await tester.pump();

    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(sampleNote.headline), findsNothing, reason: '갈라짐(0.4초)이 끝나야 결과로 바뀐다');
    expect(cookie, findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text(sampleNote.headline), findsOneWidget);
    expect(find.text('하트 1개를 받았어요'), findsOneWidget);
  });

  testWidgets('「오늘 카드 보러 가기」 는 오늘 탭으로 간다', (tester) async {
    await pump(tester, FakeFortuneRepository(today: Success(openedToday(heartsGranted: 0))));
    await tester.pump(const Duration(milliseconds: 700));

    await tester.tap(find.text('오늘 카드 보러 가기'));
    await tester.pumpAndSettle();

    expect(find.text('오늘 탭'), findsOneWidget);
  });

  testWidgets('깨기 화면 글자 — 앱바 · 날짜 · 안내 · 아래 두 줄', (tester) async {
    await pump(tester, FakeFortuneRepository());

    for (final text in [
      '포춘쿠키',
      '12월 13일 · 하루 한 개',
      '오늘의 쿠키를\n톡톡 두 번 눌러 깨 보세요',
      '한 번 누르면 흔들, 두 번 누르면 톡',
      '하루 한 번 · 재미로 보는 운세예요',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.image(const AssetImage(fortuneCookieClosedAsset)), findsOneWidget);
  });

  testWidgets('streak chip hidden at zero — 0 이면 「연속」 칩이 없다', (tester) async {
    await pump(tester, FakeFortuneRepository(today: Success(closedToday(streakDays: 0))));

    expect(find.textContaining('연속'), findsNothing);
  });

  testWidgets('streak chip — 3 이면 「연속 3일」', (tester) async {
    await pump(tester, FakeFortuneRepository(today: Success(closedToday(streakDays: 3))));

    expect(find.text('연속 3일'), findsOneWidget);
  });

  testWidgets('reduced motion shows result without animation — 동작 줄이기면 두 번째 누름 뒤 pump 한 번에 결과', (tester) async {
    await pump(tester, FakeFortuneRepository(), reduceMotion: true);

    await tapCookie(tester);
    await tapCookie(tester);

    expect(find.text(sampleNote.headline), findsOneWidget);
    expect(find.text('하트 1개를 받았어요'), findsOneWidget);
  });

  testWidgets('failure keeps cookie closed — 깨기 실패면 닫힌 쿠키 그대로 · 스낵바 「잠시 후 다시 시도해 주세요」', (tester) async {
    final repository = FakeFortuneRepository(opened: const FailureResult(ServerUnavailableFailure()));
    await pump(tester, repository);

    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tapCookie(tester);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('잠시 후 다시 시도해 주세요'), findsOneWidget);
    expect(find.image(const AssetImage(fortuneCookieClosedAsset)), findsOneWidget);
    expect(find.image(const AssetImage(fortuneCookieOpenAsset)), findsNothing);
    expect(find.text(sampleNote.headline), findsNothing);

    // 다시 누르면 다시 보낸다(흔들기부터 다시 하지 않는다).
    repository.openResult = Success(openedToday());
    await tapCookie(tester);
    expect(repository.openCalls, 2);
    await tester.pump(const Duration(seconds: 5));
  });

  // ── pen 대조(값표 12-12 `v5uGAP` · `PWyK5` · `fYmQn`) — 360 폭 pen 프레임에서 잰다. 앱바 56 아래가 본문이다.
  // 글자 13 · 22 는 짝수 기준(DESIGN §3.2)으로 14 · 24 다.
  void penFrame(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  final stage = find.byKey(fortuneStageKey);
  Rect inStage(WidgetTester tester, Finder finder) => tester.getRect(finder).shift(-tester.getTopLeft(stage));
  double appBarBottom(WidgetTester tester) => tester.getBottomLeft(find.byType(AppBar)).dy;
  Finder boxOf(String text) => find.ancestor(of: find.text(text), matching: find.byType(Container)).first;
  BoxDecoration decorationOf(WidgetTester tester, Finder box) => tester.widget<Container>(box).decoration! as BoxDecoration;
  Finder icon3d(AppIcon3d icon) =>
      find.descendant(of: stage, matching: find.byWidgetPredicate((w) => w is Icon3d && w.icon == icon));
  List<Rect> twoInStage(WidgetTester tester, Finder finder) => [inStage(tester, finder.at(0)), inStage(tester, finder.at(1))];
  (double?, FontWeight?, Color?) look(WidgetTester tester, String text) {
    final style = tester.widget<Text>(find.text(text)).style!;
    return (style.fontSize, style.fontWeight, style.color);
  }

  double? lineHeight(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style!.height;

  /// 칩(마스터 `WzXvK`) 안 아이콘 — 왼쪽 12 에 14 · primary, 글자는 그 오른쪽 6.
  void expectLeadingIcon(WidgetTester tester, Finder chip, IconData icon, {required String text}) {
    final finder = find.descendant(of: chip, matching: find.byIcon(icon));
    final widget = tester.widget<Icon>(finder);
    final rect = tester.getRect(finder);
    expect(
      (widget.size, widget.color, rect.left - tester.getRect(chip).left, tester.getRect(find.text(text)).left - rect.right),
      (14, AppColors.primary, 12, 6),
    );
  }

  testWidgets('pen v5uGAP 윗줄 — 날짜 왼쪽 · 연속 칩 오른쪽 끝, 세로 가운데, 본문 위 8', (tester) async {
    // 시험 글꼴은 한글이 Pretendard 보다 넓어 360 에서는 날짜 + 칩(338)이 328 을 넘어 칩이 다음 줄로 내려간다 — 넓은 틀에서 잰다.
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, FakeFortuneRepository(today: Success(closedToday(streakDays: 4))), reduceMotion: true);

    final chip = tester.getRect(boxOf('연속 4일'));
    final date = tester.getRect(find.text('12월 13일 · 하루 한 개'));
    expect((chip.top - appBarBottom(tester), chip.right, date.left), (8, 404, 16));
    expect(date.center.dy, closeTo(chip.center.dy, 0.01));
  });

  testWidgets('pen v5uGAP 본문 — 위 8 · 좌우 16 · 윗줄 → 20 → 제목 → 20 → 무대 → 20 → 힌트 → 20 → 안내', (tester) async {
    penFrame(tester);
    await pump(tester, FakeFortuneRepository(), reduceMotion: true);

    final date = tester.getRect(find.text('12월 13일 · 하루 한 개'));
    final title = tester.getRect(find.text('오늘의 쿠키를\n톡톡 두 번 눌러 깨 보세요'));
    final box = tester.getRect(stage);
    final hint = tester.getRect(find.text('한 번 누르면 흔들, 두 번 누르면 톡'));
    final notice = tester.getRect(find.text('하루 한 번 · 재미로 보는 운세예요'));
    expect((date.top - appBarBottom(tester), date.left), (8, 16));
    expect(title.top - date.bottom, closeTo(20, 0.01));
    expect(box.top - title.bottom, closeTo(20, 0.01));
    expect((box.left, box.size), (16, const Size(328, 300)));
    expect(hint.top - box.bottom, closeTo(20, 0.01));
    expect(notice.top - hint.bottom, closeTo(20, 0.01));
  });

  testWidgets('pen v5uGAP 글자 · 칩 — 날짜 14/600 muted · 연속 칩 primary-wash [8,12] 14/600/1.2 · 제목 24/700/1.35 · 힌트 14/600 muted · 안내 12/400 muted', (tester) async {
    penFrame(tester);
    await pump(tester, FakeFortuneRepository(today: Success(closedToday(streakDays: 4))), reduceMotion: true);

    expect(look(tester, '12월 13일 · 하루 한 개'), (14, FontWeight.w600, AppColors.muted));
    expect(look(tester, '연속 4일'), (14, FontWeight.w600, AppColors.primaryText));
    expect(lineHeight(tester, '연속 4일'), 1.2);
    // pen `C9aDO` 은 800 — DESIGN 규칙(굵기 400~700)으로 700.
    expect(look(tester, '오늘의 쿠키를\n톡톡 두 번 눌러 깨 보세요'), (24, FontWeight.w700, AppColors.ink));
    expect(lineHeight(tester, '오늘의 쿠키를\n톡톡 두 번 눌러 깨 보세요'), 1.35);
    expect(look(tester, '한 번 누르면 흔들, 두 번 누르면 톡'), (14, FontWeight.w600, AppColors.muted));
    // pen `Stpto` 은 disabled #929292 — 대비 4.5:1 위해 muted 로 둔다(대장 결정 12-12).
    expect(look(tester, '하루 한 번 · 재미로 보는 운세예요'), (12, FontWeight.w400, AppColors.muted));
    final chip = boxOf('연속 4일');
    final label = tester.getRect(find.text('연속 4일'));
    expect(decorationOf(tester, chip).color, AppColors.primaryWash);
    expect(label.top - tester.getRect(chip).top, 8);
    expectLeadingIcon(tester, chip, AppIcons.flame, text: '연속 4일');

    // pen `e9LRXF` 가운데 · pointer 16 muted → 6 → 글자.
    const how = '한 번 누르면 흔들, 두 번 누르면 톡';
    final hintIcon = find.descendant(
      of: find.ancestor(of: find.text(how), matching: find.byType(Row)).first,
      matching: find.byIcon(AppIcons.pointer),
    );
    final iconRect = tester.getRect(hintIcon);
    final hint = tester.getRect(find.text(how));
    final icon = tester.widget<Icon>(hintIcon);
    expect((icon.size, icon.color, hint.left - iconRect.right), (16, AppColors.muted, 6));
    expect((iconRect.left + hint.right) / 2, closeTo(180, 0.01));
  });

  testWidgets('pen v5uGAP 무대 — 328×300 primary-wash 모서리 24 · 쿠키 200×156 (64,66) -6도 · 탭 링 72(0.35) · 40(0.7) · 반짝임 30 (28,28) · 26 (262,44)', (tester) async {
    penFrame(tester);
    await pump(tester, FakeFortuneRepository(), reduceMotion: true);

    final box = decorationOf(tester, stage);
    expect((box.color, box.borderRadius), (AppColors.primaryWash, BorderRadius.circular(24)));
    expect(inStage(tester, cookie), const Rect.fromLTWH(64, 66, 200, 156));
    // -6도: 그림 윗변의 오른쪽 끝이 왼쪽 끝보다 200 · sin 6° 만큼 높다(앞 쪽이 들린 쿠키).
    final picture = find.descendant(of: cookie, matching: find.byType(Image));
    expect(
      tester.getTopRight(picture).dy - tester.getTopLeft(picture).dy,
      closeTo(-200 * math.sin(6 * math.pi / 180), 0.01),
    );
    final rings = find.descendant(
      of: stage,
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).shape == BoxShape.circle,
      ),
    );
    expect(twoInStage(tester, rings), const [Rect.fromLTWH(196, 176, 72, 72), Rect.fromLTWH(212, 192, 40, 40)]);
    double opacityOf(Finder ring) =>
        tester.widget<Opacity>(find.ancestor(of: ring, matching: find.byType(Opacity)).first).opacity;
    expect((opacityOf(rings.at(0)), opacityOf(rings.at(1))), (0.35, 0.7));
    expect(decorationOf(tester, rings.at(0)).border, Border.all(color: AppColors.primary, width: 2));
    // pen `m2U4d` 손가락 32×32 (224,204) pointer ink.
    final finger = find.descendant(of: stage, matching: find.byIcon(AppIcons.pointer));
    expect(
      (inStage(tester, finger), tester.widget<Icon>(finger).size, tester.widget<Icon>(finger).color),
      (const Rect.fromLTWH(224, 204, 32, 32), 32, AppColors.ink),
    );
    expect(twoInStage(tester, icon3d(AppIcon3d.sparkles)), const [Rect.fromLTWH(28, 28, 30, 30), Rect.fromLTWH(262, 44, 26, 26)]);
  });

  testWidgets('pen PWyK5 무대 — 위 8 · 328×220 primary-wash 모서리 24 · 열린 쿠키 260×138 (34,66) · 하트 40 (146,14) · 24 (104,36) · 반짝임 28 (204,26) · 24 (40,30)', (tester) async {
    penFrame(tester);
    await pump(tester, FakeFortuneRepository(today: Success(openedToday(heartsGranted: 0))), reduceMotion: true);

    final box = decorationOf(tester, stage);
    expect(tester.getRect(stage), Rect.fromLTWH(16, appBarBottom(tester) + 8, 328, 220));
    expect((box.color, box.borderRadius), (AppColors.primaryWash, BorderRadius.circular(24)));
    expect(inStage(tester, find.image(const AssetImage(fortuneCookieOpenAsset))), const Rect.fromLTWH(34, 66, 260, 138));
    expect(twoInStage(tester, icon3d(AppIcon3d.heart)), const [Rect.fromLTWH(146, 14, 40, 40), Rect.fromLTWH(104, 36, 24, 24)]);
    expect(twoInStage(tester, icon3d(AppIcon3d.sparkles)), const [Rect.fromLTWH(204, 26, 28, 28), Rect.fromLTWH(40, 30, 24, 24)]);
  });

  testWidgets('pen PWyK5 본문 — 무대 → 20 → 쪽지 카드 → 20 → 하트 알약(가운데, primary-wash [10,16] 하트 20 → 8 → 14/700) → 20 → 버튼 328×52 모서리 14', (tester) async {
    penFrame(tester);
    await pump(tester, FakeFortuneRepository(opened: Success(openedToday(heartsGranted: 1))), reduceMotion: true);
    await tapCookie(tester);
    await tapCookie(tester);
    await tester.pump();

    final card = tester.getRect(find.byType(FortuneNoteCard));
    final pillBox = boxOf('하트 1개를 받았어요');
    final pill = tester.getRect(pillBox);
    final button = tester.getRect(find.byType(AppButton));
    expect(card.top - tester.getRect(stage).bottom, 20);
    expect((card.left, card.width), (16, 328));
    expect(pill.top - card.bottom, closeTo(20, 0.01));
    expect(pill.center.dx, closeTo(180, 0.01));
    expect(button.top - pill.bottom, closeTo(20, 0.01));
    expect((button.left, button.size), (16, const Size(328, 52)));
    final style = tester
        .widget<ButtonStyleButton>(find.descendant(of: find.byType(AppButton), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)))
        .style!;
    expect((style.shape?.resolve({}) as RoundedRectangleBorder).borderRadius, BorderRadius.circular(14));

    final heart = tester.getRect(find.descendant(of: pillBox, matching: find.byType(Icon3d)));
    final label = tester.getRect(find.text('하트 1개를 받았어요'));
    expect(decorationOf(tester, pillBox).color, AppColors.primaryWash);
    expect((heart.size, heart.left - pill.left, heart.top - pill.top, label.left - heart.right), (const Size(20, 20), 16, 10, 8));
    expect(look(tester, '하트 1개를 받았어요'), (14, FontWeight.w700, AppColors.primaryText));
  });

  testWidgets('글자 배율 2.0 — 깨기 · 결과 화면 어느 줄도 넘치지 않는다(윗줄 · 행운 줄은 다음 줄로 내려간다)', (tester) async {
    penFrame(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, FakeFortuneRepository(today: Success(closedToday(streakDays: 12))), reduceMotion: true);
    expect(tester.takeException(), isNull);

    await tapCookie(tester);
    await tapCookie(tester);
    await tester.pump();
    expect(find.text('하트 1개를 받았어요'), findsOneWidget);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -600));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('pen fYmQn 쪽지 카드 — 안쪽 20 · 사이 12 · 한마디 20/700/1.35 · 설명 14/400/1.6 body · 행운 칩 #F7F7F7 [8,12] 아이콘 14 → 6 → 14/600/1.2 ink · 칩 사이 8', (tester) async {
    penFrame(tester);
    // 시험 글꼴은 한글이 넓어 「오전 10시 10분」 이면 행운 줄이 두 줄이 된다 — 한 줄에 드는 짧은 시간으로 잰다.
    final note = FortuneNote(headline: sampleNote.headline, body: sampleNote.body, place: sampleNote.place, timeLabel: '오후 3시');
    await pump(
      tester,
      FakeFortuneRepository(today: Success(FortuneToday(day: DateTime(2026, 12, 13), streakDays: 1, note: note))),
      reduceMotion: true,
    );

    final card = tester.getRect(find.byType(FortuneNoteCard));
    final eyebrow = tester.getRect(find.text('오늘의 쪽지'));
    final headline = tester.getRect(find.text(sampleNote.headline));
    final body = tester.getRect(find.text(sampleNote.body));
    final lucky = tester.getRect(find.text('행운'));
    final placeBox = boxOf(sampleNote.place);
    final place = tester.getRect(placeBox);
    final timeBox = boxOf(note.timeLabel);
    final time = tester.getRect(timeBox);
    final notice = tester.getRect(find.text('재미로 보는 운세예요'));
    expect((eyebrow.left - card.left, eyebrow.top - card.top), (20, 20));
    expect(card.bottom - notice.bottom, closeTo(20, 0.01));
    expect(headline.top - eyebrow.bottom, closeTo(12, 0.01));
    expect(body.top - headline.bottom, closeTo(12, 0.01));
    expect(place.top - body.bottom, closeTo(12, 0.01));
    expect(notice.top - place.bottom, closeTo(12, 0.01));
    expect((place.left - lucky.right, time.left - place.right), (8, 8));
    expect(lucky.center.dy, closeTo(place.center.dy, 0.01));

    expect(look(tester, '오늘의 쪽지'), (14, FontWeight.w700, AppColors.primaryText));
    // pen `FYXuX` 은 800 — DESIGN 규칙(굵기 400~700)으로 700.
    expect(look(tester, sampleNote.headline), (20, FontWeight.w700, AppColors.ink));
    expect(lineHeight(tester, sampleNote.headline), 1.35);
    expect(look(tester, sampleNote.body), (14, FontWeight.w400, AppColors.body));
    expect(lineHeight(tester, sampleNote.body), 1.6);
    expect(look(tester, '행운'), (14, FontWeight.w600, AppColors.muted));
    expect(look(tester, sampleNote.place), (14, FontWeight.w600, AppColors.ink));
    expect(lineHeight(tester, sampleNote.place), 1.2);
    expect(look(tester, '재미로 보는 운세예요'), (12, FontWeight.w400, AppColors.muted));
    final placeText = tester.getRect(find.text(sampleNote.place));
    expect(decorationOf(tester, placeBox).color, AppColors.surfaceSoft);
    expect(placeText.top - place.top, 8);
    expectLeadingIcon(tester, placeBox, AppIcons.mapPin, text: sampleNote.place);
    expectLeadingIcon(tester, timeBox, AppIcons.alarmClock, text: note.timeLabel);
  });
}

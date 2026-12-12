import 'package:campus_mate/common/widgets/edit_app_bar.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_theme.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> setPhone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.light(),
    home: home,
  );

  /// 앞 화면 위에 [appBar] 화면을 올려 둔다 — 뒤로가기는 올린 화면에서만 보인다.
  Future<void> pumpPushed(WidgetTester tester, {PreferredSizeWidget appBar = const EditAppBar(title: '자기소개·태그 수정')}) async {
    await setPhone(tester);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: appBar))),
              child: const Text('앞 화면'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('앞 화면'));
    await tester.pumpAndSettle();
  }

  /// 앞 화면 없이 바로 연다(주소 · 알림으로 연 길).
  Future<void> pumpRoot(WidgetTester tester, PreferredSizeWidget appBar) async {
    await setPhone(tester);
    await tester.pumpWidget(app(Scaffold(appBar: appBar)));
  }

  testWidgets('pen `iq3jl` · AppBar · Sub `KH1hX` — 높이 56, 뒤로 48×48(x12, arrow-left 22 ink), 제목 `YSMvI` x64 18/700 ink lh1.5', (tester) async {
    await pumpPushed(tester);

    expect(tester.getSize(find.byType(AppBar)).height, 56);
    final back = find.byTooltip('뒤로');
    expect(tester.getRect(back), const Rect.fromLTWH(12, 4, 48, 48));
    final icon = tester.widget<Icon>(find.byIcon(AppIcons.arrowLeft));
    expect((icon.size, icon.color), (22, AppColors.ink));
    // 제목 x64 = 왼쪽 여백 12 + 뒤로 48 + gap 4(`KH1hX` 2026-10-01 개편 — 옛 8 · x60).
    expect(tester.getTopLeft(find.text('자기소개·태그 수정')).dx, 64);
    final style = tester.widget<Text>(find.text('자기소개·태그 수정')).style!;
    expect((style.fontSize, style.fontWeight, style.color, style.height), (18, FontWeight.w700, AppColors.ink, 1.5));
  });

  testWidgets('뒤로를 누르면 앞 화면으로 돌아간다', (tester) async {
    await pumpPushed(tester);

    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();

    expect(find.text('앞 화면'), findsOneWidget);
    expect(find.byType(EditAppBar), findsNothing);
  });

  testWidgets('되돌아갈 곳이 없고 onBack 도 없으면 뒤로를 숨긴다', (tester) async {
    await pumpRoot(tester, const EditAppBar(title: '자기소개·태그 수정'));

    expect(find.byIcon(AppIcons.arrowLeft), findsNothing);
  });

  testWidgets('onBack 을 받으면 되돌아갈 곳이 없어도 뒤로를 보이고, 누르면 그 함수만 부른다', (tester) async {
    var calls = 0;
    await pumpRoot(tester, EditAppBar(title: '지인 차단', onBack: () => calls++));

    expect(tester.getRect(find.byTooltip('뒤로')), const Rect.fromLTWH(12, 4, 48, 48));
    await tester.tap(find.byTooltip('뒤로'));
    expect(calls, 1);
  });

  testWidgets('backEnabled 가 false 면 화살표는 그대로 두고 버튼만 끈다(03 확인 중)', (tester) async {
    var calls = 0;
    await pumpRoot(tester, EditAppBar(onBack: () => calls++, backEnabled: false));

    final button = tester.widget<IconButton>(find.widgetWithIcon(IconButton, AppIcons.arrowLeft));
    expect(button.onPressed, isNull);
    await tester.tap(find.byIcon(AppIcons.arrowLeft));
    expect(calls, 0);
  });

  testWidgets('제목이 없으면 화살표만 있다(03 · 02-g)', (tester) async {
    await pumpRoot(tester, EditAppBar(onBack: () {}));

    expect(find.descendant(of: find.byType(AppBar), matching: find.byType(Text)), findsNothing);
  });

  testWidgets('nav — 뒤로 `B8pl1` 48×48(x8), 제목 x60 20/700 ink lh1.5', (tester) async {
    await pumpPushed(tester, appBar: const EditAppBar.nav(title: '공지사항'));

    expect(tester.getSize(find.byType(AppBar)).height, 56);
    expect(tester.getRect(find.byTooltip('뒤로')), const Rect.fromLTWH(8, 4, 48, 48));
    expect(tester.getTopLeft(find.text('공지사항')).dx, 60);
    final style = tester.widget<Text>(find.text('공지사항')).style!;
    expect((style.fontSize, style.fontWeight, style.color, style.height), (20, FontWeight.w700, AppColors.ink, 1.5));
  });

  testWidgets('오른쪽 버튼(actions) · 제목 가운데 맞춤(centerTitle)은 AppBar 에 그대로 넘긴다', (tester) async {
    await pumpRoot(tester, const EditAppBar(title: '알림', centerTitle: false, actions: [Text('모두 읽음')]));

    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.centerTitle, isFalse);
    expect(find.text('모두 읽음'), findsOneWidget);
  });

  testWidgets('글자 배율 2.0 에서도 제목이 넘치지 않는다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpPushed(tester, appBar: const EditAppBar(title: '이상형 특징 수정'));

    expect(tester.takeException(), isNull);
  });
}

import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/pair_game/view/pair_game_nudge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 안내 줄(pen `FCIAd` ChatGameNudge, 감싸는 틀 `Pa9KQ`). 값은 값표 5-2, 글자 13 → 14(대장 결정 1).
void main() {
  const text = '게임으로 시작해 보세요';

  Future<void> pump(WidgetTester tester, VoidCallback onTap) async {
    // 360 폭(pen 화면). 시험 글꼴은 글자마다 글자 크기만큼(1em) 넓어 기기 글꼴보다 좁지 않다 — 여기서 한 줄이면 기기에서도 한 줄.
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Column(children: [const Spacer(), PairGameNudge(onTap: onTap)])),
    ));
  }

  Finder pill() => find.ancestor(of: find.text(text), matching: find.byType(Material)).first;

  testWidgets('글자 · 게임기 16 primary · 화살표 14 primary-text, 누르면 onTap 한 번', (tester) async {
    var taps = 0;
    await pump(tester, () => taps++);

    final style = tester.widget<Text>(find.text(text)).style!;
    expect((style.fontSize, style.fontWeight, style.color), (14, FontWeight.w600, AppColors.primaryText));
    // 큰 글자에서도 두 줄까지(빈 방 목록 자리를 지킨다).
    final label = tester.widget<Text>(find.text(text));
    expect((label.maxLines, label.overflow), (2, TextOverflow.ellipsis));
    final game = tester.widget<Icon>(find.byIcon(AppIcons.game));
    expect((game.size, game.color), (16, AppColors.primary));
    final chevron = tester.widget<Icon>(find.byIcon(AppIcons.chevronRight));
    expect((chevron.size, chevron.color), (14, AppColors.primaryText));

    await tester.tap(find.text(text));
    expect(taps, 1);
  });

  testWidgets('알약 높이 40 · primary-wash · 알약 모서리, 안쪽 왼쪽 14 · 아이콘↔글자 6, 틀 아래 8', (tester) async {
    await pump(tester, () {});

    final material = tester.widget<Material>(pill());
    expect(material.color, AppColors.primaryWash);
    expect(material.shape, const StadiumBorder());
    final box = tester.getRect(pill());
    expect(box.height, 40);
    // 360 폭에서 한 줄 = 줄 하나 높이 약 19(두 줄이면 약 39). 시험 글꼴은 줄높이를 정수로 잘라 19.0 이 나온다.
    expect(tester.getSize(find.text(text)).height, moreOrLessEquals(14 * 18 / 13, epsilon: 0.5));
    final icon = tester.getRect(find.byIcon(AppIcons.game));
    expect(icon.left - box.left, 14);
    expect(tester.getRect(find.text(text)).left - icon.right, 6);
    expect(tester.getRect(find.byType(PairGameNudge)).bottom - box.bottom, 8);
    // 눌림 효과는 알약 자신이 그린다(COMMON §4-2).
    final ink = find.descendant(of: find.byType(PairGameNudge), matching: find.byType(InkWell));
    expect(tester.getRect(find.ancestor(of: ink, matching: find.byType(Material)).first), box);
  });
}

import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_elevation.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/home/view/home_grid.dart';
import 'package:campus_mate/home/view/stat_tile.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// pen 홈 시안 A `TdmIQ`(2026-11-16 사용자 「A로 하고」) — 링크 칸 2칸 한 줄: 인스타그램 | 문의하기(에브리타임 칸을 바꿨다,
/// 사용자 「메인에 "인스타그램" , "문의하기" , "에브리타임" -> 삭제」). 링크 칸 마스터 `F4rC8g`. 홈 본문 폭 328 안에 둔다.
void main() {
  late int instagramTaps;
  late int inquiryTaps;
  late int reviewTaps;

  setUp(() {
    instagramTaps = 0;
    inquiryTaps = 0;
    reviewTaps = 0;
  });

  /// [stats] = (가입자 수, 매칭 성립 쌍). [rating] 은 리뷰 칸 평점(0 = 없음), [store] 가 false 면 스토어가 없는 기기(웹 · 데스크톱).
  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    (int, int) stats = (0, 0),
    double rating = 0,
    bool store = true,
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 780), textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: HomeGrid(
                signups: stats.$1,
                matches: stats.$2,
                reviewRating: rating,
                onInstagram: () => instagramTaps++,
                onInquiry: () => inquiryTaps++,
                onReviewTap: store ? () => reviewTaps++ : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  const labels = ['인스타그램', '문의하기'];
  Finder tileOf(String label) => find.ancestor(of: find.text(label), matching: find.byType(Material)).first;
  Finder plateIn(Finder tile) => find.descendant(of: tile, matching: find.byType(IconPlate));

  testWidgets('2칸 한 줄 — 반반(160) · 사이 8 · 높이 80 · 전체 328×80', (tester) async {
    await pump(tester);

    expect(tester.getSize(find.byType(HomeGrid)), const Size(328, 80));
    final instagram = tester.getRect(tileOf('인스타그램'));
    final inquiry = tester.getRect(tileOf('문의하기'));
    expect(instagram.topLeft, tester.getTopLeft(find.byType(HomeGrid)));
    expect(instagram.size, const Size(160, 80));
    expect(inquiry.size, const Size(160, 80));
    expect(inquiry.left - instagram.right, 8);
    expect(inquiry.right, 16 + 328);
  });

  testWidgets('통계가 모두 0(문턱 없이 정말 0 · 옛 서버) —통계 줄 · 위 여백이 없고 이벤트 · 곧 열려요 · 에브리타임 칸도 없다', (tester) async {
    await pump(tester);

    expect(find.byType(StatTile), findsNothing);
    for (final gone in ['전달된 카드', '가입 수', '시작된 대화', '가입자 수', '매칭 성립 쌍', '리뷰', '이벤트', '곧 열려요', '에브리타임']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.byIcon(AppIcons.hourglass), findsNothing);
  });

  testWidgets('그림 원 — 두 칸에 하나씩, 40 원 · surfaceSoft 채움 · 테두리 · 그림자 없음', (tester) async {
    await pump(tester);

    expect(find.byType(IconPlate), findsNWidgets(2));
    for (final plate in tester.widgetList<IconPlate>(find.byType(IconPlate))) {
      final finder = find.byWidget(plate);
      final box = tester.widget<Container>(find.descendant(of: finder, matching: find.byType(Container)).first).decoration!
          as BoxDecoration;
      expect(tester.getSize(finder), const Size(40, 40));
      expect(box.color, AppColors.surfaceSoft);
      expect(box.shape, BoxShape.circle);
      expect(box.border, isNull);
      expect(box.boxShadow, isNull);
    }
  });

  testWidgets('링크 칸 `F4rC8g` — canvas · hairline 1 안쪽 테두리 · 바깥 그림자 homeTileRaised', (tester) async {
    await pump(tester);

    for (final label in labels) {
      final tile = tileOf(label);
      final face = tester.widget<Material>(tile);
      expect(face.color, AppColors.canvas, reason: label);
      expect(
        face.shape,
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.hairline)),
        reason: label,
      );
      final shade = find.ancestor(of: tile, matching: find.byType(DecoratedBox)).first;
      final decoration = tester.widget<DecoratedBox>(shade).decoration as BoxDecoration;
      expect(decoration.boxShadow, AppElevation.homeTileRaised, reason: label);
      expect(decoration.borderRadius, BorderRadius.circular(14), reason: label);
      expect(tester.getRect(shade), tester.getRect(tile), reason: label);
    }
  });

  testWidgets('인스타그램 칸 로고 · 문의하기 칸 3D help(pen `Rb8A3`) — 둘 다 28 로 그림 원 40 가운데', (tester) async {
    await pump(tester);

    final logo = find.descendant(of: tileOf('인스타그램'), matching: find.byType(Image)).first;
    expect((tester.widget<Image>(logo).image as AssetImage).assetName, 'assets/images/brand-instagram-v1.webp');
    expect(tester.widget<Image>(logo).fit, BoxFit.contain);
    final help = find.descendant(of: tileOf('문의하기'), matching: find.byType(Icon3d));
    expect(tester.widget<Icon3d>(help).icon, AppIcon3d.help);
    for (final (label, art) in [('인스타그램', logo), ('문의하기', help)]) {
      expect(tester.getSize(art), const Size(28, 28), reason: label);
      expect(tester.getCenter(art), tester.getCenter(plateIn(tileOf(label))), reason: label);
    }
  });

  testWidgets('링크 칸 속 — 그림 원 40 → 6 → 라벨 12/600 ink lh1.4, 세로 가운데', (tester) async {
    await pump(tester);

    for (final label in labels) {
      final tile = tileOf(label);

      final plate = tester.getRect(plateIn(tile));
      final text = tester.getRect(find.text(label));
      expect(plate.top - tester.getRect(tile).top, closeTo(tester.getRect(tile).bottom - text.bottom, 0.01), reason: label);
      expect(plate.center.dx, tester.getCenter(tile).dx, reason: label);
      expect(text.top, closeTo(plate.bottom + 6, 0.01), reason: label);
      expect(
        tester.widget<Text>(find.text(label)).style,
        AppTypography.caption.copyWith(fontWeight: FontWeight.w600, height: 1.4, color: AppColors.ink),
        reason: label,
      );
    }
  });

  testWidgets('인스타그램 칸 오른쪽 위 화살표 칩 — 20 원 primaryWash · 위 6 오른쪽 6 · 안에 arrow-up-right 12 primaryText', (tester) async {
    await pump(tester);

    for (final label in ['인스타그램']) {
      final tile = tileOf(label);
      final arrow = find.descendant(of: tile, matching: find.byIcon(AppIcons.arrowUpRight));
      expect((tester.widget<Icon>(arrow).size, tester.widget<Icon>(arrow).color), (12.0, AppColors.primaryText), reason: label);
      final chip = find.ancestor(of: arrow, matching: find.byType(Container)).first;
      final box = tester.widget<Container>(chip).decoration! as BoxDecoration;
      expect((box.color, box.shape), (AppColors.primaryWash, BoxShape.circle), reason: label);
      final rect = tester.getRect(chip);
      final tileRect = tester.getRect(tile);
      expect(rect.size, const Size(20, 20), reason: label);
      expect((rect.top - tileRect.top, tileRect.right - rect.right), (6, 6), reason: label);
    }
  });

  testWidgets('문의하기 칸은 앱 안 화면으로 가니 "밖으로" 화살표 칩이 없다', (tester) async {
    await pump(tester);

    expect(find.descendant(of: tileOf('문의하기'), matching: find.byIcon(AppIcons.arrowUpRight)), findsNothing);
    expect(find.byIcon(AppIcons.arrowUpRight), findsOneWidget);
  });

  testWidgets('두 칸은 칸 전체(모서리 끝까지)가 눌리고 각자 부른다', (tester) async {
    await pump(tester);

    await tester.tapAt(tester.getBottomRight(tileOf('인스타그램')) - const Offset(6, 6));
    await tester.tapAt(tester.getTopLeft(tileOf('문의하기')) + const Offset(6, 6));
    await tester.pump();

    expect((instagramTaps, inquiryTaps), (1, 1));
  });

  testWidgets('눌림 잉크는 칸 자기 Material 에 그린다(COMMON 4-2) · 누름 칸 160×80', (tester) async {
    await pump(tester);

    for (final label in labels) {
      final ink = find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first;
      final painter = find.ancestor(of: ink, matching: find.byType(Material)).first;
      expect(tester.getSize(painter), tester.getSize(ink), reason: label);
      expect(tester.getSize(ink), const Size(160, 80), reason: label);
    }
  });

  testWidgets('낭독기 — 두 칸 모두 버튼, "CampusMate 인스타그램 열기" · "문의하기"', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);

    for (final (label, spoken) in [('인스타그램', 'CampusMate 인스타그램 열기'), ('문의하기', '문의하기')]) {
      final data = tester.getSemantics(find.text(label)).getSemanticsData();
      expect(data.label, spoken, reason: label);
      expect(data.flagsCollection.isButton, isTrue, reason: label);
      expect(data.hasAction(SemanticsAction.tap), isTrue, reason: label);
    }
    handle.dispose();
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('글자 $scale 배 — 넘치지 않고 라벨이 칸에 잘리지 않으며 칸이 늘어난다', (tester) async {
      await pump(tester, textScale: scale);

      expect(tester.takeException(), isNull);
      final clipped = [
        for (final element in find.descendant(of: find.byType(HomeGrid), matching: find.byType(RichText)).evaluate())
          if (element.renderObject case final RenderParagraph p
              when p.getMaxIntrinsicHeight(p.size.width) > p.size.height + 0.5 ||
                  p.getMinIntrinsicWidth(double.infinity) > p.size.width + 0.5)
            p.text.toPlainText(),
      ];
      expect(clipped, isEmpty);
      for (final label in labels) {
        final ownerRect = tester.getRect(tileOf(label));
        final textRect = tester.getRect(find.text(label));
        expect(ownerRect.contains(textRect.topLeft) && ownerRect.contains(textRect.bottomRight - const Offset(0.01, 0.01)), isTrue,
            reason: '$label 가 칸 안에 있다');
        expect(ownerRect.height, greaterThanOrEqualTo(80), reason: label);
      }
    });
  }

  // 통계 줄 X5WJO(HomeTileGrid v2 `R62HQ` 인스턴스 `jsmAa`, 30번 판 yjnLh 12-12) — 가입자 수 `oy8UU` · 매칭 성립 쌍 `Mohrg`(타일 마스터 `BeClX`)
  // · 리뷰 `w6Snz`(마스터 `hUfzV`), 칸 104×112 · 사이 8 · 링크 줄 위 8.
  group('통계 줄 X5WJO', () {
    const statLabels = ['가입자 수', '매칭 성립 쌍', '리뷰'];
    Finder statOf(String label) => find.ancestor(of: find.text(label), matching: find.byType(StatTile));

    testWidgets('세 칸 순서 가입자 수 · 매칭 성립 쌍 · 리뷰, 104×112 · 사이 8 · 링크 줄 위 8 · 전체 328×200, 값 193 · 79 · 5.0', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);

      expect(tester.getSize(find.byType(HomeGrid)), const Size(328, 200));
      final rects = [for (final label in statLabels) tester.getRect(statOf(label))];
      for (final rect in rects) {
        expect(rect.size, const Size(104, 112));
        expect(rect.top, tester.getTopLeft(find.byType(HomeGrid)).dy);
      }
      expect(rects[0].left, tester.getTopLeft(find.byType(HomeGrid)).dx);
      expect(rects[1].left - rects[0].right, 8);
      expect(rects[2].left - rects[1].right, 8);
      expect(tester.getRect(tileOf('인스타그램')).top - rects[0].bottom, 8);
      for (final (label, value) in [('가입자 수', '193'), ('매칭 성립 쌍', '79'), ('리뷰', '5.0')]) {
        expect(find.descendant(of: statOf(label), matching: find.text(value)), findsOneWidget, reason: label);
      }
    });

    testWidgets('천 단위 쉼표 — 12480 → 12,480', (tester) async {
      await pump(tester, stats: (12480, 1000));

      expect(find.text('12,480'), findsOneWidget);
      expect(find.text('1,000'), findsOneWidget);
    });

    testWidgets('매칭 성립 쌍이 0 이면 숨기고 남은 칸이 폭을 나눈다(DESIGN §8.9 규칙 4)', (tester) async {
      await pump(tester, stats: (89, 0), rating: 4.6);

      expect(find.text('매칭 성립 쌍'), findsNothing);
      expect(tester.getSize(statOf('가입자 수')), const Size(160, 112));
      expect(tester.getSize(statOf('리뷰')), const Size(160, 112));
    });

    testWidgets('가입자 수가 0 이면 숨긴다', (tester) async {
      await pump(tester, stats: (0, 79), rating: 4.6);

      expect(find.text('가입자 수'), findsNothing);
      expect(tester.getSize(statOf('매칭 성립 쌍')), const Size(160, 112));
    });

    testWidgets('타일 `BeClX` · `hUfzV` — canvas · 모서리 14 · 테두리 없음 · 그림자 homeTileLow, 가입자 수 · 매칭은 누르지 않는다', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);

      for (final label in statLabels) {
        final box = find.descendant(of: statOf(label), matching: find.byType(Container)).first;
        final decoration = tester.widget<Container>(box).decoration! as BoxDecoration;
        expect(decoration.color, AppColors.canvas, reason: label);
        expect(decoration.borderRadius, BorderRadius.circular(14), reason: label);
        expect(decoration.border, isNull, reason: label);
        expect(decoration.boxShadow, AppElevation.homeTileLow, reason: label);
      }
      for (final label in ['가입자 수', '매칭 성립 쌍']) {
        expect(find.ancestor(of: find.text(label), matching: find.byType(InkWell)), findsNothing, reason: label);
      }
    });

    testWidgets('숫자 24/700 primaryText lh1.35 자간 −0.48 · 라벨 12/600 muted lh1.4', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);

      final value = tester.widget<Text>(find.text('193')).style!;
      expect(value.fontSize, 24);
      expect(value.fontWeight, FontWeight.w700);
      expect(value.height, 1.35);
      expect(value.letterSpacing, -0.48);
      expect(value.color, AppColors.primaryText);
      expect(value.fontFamily, AppTypography.headline.fontFamily);
      final label = tester.widget<Text>(find.text('가입자 수')).style!;
      expect(label.fontSize, 12);
      expect(label.fontWeight, FontWeight.w600);
      expect(label.height, 1.4);
      expect(label.color, AppColors.muted);
    });

    // pen 그림: 가입자 수 join ×1.16(`oy8UU/QShQ4` transform) · 매칭 ui-3d-heart · 리뷰 feature-icon-star-3d(`QoChn`), 둘 다 transform 없음.
    const arts = [
      ('가입자 수', AppIcon3d.join, 1.16),
      ('매칭 성립 쌍', AppIcon3d.heart, 1.0),
      ('리뷰', AppIcon3d.star, 1.0),
    ];
    Finder artOf(String label) => find.descendant(of: statOf(label), matching: find.byType(Icon3d));
    Finder clipOf(String label) => find.ancestor(of: artOf(label), matching: find.byType(ClipRect)).first;

    testWidgets('그림 칸 44 안 3D 그림 — 가입 ×1.16 · 하트 · 별 그대로를 그 크기로 풀어 그린다(흐림 없음), 칸 → 2 → 숫자 → 2 → 라벨 세로 가운데', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);

      for (final (label, icon, scale) in arts) {
        expect(tester.widget<Icon3d>(artOf(label)).icon, icon, reason: label);
        // 키운 그림을 Transform 으로 늘리지 않고 40×배율 크기로 직접 그린다 — Icon3d 가 그 크기 × 화소 배율로 풀어 둔다.
        expect(tester.widget<Icon3d>(artOf(label)).size, closeTo(40 * scale, 1e-9), reason: label);
        expect(find.descendant(of: statOf(label), matching: find.byType(Transform)), findsNothing, reason: label);
        expect(tester.getCenter(artOf(label)), tester.getCenter(clipOf(label)), reason: label);
        // 그림 칸 44 = 자르는 틀 40 + 둘레 2.
        final slot = tester.getRect(clipOf(label)).inflate(2);
        final tile = tester.getRect(statOf(label));
        final text = tester.getRect(find.text(label));
        expect(slot.top - tile.top, closeTo(tile.bottom - text.bottom, 0.01), reason: label);
        expect(slot.center.dx, tile.center.dx, reason: label);
      }
      expect(tester.getRect(find.text('193')).top - (tester.getRect(clipOf('가입자 수')).bottom + 2), closeTo(2, 0.01));
    });

    testWidgets('자르는 틀은 pen 그림 사각형 40×40(`QShQ4` · `QoChn`) — 그림 칸 44 가 아니다', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);

      for (final (label, _, _) in arts) {
        expect(tester.getSize(clipOf(label)), const Size(40, 40), reason: label);
      }
    });

    for (final scale in [1.5, 2.0]) {
      testWidgets('글자 $scale 배 — 통계 칸이 넘치지 않고 늘어난다', (tester) async {
        await pump(tester, textScale: scale, stats: (12480, 862), rating: 4.6);

        expect(tester.takeException(), isNull);
        for (final label in statLabels) {
          final owner = tester.getRect(statOf(label));
          final text = tester.getRect(find.text(label));
          expect(owner.contains(text.topLeft) && owner.contains(text.bottomRight - const Offset(0.01, 0.01)), isTrue, reason: label);
          expect(owner.height, greaterThanOrEqualTo(112), reason: label);
        }
      });
    }
  });

  // 리뷰 칸 = pen 새 컴포넌트 `hUfzV`(인스턴스 `w6Snz`, 12-12 사용자 「리뷰 칸 누르면 리뷰 쓰기로 가게 해줘」) — 옛 리뷰 띠 자리를 칸 하나로 옮겼다.
  group('리뷰 칸 hUfzV', () {
    Finder review() => find.byKey(homeStatReviewKey);

    testWidgets('칸 전체(모서리 끝까지)가 누르는 영역 — 누르면 onReviewTap', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);

      // 링크 칸 시험과 같은 6 — 모서리 14 로 둥글게 잘린 칸 안쪽 끝이다.
      await tester.tapAt(tester.getBottomRight(review()) - const Offset(6, 6));
      await tester.tapAt(tester.getTopLeft(review()) + const Offset(6, 6));
      await tester.pump();

      expect((reviewTaps, instagramTaps, inquiryTaps), (2, 0, 0));
    });

    testWidgets('평점이 없으면(0) 칸을 숨기고 남은 두 칸이 폭을 나눈다', (tester) async {
      await pump(tester, stats: (193, 79));

      expect(review(), findsNothing);
      expect(find.text('리뷰'), findsNothing);
      expect(tester.getSize(find.ancestor(of: find.text('가입자 수'), matching: find.byType(StatTile))), const Size(160, 112));
    });

    testWidgets('스토어가 없는 기기(onReviewTap null)면 평점이 있어도 숨긴다', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5, store: false);

      expect(review(), findsNothing);
      expect(find.text('5.0'), findsNothing);
    });

    testWidgets('셋 다 없으면(0 · 0 · 평점 없음) 통계 줄 · 아래 8 이 빠진다', (tester) async {
      await pump(tester, rating: 5, store: false);

      expect(find.byType(StatTile), findsNothing);
      expect(tester.getSize(find.byType(HomeGrid)), const Size(328, 80));
    });

    testWidgets('숫자는 평점 소수 한 자리 — 5 → 5.0 · 4.56 → 4.6', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);
      expect(find.descendant(of: review(), matching: find.text('5.0')), findsOneWidget);

      await pump(tester, stats: (193, 79), rating: 4.56);
      expect(find.descendant(of: review(), matching: find.text('4.6')), findsOneWidget);
    });

    testWidgets('오른쪽 위 칩 `UsGdt` — 20 원 primaryWash · 위 6 오른쪽 6, 안에 arrow-up-right(`yjkCe`) 12 primaryText', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);

      final arrow = find.descendant(of: review(), matching: find.byIcon(AppIcons.arrowUpRight));
      expect((tester.widget<Icon>(arrow).size, tester.widget<Icon>(arrow).color), (12.0, AppColors.primaryText));
      final chip = find.ancestor(of: arrow, matching: find.byType(Container)).first;
      final box = tester.widget<Container>(chip).decoration! as BoxDecoration;
      expect((box.color, box.shape), (AppColors.primaryWash, BoxShape.circle));
      final rect = tester.getRect(chip);
      final tile = tester.getRect(review());
      expect(rect.size, const Size(20, 20));
      expect((rect.left - tile.left, rect.top - tile.top), (78, 6));
      expect(tester.getRect(arrow).topLeft - rect.topLeft, const Offset(4, 4));
      // 칩은 숫자 5.0 과 겹치지 않는다.
      expect(rect.overlaps(tester.getRect(find.text('5.0'))), isFalse);
    });

    testWidgets('눌림 잉크는 칸 자기 Material 에 그린다(COMMON 4-2) — 그 Material · 누름 칸이 칸 크기 104×112', (tester) async {
      await pump(tester, stats: (193, 79), rating: 5);

      final ink = find.descendant(of: review(), matching: find.byType(InkWell));
      final painter = find.ancestor(of: ink, matching: find.byType(Material)).first;
      expect(tester.getSize(painter), tester.getSize(ink));
      expect(tester.getSize(ink), const Size(104, 112));
    });

    // 다른 칸처럼 보이는 글자를 읽는다(B3 대장 결정) — 새 낭독 문구 없이 이름 「리뷰」 + 화면의 평점 글자.
    testWidgets('낭독기 — 「리뷰 4.8」 버튼, 누르기 동작이 있다', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, stats: (193, 79), rating: 4.8);

      final data = tester.getSemantics(review()).getSemanticsData();
      expect(data.label, contains('리뷰'));
      expect(data.label, contains('4.8'));
      expect(data.label, '리뷰 4.8');
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });
  });
}

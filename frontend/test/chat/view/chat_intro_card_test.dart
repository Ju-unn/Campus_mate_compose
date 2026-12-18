import 'package:campus_mate/chat/view/chat_intro_card.dart';
import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_motion.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../billing/store/view/pretendard.dart';

/// 매칭 직후 첫 입장 안내 카드(pen 마스터 `cinKv` 접힘 · `TfPlG` 펼침 · 항목 `B3PzPm`, 화면 `PI7Kg` · `U6x9nV`).
/// 값은 대장이 준 pen 값표다(도우미는 pen 을 직접 열지 않는다). 좌표는 카드 왼쪽 위 기준.
void main() {
  const title = '대화를 시작하기 전에 알아 두세요';
  const summary = '48시간 안에 두 분이 모두 수락해야 카카오톡 아이디·실사진이 공개되고 대화가 이어져요. '
      "위쪽의 '공유하고 더 알아보기'를 누르면 먼저 공개할 수 있어요.";
  const items = [
    "지금부터 48시간이 '신뢰 확인' 시간이에요. 서로 카카오톡 아이디와 실제 사진을 공개해도 좋은지 정하는 시간이에요.",
    '매칭 약 24시간 뒤, 아직 수락하지 않은 분께 알림이 가요. 알림을 누르거나 이 대화방에 들어오면 '
        "'카카오톡 아이디를 공유할까요?' 창이 떠요. 거기서 '공유하고 더 알아보기' 또는 '거절하고 나가기'를 고르면 돼요.",
    "기다리기 싫다면 지금 화면 위쪽의 '공유하고 더 알아보기'를 눌러 보세요. 상대도 수락하면 바로 공개돼요. 공유는 취소할 수 없어요.",
    '48시간 안에 두 분이 모두 수락하지 않으면 이 대화는 종료돼요. 한쪽이 나가도 끝나요.',
    '공개된 뒤의 만남과 연락은 두 분의 선택이에요. 만나기 전에는 꼭 상대를 직접 확인하고 안전에 유의해 주세요. '
        '불편하면 신고·차단·나가기를 쓸 수 있어요.',
  ];
  // 굵게 할 구절(사용자 지시 10-17, pen 은 rich text 를 못 담아 대장이 목록으로 전달). 5번 항목은 없다.
  final bold = <String, List<String>>{
    summary: ['48시간', '수락'],
    items[0]: ['48시간', '카카오톡 아이디'],
    items[1]: ['24시간', '카카오톡 아이디'],
    items[2]: ['공유하고 더 알아보기', '공유는 취소할 수 없어요'],
    items[3]: ['48시간', '종료'],
    items[4]: [],
  };

  setUpAll(loadPretendard);

  /// 접힘 상태는 부르는 쪽(채팅방 화면)이 들고 있다 — 여기서는 StatefulBuilder 가 그 자리다.
  Future<Rect> pump(
    WidgetTester tester, {
    bool expanded = false,
    double scale = 1,
    bool disableAnimations = false,
    Size screen = const Size(360, 780),
    int hours = 48,
    int askHours = 24,
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var isExpanded = expanded;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(fontFamily: 'Pretendard'),
      home: MediaQuery(
        data: MediaQueryData(
          size: screen,
          textScaler: TextScaler.linear(scale),
          disableAnimations: disableAnimations,
        ),
        child: Scaffold(
          // 실제처럼 대화 목록(좌우 16, 세로 제한 없음) 안에 둔다.
          body: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              StatefulBuilder(
                builder: (context, setState) => ChatIntroCard(
                  hours: hours,
                  askHours: askHours,
                  expanded: isExpanded,
                  onToggle: () => setState(() => isExpanded = !isExpanded),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
    return tester.getRect(find.byType(ChatIntroCard));
  }

  Rect rectOf(WidgetTester tester, Finder finder, Rect card) => tester.getRect(finder).shift(-card.topLeft);

  Finder toggle() => find.byType(TextButton);

  TextStyle styleOf(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style!;

  Finder icon() => find.descendant(of: find.byType(ChatIntroCard), matching: find.byType(Icon3d));

  /// 글자 조각마다 실제로 그려지는 스타일 — 바깥 글자 스타일에 조각 스타일을 차례로 얹는다.
  List<(String, TextStyle)> runsOf(WidgetTester tester, String text) {
    final runs = <(String, TextStyle)>[];
    void walk(InlineSpan span, TextStyle inherited) {
      final style = inherited.merge(span.style);
      if (span is! TextSpan) {
        return;
      }
      if ((span.text ?? '').isNotEmpty) {
        runs.add((span.text!, style));
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        walk(child, style);
      }
    }

    walk(tester.renderObject<RenderParagraph>(find.text(text)).text, const TextStyle());
    return runs;
  }

  group('제목 줄(Title Row, pen z83bi · cinKv)', () {
    for (final expanded in [false, true]) {
      testWidgets('${expanded ? '펼침' : '접힘'} — 파란 안내 3D 아이콘 20×20 contain → 6 → 제목(폭 270 · 한 줄), 세로 가운데', (tester) async {
        final card = await pump(tester, expanded: expanded);

        expect(icon(), findsOneWidget);
        final icon3d = tester.widget<Icon3d>(icon());
        expect((icon3d.icon, icon3d.size), (AppIcon3d.infoBlue, 20));
        expect(tester.widget<Image>(find.descendant(of: icon(), matching: find.byType(Image))).fit, BoxFit.contain);
        final iconRect = rectOf(tester, icon(), card);
        final titleRect = rectOf(tester, find.text(title), card);
        expect(iconRect.size, const Size(20, 20));
        expect(iconRect.left, 16);
        expect(titleRect.left - iconRect.right, 6);
        // 296 − 20 − 6 = 270.
        expect(titleRect.width, 270);
        // 제목 줄(21)이 아이콘(20)보다 커서 제목이 위 여백 16 에 붙는다.
        expect(titleRect.top, 16);
        expect(iconRect.center.dy, moreOrLessEquals(titleRect.center.dy, epsilon: 0.5));
        expect(titleRect.height, lessThan(2 * 14 * 1.5), reason: '한 줄');
      });
    }
  });

  // 기한 길이는 서버 값에서 온다(대장 판단 11-24) — 글자에 숫자를 박으면 서버가 72 로 바뀔 때 앱이 48 을 약속한다.
  testWidgets('기한이 72시간인 방은 요약 · 항목 1 · 4 가 72시간이고 그 구절이 굵다', (tester) async {
    await pump(tester, hours: 72);
    const summary72 = '72시간 안에 두 분이 모두 수락해야 카카오톡 아이디·실사진이 공개되고 대화가 이어져요. '
        "위쪽의 '공유하고 더 알아보기'를 누르면 먼저 공개할 수 있어요.";
    expect([for (final run in runsOf(tester, summary72)) if (run.$2.fontWeight == FontWeight.w700) run.$1], ['72시간', '수락']);

    await tester.tap(toggle());
    await tester.pumpAndSettle();
    const item1 = "지금부터 72시간이 '신뢰 확인' 시간이에요. 서로 카카오톡 아이디와 실제 사진을 공개해도 좋은지 정하는 시간이에요.";
    const item4 = '72시간 안에 두 분이 모두 수락하지 않으면 이 대화는 종료돼요. 한쪽이 나가도 끝나요.';
    expect([for (final run in runsOf(tester, item1)) if (run.$2.fontWeight == FontWeight.w700) run.$1], ['72시간', '카카오톡 아이디']);
    expect([for (final run in runsOf(tester, item4)) if (run.$2.fontWeight == FontWeight.w700) run.$1], ['72시간', '종료']);
    expect(find.textContaining('48시간'), findsNothing);
  });

  // 확인 시트가 뜨는 시각도 서버 값(prompt_at)이다(사용자 확정 11-24 — 48시간째 시트).
  testWidgets('물어보는 시각이 48시간인 방은 항목 2 가 "매칭 약 48시간 뒤" 이고 그 구절이 굵다', (tester) async {
    await pump(tester, hours: 72, askHours: 48, expanded: true);

    const item2 = '매칭 약 48시간 뒤, 아직 수락하지 않은 분께 알림이 가요. 알림을 누르거나 이 대화방에 들어오면 '
        "'카카오톡 아이디를 공유할까요?' 창이 떠요. 거기서 '공유하고 더 알아보기' 또는 '거절하고 나가기'를 고르면 돼요.";
    expect([for (final run in runsOf(tester, item2)) if (run.$2.fontWeight == FontWeight.w700) run.$1], ['48시간', '카카오톡 아이디']);
    expect(find.textContaining('24시간'), findsNothing);
  });

  group('굵게(사용자 지시 10-17)', () {
    for (final expanded in [false, true]) {
      testWidgets('${expanded ? '펼침 항목' : '접힘 요약'} — 표의 구절만 700, 나머지는 400 · 색 · 크기 · 줄높이는 본문 그대로', (tester) async {
        await pump(tester, expanded: expanded);

        for (final text in expanded ? items : [summary]) {
          final runs = runsOf(tester, text);
          expect(runs.map((run) => run.$1).join(), text);
          expect([for (final run in runs) if (run.$2.fontWeight == FontWeight.w700) run.$1], bold[text], reason: text);
          for (final (part, style) in runs) {
            expect(style.fontWeight, anyOf(FontWeight.w400, FontWeight.w700), reason: part);
            expect((style.fontSize, style.color, style.height), (14, AppColors.body, 1.55), reason: part);
          }
        }
      });
    }
  });

  group('접힘(cinKv)', () {
    testWidgets('기본은 접힘 — 제목 · 요약 · "자세히 보기" 만 있고 항목은 없다', (tester) async {
      await pump(tester);

      expect(find.text(title), findsOneWidget);
      expect(find.text(summary), findsOneWidget);
      expect(find.text('자세히 보기'), findsOneWidget);
      expect(find.byIcon(AppIcons.chevronDown), findsOneWidget);
      for (final item in items) {
        expect(find.text(item), findsNothing);
      }
    });

    testWidgets('카드 — 폭 328(방 폭 − 좌우 16) · surface-strong · 모서리 14 · 그림자 없음', (tester) async {
      final card = await pump(tester);

      expect(card.width, 328);
      final box = find.descendant(of: find.byType(ChatIntroCard), matching: find.byType(DecoratedBox)).first;
      expect(tester.getRect(box), card);
      final decoration = tester.widget<DecoratedBox>(box).decoration as BoxDecoration;
      expect(decoration.color, AppColors.surfaceStrong);
      expect(decoration.borderRadius, BorderRadius.circular(14));
      expect(decoration.boxShadow, isNull);
      expect(find.descendant(of: find.byType(ChatIntroCard), matching: find.byType(Material)).evaluate().every(
            (element) => (element.widget as Material).elevation == 0,
          ), isTrue);
    });

    testWidgets('안쪽 여백 [16,16,4,16] · 세로 gap 8 · 토글 줄 높이 48', (tester) async {
      final card = await pump(tester);

      final titleRect = rectOf(tester, find.text(title), card);
      final summaryRect = rectOf(tester, find.text(summary), card);
      final toggleRect = rectOf(tester, toggle(), card);
      // 제목 줄은 아이콘(왼쪽 16)부터 시작한다 — 제목 글자 자리는 '제목 줄' 시험이 본다.
      expect((rectOf(tester, icon(), card).left, titleRect.top), (16, 16));
      expect(summaryRect.left, 16);
      expect(summaryRect.right, lessThanOrEqualTo(328 - 16));
      expect(summaryRect.top - titleRect.bottom, 8);
      expect(toggleRect.top - summaryRect.bottom, 8);
      expect(toggleRect.height, 48);
      expect(card.height - toggleRect.bottom, 4);
    });

    testWidgets('글자 — 제목 14/700 ink 1.5 · 요약 14/400 body 1.55 · 요약은 3줄 안', (tester) async {
      await pump(tester);

      final titleStyle = styleOf(tester, title);
      expect((titleStyle.fontSize, titleStyle.fontWeight, titleStyle.color, titleStyle.height), (14, FontWeight.w700, AppColors.ink, 1.5));
      final summaryStyle = styleOf(tester, summary);
      expect((summaryStyle.fontSize, summaryStyle.fontWeight, summaryStyle.color, summaryStyle.height), (14, FontWeight.w400, AppColors.body, 1.55));
      // 줄 수는 렌더로 잰다: 한 줄 14 × 1.55 = 21.7(Pretendard 렌더는 줄마다 22) — 4줄 높이 아래면 3줄 이하다.
      expect(tester.getSize(find.text(summary)).height, lessThan(4 * 14 * 1.55));
    });

    testWidgets('토글 — TextButton "자세히 보기" primary-text + chevron-down 16, 누르는 곳 48 이상', (tester) async {
      await pump(tester);

      expect(styleOf(tester, '자세히 보기').color, AppColors.primaryText);
      final chevron = tester.widget<Icon>(find.byIcon(AppIcons.chevronDown));
      expect((chevron.size, chevron.color), (16, AppColors.primaryText));
      // 아이콘은 글자 뒤(오른쪽)다.
      expect(tester.getCenter(find.byIcon(AppIcons.chevronDown)).dx, greaterThan(tester.getCenter(find.text('자세히 보기')).dx));
      final size = tester.getSize(toggle());
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    });

    for (final expanded in [false, true]) {
      final label = expanded ? '접기' : '자세히 보기';
      final icon = expanded ? AppIcons.chevronUp : AppIcons.chevronDown;
      testWidgets('토글 줄(pen 296×48) "$label" — 오른쪽 정렬 · 세로 가운데 · 버튼 왼쪽 12 · 글자 → chevron 4 · chevron 끝 = 카드 오른쪽 안쪽 16', (tester) async {
        final card = await pump(tester, expanded: expanded);

        final button = rectOf(tester, toggle(), card);
        final text = rectOf(tester, find.text(label), card);
        final chevron = rectOf(tester, find.byIcon(icon), card);
        final labelStyle = styleOf(tester, label);
        expect((labelStyle.fontSize, labelStyle.fontWeight, labelStyle.color), (14, FontWeight.w600, AppColors.primaryText));
        expect(chevron.right, 328 - 16);
        // chevron 은 pen 에서 버튼 밖이지만 앱은 같이 눌리게 버튼 안에 둔다(대장 지시) — 버튼 오른쪽 끝 = chevron 오른쪽 끝.
        expect(button.right, chevron.right);
        expect(chevron.left - text.right, 4);
        expect(text.left - button.left, 12);
        expect(button.height, 48);
        expect(text.center.dy, moreOrLessEquals(button.center.dy, epsilon: 0.5));
        expect(chevron.center.dy, moreOrLessEquals(button.center.dy, epsilon: 0.5));
        expect(button.width, greaterThanOrEqualTo(48));
      });
    }
  });

  group('펼침(TfPlG)', () {
    testWidgets('"자세히 보기" → 항목 5개(글자 그대로) + "접기" chevron-up → 다시 접힘', (tester) async {
      await pump(tester);

      await tester.tap(find.text('자세히 보기'));
      await tester.pumpAndSettle();

      expect(find.text(summary), findsNothing);
      for (var index = 0; index < items.length; index++) {
        expect(find.text(items[index]), findsOneWidget, reason: '항목 ${index + 1}');
        expect(find.text('${index + 1}.'), findsOneWidget);
      }
      expect(find.text('접기'), findsOneWidget);
      expect(find.byIcon(AppIcons.chevronUp), findsOneWidget);
      expect(find.byIcon(AppIcons.chevronDown), findsNothing);

      await tester.tap(find.text('접기'));
      await tester.pumpAndSettle();

      expect(find.text(summary), findsOneWidget);
      expect(find.text(items.first), findsNothing);
      expect(find.text('자세히 보기'), findsOneWidget);
    });

    testWidgets('항목(B3PzPm) — 번호 칸 20 · 14/700 ink, 본문 14/400 body 1.55, 가로 gap 6, 항목 사이 8', (tester) async {
      final card = await pump(tester, expanded: true);

      final titleRect = rectOf(tester, find.text(title), card);
      final first = rectOf(tester, find.text(items.first), card);
      expect(first.top - titleRect.bottom, 8);
      for (var index = 0; index < items.length; index++) {
        final number = rectOf(tester, find.text('${index + 1}.'), card);
        final body = rectOf(tester, find.text(items[index]), card);
        expect(number.left, 16, reason: '항목 ${index + 1}');
        // 번호 칸 폭 20 + 가로 gap 6 = 본문은 번호 칸 왼쪽에서 26.
        expect(body.left - number.left, 26, reason: '항목 ${index + 1}');
        expect(body.right, lessThanOrEqualTo(328 - 16));
        expect(body.top, number.top);
        final numberStyle = styleOf(tester, '${index + 1}.');
        expect((numberStyle.fontSize, numberStyle.fontWeight, numberStyle.color), (14, FontWeight.w700, AppColors.ink));
        final bodyStyle = styleOf(tester, items[index]);
        expect((bodyStyle.fontSize, bodyStyle.fontWeight, bodyStyle.color, bodyStyle.height), (14, FontWeight.w400, AppColors.body, 1.55));
        if (index > 0) {
          final above = rectOf(tester, find.text(items[index - 1]), card);
          expect(body.top - above.bottom, 8, reason: '항목 $index → ${index + 1}');
        }
      }
      final toggleRect = rectOf(tester, toggle(), card);
      expect(toggleRect.top - rectOf(tester, find.text(items.last), card).bottom, 8);
      expect(toggleRect.height, 48);
      expect(card.height - toggleRect.bottom, 4);
    });
  });

  group('접근성', () {
    testWidgets('토글은 버튼이고 펼침 상태를 알린다', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);

      expect(
        tester.getSemantics(toggle()),
        isSemantics(label: '자세히 보기', isButton: true, hasTapAction: true, hasExpandedState: true, isExpanded: false),
      );

      await tester.tap(toggle());
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(toggle()),
        isSemantics(label: '접기', isButton: true, hasTapAction: true, hasExpandedState: true, isExpanded: true),
      );
      semantics.dispose();
    });

    testWidgets('카드 전체는 읽기용 묶음 하나다(제목 · 본문이 같은 그룹)', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);

      final group = tester.getSemantics(find.byType(ChatIntroCard));
      final titleNode = tester.getSemantics(find.text(title));
      final summaryNode = tester.getSemantics(find.text(summary));
      bool isInside(SemanticsNode node) {
        for (SemanticsNode? parent = node; parent != null; parent = parent.parent) {
          if (parent == group) {
            return true;
          }
        }
        return false;
      }

      expect(isInside(titleNode), isTrue);
      expect(isInside(summaryNode), isTrue);
      semantics.dispose();
    });

    for (final expanded in [false, true]) {
      testWidgets('${expanded ? '펼침' : '접힘'} — 아이콘은 읽히지 않고, 굵은 구절이 있어도 문장은 끊기지 않고 한 번에 읽힌다', (tester) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, expanded: expanded);

        // 아이콘은 장식이다 — 그림 노드가 없고 이미지도 낭독에서 빠져 있다.
        expect(tester.widget<Image>(find.descendant(of: icon(), matching: find.byType(Image))).excludeFromSemantics, isTrue);
        final group = tester.getSemantics(find.byType(ChatIntroCard));
        final labels = <String>[];
        void collect(SemanticsNode node) {
          expect(node.flagsCollection.isImage, isFalse, reason: node.label);
          labels.add(node.label);
          node.visitChildren((child) {
            collect(child);
            return true;
          });
        }

        collect(group);
        final spoken = labels.join('\n');
        // 굵은 조각이 따로 노드가 되면 문장이 "48시간" / "안에 …" 처럼 끊겨 읽힌다 — 문장 전체가 한 덩어리로, 한 번만 있다.
        for (final text in [title, ...expanded ? items : [summary]]) {
          expect(spoken.split(text).length - 1, 1, reason: text);
        }
        for (final phrase in {for (final list in bold.values) ...list}) {
          expect(labels, isNot(contains(phrase)), reason: phrase);
        }
        semantics.dispose();
      });
    }

    for (final scale in [1.3, 2.0]) {
      for (final expanded in [false, true]) {
        testWidgets('글자 배율 $scale · ${expanded ? '펼침' : '접힘'} · 360×640 — 넘치거나 잘리는 글자가 없고 토글 줄은 48 이상', (tester) async {
          final card = await pump(tester, scale: scale, expanded: expanded, screen: const Size(360, 640));

          expect(tester.takeException(), isNull);
          // 아이콘은 고정 20 이고 제목은 글자가 커지면 아이콘 옆에서 줄바꿈한다(겹치지 않는다).
          final iconRect = rectOf(tester, icon(), card);
          expect(iconRect.size, const Size(20, 20));
          expect(rectOf(tester, find.text(title), card).left - iconRect.right, 6);
          for (final paragraph in tester.renderObjectList<RenderParagraph>(
              find.descendant(of: find.byType(ChatIntroCard), matching: find.byType(RichText)))) {
            expect(paragraph.didExceedMaxLines, isFalse, reason: paragraph.text.toPlainText());
            expect(paragraph.getMaxIntrinsicHeight(paragraph.size.width), lessThanOrEqualTo(paragraph.size.height + 0.5),
                reason: paragraph.text.toPlainText());
          }
          expect(tester.getSize(toggle()).height, greaterThanOrEqualTo(48));
          if (expanded) {
            // 번호 칸(배율 1 에서 20)이 글자와 같이 커진다 — "5." 가 "5" / "." 두 줄로 쪼개지지 않는다.
            for (var index = 1; index <= items.length; index++) {
              // 두 줄 높이(14 × 배율 × 1.55 × 2) 아래면 한 줄이다.
              expect(tester.getSize(find.text('$index.')).height, lessThan(2 * 14 * scale * 1.55), reason: '$index.');
            }
          }
        });
      }
    }
  });

  group('모션', () {
    testWidgets('높이는 {motion.standard} 220ms · easeOutCubic 으로 바뀌고 끝까지 가라앉는다', (tester) async {
      await pump(tester);

      final animated = tester.widget<AnimatedSize>(find.byType(AnimatedSize));
      expect((animated.duration, animated.curve), (AppMotion.standard, AppMotion.standardCurve));
      final before = tester.getSize(find.byType(ChatIntroCard)).height;

      await tester.tap(find.text('자세히 보기'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final middle = tester.getSize(find.byType(ChatIntroCard)).height;
      await tester.pumpAndSettle();
      final after = tester.getSize(find.byType(ChatIntroCard)).height;

      expect(middle, greaterThan(before));
      expect(middle, lessThan(after));
    });

    testWidgets('동작 줄이기면 애니메이션 없이 바로 펼친다', (tester) async {
      await pump(tester, disableAnimations: true);

      expect(find.byType(AnimatedSize), findsNothing);
      await tester.tap(find.text('자세히 보기'));
      await tester.pump();

      // 첫 프레임에 이미 다 펼친 높이다(버튼 잉크는 따로 움직이니 높이만 본다).
      expect(find.text(items.last), findsOneWidget);
      final first = tester.getSize(find.byType(ChatIntroCard)).height;
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(ChatIntroCard)).height, first);
    });
  });
}

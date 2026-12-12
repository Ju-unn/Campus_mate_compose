import 'package:campus_mate/account/model/data/withdrawal_reason.dart';
import 'package:campus_mate/account/view/withdraw_reason_sheet.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/reason_radio_row.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// 17 탈퇴 사유(pen 28-B, ReasonSheet 마스터 `DQP21`, 화면 `X1D2o` · `nblnI` · `VJ7F7`). 1차 확인 뒤 · 최종 확인 앞.
/// 사용자 결정: 「다음」은 늘 켜짐, 사유 7개는 그림 그대로.
void main() {
  const reasons = [
    '원하는 사람을 못 만났어요',
    '매칭이 잘 안 돼요',
    '연인이 생겼어요',
    '앱 쓰기가 불편해요',
    '하트(결제)가 부담돼요',
    '개인정보가 걱정돼요',
    '기타 (직접 쓰기)',
  ];

  late WithdrawalReason? result;
  late bool closed;

  Future<void> openSheet(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    closed = false;
    result = null;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showWithdrawReasonSheet(context);
                closed = true;
              },
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Finder sheet() => find.byType(WithdrawReasonSheet);
  Finder rowOf(String label) => find.ancestor(of: find.text(label), matching: find.byType(ReasonRadioRow));
  Map<String, Object?>? sent() => result?.toJson();

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('X1D2o — 제목 · 부제 · 사유 7개(모두 꺼짐) · 다음 · 건너뛰기, 직접 쓰기 칸 없음', (tester) async {
    await openSheet(tester);

    expect(find.text('떠나시는 이유를 알려 주세요'), findsOneWidget);
    expect(find.text('더 나은 CampusMate 를 만드는 데만 써요 (선택)'), findsOneWidget);
    final rows = tester.widgetList<ReasonRadioRow>(find.byType(ReasonRadioRow)).toList();
    expect(rows.map((row) => row.label), reasons);
    expect(rows.where((row) => row.isSelected), isEmpty);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('다음'), findsOneWidget);
    expect(find.text('건너뛰기'), findsOneWidget);
  });

  testWidgets('글자 — 제목 18/700 ink lh1.2 자간 −0.18 · 부제 14/400 muted lh1.4 · 건너뛰기 14/600 muted lh1.2', (tester) async {
    await openSheet(tester);

    final title = tester.widget<Text>(find.text('떠나시는 이유를 알려 주세요')).style!;
    expect((title.fontSize, title.fontWeight, title.height, title.letterSpacing, title.color), (18, FontWeight.w700, 1.2, -0.18, AppColors.ink));
    final subtitle = tester.widget<Text>(find.text('더 나은 CampusMate 를 만드는 데만 써요 (선택)')).style!;
    expect((subtitle.fontSize, subtitle.fontWeight, subtitle.height, subtitle.color), (14, FontWeight.w400, 1.4, AppColors.muted));
    final skip = tester.widget<Text>(find.text('건너뛰기')).style!;
    expect((skip.fontSize, skip.fontWeight, skip.height, skip.color), (14, FontWeight.w600, 1.2, AppColors.muted));
  });

  /// pen 부제는 한 줄(320×20)이다. 시험 글꼴은 Pretendard 보다 넓어 두 줄이 될 수 있어, 시트 높이는 부제가 20 보다 큰 만큼 더해 본다.
  double subtitleExtra(WidgetTester tester) => tester.getSize(find.text('더 나은 CampusMate 를 만드는 데만 써요 (선택)')).height - 20;

  testWidgets('자리 — 시트 y214 · 높이 566(부제 한 줄 기준), 제목 → 4 → 부제 → 4 → 사유 48×7 → 16 → 다음 52 → 4 → 건너뛰기 48(폭 320)', (tester) async {
    await openSheet(tester);

    final box = tester.getRect(sheet());
    expect(box.height, closeTo(566 + subtitleExtra(tester), 1));
    expect(box.bottom, 780);
    final title = tester.getRect(find.text('떠나시는 이유를 알려 주세요'));
    final subtitle = tester.getRect(find.text('더 나은 CampusMate 를 만드는 데만 써요 (선택)'));
    final first = tester.getRect(rowOf(reasons.first));
    final last = tester.getRect(rowOf(reasons.last));
    final next = tester.getRect(find.byType(AppButton));
    final skip = tester.getRect(find.ancestor(of: find.text('건너뛰기'), matching: find.byType(InkWell)).first);
    expect(title.top - box.top, closeTo(32, 0.01));
    expect(title.left - box.left, 20);
    expect(subtitle.top - title.bottom, closeTo(4, 0.01));
    expect(first.top - subtitle.bottom, closeTo(4, 0.01));
    expect(first.size, const Size(320, 48));
    expect(last.bottom - first.top, 48 * 7);
    expect(next.top - last.bottom, closeTo(16, 0.01));
    expect(next.size, const Size(320, 52));
    expect(skip.top - next.bottom, closeTo(4, 0.01));
    expect(skip.size, const Size(320, 48));
    expect(box.bottom - skip.bottom, closeTo(28, 0.01));
  });

  testWidgets('다음은 pen Button `HE8FZ` — AppButton primary, 사유를 안 골라도 켜져 있다', (tester) async {
    await openSheet(tester);

    final next = tester.widget<AppButton>(find.byType(AppButton));
    expect(next.label, '다음');
    expect(next.variant, AppButtonVariant.primary);
    expect(next.onPressed, isNotNull);
  });

  testWidgets('아무것도 안 고르고 다음 — 건너뜀(reason null)으로 닫힌다', (tester) async {
    await openSheet(tester);

    await tapText(tester, '다음');

    expect(closed, isTrue);
    expect(sent(), {'reason': null, 'other_text': null});
  });

  testWidgets('건너뛰기 — 골라 둔 사유가 있어도 건너뜀으로 닫힌다', (tester) async {
    await openSheet(tester);
    await tapText(tester, '매칭이 잘 안 돼요');

    await tapText(tester, '건너뛰기');

    expect(sent(), {'reason': null, 'other_text': null});
  });

  testWidgets('nblnI — 앱 쓰기가 불편해요를 고르면 그 줄만 켜지고 다음이 그 코드를 돌려준다', (tester) async {
    await openSheet(tester);

    await tapText(tester, '앱 쓰기가 불편해요');

    final selected = tester.widgetList<ReasonRadioRow>(find.byType(ReasonRadioRow)).where((row) => row.isSelected);
    expect(selected.map((row) => row.label), ['앱 쓰기가 불편해요']);
    expect(find.byType(TextField), findsNothing);
    await tapText(tester, '다음');
    expect(sent(), {'reason': 'hard_to_use', 'other_text': null});
  });

  testWidgets('VJ7F7 — 기타를 고르면 사유 아래 16 에 직접 쓰기 칸 320×104 · 시트 686(부제 한 줄 기준)', (tester) async {
    await openSheet(tester);

    await tapText(tester, '기타 (직접 쓰기)');

    final box = tester.getRect(find.byKey(withdrawReasonOtherBoxKey));
    expect(box.size, const Size(320, 104));
    expect(box.top - tester.getRect(rowOf(reasons.last)).bottom, closeTo(16, 0.01));
    expect(tester.getRect(find.byType(AppButton)).top - box.bottom, closeTo(16, 0.01));
    expect(tester.getRect(sheet()).height, closeTo(686 + subtitleExtra(tester), 1));
    expect(tester.getRect(sheet()).bottom, 780);
  });

  testWidgets('직접 쓰기 칸 `Zhq9p` — surfaceSoft · 모서리 8 · outline 1 · 안쪽 12, 안내 14 muted lh1.55 · 글자 수 12 muted lh1.4', (tester) async {
    await openSheet(tester);
    await tapText(tester, '기타 (직접 쓰기)');

    final container = tester.widget<Container>(find.byKey(withdrawReasonOtherBoxKey));
    final fill = container.decoration! as BoxDecoration;
    final line = container.foregroundDecoration! as BoxDecoration;
    expect(fill.color, AppColors.surfaceSoft);
    expect(fill.borderRadius, BorderRadius.circular(8));
    expect(line.border, Border.all(color: AppColors.outline));
    expect(container.padding, const EdgeInsets.all(12));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.hintText, '자유롭게 적어 주세요');
    final hint = field.decoration!.hintStyle!;
    expect((hint.fontSize, hint.fontWeight, hint.height, hint.color), (14, FontWeight.w400, 1.55, AppColors.muted));
    final count = tester.widget<Text>(find.text('0 / 200')).style!;
    expect((count.fontSize, count.height, count.color), (12, 1.4, AppColors.muted));
  });

  testWidgets('기타 글을 쓰면 글자 수가 늘고, 다음이 앞뒤 공백을 걷은 글을 돌려준다', (tester) async {
    await openSheet(tester);
    await tapText(tester, '기타 (직접 쓰기)');

    await tester.enterText(find.byType(TextField), '  졸업했어요 ');
    await tester.pump();

    expect(find.text('8 / 200'), findsOneWidget);
    await tapText(tester, '다음');
    expect(sent(), {'reason': 'other', 'other_text': '졸업했어요'});
  });

  testWidgets('기타 글은 200 코드포인트에서 더 들어가지 않는다', (tester) async {
    await openSheet(tester);
    await tapText(tester, '기타 (직접 쓰기)');

    await tester.enterText(find.byType(TextField), '가' * 205);
    await tester.pump();

    expect(find.text('200 / 200'), findsOneWidget);
  });

  testWidgets('기타에 글을 쓰고 다른 사유로 옮기면 칸이 사라지고 글은 보내지 않는다', (tester) async {
    await openSheet(tester);
    await tapText(tester, '기타 (직접 쓰기)');
    await tester.enterText(find.byType(TextField), '쓰다 만 글');

    await tapText(tester, '하트(결제)가 부담돼요');

    expect(find.byType(TextField), findsNothing);
    await tapText(tester, '다음');
    expect(sent(), {'reason': 'cost', 'other_text': null});
  });

  testWidgets('바깥을 누르면 아무것도 돌려주지 않고 닫힌다(탈퇴를 멈춘다)', (tester) async {
    await openSheet(tester);

    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();

    expect(closed, isTrue);
    expect(result, isNull);
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('글자 배율 $scale — 넘치거나 잘리는 글자 없이 건너뛰기까지 스크롤된다', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openSheet(tester);
      await tapText(tester, '기타 (직접 쓰기)');

      expect(tester.takeException(), isNull);
      final clipped = [
        for (final element in find.descendant(of: sheet(), matching: find.byType(RichText)).evaluate())
          if (element.renderObject case final RenderParagraph p when p.getMaxIntrinsicHeight(p.size.width) > p.size.height + 0.5)
            p.text.toPlainText(),
      ];
      expect(clipped, isEmpty);
      await tapText(tester, '건너뛰기');
      expect(sent(), {'reason': null, 'other_text': null});
    });
  }
}

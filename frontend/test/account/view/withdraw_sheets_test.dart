import 'dart:async';

import 'package:campus_mate/account/model/repository/account_repository.dart';
import 'package:campus_mate/account/model/repository/apple_withdrawal_code.dart';
import 'package:campus_mate/account/view/withdraw_reason_sheet.dart';
import 'package:campus_mate/account/view/withdraw_sheets.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/confirm_popup.dart';
import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/core/auth/account_status_listenable.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/matching/model/repository/card_repository_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../matching/model/repository/fake_card_repository.dart';
import '../model/repository/fake_account_repository.dart';
import '../model/repository/fake_apple_withdrawal_code.dart';

void main() {
  late FakeCardRepository cards;
  late FakeAccountRepository account;
  late ProviderContainer container;

  /// 설정 화면 대신 버튼 하나로 16c 를 연다. 기본은 pen 프레임과 같은 360×780.
  Future<void> openSheets(
    WidgetTester tester, {
    Future<void> Function(BuildContext) open = showWithdrawSheets,
    Size size = const Size(360, 780),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    cards = FakeCardRepository();
    account = FakeAccountRepository();
    container = ProviderContainer(
      overrides: [
        cardRepositoryProvider.overrideWithValue(cards),
        accountRepositoryProvider.overrideWithValue(account),
        appleWithdrawalCodeProvider.overrideWithValue(FakeAppleWithdrawalCode()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(onPressed: () => open(context), child: const Text('열기')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  /// pen 회색 삭제 버튼 `l1XDPi` · `FbrhB`(= 노드 `l44zcf`) — #F2F2F2 · 모서리 8 · 높이 52 가로 꽉 · 글자 #222222 18/700.
  void expectGrayDelete(WidgetTester tester, Finder Function(Finder) within, String label) {
    final button = within(find.widgetWithText(ElevatedButton, label));
    expect(button, findsOneWidget);
    final style = tester.widget<ElevatedButton>(button).style!;
    expect(style.backgroundColor!.resolve({}), const Color(0xFFF2F2F2));
    expect((style.shape!.resolve({}) as RoundedRectangleBorder).borderRadius, BorderRadius.circular(8));
    expect(tester.getSize(button), const Size(328, 52));
    final text = tester.widget<Text>(within(find.text(label)));
    expect(style.foregroundColor!.resolve({}), const Color(0xFF222222)); // 글자색은 버튼의 foregroundColor 가 준다
    expect(text.style!.fontSize, 18);
    expect(text.style!.fontWeight, FontWeight.w700);
  }

  /// pen 취소 `PHIZw` · `fEu75` — 328×48 · 모서리 14 · #FF385C · 흰 글자 16/700.
  Finder cancelBox(Finder Function(Finder) within) => within(find.ancestor(of: find.text('취소'), matching: find.byType(Material)).first);

  void expectBrandCancel(WidgetTester tester, Finder Function(Finder) within) {
    final cancel = cancelBox(within);
    final material = tester.widget<Material>(cancel);
    expect(material.color, const Color(0xFFFF385C));
    expect((material.shape! as RoundedRectangleBorder).borderRadius, BorderRadius.circular(14));
    expect(tester.getSize(cancel), const Size(328, 48));
    final text = tester.widget<Text>(within(find.text('취소')));
    expect(text.style!.color, const Color(0xFFFFFFFF));
    expect(text.style!.fontSize, 16);
    expect(text.style!.fontWeight, FontWeight.w700);
  }

  /// 1차 시트 → 17 탈퇴 사유(pen 28-B, 1.0.9) → 최종 확인. 사유는 안 고르고 「다음」(= 건너뜀).
  Future<void> openFinalSheet(WidgetTester tester) async {
    await openSheets(tester);
    await tester.tap(find.text('영구 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
  }

  Finder inFirst(Finder finder) => find.descendant(of: find.byType(WithdrawFirstSheet), matching: finder);
  Finder inFinal(Finder finder) => find.descendant(of: find.byType(WithdrawFinalPopup), matching: finder);
  ElevatedButton deleteButton(WidgetTester tester) => tester.widget<ElevatedButton>(
        find.ancestor(of: find.text('정말 영구 삭제'), matching: find.byType(ElevatedButton)),
      );

  group('1차 시트(pen t4KbA)', () {
    testWidgets('값표 6-1 글자를 보여준다', (tester) async {
      await openSheets(tester);

      for (final text in [
        '정말 떠나시나요?',
        '탈퇴보다 먼저 매칭을 잠시 쉬어 볼 수 있어요.',
        '매칭만 잠시 멈추기',
        '프로필과 대화는 그대로 유지돼요.',
        '일시중지',
        '탈퇴하면 아래 내용이 삭제돼요',
        '프로필과 인증 정보',
        '신청·매칭 기록',
        '모든 대화 내용',
        '남은 하트도 사라져요',
        '삭제한 내용은 되돌릴 수 없고\n재가입은 2개월 뒤에 가능해요.',
        '영구 삭제',
        '취소',
      ]) {
        expect(inFirst(find.text(text)), findsOneWidget, reason: text);
      }
      // pen 삭제 항목 3줄 — 3D 그림 `PkqpC` · `zxXQG` · `Lua1H`, 인스턴스 `UJN6X` · `u0hZwa` · `uZeTa` 20×20.
      for (final icon in [AppIcon3d.userRound, AppIcon3d.heart, AppIcon3d.chat]) {
        final found = inFirst(find.byWidgetPredicate((w) => w is Icon3d && w.icon == icon));
        expect(found, findsOneWidget, reason: '$icon');
        expect(tester.getSize(found), const Size(20, 20));
      }
    });

    // 사용자 결정 10-15 "탈퇴 시 하트 소멸 유지" — 남은 하트가 사라진다는 걸 삭제 목록 끝 줄로 알린다(환불 약속은 넣지 않는다).
    Finder deletedItemsBox() => find.ancestor(
          of: inFirst(find.text('프로필과 인증 정보')),
          matching: find.byWidgetPredicate(
            (widget) => widget is Container && (widget.decoration as BoxDecoration?)?.color == AppColors.surfaceSoft,
          ),
        );

    testWidgets('삭제 항목은 4줄 — 순서와 문구가 정확하고 줄 높이는 모두 44다', (tester) async {
      await openSheets(tester);

      final labels = [
        for (final text in tester.widgetList<Text>(find.descendant(of: deletedItemsBox(), matching: find.byType(Text))))
          text.data,
      ];
      expect(labels, ['프로필과 인증 정보', '신청·매칭 기록', '모든 대화 내용', '남은 하트도 사라져요']);
      final tops = [for (final label in labels) tester.getRect(inFirst(find.text(label!))).top];
      for (var i = 1; i < tops.length; i++) {
        expect(tops[i] - tops[i - 1], 44, reason: '${labels[i - 1]} → ${labels[i]}');
      }
      expect(tester.getSize(deletedItemsBox()).height, 4 * 44 + 8); // 줄 4 × 44 + 위아래 4(pen J8iid padding [4,14])
    });

    // _DeletedItems 는 그림 목록(_icons)과 글(ARB 4키)을 따로 들고 인덱스로 짝짓는다 — 한쪽만 늘면 줄이 어긋나거나 범위를 벗어난다.
    testWidgets('삭제 항목은 글 한 줄마다 그림이 하나씩이다 — 그림 수와 글 수가 같다', (tester) async {
      await openSheets(tester);

      final texts = find.descendant(of: deletedItemsBox(), matching: find.byType(Text));
      final pictures = find.descendant(of: deletedItemsBox(), matching: find.byType(Image)); // Icon3d 도 안에서 Image 를 그린다
      expect(texts, findsNWidgets(4));
      expect(pictures.evaluate().length, texts.evaluate().length);
      for (var i = 0; i < 4; i++) {
        // 줄마다 그림이 글 왼쪽 같은 높이에 있다.
        expect(tester.getCenter(pictures.at(i)).dy, closeTo(tester.getCenter(texts.at(i)).dy, 0.5), reason: '${i + 1}번째 줄');
        expect(tester.getRect(pictures.at(i)).right, lessThan(tester.getRect(texts.at(i)).left));
      }
    });

    testWidgets('남은 하트 줄 아이콘은 재화 하트 글리프 20×20(DESIGN §8.10)이고 같은 줄에 놓인다', (tester) async {
      await openSheets(tester);

      final glyph = inFirst(find.byWidgetPredicate(
        (w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/images/heart-flat-vector-v3.webp',
      ));
      expect(glyph, findsOneWidget);
      expect(tester.getSize(glyph), const Size(20, 20));
      final label = inFirst(find.text('남은 하트도 사라져요'));
      expect(tester.getCenter(glyph).dy, closeTo(tester.getCenter(label).dy, 0.5));
      expect(tester.getRect(label).left - tester.getRect(glyph).right, 10); // 다른 줄과 같은 아이콘 ↔ 글 간격
    });

    testWidgets('남은 하트 줄은 낭독기에 문구 그대로 한 번만 읽힌다', (tester) async {
      final semantics = tester.ensureSemantics();
      await openSheets(tester);

      expect(find.bySemanticsLabel('남은 하트도 사라져요'), findsOneWidget);
      // 글리프는 장식이다 — 문구에 이미 "하트"가 있어 "하트, 남은 하트도…"로 겹쳐 읽히지 않게 한다.
      expect(find.bySemanticsLabel('하트'), findsNothing);
      semantics.dispose(); // 테스트 끝 검사보다 먼저 닫아야 한다(addTearDown 은 그 뒤에 돈다)
    });

    testWidgets('요소 사이 간격 14(pen t4KbA gap)', (tester) async {
      await openSheets(tester);

      final heading = inFirst(find.text('탈퇴하면 아래 내용이 삭제돼요'));
      final items = find.ancestor(
        of: inFirst(find.text('프로필과 인증 정보')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Container && (widget.decoration as BoxDecoration?)?.color == AppColors.surfaceSoft,
        ),
      );
      expect(tester.getRect(items).top - tester.getRect(heading).bottom, 14);
    });

    testWidgets('슬픈 마스코트 88(pen ycFq3)', (tester) async {
      await openSheets(tester);

      final mascot = inFirst(find.byWidgetPredicate((w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName.contains('mascot')));
      expect((tester.widget<Image>(mascot).image as AssetImage).assetName, 'assets/images/mascot-female-sad.webp');
      expect(tester.widget<Image>(mascot).fit, BoxFit.contain); // pen x3aGgV
      expect(tester.getSize(mascot), const Size(88, 88));
    });

    testWidgets('first sheet pause button pauses matching and closes the sheet', (tester) async {
      await openSheets(tester);

      await tester.tap(find.text('일시중지'));
      await tester.pumpAndSettle();

      expect(cards.pausedValue, isTrue);
      expect(find.byType(WithdrawFirstSheet), findsNothing);
      expect(find.byType(WithdrawFinalPopup), findsNothing);
    });

    testWidgets('일시중지의 눌림 효과는 그 버튼 안에 그려진다(COMMON §4-2)', (tester) async {
      await openSheets(tester);

      final material = find.ancestor(of: find.text('일시중지'), matching: find.byType(Material)).first;
      final ink = find.ancestor(of: find.text('일시중지'), matching: find.byType(InkWell)).first;
      expect(tester.getSize(material), tester.getSize(ink));
      expect(tester.getSize(material).height, 48);
    });

    testWidgets('영구 삭제는 최종 확인 앞에 탈퇴 사유 시트를 연다(pen 28-B: 1차 → 사유 → 최종)', (tester) async {
      await openSheets(tester);
      await tester.tap(find.text('영구 삭제'));
      await tester.pumpAndSettle();

      expect(find.byType(WithdrawFirstSheet), findsNothing);
      expect(find.byType(WithdrawReasonSheet), findsOneWidget);
      expect(find.byType(WithdrawFinalPopup), findsNothing);
      expect(account.withdrawCalls, 0);
    });

    for (final button in ['다음', '건너뛰기']) {
      testWidgets('사유 시트에서 $button 을 누르면 최종 확인 팝업이 뜬다', (tester) async {
        await openSheets(tester);
        await tester.tap(find.text('영구 삭제'));
        await tester.pumpAndSettle();

        await tester.tap(find.text(button));
        await tester.pumpAndSettle();

        expect(find.byType(WithdrawReasonSheet), findsNothing);
        expect(find.byType(WithdrawFinalPopup), findsOneWidget);
        expect(account.withdrawCalls, 0);
      });
    }

    testWidgets('사유 시트를 바깥 탭으로 닫으면 최종 확인 없이 멈춘다', (tester) async {
      await openSheets(tester);
      await tester.tap(find.text('영구 삭제'));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(180, 40));
      await tester.pumpAndSettle();

      expect(find.byType(WithdrawReasonSheet), findsNothing);
      expect(find.byType(WithdrawFinalPopup), findsNothing);
      expect(account.withdrawCalls, 0);
    });

    testWidgets('고른 사유가 최종 확인의 탈퇴 요청에 실린다', (tester) async {
      await openSheets(tester);
      await tester.tap(find.text('영구 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('연인이 생겼어요'));
      await tester.pump();
      await tester.tap(find.text('다음'));
      await tester.pumpAndSettle();

      await tester.tap(inFinal(find.text('정말 영구 삭제')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(account.withdrawReasons.single!.toJson(), {'reason': 'found_partner', 'other_text': null});
    });

    testWidgets('사유를 안 고르고 다음이면 건너뜀(reason null)으로 실린다', (tester) async {
      await openFinalSheet(tester);

      await tester.tap(inFinal(find.text('정말 영구 삭제')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(account.withdrawReasons.single!.toJson(), {'reason': null, 'other_text': null});
    });

    testWidgets('영구 삭제는 회색 AppButton(neutral) · 취소는 #FF385C 이다(pen `l1XDPi` · `PHIZw`)', (tester) async {
      await openSheets(tester);

      final button = tester.widget<AppButton>(inFirst(find.byType(AppButton)));
      expect(button.label, '영구 삭제');
      expect(button.variant, AppButtonVariant.neutral);
      expectGrayDelete(tester, inFirst, '영구 삭제');
      expectBrandCancel(tester, inFirst);
    });

    testWidgets('취소는 아무것도 하지 않고 닫는다', (tester) async {
      await openSheets(tester);

      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();

      expect(find.byType(WithdrawFirstSheet), findsNothing);
      expect(find.byType(WithdrawFinalPopup), findsNothing);
      expect(cards.pausedValue, isNull);
      expect(tester.getSize(find.text('열기')), isNot(Size.zero));
    });
  });

  // 최종 확인 · 정지 중 탈퇴는 공용 확인 팝업 위험 변형이다(대장 전달 2026-11-16) — 빨강 "정말 영구 삭제" · 회색 취소.
  Finder confirmIn(String label) =>
      inFinal(find.byWidgetPredicate((widget) => widget is AppButton && widget.label == label));

  group('최종 확인 팝업', () {
    testWidgets('제목 · 설명(되돌릴 수 없고 · 재가입 2개월 — 사용자 문구) · 빨강 정말 영구 삭제 · 회색 취소', (tester) async {
      await openFinalSheet(tester);

      expect(find.byKey(confirmPopupCardKey), findsOneWidget);
      for (final text in ['정말 삭제할까요?', '삭제한 내용은 되돌릴 수 없고\n재가입은 2개월 뒤에 가능해요.', '정말 영구 삭제', '취소']) {
        expect(inFinal(find.text(text)), findsOneWidget, reason: text);
      }
      expect(tester.widget<AppButton>(confirmIn('정말 영구 삭제')).variant, AppButtonVariant.dangerStrong);
      expect(tester.widget<AppButton>(confirmIn('취소')).variant, AppButtonVariant.tonal);
    });

    testWidgets('정말 영구 삭제 한 번이 곧 탈퇴 — 처리 중엔 빨강 그대로 도는 표시라 다시 눌리지 않는다', (tester) async {
      await openFinalSheet(tester);
      account.holdWithdraw = Completer<void>();

      await tester.tap(find.text('정말 영구 삭제'));
      await tester.pump();

      expect(tester.widget<AppButton>(confirmIn('정말 영구 삭제')).isLoading, isTrue);
      expect(find.descendant(of: confirmIn('정말 영구 삭제'), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      await tester.tap(confirmIn('정말 영구 삭제'), warnIfMissed: false);
      account.holdWithdraw!.complete();
      // 성공하면 앱은 로그아웃 → 라우터가 화면을 바꾼다. 시험에는 라우터가 없어 팝업이 도는 표시인 채 남으므로 settle 대신 시간을 넘긴다.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(account.withdrawCalls, 1);
      // 로그아웃은 main.dart 리스너 한 곳이 한다 — 팝업은 상태만 바꾼다.
      expect(container.read(accountStatusListenableProvider).value, AccountStatus.withdrawn);
    });

    testWidgets('실패하면 팝업 안에 문구를 보여주고 다시 누를 수 있다', (tester) async {
      await openFinalSheet(tester);
      account.withdrawResult = const FailureResult(NetworkFailure());

      await tester.tap(find.text('정말 영구 삭제'));
      await tester.pumpAndSettle();

      expect(inFinal(find.text('네트워크 연결을 확인해 주세요')), findsOneWidget);
      expect(deleteButton(tester).enabled, isTrue);
      expect(container.read(accountStatusListenableProvider).value, AccountStatus.active);
    });

    testWidgets('취소는 탈퇴를 부르지 않고 닫는다', (tester) async {
      await openFinalSheet(tester);

      await tester.tap(inFinal(find.text('취소')));
      await tester.pumpAndSettle();

      expect(find.byType(WithdrawFinalPopup), findsNothing);
      expect(account.withdrawCalls, 0);
    });
  });

  group('정지 중 탈퇴 확인 팝업', () {
    Future<void> openSuspended(WidgetTester tester) => openSheets(tester, open: showSuspendedWithdrawPopup);

    testWidgets('제목 · 설명(무기한 재가입 제한)만 다르고 버튼은 같다(대장 10-03)', (tester) async {
      await openSuspended(tester);

      for (final text in ['정지 중에 탈퇴할까요?', '정지 중에 탈퇴하면 다시 가입할 수 없어요', '정말 영구 삭제', '취소']) {
        expect(inFinal(find.text(text)), findsOneWidget, reason: text);
      }
      expect(find.text('삭제한 내용은 되돌릴 수 없고\n재가입은 2개월 뒤에 가능해요.'), findsNothing);
      expect(tester.widget<AppButton>(confirmIn('정말 영구 삭제')).variant, AppButtonVariant.dangerStrong);
    });

    testWidgets('정지 중 탈퇴는 사유 시트 없이 사유 칸 없이 보낸다(pen 28-B 는 1차 확인 뒤만 그렸다)', (tester) async {
      await openSuspended(tester);
      expect(find.byType(WithdrawReasonSheet), findsNothing);

      await tester.tap(inFinal(find.text('정말 영구 삭제')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(account.withdrawReasons, [null]);
    });

    testWidgets('정말 영구 삭제 한 번이 곧 탈퇴다', (tester) async {
      await openSuspended(tester);

      await tester.tap(inFinal(find.text('정말 영구 삭제')));
      // 성공하면 앱은 로그아웃 → 라우터가 화면을 바꾼다. 시험에는 라우터가 없어 팝업이 도는 표시인 채 남으므로 settle 대신 시간을 넘긴다.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(account.withdrawCalls, 1);
      expect(container.read(accountStatusListenableProvider).value, AccountStatus.withdrawn);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('배율 $scale 에서 넘치거나 잘리는 글자가 없다', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openSuspended(tester);

        expect(tester.takeException(), isNull);
        expect(
          [
            for (final element in find.byType(RichText).evaluate())
              if (element.renderObject case final RenderParagraph p
                  when p.getMaxIntrinsicHeight(p.size.width) > p.size.height + 0.5)
                p.text.toPlainText(),
          ],
          isEmpty,
        );
      });
    }
  });

  // DESIGN §11.2 — 시스템 글꼴 확대. 넘침(Flex 오류)과 잘림(고정 상자, 오류 없음)을 따로 본다.
  group('글자 확대', () {
    List<String> clippedTexts() => [
          for (final element in find.byType(RichText).evaluate())
            if (element.renderObject case final RenderParagraph p
                when p.getMaxIntrinsicHeight(p.size.width) > p.size.height + 0.5)
              p.text.toPlainText(),
        ];

    for (final scale in [1.3, 1.5, 2.0]) {
      testWidgets('배율 $scale 에서 두 시트 모두 넘치거나 잘리는 글자가 없다', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openSheets(tester);

        expect(tester.takeException(), isNull);
        expect(clippedTexts(), isEmpty);

        await tester.ensureVisible(find.text('영구 삭제'));
        await tester.tap(find.text('영구 삭제'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(clippedTexts(), isEmpty);
      });
    }

    // 4번째 줄(남은 하트)로 시트가 44 길어졌다 — 높이 600 화면에서도 넘치지 않고 스크롤로 끝까지 닿는지 본다.
    for (final scale in [1.0, 2.0]) {
      testWidgets('높이 600 화면 · 배율 $scale 에서 1차 시트가 넘치지 않고 남은 하트 줄과 버튼까지 스크롤된다', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openSheets(tester, size: const Size(360, 600));

        expect(tester.takeException(), isNull);
        expect(clippedTexts(), isEmpty);
        final hearts = find.descendant(of: find.byType(WithdrawFirstSheet), matching: find.text('남은 하트도 사라져요'));
        await tester.ensureVisible(hearts);
        await tester.pumpAndSettle();
        expect(tester.getRect(hearts).bottom, lessThanOrEqualTo(600));

        final delete = find.descendant(of: find.byType(WithdrawFirstSheet), matching: find.text('영구 삭제'));
        await tester.ensureVisible(delete);
        await tester.pumpAndSettle();
        expect(tester.getRect(delete).bottom, lessThanOrEqualTo(600));
        await tester.tap(delete);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // 1.0.9: 영구 삭제 다음은 17 탈퇴 사유 시트다(최종 확인은 그 뒤).
        expect(find.byType(WithdrawReasonSheet), findsOneWidget);
      });
    }
  });
}

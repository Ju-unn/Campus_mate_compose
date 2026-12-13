import 'package:campus_mate/chat/model/repository/chat_repository_provider.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/common/widgets/app_toast.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/l10n/app_localizations_ko.dart';
import 'package:campus_mate/safety/model/repository/safety_repository_provider.dart';
import 'package:campus_mate/safety/view/safety_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../chat/model/repository/fake_chat_repository.dart';
import '../model/repository/fake_safety_repository.dart';

const double _baselineBottom = 770; // 360×780 에서 잰 값(토스트 288×40, x 36 ~ 324)

/// 신고 · 차단 흐름 자체는 채팅방(chat_room_safety_test)과 14c(partner_profile_screen_test)가 확인한다.
void main() {
  testWidgets('완료 토스트는 공용 AppToast 로 pen yEDB9 크기(288×60, 글자 232×40)다', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSafetyToast(ScaffoldMessenger.of(context), AppLocalizationsKo().safetyReported),
            child: const Text('띄우기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('띄우기'));
    await tester.pumpAndSettle();

    final toast = find.byType(AppToast);
    expect(toast, findsOneWidget);
    expect(tester.getSize(toast), const Size(288, 60));
    expect(tester.getSize(find.text(AppLocalizationsKo().safetyReported)), const Size(232, 40));
    expect(find.descendant(of: toast, matching: find.byIcon(AppIcons.circleCheck)), findsOneWidget);
  });

  // 기본 호출(bottomInset 없음)은 기존 위치 그대로다 — 360×780 에서 토스트 바닥이 BASELINE 에 닿는다(값은 이 변경 전 코드에서 잰 것).
  testWidgets('bottomInset 을 안 주면 토스트 위치는 그대로이고, 주면 그만큼만 올라간다', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var inset = 0.0;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => inset == 0
                ? showSafetyToast(ScaffoldMessenger.of(context), '기본')
                : showSafetyToast(ScaffoldMessenger.of(context), '올림', bottomInset: inset),
            child: const Text('띄우기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('띄우기'));
    await tester.pumpAndSettle();
    final base = tester.getRect(find.byType(AppToast));
    expect(base.bottom, _baselineBottom);
    expect(base.size, const Size(288, 40));

    ScaffoldMessenger.of(tester.element(find.text('띄우기'))).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    inset = 80;
    await tester.tap(find.text('띄우기'));
    await tester.pumpAndSettle();
    final raised = tester.getRect(find.byType(AppToast));
    expect(raised.size, base.size);
    expect(raised.left, base.left);
    expect(base.bottom - raised.bottom, 80);
  });

  testWidgets('아이콘을 넘기면 그 아이콘으로 띄운다(실패 · 404 안내)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSafetyToast(ScaffoldMessenger.of(context), '프로필을 찾을 수 없어요', icon: AppIcons.circleAlert),
            child: const Text('띄우기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('띄우기'));
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byType(AppToast), matching: find.byIcon(AppIcons.circleAlert)), findsOneWidget);
    expect(find.byIcon(AppIcons.circleCheck), findsNothing);
  });

  testWidgets('textAlign 을 넘기면 AppToast 로 그대로 가고, 안 넘기면 null 이다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              TextButton(
                onPressed: () => showSafetyToast(ScaffoldMessenger.of(context), '가운데', textAlign: TextAlign.center),
                child: const Text('가운데로'),
              ),
              TextButton(onPressed: () => showSafetyToast(ScaffoldMessenger.of(context), '기본'), child: const Text('기본으로')),
            ],
          ),
        ),
      ),
    ));
    await tester.tap(find.text('가운데로'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppToast>(find.byType(AppToast)).textAlign, TextAlign.center);

    ScaffoldMessenger.of(tester.element(find.text('기본으로'))).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.text('기본으로'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppToast>(find.byType(AppToast)).textAlign, isNull);
  });

  testWidgets('아이콘을 null 로 주면 글자만 뜬다(문의 보냄 토스트 pen WxKM6)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSafetyToast(ScaffoldMessenger.of(context), '문의를 보냈어요', icon: null),
            child: const Text('띄우기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('띄우기'));
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byType(AppToast), matching: find.text('문의를 보냈어요')), findsOneWidget);
    expect(find.descendant(of: find.byType(AppToast), matching: find.byType(Icon)), findsNothing);
  });

  testWidgets('shrinkToText 를 켜면 글자에 맞춘 알약이 가운데에 뜨고 288 보다 좁다(문의 보냄 pen WxKM6), 기본 토스트는 288 그대로다', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              TextButton(
                onPressed: () => showSafetyToast(ScaffoldMessenger.of(context), '문의를 보냈어요', icon: null, shrinkToText: true),
                child: const Text('줄임'),
              ),
              TextButton(
                onPressed: () => showSafetyToast(ScaffoldMessenger.of(context), '문의를 보냈어요'),
                child: const Text('기본'),
              ),
            ],
          ),
        ),
      ),
    ));

    await tester.tap(find.text('줄임'));
    await tester.pumpAndSettle();
    final shrunk = find.byType(AppToast);
    expect(tester.getSize(shrunk).width, lessThan(288));
    expect(tester.getCenter(shrunk).dx, 180);
    ScaffoldMessenger.of(tester.element(find.text('줄임'))).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.tap(find.text('기본'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AppToast)).width, 288);
  });

  // blockThenLeave 는 글자가 아니라 Failure 를 돌려준다 — 보여 주는 자리는 화면마다 다르고 글자는 그 화면이 context.errorText 로 만든다.
  group('blockThenLeave', () {
    Object? returned;

    /// "열기" → 14e 확인 시트 → [tapLabel] 을 누른 뒤까지 간다.
    Future<void> openAndTap(WidgetTester tester, FakeSafetyRepository safety, String tapLabel) async {
      returned = 'not-returned';
      await tester.pumpWidget(ProviderScope(
        overrides: [
          safetyRepositoryProvider.overrideWithValue(safety),
          chatRepositoryProvider.overrideWithValue(FakeChatRepository()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () async => returned = await blockThenLeave(context, ref, profileId: 'p2', nickname: '토끼'),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tapLabel));
      await tester.pumpAndSettle();
    }

    testWidgets('차단 요청이 실패하면 글자가 아니라 그 Failure 를 돌려준다', (tester) async {
      await openAndTap(tester, FakeSafetyRepository()..blockResult = const FailureResult(NetworkFailure()), '차단');

      expect(returned, isA<NetworkFailure>());
    });

    testWidgets('차단에 성공하면 null 이다', (tester) async {
      final safety = FakeSafetyRepository();
      await openAndTap(tester, safety, '차단');

      expect(safety.blocked, ['p2']);
      expect(returned, isNull);
    });

    testWidgets('확인 시트에서 취소하면 차단하지 않고 null 이다', (tester) async {
      final safety = FakeSafetyRepository();
      await openAndTap(tester, safety, '취소');

      expect(safety.blocked, isEmpty);
      expect(returned, isNull);
    });
  });
}

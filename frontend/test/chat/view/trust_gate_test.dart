import 'package:campus_mate/chat/model/repository/chat_repository_provider.dart';
import 'package:campus_mate/chat/model/data/chat_room.dart';
import 'package:campus_mate/chat/view/chat_room_screen.dart';
import 'package:campus_mate/chat/view/trust_banner.dart';
import 'package:campus_mate/chat/view/trust_gate_sheet.dart';
import 'package:campus_mate/chat/viewmodel/chat_room_view_model.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/confirm_popup.dart';
import 'package:campus_mate/core/router/app_routes.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/l10n/app_localizations_ko.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../billing/store/view/pretendard.dart';
import '../model/repository/fake_chat_repository.dart';

void main() {
  late FakeChatRepository repository;
  late FakeMessageStream stream;

  setUp(() {
    repository = FakeChatRepository();
    stream = FakeMessageStream();
  });

  Future<void> pump(WidgetTester tester, {DateTime Function()? now}) async {
    final container = ProviderContainer(
      overrides: [
        chatRepositoryProvider.overrideWithValue(repository),
        messageStreamProvider.overrideWithValue(stream),
        if (now != null) chatRoomNowProvider.overrideWithValue(now),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: ChatRoomScreen(matchId: 'm1')),
      ),
    );
    await tester.pumpAndSettle();
  }

  DateTime hoursAgo(int hours) => DateTime.now().subtract(Duration(hours: hours));

  testWidgets('24시간 전에는 시트가 아니라 미리 수락 배너가 뜬다', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(1)));

    await pump(tester);

    expect(find.byType(TrustGateSheet), findsNothing);
    expect(find.text('카카오톡 아이디를 먼저 공유해도 돼요'), findsOneWidget);
    expect(find.text('공유하고 더 알아보기'), findsOneWidget);
  });

  // 기한 길이는 서버 값(deadline_at − created_at)에서 만든다(대장 판단 11-24) — 서버가 48 이든 72 든 글자가 맞다.
  for (final hours in [48, 72]) {
    testWidgets('기한 $hours시간 방 — 미리 수락 배너 설명이 $hours시간', (tester) async {
      repository.room = Success(roomFixture(createdAt: hoursAgo(1), gateDeadline: Duration(hours: hours)));

      await pump(tester);

      expect(find.text('24시간 뒤에 물어봐요. 매칭 후 $hours시간 안에 둘 다 수락하지 않으면 대화가 종료돼요'), findsOneWidget);
    });

    testWidgets('기한 $hours시간 방 — 시트 설명이 $hours시간', (tester) async {
      repository.room = Success(roomFixture(createdAt: hoursAgo(25), gateDeadline: Duration(hours: hours)));

      await pump(tester);

      expect(
        find.text('둘 다 수락하면 카카오톡 아이디와 실제 사진이 서로 공개돼요. 매칭 후 $hours시간 안에 둘 다 수락하지 않으면 이 대화는 종료돼요.'),
        findsOneWidget,
      );
    });
  }

  // 새 규칙(사용자 확정 11-24): 자유 대화 48시간 → 48시간째 시트(서버 prompt_at) → 72시간 마감.
  group('시트 시각 48 · 마감 72 인 방', () {
    ChatRoom newRuleRoom(DateTime createdAt) =>
        roomFixture(createdAt: createdAt, promptAfter: const Duration(hours: 48), gateDeadline: const Duration(hours: 72));

    testWidgets('30시간째에는 시트가 아니라 미리 수락 배너 — "48시간 뒤에 물어봐요 … 72시간"', (tester) async {
      repository.room = Success(newRuleRoom(hoursAgo(30)));

      await pump(tester);

      expect(find.byType(TrustGateSheet), findsNothing);
      expect(find.text('48시간 뒤에 물어봐요. 매칭 후 72시간 안에 둘 다 수락하지 않으면 대화가 종료돼요'), findsOneWidget);
    });

    testWidgets('48시간이 지나면 시트가 뜬다', (tester) async {
      repository.room = Success(newRuleRoom(hoursAgo(49)));

      await pump(tester);

      expect(find.byType(TrustGateSheet), findsOneWidget);
    });

    testWidgets('방에 머무는 중 48시간 경계를 넘으면 그 자리에서 시트가 뜬다', (tester) async {
      var now = DateTime(2026, 9, 22, 12);
      repository.room = Success(newRuleRoom(now.subtract(const Duration(hours: 48)).add(const Duration(minutes: 1))));
      await pump(tester, now: () => now);

      expect(find.byType(TrustGateSheet), findsNothing);

      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();

      expect(find.byType(TrustGateSheet), findsOneWidget);
    });
  });

  testWidgets('prompt_at 이 없는 옛 서버 방은 24시간째에 시트가 뜬다', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(24), gateDeadline: const Duration(hours: 72)));

    await pump(tester);

    expect(find.byType(TrustGateSheet), findsOneWidget);
  });

  testWidgets('배너 수락은 확인 다이얼로그를 거쳐야 서버로 간다', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(1)));
    await pump(tester);

    await tester.tap(find.text('공유하고 더 알아보기'));
    await tester.pumpAndSettle();

    expect(find.text('카카오톡 아이디·실사진을\n더 알아볼까요?'), findsOneWidget);
    expect(find.text('누르면 채팅창에 공유했다는 문구가 상대에게 전송됩니다.'), findsOneWidget);
    expect(repository.trustCount, 0);

    repository.room = Success(roomFixture(createdAt: hoursAgo(1), myResponse: 'accept'));
    await tester.tap(find.descendant(of: find.byKey(confirmPopupCardKey), matching: find.text('공유하고 더 알아보기')));
    await tester.pumpAndSettle();

    expect(repository.trustCount, 1);
    expect(find.text('수락했어요. 상대의 응답을 기다리고 있어요'), findsOneWidget);
  });

  testWidgets('24시간이 지나고 미수락이면 시트가 뜬다', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(25)));

    await pump(tester);

    expect(find.byType(TrustGateSheet), findsOneWidget);
    expect(find.text('카카오톡 아이디를 공유할까요?'), findsOneWidget);
    // pen 라벨은 "거절하기" 였다 — 거절이 곧 나가기가 되면서 라벨이 그 사실을 말해야 한다(결정 11).
    expect(find.text('거절하고 나가기'), findsOneWidget);
  });

  testWidgets('시트는 공유할 내 아이디를 보여주고 수락은 다이얼로그 없이 바로 간다', (tester) async {
    // pen `p0XJA6` 에는 확인 다이얼로그가 없다 — 아이디까지 보여 준 시트가 곧 확인이다.
    // 배너(14g)는 그대로 한 번 더 묻는다(위 테스트).
    repository.room = Success(roomFixture(createdAt: hoursAgo(25), myKakaoId: 'fox_rain_me'));
    await pump(tester);

    expect(find.text('공유할 카카오톡 아이디'), findsOneWidget);
    expect(find.text('fox_rain_me'), findsOneWidget);

    await tester.tap(find.text('공유하고 더 알아보기'));
    await tester.pumpAndSettle();

    expect(find.text('카카오톡 아이디·실사진을\n더 알아볼까요?'), findsNothing);
    expect(repository.trustCount, 1);
  });

  testWidgets('내 아이디를 못 받았으면 빈 칸 대신 자리를 보여준다', (tester) async {
    // 서버 배포 전(응답에 my_kakao_id 가 없음)에도 시트가 무너지지 않아야 한다.
    repository.room = Success(roomFixture(createdAt: hoursAgo(25)));
    await pump(tester);

    expect(find.text('공유할 카카오톡 아이디'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('시트를 닫으면 종료 예정 배너로 바뀐다', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(25)));
    await pump(tester);

    Navigator.of(tester.element(find.byType(TrustGateSheet))).pop();
    await tester.pumpAndSettle();

    expect(find.byType(TrustGateSheet), findsNothing);
    expect(find.textContaining('이 대화는'), findsOneWidget);
    expect(find.text('응답 기한이 지나면 대화 목록에서 사라져요'), findsOneWidget);
  });

  // 대장 전달 2026-11-16: 설명 아래 "수락은 취소할 수 없어요"(14/700 ink), 버튼 셋(사이 8) — 수락 · 조금 더 대화 · 거절하고 나가기.
  // 사용자 pen 확정 12-18: 글자는 "공유는 취소할 수 없어요" · 수락 버튼은 "공유하고 더 알아보기".
  testWidgets('시트 설명 아래 "공유는 취소할 수 없어요" 한 줄 · 버튼 셋은 사이 8', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(25)));
    await pump(tester);

    final notice = tester.widget<Text>(find.text('공유는 취소할 수 없어요'));
    expect((notice.style!.fontSize, notice.style!.fontWeight, notice.style!.color), (14, FontWeight.w700, AppColors.ink));
    expect(
      tester.getTopLeft(find.text('공유는 취소할 수 없어요')).dy,
      greaterThan(tester.getBottomLeft(find.text(AppLocalizationsKo().chatGateBody(hours: 48))).dy),
    );
    final accept = tester.getRect(find.widgetWithText(AppButton, '공유하고 더 알아보기'));
    final later = tester.getRect(find.widgetWithText(AppButton, '조금 더 대화해 볼게요'));
    final decline = tester.getRect(find.widgetWithText(AppButton, '거절하고 나가기'));
    expect(later.top - accept.bottom, 8);
    expect(decline.top - later.bottom, 8);
    expect(tester.widget<AppButton>(find.widgetWithText(AppButton, '조금 더 대화해 볼게요')).variant, AppButtonVariant.tonal);
  });

  testWidgets('"조금 더 대화해 볼게요" 는 시트만 닫고(스와이프와 같은 길) 종료 예정 배너로 바뀐다 — 나가기 · 수락은 부르지 않는다', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(25)));
    await pump(tester);

    await tester.tap(find.text('조금 더 대화해 볼게요'));
    await tester.pumpAndSettle();

    expect(find.byType(TrustGateSheet), findsNothing);
    expect(find.text('응답 기한이 지나면 대화 목록에서 사라져요'), findsOneWidget);
    expect(find.byKey(confirmPopupCardKey), findsNothing);
    expect(repository.leaveCount, 0);
    expect(repository.trustCount, 0);
  });

  testWidgets('배너 수락 확인은 공용 확인 팝업 일반 변형이고 한 줄 메모는 없다(대장 전달 2026-11-16)', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(1)));
    await pump(tester);

    await tester.tap(find.text('공유하고 더 알아보기'));
    await tester.pumpAndSettle();

    expect(find.byKey(confirmPopupCardKey), findsOneWidget);
    final confirm = find.descendant(of: find.byKey(confirmPopupCardKey), matching: find.widgetWithText(AppButton, '공유하고 더 알아보기'));
    expect(tester.widget<AppButton>(confirm).variant, AppButtonVariant.primary);
    expect(find.descendant(of: find.byKey(confirmPopupCardKey), matching: find.text('공유는 취소할 수 없어요')), findsNothing);
  });

  testWidgets('나가기 확인은 공용 확인 팝업 위험 변형이고 설명은 줄인 한 문장이다(사용자 2026-11-16)', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(25)));
    await pump(tester);

    await tester.tap(find.text('거절하고 나가기'));
    await tester.pumpAndSettle();

    expect(find.byKey(confirmPopupCardKey), findsOneWidget);
    expect(find.text('나가면 이 대화를 다시 볼 수 없어요.'), findsOneWidget);
    final confirm = find.descendant(of: find.byKey(confirmPopupCardKey), matching: find.widgetWithText(AppButton, '나가기'));
    expect(tester.widget<AppButton>(confirm).variant, AppButtonVariant.dangerStrong);
  });

  testWidgets('거절하고 나가기는 나가기 다이얼로그를 거쳐 /leave 만 부른다', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(25)));
    await pump(tester);

    await tester.tap(find.text('거절하고 나가기'));
    await tester.pumpAndSettle();

    // 앱바 메뉴의 나가기와 같은 다이얼로그다 — 게이트 전용 거절 문구를 따로 만들지 않는다.
    expect(find.text('채팅방을 나갈까요?'), findsOneWidget);

    await tester.tap(find.text('나가기'));
    await tester.pumpAndSettle();

    expect(repository.leaveCount, 1);
    // 거절 전용 호출은 존재하지 않는다(결정 11).
    expect(repository.trustCount, 0);
  });

  testWidgets('상대가 나간 방에서는 배너도 시트도 안 뜬다', (tester) async {
    repository.room = Success(roomFixture(createdAt: hoursAgo(25), partnerLeft: true));

    await pump(tester);

    expect(find.byType(TrustGateSheet), findsNothing);
    expect(find.byType(TrustBanner), findsNothing);
  });

  testWidgets('방에 머무는 중 24시간 경계를 넘으면 그 자리에서 시트가 뜬다(백로그 22)', (tester) async {
    // 실제 시계에 기대지 않는다 — 화면 시계를 갈아끼우고 Timer 는 가짜 시간으로 넘긴다.
    var now = DateTime(2026, 9, 22, 12);
    final created = now.subtract(trustGateReminderAfter).add(const Duration(minutes: 1));
    repository.room = Success(roomFixture(createdAt: created));
    await pump(tester, now: () => now);

    expect(find.byType(TrustGateSheet), findsNothing);
    expect(find.text('카카오톡 아이디를 먼저 공유해도 돼요'), findsOneWidget);

    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();

    expect(find.byType(TrustGateSheet), findsOneWidget);
    // 미리 수락 배너도 같이 내려간다 — 시트가 뜨는 단계에는 배너가 없다.
    expect(find.text('카카오톡 아이디를 먼저 공유해도 돼요'), findsNothing);
  });

  testWidgets('통과한 방에는 배너가 없다', (tester) async {
    repository.room = Success(roomFixture(passed: true, kakaoId: 'fox_rain'));

    await pump(tester);

    expect(find.byType(TrustBanner), findsNothing);
    expect(find.text('신뢰 확인 완료'), findsOneWidget);
  });

  group('저장된 아이디 "변경"(pen p0XJA6 dB7yu · Ek58H → 16e-1)', () {
    Future<void> pumpSheet(WidgetTester tester, {VoidCallback? onChangeKakaoId}) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TrustGateSheet(
            gateHours: 48,
            deadlineAt: DateTime.now().add(const Duration(hours: 20)),
            myKakaoId: 'fox_rain_me',
            onAccept: () {},
            onLeave: () {},
            onChangeKakaoId: onChangeKakaoId,
          ),
        ),
      ));
    }

    testWidgets('14f 변경 calls onChangeKakaoId', (tester) async {
      var changes = 0;
      await pumpSheet(tester, onChangeKakaoId: () => changes++);

      await tester.tap(find.text('변경'));
      await tester.pump();

      expect(changes, 1);
    });

    testWidgets('변경은 아이디 칸 오른쪽, 누르는 높이 48, 글자 14/600 primary-text', (tester) async {
      await pumpSheet(tester, onChangeKakaoId: () {});

      final button = find.ancestor(of: find.text('변경'), matching: find.byType(TextButton));
      expect(tester.getSize(button).height, 48);
      expect(tester.getCenter(button).dy, tester.getCenter(find.text('fox_rain_me')).dy);
      // 아이디 글자는 Expanded 라 오른쪽 끝이 곧 "변경"의 왼쪽 끝이다. 시트 좌우 16 안쪽, 칸 오른쪽 여백 4(pen d5T8Iu).
      expect(tester.getRect(button).left, greaterThanOrEqualTo(tester.getRect(find.text('fox_rain_me')).right));
      expect(tester.getRect(button).right, 800 - 16 - 4);
      // 칸 높이 56(pen d5T8Iu) — 배율 1.0 에서는 최소 높이가 곧 높이다.
      final box = find.ancestor(of: find.text('fox_rain_me'), matching: find.byType(Container)).first;
      expect(tester.getSize(box).height, 56);
      final style = tester.widget<Text>(find.text('변경')).style!;
      expect((style.fontSize, style.fontWeight, style.color), (14, FontWeight.w600, AppColors.primaryText));
    });

    testWidgets('갈 곳을 받지 않으면 변경을 그리지 않는다', (tester) async {
      await pumpSheet(tester);

      expect(find.text('변경'), findsNothing);
    });

    // DESIGN §11.2 — "변경" 만큼 좁아진 칸에서 긴 아이디가 두 줄이 된다. 칸 높이를 56 에 묶으면 아래 줄이 표시 없이 잘린다.
    for (final scale in [1.3, 1.5]) {
      testWidgets('글자 배율 $scale 에서 "변경" 옆 긴 아이디가 잘리지 않는다', (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: TrustGateSheet(
              gateHours: 48,
              deadlineAt: DateTime.now().add(const Duration(hours: 20)),
              myKakaoId: 'campus_fox_rain_2026',
              onAccept: () {},
              onLeave: () {},
              onChangeKakaoId: () {},
            ),
          ),
        ));

        final id = tester.renderObject<RenderParagraph>(find.text('campus_fox_rain_2026'));
        expect(id.getMaxIntrinsicHeight(id.size.width), lessThanOrEqualTo(id.size.height + 0.5));
      });
    }

    Future<void> pumpRoomInRouter(WidgetTester tester) async {
      final container = ProviderContainer(
        overrides: [
          chatRepositoryProvider.overrideWithValue(repository),
          messageStreamProvider.overrideWithValue(stream),
        ],
      );
      addTearDown(container.dispose);
      final router = GoRouter(
        initialLocation: '${AppRoutes.chatRoom}/m1',
        routes: [
          GoRoute(
            path: '${AppRoutes.chatRoom}/:matchId',
            builder: (context, state) => ChatRoomScreen(matchId: state.pathParameters['matchId']!),
          ),
          // 16e-1 자리. 저장 · 뒤로를 흉내 낸다.
          GoRoute(
            path: AppRoutes.kakaoIdSettings,
            builder: (context, state) => Scaffold(
              body: Column(children: [
                TextButton(onPressed: () => context.pop(true), child: const Text('저장한 척')),
                TextButton(onPressed: () => context.pop(), child: const Text('뒤로')),
              ]),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: MaterialApp.router(localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, routerConfig: router)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('chat room reloads after returning from 16e-1', (tester) async {
      repository.room = Success(roomFixture(createdAt: hoursAgo(25), myKakaoId: 'old_id'));
      await pumpRoomInRouter(tester);
      expect(find.text('old_id'), findsOneWidget);
      final fetchesBefore = repository.roomFetchCount;
      repository.room = Success(roomFixture(createdAt: hoursAgo(25), myKakaoId: 'new_id'));

      await tester.tap(find.text('변경'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장한 척'));
      await tester.pumpAndSettle();

      expect(repository.roomFetchCount, greaterThan(fetchesBefore));
      // 시트는 그대로 떠 있고 새로 읽은 아이디를 보여 준다 — 돌아와서 바로 수락할 수 있다.
      expect(find.byType(TrustGateSheet), findsOneWidget);
      expect(find.text('new_id'), findsOneWidget);
      expect(find.text('old_id'), findsNothing);
    });

    testWidgets('저장하지 않고 돌아오면 방을 다시 읽지 않는다', (tester) async {
      repository.room = Success(roomFixture(createdAt: hoursAgo(25), myKakaoId: 'old_id'));
      await pumpRoomInRouter(tester);
      final fetchesBefore = repository.roomFetchCount;

      await tester.tap(find.text('변경'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('뒤로'));
      await tester.pumpAndSettle();

      expect(repository.roomFetchCount, fetchesBefore);
      expect(find.text('old_id'), findsOneWidget);
    });
  });

  // 실제 글꼴 Pretendard 로 "공유하고 더 알아보기" 16/700 은 1.0배에서 약 130 이라 반쪽(136)에 들어간다 — 폭으로는 나란히가 된다.
  // 신뢰 수락 확인만 늘 쌓는다(사용자 결정 12-18 「추천대로」). 글꼴은 한 번 불러오면 뒤 시험에도 남아 파일 맨 끝 묶음에 둔다.
  group('실제 글꼴(Pretendard) 1.0배', () {
    setUpAll(loadPretendard);

    testWidgets('배너 수락 확인 팝업은 라벨이 반쪽에 들어가도 확인 위 · 취소 아래로 쌓인다', (tester) async {
      repository.room = Success(roomFixture(createdAt: hoursAgo(1)));
      await pump(tester);

      await tester.tap(find.text('공유하고 더 알아보기'));
      await tester.pumpAndSettle();

      final card = find.byKey(confirmPopupCardKey);
      final confirm = tester.getRect(find.descendant(of: card, matching: find.widgetWithText(AppButton, '공유하고 더 알아보기')));
      final cancel = tester.getRect(find.descendant(of: card, matching: find.widgetWithText(AppButton, '취소')));
      expect(cancel.top - confirm.bottom, 8);
      expect(confirm.width, cancel.width);
    });
  });
}

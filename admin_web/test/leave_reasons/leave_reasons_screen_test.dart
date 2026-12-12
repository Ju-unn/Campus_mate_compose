import 'dart:async';

import 'package:campus_mate_admin/auth/admin_auth.dart';
import 'package:campus_mate_admin/theme/admin_colors.dart';
import 'package:campus_mate_admin/widgets/admin_button.dart';
import 'package:campus_mate_admin/widgets/admin_chip.dart';
import 'package:campus_mate_admin/widgets/stat_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes.dart';
import '../helpers/leave_reason_fakes.dart';

/// A12 탈퇴 사유(pen 28-E U3iOiI · 1440 폭, 내용이 길어 세로로 스크롤). 값은 scratchpad pen28/values.md 「28-E」.
/// 내용 32 안쪽 · 세로 24: 기간 칩 줄 → 요약 카드 2장 → 「사유별 집계 · 많은 순」 → 표(8줄) → 반올림 안내 → 「「기타」 직접 쓴 글」 → 표 → 맨 아래 안내.
void main() {
  const aal2 = MfaState(aal2: true, factorId: 'f');

  setUpAll(() async {
    final loader = FontLoader('Pretendard');
    for (final weight in ['Regular', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/Pretendard-$weight.otf'));
    }
    await loader.load();
  });

  Future<FakeLeaveReasonServer> open(WidgetTester tester, {FakeLeaveReasonServer? server, bool settle = true}) async {
    final fake = server ?? FakeLeaveReasonServer();
    await pumpAdminApp(tester, auth: FakeAdminAuth(mfa: aal2), api: fake.api(), initialPath: '/leave-reasons', settle: settle);
    return fake;
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder chip(String label) => find.widgetWithText(AdminChip, label);
  TextStyle styleOf(WidgetTester tester, Finder text) => tester.widget<Text>(text).style!;
  Finder inTable(String table, String text) => find.descendant(of: key(table), matching: find.text(text));

  group('pen 배치(28-E)', () {
    testWidgets('메뉴 "탈퇴 사유"(사용자 아래) 선택 · TopBar 제목 "탈퇴 사유"', (tester) async {
      await open(tester);

      expect(find.text('탈퇴 사유'), findsNWidgets(2));
      expect(tester.getTopLeft(key('nav-leaveReasons')).dy, greaterThan(tester.getTopLeft(key('nav-users')).dy));
      expect(tester.getTopLeft(key('nav-leaveReasons')).dy, lessThan(tester.getTopLeft(key('nav-billing')).dy));
    });

    testWidgets('기간 칩(IJ7MA) y96: 최근 30일(켜짐) · 최근 90일 · 전체, 사이 8', (tester) async {
      await open(tester);

      final rects = [for (final l in ['최근 30일', '최근 90일', '전체']) tester.getRect(chip(l))];
      expect(rects.first.topLeft, const Offset(272, 96));
      expect(rects.first.height, 36);
      expect(rects[1].left - rects[0].right, 8);
      expect(rects[2].left - rects[1].right, 8);
      expect(tester.widget<AdminChip>(chip('최근 30일')).selected, isTrue);
      expect(tester.widget<AdminChip>(chip('전체')).selected, isFalse);
    });

    testWidgets('요약 카드 2장(JFcGI) y156 · 280×146 · 사이 16: 탈퇴 수 23명 · 직전 30일 19명 / 사유를 고른 비율 96% · 22명이 고름 · 1명 건너뜀', (tester) async {
      await open(tester);

      final cards = find.byType(StatCard);
      expect(tester.getRect(cards.at(0)), const Rect.fromLTWH(272, 156, 280, 146));
      expect(tester.getRect(cards.at(1)), const Rect.fromLTWH(568, 156, 280, 146));
      for (final text in ['탈퇴 수 (최근 30일)', '23명', '사유를 고른 비율', '96%']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      for (final text in ['직전 30일 19명', '22명이 고름 · 1명 건너뜀']) {
        final line = find.text(text);
        expect((styleOf(tester, line).fontSize, styleOf(tester, line).fontWeight, styleOf(tester, line).color), (14, FontWeight.w600, AdminColors.muted), reason: text);
      }
    });

    testWidgets('「사유별 집계 · 많은 순」 y326 16/700 → 24 → 표(oAAf8) (272,372) 1136×460, 열 사유 300 · 수 100 · 비율 100 · 비중 남는 폭', (tester) async {
      await open(tester);

      final title = find.text('사유별 집계 · 많은 순');
      expect(tester.getTopLeft(title), const Offset(272, 326));
      expect((styleOf(tester, title).fontSize, styleOf(tester, title).fontWeight, styleOf(tester, title).color), (16, FontWeight.w700, AdminColors.ink));
      expect(tester.getRect(key('leave-table')), const Rect.fromLTWH(272, 372, 1136, 44 + 52 * 8));
      for (final (head, x) in [('사유', 288.0), ('수', 588.0), ('비율', 688.0), ('비중', 788.0)]) {
        expect(tester.getRect(inTable('leave-table', head)).left, x, reason: head);
      }
    });

    testWidgets('집계 줄: 많은 순(같으면 앱 순서 · 건너뜀 마지막) — "6명" · "26%", 칸 14 web-ink', (tester) async {
      await open(tester);

      final labels = ['연인이 생겼어요', '원하는 사람을 못 만났어요', '매칭이 잘 안 돼요', '앱 쓰기가 불편해요', '기타 (직접 쓰기)', '하트(결제)가 부담돼요', '개인정보가 걱정돼요', '건너뜀 (고르지 않음)'];
      final ys = [for (final l in labels) tester.getTopLeft(inTable('leave-table', l)).dy];
      expect(ys, [...ys]..sort());
      expect(ys.first, closeTo(372 + 44 + 16, 2));
      expect(inTable('leave-table', '6명'), findsOneWidget);
      expect(inTable('leave-table', '26%'), findsOneWidget);
      expect(inTable('leave-table', '22%'), findsOneWidget);
      expect(inTable('leave-table', '4%'), findsNWidgets(3));
      final cell = inTable('leave-table', '연인이 생겼어요');
      expect((styleOf(tester, cell).fontSize, styleOf(tester, cell).color), (14, AdminColors.ink));
    });

    testWidgets('막대(Bar Cell): 트랙 604×10 web-primary-wash 모서리 5, 막대 폭 = 604 × 수 / 6, web-primary · 건너뜀만 web-disabled', (tester) async {
      await open(tester);

      final track = key('leave-track-found_partner');
      expect(tester.getRect(track), Rect.fromLTWH(788, tester.getRect(track).top, 604, 10));
      final trackBox = tester.widget<Container>(track).decoration! as BoxDecoration;
      expect((trackBox.color, trackBox.borderRadius), (AdminColors.primaryWash, BorderRadius.circular(5)));
      expect(tester.getSize(key('leave-bar-found_partner')), const Size(604, 10));
      expect(tester.getSize(key('leave-bar-not_met')).width, closeTo(503.3, 0.5));
      expect(tester.getSize(key('leave-bar-hard_to_use')).width, closeTo(302, 0.5));
      expect(tester.getSize(key('leave-bar-skip')).width, closeTo(100.7, 0.5));
      Color colorOf(String name) => (tester.widget<Container>(key(name)).decoration! as BoxDecoration).color!;
      expect(colorOf('leave-bar-found_partner'), AdminColors.primary);
      expect(colorOf('leave-bar-skip'), AdminColors.disabled);
      // 막대 세로 가운데(줄 52 안)
      final row = tester.getRect(track);
      expect(row.top, closeTo(372 + 44 + 21, 0.5));
    });

    testWidgets('반올림 안내 y856 12 web-muted → 「「기타」 직접 쓴 글」 y896 → 표(PwpDc) (272,942) 1136×200 날짜 160 · 글 → 맨 아래 안내 y1166', (tester) async {
      await open(tester);

      final note = find.text('비율은 반올림이라 합이 100% 와 조금 다를 수 있어요');
      expect(tester.getTopLeft(note), const Offset(272, 856));
      expect((styleOf(tester, note).fontSize, styleOf(tester, note).color), (12, AdminColors.muted));
      expect(tester.getTopLeft(find.text('「기타」 직접 쓴 글')), const Offset(272, 896));
      expect(tester.getRect(key('leave-others-table')), const Rect.fromLTWH(272, 942, 1136, 200));
      expect(tester.getRect(inTable('leave-others-table', '날짜')).left, 288);
      expect(tester.getRect(inTable('leave-others-table', '글')).left, 448);
      final rows = [
        ('2026-12-10', '다른 학교 사람이 너무 적어서 아쉬웠어요'),
        ('2026-12-07', '졸업해서 더 이상 쓸 일이 없어요'),
        ('2026-12-02', '알림이 너무 자주 와서 불편했어요'),
      ];
      for (final (i, (date, text)) in rows.indexed) {
        expect(tester.getTopLeft(inTable('leave-others-table', date)).dy, closeTo(942 + 44 + 52 * i + 16, 2), reason: date);
        expect(inTable('leave-others-table', text), findsOneWidget);
      }
      final footer = find.text('최신순 · 최대 50건 · 날짜만 저장해요 (익명이라 몇 시에 썼는지, 누가 썼는지 남기지 않아요)');
      expect(tester.getTopLeft(footer), const Offset(272, 1166));
      expect((styleOf(tester, footer).fontSize, styleOf(tester, footer).color), (12, AdminColors.muted));
    });
  });

  group('기간', () {
    testWidgets('처음은 최근 30일(days=30) — 최근 90일을 누르면 days=90 으로 새로 받고 "직전 90일 31명"', (tester) async {
      final server = await open(tester);
      expect(server.askedDays, ['30']);

      await tester.tap(chip('최근 90일'));
      await tester.pumpAndSettle();

      expect(server.askedDays, ['30', '90']);
      expect(tester.widget<AdminChip>(chip('최근 90일')).selected, isTrue);
      expect(find.text('탈퇴 수 (최근 90일)'), findsOneWidget);
      expect(find.text('직전 90일 31명'), findsOneWidget);
      expect(find.text('40명'), findsOneWidget);
    });

    testWidgets('전체는 쿼리 없이 받고, 직전 기간 줄(previous_total null)을 숨긴다', (tester) async {
      final server = await open(tester);

      await tester.tap(chip('전체'));
      await tester.pumpAndSettle();

      expect(server.askedDays.last, isNull);
      expect(find.text('탈퇴 수 (전체)'), findsOneWidget);
      expect(find.textContaining('직전'), findsNothing);
      expect(find.text('86명'), findsOneWidget);
    });
  });

  group('상태(공용 LoadingBlock · ErrorBlock · EmptyBlock)', () {
    testWidgets('받는 중: 칩 줄 아래 "탈퇴 사유를 불러오고 있어요"', (tester) async {
      final server = FakeLeaveReasonServer()..hold = Completer<void>();
      await open(tester, server: server, settle: false);
      await tester.pump();

      expect(find.text('탈퇴 사유를 불러오고 있어요'), findsOneWidget);
      expect(chip('최근 30일'), findsOneWidget);
      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('23명'), findsOneWidget);
    });

    testWidgets('못 받음: "탈퇴 사유를 불러오지 못했어요" + [다시 시도] → 다시 받는다', (tester) async {
      final server = FakeLeaveReasonServer()..failure = 500;
      await open(tester, server: server);

      expect(find.text('탈퇴 사유를 불러오지 못했어요'), findsOneWidget);
      server.failure = null;
      await tester.tap(find.widgetWithText(AdminButton, '다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('23명'), findsOneWidget);
    });

    testWidgets('기타 글이 없으면 표 · 맨 아래 안내 대신 빈 목록 "직접 쓴 글이 없어요"', (tester) async {
      final server = FakeLeaveReasonServer()..bodies['30'] = leaveReasonsJson(others: const []);
      await open(tester, server: server);

      expect(key('leave-others-table'), findsNothing);
      expect(find.text('직접 쓴 글이 없어요'), findsOneWidget);
      expect(find.textContaining('최신순 · 최대 50건'), findsNothing);
    });

    testWidgets('탈퇴가 0명이면 비율 "—", 수 "0명", 막대 길이 0 — 표는 그대로 8줄', (tester) async {
      final server = FakeLeaveReasonServer()..bodies['30'] = leaveReasonsJson(counts: const [0, 0, 0, 0, 0, 0, 0, 0], others: const [], previousTotal: 4);
      await open(tester, server: server);

      expect(find.text('0명'), findsNWidgets(9)); // 카드 1 + 표 8
      expect(find.descendant(of: find.byType(StatCard).at(1), matching: find.text('—')), findsOneWidget);
      expect(inTable('leave-table', '—'), findsNWidgets(8));
      expect(tester.getSize(key('leave-bar-cost')).width, 0);
      expect(find.text('0명이 고름 · 0명 건너뜀'), findsOneWidget);
    });
  });

  testWidgets('1280 폭 · 글자 1.3배에서도 넘치지 않는다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final server = FakeLeaveReasonServer();
    await pumpAdminApp(tester, auth: FakeAdminAuth(mfa: aal2), api: server.api(), initialPath: '/leave-reasons', size: const Size(1280, 800));

    expect(tester.takeException(), isNull);
  });
}

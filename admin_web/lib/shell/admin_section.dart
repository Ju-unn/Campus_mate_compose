import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// 왼쪽 메뉴 순서(설계서 §9 + 10-18 결제 · 매칭(A9, §8-4c) 추가 + 졸업생 검수(A10)는 인증샷 검수 다음 3번째). 경로는 화면 주소일 뿐 서버 경로와 무관하다.
/// 아이콘은 pen SideNav(UUkLx) 의 Lucide 선 아이콘(매칭 heart-handshake — 대장 지시 10-18).
enum AdminSection {
  home('/', '홈', LucideIcons.house),
  heartTasks('/heart-tasks', '인증샷 검수', LucideIcons.image),
  graduates('/graduates', '졸업생', LucideIcons.graduationCap),
  reports('/reports', '신고', LucideIcons.flag),
  // pen 에 없는 메뉴(11-08 회의 6번 · 사용자 요청) — 신고 바로 아래 둔다. 아이콘은 Lucide 말풍선.
  inquiries('/inquiries', '문의', LucideIcons.messageSquare),
  // pen 에 없는 메뉴(할 일 21) — 문의 바로 아래. 아이콘은 Lucide 확성기.
  notices('/notices', '공지사항', LucideIcons.megaphone),
  matching('/matching', '매칭', LucideIcons.heartHandshake),
  users('/users', '사용자', LucideIcons.users),
  // pen 28-E SideNav v3(Hy0Si) — 사용자 바로 아래, Lucide log-out. 주소에 'withdraw' 를 쓰지 않는다(서버 관리자 경로 규칙과 같게).
  leaveReasons('/leave-reasons', '탈퇴 사유', LucideIcons.logOut),
  billing('/billing', '결제', LucideIcons.creditCard),
  unknownDomains('/unknown-domains', '미등록 학교 메일', LucideIcons.mail),
  // pen SideNav v2(BQyo6) — 작업 기록 바로 위, Lucide activity(11-17)
  serverStatus('/server-status', '서버 상태', LucideIcons.activity),
  actions('/actions', '작업 기록', LucideIcons.clipboardList),
  // pen 에 없는 메뉴(포춘쿠키 쪽지, 12-12) — 작업 기록 다음. 아이콘은 Lucide 쿠키.
  fortuneMessages('/fortune-messages', '포춘쿠키 쪽지', LucideIcons.cookie),
  // pen 에 없는 메뉴(12-12 우리 통할까?) — 맨 끝에 덧붙인다. 아이콘은 Lucide 물음표 말풍선.
  pairGameQuestions('/pair-game-questions', '우리 통할까 질문', LucideIcons.messageCircleQuestion);

  const AdminSection(this.path, this.label, this.icon);

  final String path;
  final String label;
  final IconData icon;

  /// TopBar · 탭 제목. 신고 아래 주소(`/reports/{id}`)는 "신고 상세"(pen A4 상세 TopBar), 사용자 아래 주소는 "사용자 상세"(A5),
  /// 문의 아래 주소(`/inquiries/{id}`)는 "문의 상세",
  /// 결제는 "결제 조회"(A8 TopBar — 메뉴 이름은 "결제"), 매칭은 "매칭 현황"(A9 TopBar — 메뉴 이름은 "매칭"), 그 밖은 메뉴 이름.
  String titleOf(String path) {
    final detail = path != this.path;
    return switch (this) {
      reports when detail => '신고 상세',
      users when detail => '사용자 상세',
      inquiries when detail => '문의 상세',
      billing => '결제 조회',
      matching => '매칭 현황',
      // pen A10 TopBar "졸업생 검수" — 메뉴 이름은 "졸업생"
      graduates => '졸업생 검수',
      _ => label,
    };
  }

  /// 주소가 속한 메뉴. 메뉴 경로와 같거나 그 아래(`/reports/123` → 신고)면 그 메뉴, 홈은 `/` 하나만.
  static AdminSection? ownerOf(String path) {
    for (final section in values) {
      if (section.path == path) return section;
      if (section != home && path.startsWith('${section.path}/')) return section;
    }
    return null;
  }
}

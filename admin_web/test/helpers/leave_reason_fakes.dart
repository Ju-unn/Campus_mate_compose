import 'dart:async';
import 'dart:convert';

import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const List<String?> leaveCodes = ['not_met', 'poor_matching', 'found_partner', 'hard_to_use', 'cost', 'privacy', 'other', null];

/// 서버 `/admin/leave-reasons` 본문. [counts] 는 앱 순서 7개 + 건너뜀(서버처럼 0 건도 싣는다).
/// 기본은 pen 28-E 예시(23명 · 직전 30일 19명 · 기타 글 3개).
Map<String, Object?> leaveReasonsJson({
  List<int> counts = const [5, 3, 6, 3, 1, 1, 3, 1],
  List<Map<String, Object?>>? others,
  int? previousTotal = 19,
}) {
  final total = counts.fold(0, (a, b) => a + b);
  return {
    'total': total,
    'chosen': total - counts.last,
    'reasons': [for (final (i, code) in leaveCodes.indexed) {'reason': code, 'count': counts[i]}],
    'others': others ??
        [
          {'withdrawn_on': '2026-12-10', 'text': '다른 학교 사람이 너무 적어서 아쉬웠어요'},
          {'withdrawn_on': '2026-12-07', 'text': '졸업해서 더 이상 쓸 일이 없어요'},
          {'withdrawn_on': '2026-12-02', 'text': '알림이 너무 자주 와서 불편했어요'},
        ],
    'previous_total': previousTotal,
  };
}

/// 관문(/admin/me) · 대기 건수 · 탈퇴 사유만 답하는 가짜. 그 밖 경로는 404.
class FakeLeaveReasonServer {
  /// days 쿼리('30' · '90' · null=전체) → 본문
  final Map<String?, Map<String, Object?>> bodies = {
    '30': leaveReasonsJson(),
    '90': leaveReasonsJson(counts: const [9, 7, 8, 4, 2, 2, 5, 3], previousTotal: 31),
    null: leaveReasonsJson(counts: const [20, 15, 18, 9, 4, 3, 11, 6], previousTotal: null),
  };

  /// 0 이면 연결 실패, 그 밖은 그 상태코드
  int? failure;
  Completer<void>? hold;
  final List<http.Request> requests = <http.Request>[];

  AdminApi api() => AdminApi('https://api.test', MockClient(_handle), () => 'token-test');

  List<String?> get askedDays => [for (final r in requests.where((r) => r.url.path == '/admin/leave-reasons')) r.url.queryParameters['days']];

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    switch (request.url.path) {
      case '/admin/me':
        return _json(200, const {});
      case '/admin/pending-counts':
        return _json(200, const {'heart_tasks': 0, 'graduates': 0, 'reports': 0, 'inquiries': 0});
      case '/admin/leave-reasons':
        await hold?.future;
        final status = failure;
        if (status == 0) throw http.ClientException('offline');
        if (status != null) return _json(status, const {});
        return _json(200, bodies[request.url.queryParameters['days']]!);
    }
    return _json(404, const {'detail': 'Not Found'});
  }

  static http.Response _json(int status, Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);
}

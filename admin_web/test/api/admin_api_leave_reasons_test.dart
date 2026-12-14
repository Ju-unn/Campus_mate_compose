import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/leave_reason_fakes.dart';

/// 탈퇴 사유 집계 경로(PR #845): GET /admin/leave-reasons?days=30|90, 전체는 쿼리 없음. 경로에 'withdraw' 를 쓰지 않는다.
void main() {
  late FakeLeaveReasonServer server;
  late AdminApi api;

  setUp(() {
    server = FakeLeaveReasonServer();
    api = server.api();
  });

  test('30 · 90 은 days 쿼리, 전체는 쿼리 없이', () async {
    final thirty = await api.leaveReasons(days: 30);
    expect(server.requests.last.url.path, '/admin/leave-reasons');
    expect(server.requests.last.method, 'GET');
    expect(server.requests.last.url.queryParameters, {'days': '30'});
    expect(thirty.total, 23);

    await api.leaveReasons(days: 90);
    expect(server.requests.last.url.queryParameters, {'days': '90'});

    final all = await api.leaveReasons();
    expect(server.requests.last.url.queryParameters, isEmpty);
    expect(all.previousTotal, isNull);
  });

  test('실패 · 모양이 틀린 본문은 AdminApiFailure', () async {
    server.failure = 500;
    await expectLater(api.leaveReasons(days: 30), throwsA(isA<AdminApiFailure>().having((f) => f.statusCode, 'status', 500)));
    server
      ..failure = null
      ..bodies['30'] = {'rows': <Object?>[]};
    await expectLater(api.leaveReasons(days: 30), throwsA(isA<AdminApiFailure>()));
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 서버 쪽지 한 줄(backend/app/admin/fortune_messages.py 목록 한 줄) 모양
Map<String, Object?> fortuneRow(int id, {String topic = 'talk', String headline = '오늘의 한마디', String body = '쪽지 설명', bool active = true}) {
  return {'id': id, 'topic': topic, 'headline': headline, 'body': body, 'active': active, 'created_at': '2026-12-12T01:00:00.123456+00:00'};
}

/// 서버 대신 `/admin/fortune-messages` 에 답한다. 목록은 번호 오름차순 전부(꺼진 것 포함), 넣기는 그 주제 칸(바닥+1~바닥+99)의
/// 다음 번호로 켜진 줄을 더하고, 켜기/끄기는 그 줄의 active 를 바꾼다. 실패 상태코드 칸에 0 을 넣으면 연결 실패(ClientException)다.
class FakeFortuneServer {
  FakeFortuneServer({List<Map<String, Object?>>? rows}) : rows = rows ?? [];

  List<Map<String, Object?>> rows;

  int? listFailure;

  /// 다음 목록 요청 하나를 붙잡는다 — 답은 요청 때의 줄로 만들어 두고 풀린 뒤 보낸다(늦게 온 응답 시험)
  Completer<void>? holdNextList;
  int? createFailure;
  String? createReason;
  int? patchFailure;
  String? patchReason;
  final List<http.Request> requests = <http.Request>[];

  static const Map<String, int> _floors = {'talk': 100, 'heart': 200, 'meet': 300, 'me': 400};

  AdminApi api() => AdminApi('https://api.test', MockClient(_handle), () => 'token-test');

  Iterable<http.Request> get lists => requests.where((r) => r.method == 'GET' && r.url.path == '/admin/fortune-messages');
  Iterable<http.Request> get creates => requests.where((r) => r.method == 'POST' && r.url.path == '/admin/fortune-messages');
  Iterable<http.Request> get patches => requests.where((r) => r.method == 'PATCH');

  /// 관문이 로그인 판정에 부르는 `/admin/me` 요청들(관문이 다시 판정되면 늘어난다)
  Iterable<http.Request> get gateChecks => requests.where((r) => r.url.path == '/admin/me');

  bool activeOf(int id) => rows.firstWhere((row) => row['id'] == id)['active']! as bool;

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    final path = request.url.path;
    if (path == '/admin/me') return _json(200, const {});
    if (path == '/admin/fortune-messages' && request.method == 'GET') return _list();
    if (path == '/admin/fortune-messages' && request.method == 'POST') return _create(request);
    if (path.startsWith('/admin/fortune-messages/') && request.method == 'PATCH') return _patch(int.parse(path.split('/').last), request);
    return _json(404, const {'detail': 'Not Found'});
  }

  Future<http.Response> _list() async {
    final failure = listFailure;
    if (failure != null) return failure == 0 ? throw http.ClientException('offline') : _json(failure, const {});
    final sorted = [for (final row in rows) {...row}]..sort((a, b) => (a['id']! as int).compareTo(b['id']! as int));
    final hold = holdNextList;
    holdNextList = null;
    await hold?.future;
    return _json(200, {'items': sorted});
  }

  http.Response _create(http.Request request) {
    final failure = createFailure;
    if (failure != null) {
      return failure == 0 ? throw http.ClientException('offline') : _json(failure, {'detail': createReason ?? 'failed'});
    }
    final body = jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, Object?>;
    final topic = body['topic']! as String;
    final floor = _floors[topic]!;
    final taken = [for (final row in rows) if (row['topic'] == topic) row['id']! as int];
    final id = taken.isEmpty ? floor + 1 : taken.reduce((a, b) => a > b ? a : b) + 1;
    rows.add(fortuneRow(id, topic: topic, headline: body['headline']! as String, body: body['body']! as String));
    return _json(201, {'id': id});
  }

  http.Response _patch(int id, http.Request request) {
    final failure = patchFailure;
    if (failure != null) return failure == 0 ? throw http.ClientException('offline') : _json(failure, {'detail': patchReason ?? 'failed'});
    final active = (jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, Object?>)['active']! as bool;
    rows.firstWhere((row) => row['id'] == id)['active'] = active;
    return _json(200, {'id': id, 'active': active});
  }

  static http.Response _json(int status, Object body) {
    return http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});
  }
}

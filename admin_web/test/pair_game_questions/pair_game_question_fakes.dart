import 'dart:convert';

import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 서버 질문 한 줄(backend/app/admin/pair_game_questions.py SELECT) 모양
Map<String, Object?> questionRow(int id, String topic, {String? a, String? b, bool active = true}) {
  return {'id': id, 'topic': topic, 'option_a': a ?? 'A$id', 'option_b': b ?? 'B$id', 'active': active};
}

/// 서버 대신 `/admin/pair-game-questions` 에 답한다. 목록은 번호 순 전부, 넣기는 그 주제 다음 번호로 한 줄을 더하고,
/// 끄기 · 켜기는 active 를 바꾼다. 실패 상태코드 칸에 0 을 넣으면 연결 실패(ClientException)다.
class FakePairGameQuestionServer {
  FakePairGameQuestionServer({List<Map<String, Object?>>? rows}) : rows = rows ?? [];

  List<Map<String, Object?>> rows;
  int? listFailure;
  int? createFailure;
  int? toggleFailure;

  /// 실패의 detail(topic_full · too_few_active · not_found)
  String? failureReason;
  final List<http.Request> requests = <http.Request>[];

  AdminApi api() => AdminApi('https://api.test', MockClient(_handle), () => 'token-test');

  static const String path = '/admin/pair-game-questions';

  Iterable<http.Request> get lists => requests.where((r) => r.method == 'GET' && r.url.path == path);
  Iterable<http.Request> get creates => requests.where((r) => r.method == 'POST' && r.url.path == path);
  Iterable<http.Request> get toggles => requests.where((r) => r.method == 'PATCH');

  /// 관문이 로그인 판정에 부르는 `/admin/me` 요청들(관문이 다시 판정되면 늘어난다)
  Iterable<http.Request> get gateChecks => requests.where((r) => r.url.path == '/admin/me');

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    final url = request.url.path;
    if (url == '/admin/me') return _json(200, const {});
    if (url == path && request.method == 'GET') return _fail(listFailure) ?? _json(200, {'items': _sorted()});
    if (url == path && request.method == 'POST') return _fail(createFailure) ?? _create(request);
    if (url.startsWith('$path/') && request.method == 'PATCH') return _fail(toggleFailure) ?? _toggle(request);
    return _json(404, const {'detail': 'Not Found'});
  }

  List<Map<String, Object?>> _sorted() => [...rows]..sort((x, y) => (x['id']! as int).compareTo(y['id']! as int));

  http.Response? _fail(int? status) {
    if (status == null) return null;
    if (status == 0) throw http.ClientException('offline');
    return _json(status, {'detail': failureReason ?? 'failed'});
  }

  http.Response _create(http.Request request) {
    final body = jsonDecode(request.body) as Map<String, Object?>;
    final topic = body['topic']! as String;
    final base = (['date', 'food', 'rest', 'habit', 'love'].indexOf(topic) + 1) * 100;
    final taken = [for (final row in rows) if (row['topic'] == topic) row['id']! as int];
    final id = (taken.isEmpty ? base : taken.reduce((x, y) => x > y ? x : y)) + 1;
    final row = questionRow(id, topic, a: body['option_a']! as String, b: body['option_b']! as String);
    rows.add(row);
    return _json(201, row);
  }

  http.Response _toggle(http.Request request) {
    final id = int.parse(request.url.pathSegments.last);
    final active = (jsonDecode(request.body) as Map<String, Object?>)['active']! as bool;
    final index = rows.indexWhere((row) => row['id'] == id);
    rows[index] = {...rows[index], 'active': active};
    return _json(200, rows[index]);
  }

  static http.Response _json(int status, Object body) {
    return http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});
  }
}

import 'dart:convert';

import 'package:campus_mate/core/http/api_client.dart';
import 'package:campus_mate/fortune/model/data/fortune_today.dart';
import 'package:campus_mate/fortune/model/repository/http_fortune_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockGoTrueClient extends Mock implements GoTrueClient {}

class MockSession extends Mock implements Session {}

void main() {
  late MockGoTrueClient auth;

  setUp(() {
    auth = MockGoTrueClient();
    final session = MockSession();
    when(() => session.accessToken).thenReturn('token-abc');
    when(() => auth.currentSession).thenReturn(session);
  });

  Future<FortuneToday?> call(String method, String path, Map<String, Object?> body,
      Future<Object> Function(HttpFortuneRepository) run) async {
    final client = MockClient((request) async {
      expect(request.method, method);
      expect(request.url.toString(), 'https://api.test$path');
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final result = await run(HttpFortuneRepository(ApiClient('https://api.test', client, auth)));
    return (result as dynamic).when(onSuccess: (FortuneToday v) => v, onFailure: (_) => null) as FortuneToday?;
  }

  test('today 는 GET /fortune/today', () async {
    final today = await call('GET', '/fortune/today',
        {'day': '2026-12-13', 'opened': false, 'streak_days': 2, 'note': null}, (r) => r.today());

    expect(today!.streakDays, 2);
  });

  test('open 은 POST /fortune/today/open', () async {
    final today = await call('POST', '/fortune/today/open', {
      'day': '2026-12-13',
      'note': {'headline': '한마디', 'body': '설명', 'place': '도서관', 'time_label': '낮 12시'},
      'hearts_granted': 0,
      'streak_days': 1,
    }, (r) => r.open());

    expect(today!.note!.timeLabel, '낮 12시');
    expect(today.heartsGranted, 0);
  });
}

import 'dart:convert';

import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/core/http/api_client.dart';
import 'package:campus_mate/home/model/data/home_people.dart';
import 'package:campus_mate/home/model/data/home_summary.dart';
import 'package:campus_mate/home/model/data/profile_completion_item.dart';
import 'package:campus_mate/home/model/repository/http_home_repository.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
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

  HttpHomeRepository buildRepository(http.Client client) =>
      HttpHomeRepository(ApiClient('https://api.test', client, auth));

  http.Response jsonResponse(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

  // 서버는 delivered_cards · conversations_started 를 계속 보낸다(옛 앱이 읽는다) — 새 숫자 줄(12-12)은 signups · matches 만 읽는다.
  test('GET /home/summary 의 가입자 수 · 매칭 성립 쌍 · 대학 · 완성도를 HomeSummary 로 읽는다', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.toString(), 'https://api.test/home/summary');
      expect(request.headers['Authorization'], 'Bearer token-abc');
      return jsonResponse({
        'delivered_cards': 12,
        'signups': 3,
        'conversations_started': 0,
        'matches': 7,
        'campuses': ['가람대', '새솔대'],
        'profile_completion_percent': 70,
      });
    });

    final result = await buildRepository(client).fetchSummary();

    final summary = result.when<HomeSummary?>(onSuccess: (s) => s, onFailure: (_) => null)!;
    expect(summary.signups, 3);
    expect(summary.matches, 7);
    expect(summary.campuses, ['가람대', '새솔대']);
    expect(summary.profileCompletionPercent, 70);
  });

  test('숫자 칸이 없는 응답(옛 서버 — matches 칸 없음) — 0 으로 읽어 그 칸을 숨기게 한다', () async {
    final client = MockClient((request) async => jsonResponse({
          'campuses': <String>[],
          'profile_completion_percent': 70,
        }));

    final result = await buildRepository(client).fetchSummary();

    final summary = result.when<HomeSummary?>(onSuccess: (s) => s, onFailure: (_) => null)!;
    expect(summary.signups, 0);
    expect(summary.matches, 0);
  });

  // 홈 숫자 줄 리뷰 칸 별점(2026-11-16 사용자 결정 「실제 스토어 값만」): 서버 store_ratings 의 내 플랫폼 값만 읽는다.
  group('스토어 별점(store_ratings)', () {
    Map<String, Object?> summaryJson(Map<String, Object?> extra) => {
          'delivered_cards': 0,
          'signups': 0,
          'conversations_started': 0,
          'campuses': <String>[],
          'profile_completion_percent': 60,
          ...extra,
        };
    const ratings = {
      'store_ratings': {
        'ios': {'rating': 5, 'count': 1},
        'android': {'rating': 4.5, 'count': null},
      },
    };

    Future<HomeSummary> read(Map<String, Object?> json, TargetPlatform? platform) async {
      final repository = HttpHomeRepository(
        ApiClient('https://api.test', MockClient((_) async => jsonResponse(json)), auth),
        platform: platform,
      );
      final result = await repository.fetchSummary();
      return result.when<HomeSummary?>(onSuccess: (s) => s, onFailure: (_) => null)!;
    }

    test('아이폰은 ios 별점을 읽는다 — 정수 JSON(5)도 소수로', () async {
      final summary = await read(summaryJson(ratings), TargetPlatform.iOS);
      expect(summary.reviewRating, 5.0);
    });

    test('안드로이드는 android 별점을 읽는다(평가 수는 읽지 않는다)', () async {
      final summary = await read(summaryJson(ratings), TargetPlatform.android);
      expect(summary.reviewRating, 4.5);
    });

    test('스토어가 없는 플랫폼(웹 · 데스크톱)은 0명 상태', () async {
      for (final platform in [null, TargetPlatform.windows]) {
        final summary = await read(summaryJson(ratings), platform);
        expect(summary.reviewRating, 0.0, reason: '$platform');
      }
    });

    test('옛 서버(store_ratings 없음)면 0명 상태 — 사람이 넣던 옛 칸(store_rating · store_rating_count)은 읽지 않는다', () async {
      final summary = await read(summaryJson({'store_rating': 4.3, 'store_rating_count': 27}), TargetPlatform.iOS);
      expect(summary.reviewRating, 0.0);
    });

    test('내 플랫폼 칸이 없거나 모양이 다르면 0명 상태', () async {
      for (final storeRatings in <Object?>[
        null,
        <String, Object?>{},
        {'ios': null},
        {'ios': 'five'},
        {'ios': {'rating': 'five', 'count': 1}},
      ]) {
        final summary = await read(summaryJson({'store_ratings': storeRatings}), TargetPlatform.iOS);
        expect(summary.reviewRating, 0.0, reason: '$storeRatings');
      }
    });
  });

  test('cohort 가 null 이면 대기 없음이다(이미 열린 학교)', () async {
    final client = MockClient((_) async => jsonResponse({
          'delivered_cards': 0,
          'signups': 0,
          'conversations_started': 0,
          'campuses': <String>[],
          'profile_completion_percent': 60,
          'cohort': null,
        }));

    final result = await buildRepository(client).fetchSummary();

    final summary = result.when<HomeSummary?>(onSuccess: (s) => s, onFailure: (_) => null)!;
    expect(summary.cohort, isNull);
  });

  test('cohort 가 있으면 첫 카드 시각(기기 시간대)과 모집 인원을 읽는다', () async {
    final client = MockClient((_) async => jsonResponse({
          'delivered_cards': 0,
          'signups': 0,
          'conversations_started': 0,
          'campuses': <String>[],
          'profile_completion_percent': 60,
          // 서울 월요일 07:00 = UTC 일요일 22:00. PostgREST 는 +00:00 으로 준다.
          'cohort': {'first_card_at': '2099-01-04T22:00:00+00:00', 'recruit_count': 87},
        }));

    final result = await buildRepository(client).fetchSummary();

    final cohort = result.when<HomeSummary?>(onSuccess: (s) => s, onFailure: (_) => null)!.cohort!;
    expect(cohort.firstCardAt.toUtc(), DateTime.utc(2099, 1, 4, 22));
    expect(cohort.firstCardAt.isUtc, isFalse, reason: '화면은 기기 시간대의 달력 날짜로 D-숫자를 센다');
    expect(cohort.recruitCount, 87);
  });

  group('홈 배너(banners, 홈 v3 11-12)', () {
    Map<String, Object?> summaryJson([Map<String, Object?> extra = const {}]) => {
          'delivered_cards': 0,
          'signups': 0,
          'conversations_started': 0,
          'campuses': <String>[],
          'profile_completion_percent': 60,
          ...extra,
        };

    Future<List<HomeBanner>> bannersOf(Map<String, Object?> json) async {
      final result = await buildRepository(MockClient((_) async => jsonResponse(json))).fetchSummary();
      return result.when<HomeSummary?>(onSuccess: (s) => s, onFailure: (_) => null)!.banners;
    }

    test('옛 서버(banners 칸 없음)면 빈 목록이다', () async {
      expect(await bannersOf(summaryJson()), isEmpty);
    });

    test('null 이어도 빈 목록이다', () async {
      expect(await bannersOf(summaryJson({'banners': null})), isEmpty);
    });

    test('빈 목록은 빈 목록이다', () async {
      expect(await bannersOf(summaryJson({'banners': <Object>[]})), isEmpty);
    });

    test('여러 장은 서버가 준 순서 그대로 그림 주소 · 문구를 읽는다', () async {
      final banners = await bannersOf(summaryJson({
        'banners': [
          {'image_url': 'https://cdn.test/a.webp', 'alt_text': '크리스마스에 어디 가세요?'},
          {'image_url': 'https://cdn.test/b.webp', 'alt_text': '곧 1월 1일이에요'},
        ],
      }));

      expect(banners, const [
        HomeBanner(imageUrl: 'https://cdn.test/a.webp', altText: '크리스마스에 어디 가세요?'),
        HomeBanner(imageUrl: 'https://cdn.test/b.webp', altText: '곧 1월 1일이에요'),
      ]);
    });
  });

  // 완성도 카드 칩(2026-11-15 사용자 「~더 채우기 칩 모양으로」): 안 채운 항목 목록.
  group('안 채운 항목(profile_completion_missing)', () {
    Future<List<ProfileCompletionItem>> missingOf(Object? missing, {bool omit = false}) async {
      final json = <String, Object?>{
        'delivered_cards': 0,
        'signups': 0,
        'conversations_started': 0,
        'campuses': <String>[],
        'profile_completion_percent': 60,
        if (!omit) 'profile_completion_missing': missing,
      };
      final result = await buildRepository(MockClient((_) async => jsonResponse(json))).fetchSummary();
      return result.when<HomeSummary?>(onSuccess: (s) => s, onFailure: (_) => null)!.profileCompletionMissing;
    }

    test('서버가 준 순서 그대로 읽는다', () async {
      expect(await missingOf(['photos', 'mbti', 'preferred_height', 'interest_tags']), [
        ProfileCompletionItem.photos,
        ProfileCompletionItem.mbti,
        ProfileCompletionItem.preferredHeight,
        ProfileCompletionItem.interestTags,
      ]);
    });

    test('옛 서버(칸 없음) · null 이면 빈 목록이다 — 칩 줄을 그리지 않는다', () async {
      expect(await missingOf(null, omit: true), isEmpty);
      expect(await missingOf(null), isEmpty);
    });

    test('모르는 값은 건너뛴다 — 한 값 때문에 홈이 실패하지 않는다', () async {
      expect(await missingOf(['bio', 'mbti', 7]), [ProfileCompletionItem.mbti]);
    });
  });

  test('서버 오류면 실패를 돌려준다', () async {
    final client = MockClient((_) async => jsonResponse({'detail': 'boom'}, 500));

    final result = await buildRepository(client).fetchSummary();

    expect(result.when(onSuccess: (_) => null, onFailure: (f) => f), isA<Failure>());
  });

  test('약속과 다른 모양이면 실패를 돌려준다', () async {
    final client = MockClient((_) async => jsonResponse({
          'matches': '12',
          'campuses': <String>[],
          'profile_completion_percent': 60,
        }));

    final result = await buildRepository(client).fetchSummary();

    expect(result.when(onSuccess: (_) => null, onFailure: (f) => f), isA<UnknownFailure>());
  });

  group('GET /home/people — 레일 사람 칸(요약과 따로 읽는다)', () {
    test('서버가 줄인 그림 base64 목록을 주면 풀어서 돌려준다', () async {
      final image = [0xFF, 0xD8, 0xFF, 0xE0];
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.toString(), 'https://api.test/home/people');
        expect(request.headers['Authorization'], 'Bearer token-abc');
        return jsonResponse({
          'people': [base64Encode(image)],
        });
      });

      final result = await buildRepository(client).fetchPeople();

      final people = result.when<HomePeople?>(onSuccess: (p) => p, onFailure: (_) => null)!;
      expect(people.map((bytes) => bytes.toList()), [image]);
    });

    test('후보가 모자라 빈 목록이면 비어 있는 성공이다', () async {
      final client = MockClient((_) async => jsonResponse({'people': <String>[]}));

      final result = await buildRepository(client).fetchPeople();

      expect(result.when(onSuccess: (p) => p.isEmpty, onFailure: (_) => null), isTrue);
    });

    test('서버 오류면 실패를 돌려준다', () async {
      final client = MockClient((_) async => jsonResponse({'detail': 'boom'}, 500));

      final result = await buildRepository(client).fetchPeople();

      expect(result.when(onSuccess: (_) => null, onFailure: (f) => f), isA<Failure>());
    });

    test('약속과 다른 모양이면 실패를 돌려준다', () async {
      final client = MockClient((_) async => jsonResponse({'people': 'oops'}));

      final result = await buildRepository(client).fetchPeople();

      expect(result.when(onSuccess: (_) => null, onFailure: (f) => f), isA<UnknownFailure>());
    });
  });
}

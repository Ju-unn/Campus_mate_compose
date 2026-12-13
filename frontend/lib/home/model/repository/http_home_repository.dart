import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/core/http/api_client.dart';
import 'package:campus_mate/home/model/data/cohort_wait.dart';
import 'package:campus_mate/home/model/data/home_people.dart';
import 'package:campus_mate/home/model/data/home_summary.dart';
import 'package:campus_mate/home/model/data/profile_completion_item.dart';
import 'package:campus_mate/home/model/repository/home_repository.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;

/// [HomeRepository] 를 FastAPI `GET /home/summary` · `GET /home/people` 로 구현한다.
class HttpHomeRepository implements HomeRepository {
  const HttpHomeRepository(this._api, {this._platform});

  final ApiClient _api;

  /// 리뷰 칸이 읽을 스토어(아이폰 = ios, 안드로이드 = android). 웹 · 데스크톱은 null — 스토어가 없어 0명 상태.
  final TargetPlatform? _platform;

  /// 서버 `store_ratings` 의 칸 이름.
  String? get _store => switch (_platform) {
        TargetPlatform.iOS => 'ios',
        TargetPlatform.android => 'android',
        _ => null,
      };

  /// 내 스토어의 별점. 못 읽으면 0(평가 없음 — 리뷰 칸을 숨긴다). 평가 수(`count`)는 읽지 않는다 —
  /// 옛 칸 `store_rating` · `store_rating_count` 는 사람이 넣던 값이라 읽지 않는다(2026-11-16 사용자 「실제 스토어 값만」).
  double _rating(Map<String, dynamic> json) {
    final ratings = json['store_ratings'];
    final mine = ratings is Map<String, dynamic> ? ratings[_store] : null;
    final rating = mine is Map<String, dynamic> ? mine['rating'] : null;
    return rating is num ? rating.toDouble() : 0;
  }

  @override
  Future<Result<HomeSummary>> fetchSummary() => _api.send('GET', '/home/summary', (body) {
        final json = body as Map<String, dynamic>;
        final cohort = json['cohort'] as Map<String, dynamic>?;
        return HomeSummary(
          reviewRating: _rating(json),
          // 서버는 문턱 없이 실제 수를 준다(2026-12-12 HOME_STATS_MIN_SIGNUPS 삭제). 칸이 없으면(옛 서버 — matches 는 12-12 에 생김) 0 이고
          // 홈이 그 칸을 숨긴다. delivered_cards · conversations_started 는 옛 앱이 읽는 칸이라 서버가 계속 보내지만 이 앱은 읽지 않는다.
          signups: json['signups'] as int? ?? 0,
          matches: json['matches'] as int? ?? 0,
          campuses: (json['campuses'] as List<dynamic>).cast<String>(),
          profileCompletionPercent: json['profile_completion_percent'] as int,
          // 옛 서버는 칸이 없다 — 빈 목록. 모르는 값은 건너뛴다(한 값 때문에 홈 전체가 실패하지 않게).
          profileCompletionMissing: [
            for (final code in json['profile_completion_missing'] as List<dynamic>? ?? const [])
              ?ProfileCompletionItem.tryParse(code),
          ],
          cohort: cohort == null
              ? null
              : CohortWait(
                  firstCardAt: DateTime.parse(cohort['first_card_at'] as String).toLocal(),
                  recruitCount: cohort['recruit_count'] as int,
                ),
          // 옛 서버는 칸이 없다 — 없거나 null 이면 빈 목록(배너 칸을 숨긴다).
          banners: [
            for (final banner in json['banners'] as List<dynamic>? ?? const [])
              HomeBanner.fromJson(banner as Map<String, dynamic>),
          ],
        );
      });

  @override
  Future<Result<HomePeople>> fetchPeople() => _api.send('GET', '/home/people', HomePeople.fromJson);
}

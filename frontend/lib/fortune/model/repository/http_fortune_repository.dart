import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/core/http/api_client.dart';
import 'package:campus_mate/fortune/model/data/fortune_today.dart';
import 'package:campus_mate/fortune/model/repository/fortune_repository.dart';

/// [FortuneRepository] 를 FastAPI `GET /fortune/today` · `POST /fortune/today/open` 로 구현한다.
class HttpFortuneRepository implements FortuneRepository {
  const HttpFortuneRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<FortuneToday>> today() => _api.send('GET', '/fortune/today', FortuneToday.fromJson);

  @override
  Future<Result<FortuneToday>> open() => _api.send('POST', '/fortune/today/open', FortuneToday.fromJson);
}

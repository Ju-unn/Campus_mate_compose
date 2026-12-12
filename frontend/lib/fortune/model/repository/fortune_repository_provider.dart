import 'package:campus_mate/core/http/api_client_provider.dart';
import 'package:campus_mate/fortune/model/repository/fortune_repository.dart';
import 'package:campus_mate/fortune/model/repository/http_fortune_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 테스트는 이 provider 를 가짜로 덮어쓴다.
final fortuneRepositoryProvider = Provider<FortuneRepository>(
  (ref) => HttpFortuneRepository(ref.read(apiClientProvider)),
);

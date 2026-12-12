import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/fortune/model/data/fortune_today.dart';

/// 포춘쿠키 서버 호출. 화면은 이 인터페이스만 보고 구현을 모른다.
abstract interface class FortuneRepository {
  Future<Result<FortuneToday>> today();

  /// 오늘 쿠키를 깬다. 이미 깬 날이면 같은 쪽지와 하트 0 이 온다.
  Future<Result<FortuneToday>> open();
}

import 'dart:async';

import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/fortune/model/data/fortune_today.dart';
import 'package:campus_mate/fortune/model/repository/fortune_repository.dart';

const FortuneNote sampleNote = FortuneNote(
  headline: '먼저 웃어 주는 사람이 이기는 날',
  body: '오늘은 가벼운 농담 하나로 시작해 보세요.',
  place: '도서관',
  timeLabel: '오전 10시 10분',
);

/// 깨기 전 오늘.
FortuneToday closedToday({int streakDays = 0}) =>
    FortuneToday(day: DateTime(2026, 12, 13), streakDays: streakDays, note: null);

/// 깬 뒤 오늘.
FortuneToday openedToday({int heartsGranted = 1, int streakDays = 1}) =>
    FortuneToday(day: DateTime(2026, 12, 13), streakDays: streakDays, note: sampleNote, heartsGranted: heartsGranted);

/// 테스트가 돌려줄 값을 직접 정하는 가짜 저장소.
class FakeFortuneRepository implements FortuneRepository {
  FakeFortuneRepository({Result<FortuneToday>? today, Result<FortuneToday>? opened})
      : todayResult = today ?? Success(closedToday()),
        openResult = opened ?? Success(openedToday());

  Result<FortuneToday> todayResult;
  Result<FortuneToday> openResult;
  int todayCalls = 0;
  int openCalls = 0;

  /// 깨기 응답을 붙잡아 두면(받는 중) 이 Completer 가 끝날 때 [openResult] 를 돌려준다.
  Completer<void>? holdOpen;

  @override
  Future<Result<FortuneToday>> today() async {
    todayCalls++;
    return todayResult;
  }

  @override
  Future<Result<FortuneToday>> open() async {
    openCalls++;
    await holdOpen?.future;
    return openResult;
  }
}

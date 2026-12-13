/// 우리 통할까 질문 데이터. 서버 모양은 backend/app/admin/pair_game_questions.py 의 SELECT(id · topic · option_a · option_b · active).
/// 보기 글은 손대지 않고 그대로 들고 있다 — 화면은 일반 Text 로만 그린다.
library;

import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:campus_mate_admin/reports/report_dialogs.dart' show dialogFailedText;

/// 주제 — 서버 TOPICS(app/chat/pair_game.py) 순서 그대로, 이름은 설계 문서(2026-12-12-pair-game-design.md)의 이름.
enum PairGameTopic {
  date('date', '데이트'),
  food('food', '음식'),
  rest('rest', '쉬는 날·여행'),
  habit('habit', '생활 습관'),
  love('love', '연애 생각');

  const PairGameTopic(this.code, this.label);

  final String code;
  final String label;

  /// 목록 "주제" 칸 — 모르는 코드는 그대로
  static String labelOf(String code) => values.where((t) => t.code == code).firstOrNull?.label ?? code;
}

/// 보기 A · B 의 최대 글자 수(서버 · DB check 와 같다)
const int pairGameOptionMaxChars = 20;

/// 넣기 실패 → 대화상자 오류 줄. 주제 번호가 다 참(409 topic_full) · 글 검사(422)는 따로, 그 밖은 일반 실패 글자.
String pairGameCreateErrorText(AdminApiFailure failure) {
  return switch (failure) {
    AdminApiFailure(statusCode: 409, reason: 'topic_full') => '이 주제는 질문이 99개로 꽉 차서 더 넣을 수 없어요',
    AdminApiFailure(statusCode: 422) => '넣을 수 없는 글이에요. A · B 를 한 줄로, 서로 다르게 적어 주세요.',
    _ => dialogFailedText,
  };
}

/// 끄기 · 켜기 실패 → 대화상자 오류 줄. 이미 그 상태면 서버가 그대로 200 이라 실패가 아니다.
String pairGameToggleErrorText(AdminApiFailure failure) {
  return switch (failure) {
    AdminApiFailure(statusCode: 404) => '질문을 찾지 못했어요. 목록을 새로 불러왔어요.',
    AdminApiFailure(statusCode: 409, reason: 'too_few_active') => '이 주제에 켜진 질문이 5개뿐이라 더 끌 수 없어요. 다른 질문을 먼저 켜 주세요',
    _ => dialogFailedText,
  };
}

/// 질문 한 줄(꺼진 질문 포함).
class PairGameQuestion {
  const PairGameQuestion({required this.id, required this.topic, required this.optionA, required this.optionB, required this.active});

  final int id;
  final String topic;
  final String optionA;
  final String optionB;

  /// 꺼지면 새 게임에 나오지 않는다(지난 게임 결과는 그대로)
  final bool active;

  PairGameQuestion withActive(bool value) => PairGameQuestion(id: id, topic: topic, optionA: optionA, optionB: optionB, active: value);

  static PairGameQuestion fromJson(Object? json) {
    if (json case {
      'id': final int id,
      'topic': final String topic,
      'option_a': final String optionA,
      'option_b': final String optionB,
      'active': final bool active,
    }) {
      return PairGameQuestion(id: id, topic: topic, optionA: optionA, optionB: optionB, active: active);
    }
    throw const FormatException('질문 한 줄의 모양이 아니에요');
  }
}

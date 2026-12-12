/// 포춘쿠키 쪽지 데이터. 서버 모양은 backend/app/admin/fortune_messages.py 목록 한 줄. 한마디 · 설명은 손대지 않고 그대로
/// 들고 있다 — 화면은 일반 Text 로만 그린다.
library;

import 'package:campus_mate_admin/reports/report_dialogs.dart' show dialogFailedText;

/// 넣기 · 켜기/끄기 실패 이유 → 오류 줄 글자. 서버 409 두 가지(넣기 `topic_full` · 끄기 `too_few_active`)만 따로, 그 밖은 일반 실패 글자.
enum FortuneFailure {
  topicFull('이 주제는 쪽지가 99개로 꽉 차서 더 넣을 수 없어요'),
  tooFewActive('켜진 쪽지가 30개뿐이라 더 끌 수 없어요. 다른 쪽지를 먼저 켜 주세요'),
  other(dialogFailedText);

  const FortuneFailure(this.text);

  final String text;
}

/// 쪽지 주제(DB check talk · heart · meet · me — 이름이 곧 서버 값). 글자는 설계서 부록 A 머리 그대로.
enum FortuneTopic {
  talk('대화'),
  heart('마음'),
  meet('만남'),
  me('나');

  const FortuneTopic(this.label);

  final String label;
}

/// 쪽지 한 줄(꺼진 쪽지 포함). 번호는 서버가 주제 칸(대화 101~ · 마음 201~ · 만남 301~ · 나 401~) 안에서 정한다.
class FortuneMessage {
  const FortuneMessage({required this.id, required this.topic, required this.headline, required this.body, required this.active});

  final int id;
  final FortuneTopic topic;
  final String headline;
  final String body;

  /// 켜짐 — 앱 깨기가 고르는 쪽지
  final bool active;

  static FortuneMessage fromJson(Object? json) {
    if (json case {
      'id': final int id,
      'topic': final String code,
      'headline': final String headline,
      'body': final String body,
      'active': final bool active,
      'created_at': String _,
    }) {
      final topic = FortuneTopic.values.asNameMap()[code];
      if (topic != null) return FortuneMessage(id: id, topic: topic, headline: headline, body: body, active: active);
    }
    throw const FormatException('포춘쿠키 쪽지 한 줄의 모양이 아니에요');
  }
}

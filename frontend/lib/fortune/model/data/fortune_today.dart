/// 오늘의 쪽지 — 한마디 + 설명 + 행운의 장소 · 시간(서버가 고른 글자 그대로).
class FortuneNote {
  const FortuneNote({required this.headline, required this.body, required this.place, required this.timeLabel});

  factory FortuneNote.fromJson(Map<String, dynamic> json) => FortuneNote(
    headline: json['headline'] as String,
    body: json['body'] as String,
    place: json['place'] as String,
    timeLabel: json['time_label'] as String,
  );

  final String headline;
  final String body;
  final String place;
  final String timeLabel;
}

/// 포춘쿠키 오늘(`GET /fortune/today` · `POST /fortune/today/open`). 하루는 서버가 정한 한국 날짜다.
class FortuneToday {
  const FortuneToday({required this.day, required this.streakDays, required this.note, this.heartsGranted = 0});

  /// 두 응답 모양을 같이 읽는다. GET 에는 `hearts_granted` 가 없어 0 이다.
  factory FortuneToday.fromJson(Object body) {
    final json = body as Map<String, dynamic>;
    final note = json['note'] as Map<String, dynamic>?;
    return FortuneToday(
      day: DateTime.parse(json['day'] as String),
      streakDays: json['streak_days'] as int,
      note: note == null ? null : FortuneNote.fromJson(note),
      heartsGranted: json['hearts_granted'] as int? ?? 0,
    );
  }

  final DateTime day;
  final int streakDays;

  /// 깨기 전이면 null.
  final FortuneNote? note;

  /// 이번 깨기로 받은 하트(0 또는 1). 오늘 이미 깼거나 조회만 했으면 0.
  final int heartsGranted;

  bool get opened => note != null;
}

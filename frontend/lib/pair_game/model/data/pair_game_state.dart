/// 방 머리말의 `pair_game` 상태(서버 `app/chat/pair_game.py` `game_state`).
enum PairGameStatus {
  waitingPartner('waiting_partner'),
  myTurn('my_turn'),
  finished('finished'),
  closed('closed');

  const PairGameStatus(this.wire);

  final String wire;
}

/// 이 방의 우리 통할까? 한 판. 답 내용은 끝난 뒤 **같은 답만** [result] 로 온다.
class PairGameState {
  const PairGameState({
    required this.status,
    required this.startedByMe,
    required this.expiresAt,
    this.result,
  });

  final PairGameStatus status;
  final bool startedByMe;

  /// 시작 + 3일. 둘 다 고르지 않으면 이때 닫힌다.
  final DateTime expiresAt;

  /// [PairGameStatus.finished] 일 때만 있다.
  final PairGameResult? result;

  /// 모르는 상태면 null — 서버가 상태를 늘려도 옛 앱의 방은 깨지지 않고 게임만 안 보인다.
  static PairGameState? fromJson(Map<String, dynamic> json) {
    final status = PairGameStatus.values.where((s) => s.wire == json['status']).firstOrNull;
    if (status == null) {
      return null;
    }
    return PairGameState(
      status: status,
      startedByMe: json['started_by_me'] as bool,
      expiresAt: DateTime.parse(json['expires_at'] as String).toLocal(),
      result: switch (json['result']) {
        final Map<String, dynamic> result => PairGameResult.fromJson(result),
        _ => null,
      },
    );
  }
}

/// 결과 카드 재료. 다른 답은 개수만 안다(5 − [sameCount]).
class PairGameResult {
  const PairGameResult({required this.sameCount, required this.same, required this.myHearts});

  final int sameCount;
  final List<PairGameSame> same;

  /// 이 판으로 **내가** 받은 하트(주간 한도에 걸리면 0 — 사람마다 다르다).
  final int myHearts;

  factory PairGameResult.fromJson(Map<String, dynamic> json) => PairGameResult(
        sameCount: json['same_count'] as int,
        same: (json['same'] as List<dynamic>)
            .map((row) => PairGameSame.fromJson(row as Map<String, dynamic>))
            .toList(),
        myHearts: json['my_hearts'] as int,
      );
}

/// 둘이 같은 답을 고른 질문 한 줄.
class PairGameSame {
  const PairGameSame({
    required this.questionId,
    required this.optionA,
    required this.optionB,
    required this.choice,
  });

  final int questionId;
  final String optionA;
  final String optionB;

  /// `'a'` 또는 `'b'`.
  final String choice;

  factory PairGameSame.fromJson(Map<String, dynamic> json) => PairGameSame(
        questionId: json['question_id'] as int,
        optionA: json['option_a'] as String,
        optionB: json['option_b'] as String,
        choice: json['choice'] as String,
      );
}

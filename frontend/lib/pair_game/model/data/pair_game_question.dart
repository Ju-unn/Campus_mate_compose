/// 우리 통할까? 질문 한 줄(서버 `pair_game_questions`). 「A vs B」 중 하나를 고른다.
class PairGameQuestion {
  const PairGameQuestion({
    required this.id,
    required this.topic,
    required this.optionA,
    required this.optionB,
  });

  final int id;

  /// `date` · `food` · `rest` · `habit` · `love`.
  final String topic;
  final String optionA;
  final String optionB;

  factory PairGameQuestion.fromJson(Map<String, dynamic> json) => PairGameQuestion(
        id: json['id'] as int,
        topic: json['topic'] as String,
        optionA: json['option_a'] as String,
        optionB: json['option_b'] as String,
      );
}

import 'package:campus_mate/chat/model/data/chat_room.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_question.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../chat/model/data/chat_room_test.dart' show roomJson;

Map<String, dynamic> _state(String status, {Object? result}) => {
      'status': status,
      'started_by_me': true,
      'expires_at': '2026-12-15T05:00:00Z',
      'result': result,
    };

void main() {
  test('네 상태를 읽는다', () {
    expect(PairGameState.fromJson(_state('waiting_partner'))!.status, PairGameStatus.waitingPartner);
    expect(PairGameState.fromJson(_state('my_turn'))!.status, PairGameStatus.myTurn);
    expect(PairGameState.fromJson(_state('closed'))!.status, PairGameStatus.closed);

    final finished = PairGameState.fromJson(_state('finished', result: {
      'same_count': 1,
      'same': [
        {'question_id': 301, 'option_a': '바다', 'option_b': '산', 'choice': 'a'},
      ],
      'my_hearts': 5,
    }))!;
    expect(finished.status, PairGameStatus.finished);
    expect(finished.startedByMe, isTrue);
    expect(finished.expiresAt.isAtSameMomentAs(DateTime.parse('2026-12-15T05:00:00Z')), isTrue);
    final result = finished.result!;
    expect(result.sameCount, 1);
    expect(result.myHearts, 5);
    final same = result.same.single;
    expect((same.questionId, same.optionA, same.optionB, same.choice), (301, '바다', '산', 'a'));
  });

  test('모르는 상태(새 서버)면 게임이 없는 것처럼 null — 방이 깨지지 않는다', () {
    expect(PairGameState.fromJson(_state('paused')), isNull);
  });

  test('방 머리말의 pair_game — 없거나 null 이면 null, 있으면 읽는다', () {
    expect(ChatRoom.fromJson(roomJson()).pairGame, isNull);
    expect(ChatRoom.fromJson(roomJson({'pair_game': null})).pairGame, isNull);
    expect(ChatRoom.fromJson(roomJson({'pair_game': _state('my_turn')})).pairGame!.status,
        PairGameStatus.myTurn);
  });

  test('질문 한 줄을 읽는다', () {
    final question = PairGameQuestion.fromJson(
        {'id': 301, 'topic': 'rest', 'option_a': '바다', 'option_b': '산'});

    expect((question.id, question.topic, question.optionA, question.optionB), (301, 'rest', '바다', '산'));
  });
}

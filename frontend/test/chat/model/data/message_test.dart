import 'package:campus_mate/chat/model/data/message.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String kind) => {
      'id': 'msg-1',
      'sender_id': 'p2',
      'body': '우리 통할까? 게임을 시작했어요',
      'kind': kind,
      'created_at': '2026-12-12T05:00:00Z',
    };

void main() {
  test('우리 통할까? 시작 · 결과 줄을 읽고 시스템 줄로 본다', () {
    final start = Message.fromJson(_json('pair_game'))!;
    final result = Message.fromJson(_json('pair_game_result'))!;

    expect(start.kind, MessageKind.pairGame);
    expect(result.kind, MessageKind.pairGameResult);
    expect(start.isSystem, isTrue);
    expect(result.isSystem, isTrue);
  });

  test('모르는 종류는 여전히 건너뛴다(옛 앱 호환과 같은 길)', () {
    expect(Message.fromJson(_json('foo')), isNull);
  });
}

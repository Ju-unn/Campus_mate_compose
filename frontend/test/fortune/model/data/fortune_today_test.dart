import 'package:campus_mate/fortune/model/data/fortune_today.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('깨기 전(GET) 모양은 쪽지 없이 읽는다', () {
    final today = FortuneToday.fromJson({'day': '2026-12-13', 'opened': false, 'streak_days': 0, 'note': null});

    expect(today.day, DateTime(2026, 12, 13));
    expect(today.opened, isFalse);
    expect(today.note, isNull);
    expect(today.streakDays, 0);
    expect(today.heartsGranted, 0);
  });

  test('깬 뒤(POST) 모양은 쪽지와 받은 하트를 읽는다', () {
    final today = FortuneToday.fromJson({
      'day': '2026-12-13',
      'note': {'headline': '한마디', 'body': '설명', 'place': '도서관', 'time_label': '오전 10시 10분'},
      'hearts_granted': 1,
      'streak_days': 3,
    });

    expect(today.opened, isTrue);
    expect(today.note!.headline, '한마디');
    expect(today.note!.body, '설명');
    expect(today.note!.place, '도서관');
    expect(today.note!.timeLabel, '오전 10시 10분');
    expect(today.heartsGranted, 1);
    expect(today.streakDays, 3);
  });
}

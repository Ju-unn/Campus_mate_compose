import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/fortune/model/data/fortune_today.dart';
import 'package:campus_mate/fortune/model/repository/fortune_repository_provider.dart';
import 'package:campus_mate/me/viewmodel/my_profile_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 홈 카드와 깨기 · 결과 화면이 같이 본다 — 깨고 돌아오면 홈 카드가 바로 ② 상태다. 홈 요약처럼 autoDispose 가 아니다 —
/// 홈에 다시 들어올 때 · 앱이 돌아올 때 홈 화면이 [FortuneViewModel.load] 를 다시 부른다(로그아웃하면 ProviderScope 째 새로 생긴다).
final fortuneViewModelProvider = NotifierProvider<FortuneViewModel, FortuneState>(FortuneViewModel.new);

class FortuneState {
  const FortuneState({this.today, this.opening = false, this.failure});

  /// 못 읽었거나 읽는 중이면 null — 홈 카드는 숨는다.
  final FortuneToday? today;

  /// 깨기 요청을 보내고 응답을 기다리는 중.
  final bool opening;

  /// 마지막 읽기 · 깨기 실패. 깨기 실패여도 [today] 는 그대로 둔다(쿠키가 닫힌 채로 남는다).
  final Failure? failure;
}

class FortuneViewModel extends Notifier<FortuneState> {
  @override
  FortuneState build() {
    // 만들자마자 버려졌으면(로그아웃) 읽지 않는다 — 버려진 ref 를 쓰면 던진다.
    Future.microtask(() => ref.mounted ? load() : null);
    return const FortuneState();
  }

  /// 못 읽으면 오늘을 비운다 — 홈 카드가 숨는다(0시를 넘긴 뒤 어제 쪽지를 오늘 것처럼 보이지 않게).
  Future<void> load() async {
    final result = await ref.read(fortuneRepositoryProvider).today();
    if (!ref.mounted) return;
    state = result.when(
      onSuccess: (today) => FortuneState(today: today),
      onFailure: (failure) => FortuneState(failure: failure),
    );
  }

  /// 응답 전에 다시 불러도 요청은 한 번이다.
  Future<void> open() async {
    if (state.opening) return;
    state = FortuneState(today: state.today, opening: true);
    final result = await ref.read(fortuneRepositoryProvider).open();
    if (!ref.mounted) return;
    state = result.when(
      onSuccess: (today) {
        // 하트가 들어왔다 — 홈 칩 · 하트 스토어 · 설정이 읽는 잔액(내 프로필)을 다시 읽게 한다. 0개면 부르지 않는다.
        if (today.heartsGranted > 0) ref.invalidate(myProfileProvider);
        return FortuneState(today: today);
      },
      onFailure: (failure) => FortuneState(today: state.today, failure: failure),
    );
  }
}

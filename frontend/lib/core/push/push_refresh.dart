import 'dart:async';

import 'package:campus_mate/auth/gate/model/data/verification_gate.dart';
import 'package:campus_mate/billing/task/viewmodel/heart_tasks_view_model.dart';
import 'package:campus_mate/chat/viewmodel/conversations_view_model.dart';
import 'package:campus_mate/community/viewmodel/poll_detail_view_model.dart';
import 'package:campus_mate/core/router/verification_gate_listenable_provider.dart';
import 'package:campus_mate/matching/viewmodel/acceptances_view_model.dart';
import 'package:campus_mate/matching/viewmodel/sent_requests_view_model.dart';
import 'package:campus_mate/matching/viewmodel/today_cards_view_model.dart';
import 'package:campus_mate/me/viewmodel/my_profile_provider.dart';
import 'package:campus_mate/notifications/viewmodel/unread_count_provider.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase, ProviderListenable, ProviderOrFamily;

/// 푸시 `data.route` 가 가리키는 화면의 목록을 다시 읽는다. 앱이 켜져 있을 때 받은 알림과,
/// 알림을 눌러 화면을 옮기기 직전에 같이 쓴다 — 옮기기만 하면 백그라운드 동안 낡은 목록이 그대로 남는다.
/// `ref.read` 와 `ProviderContainer.read` 를 둘 다 받는다. [invalidate] 는 `ref.invalidate` · `ProviderContainer.invalidate`
/// — 지금 안 열려 있는 화면의 provider 를 일부러 만들어 읽지 않고, 열려 있는 것만 다시 읽히게 할 때 쓴다.
void refreshForPush(
  T Function<T>(ProviderListenable<T>) read,
  Map<String, dynamic> data, {
  required void Function(ProviderOrFamily provider) invalidate,
  required bool Function(ProviderBase<Object?> provider) exists,
}) {
  switch (data['route']) {
    case 'daily_card':
      unawaited(read(todayCardsViewModelProvider.notifier).refresh());
    case 'acceptances':
      unawaited(read(acceptancesViewModelProvider.notifier).refresh());
    // 매칭 성사 — 수락함에서 그 줄이 빠지고 대화 목록에 방이 생긴다. 내가 보낸 신청이었으면 보낸 신청이 "매칭됨" 이 된다.
    case 'match':
      unawaited(read(acceptancesViewModelProvider.notifier).refresh());
      unawaited(read(sentRequestsViewModelProvider.notifier).refresh());
      unawaited(read(conversationsViewModelProvider.notifier).refresh());
    // 방을 열어 두고 있으면 Realtime 이 이미 줄을 붙였다 — 여기서는 목록만 맞춘다.
    case 'chat':
      unawaited(read(conversationsViewModelProvider.notifier).refresh());
      // 우리 통할까 결과 하트가 채팅 푸시로 온다 — 홈 칩이 옛 값으로 남지 않게.
      invalidate(myProfileProvider);
    // 인증샷 결과(2026-10-18) — 18a 를 이미 보고 있으면 줄 상태(반려 사유 · 완료)와 하트 잔액이 바로 바뀐다.
    // 18a 는 autoDispose 라 안 열려 있으면 이 한 줄은 아무 일도 하지 않고, 들어올 때 새로 읽는다.
    case 'heart_tasks' || 'heart_task_retry':
      invalidate(heartTasksViewModelProvider);
      invalidate(myProfileProvider);
    // 내 O/X 글의 새 댓글(2026-11-10) — 그 글의 상세를 이미 보고 있으면 새 댓글이 붙는다. 상세는 autoDispose 라 안 열려 있으면
    // 이 한 줄은 아무 일도 하지 않고(exists 로 확인 — 일부러 만들어 읽지 않는다), 들어올 때 새로 읽는다.
    // 비우지(invalidate) 않고 그 글 하나의 새 댓글만 읽는다 — 비우면 쓰던 댓글 · 입력줄 · 스크롤 자리가 사라진다.
    // poll_id 를 모르면(없거나 문자열이 아님) 아무것도 하지 않는다.
    case 'poll':
      if (data['poll_id'] case final String id when id.isNotEmpty) {
        final detail = pollDetailViewModelProvider(id);
        if (exists(detail)) unawaited(read(detail.notifier).refreshForNewComment());
      }
    // 졸업생 인증 결과(승인 · 반려) — 화면은 옮기지 않는다([PushRoute] 는 null). 관문만 다시 물으면 AuthRedirect 가
    // 승인이면 3c 로, 반려면 신청 폼으로 옮긴다.
    case 'graduate_verification':
      unawaited(read(verificationGateListenableProvider).refresh());
  }
}

/// 앱이 켜진 채 푸시가 오면 홈 종 배지(안 읽은 알림 수)를 서버 값으로 다시 맞춘다 — 푸시 한 번에 한 번.
/// 서버가 알림함에 한 줄 남기는 일과 푸시는 같은 자리에서 일어나는데, 앱은 홈 진입 · 앱 재개 · 알림함 복귀 때만 읽어 왔다.
///
/// `data` 를 보지 않고 모든 푸시에서 읽는다: 푸시 data 에는 kind 가 없고 route 만 있는데, `route: chat` 은 알림함에 안 남는
/// 새 메시지 · 신뢰 리마인드와 남는 match_made(카톡 아이디 공개)가 함께 쓴다 — 채팅을 빼면 그 배지를 놓친다.
/// 안 남는 알림에서는 같은 수를 한 번 더 읽을 뿐이라 배지는 틀리지 않는다.
/// 로그아웃 상태와 관문이 끝나지 않은 계정은 [refreshOnResume] 과 같이 건너뛴다.
void refreshUnreadForPush(
  T Function<T>(ProviderListenable<T>) read, {
  required bool isAuthenticated,
  required VerificationGate gate,
}) {
  if (!isAuthenticated || gate != VerificationGate.complete) {
    return;
  }
  unawaited(read(unreadCountProvider.notifier).refresh());
}

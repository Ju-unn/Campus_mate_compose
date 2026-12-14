import 'dart:async';
import 'dart:math';

import 'package:campus_mate/chat/model/data/chat_room.dart';
import 'package:campus_mate/chat/model/data/conversation.dart';
import 'package:campus_mate/chat/model/data/message.dart';
import 'package:campus_mate/chat/model/repository/chat_repository.dart';
import 'package:campus_mate/chat/model/repository/chat_repository_provider.dart';
import 'package:campus_mate/chat/view/bubble_report_menu.dart';
import 'package:campus_mate/chat/view/chat_dialogs.dart';
import 'package:campus_mate/chat/view/chat_input_bar.dart';
import 'package:campus_mate/chat/view/chat_intro_card.dart';
import 'package:campus_mate/chat/view/chat_room_menu_sheet.dart';
import 'package:campus_mate/chat/view/chat_time.dart';
import 'package:campus_mate/chat/view/date_divider.dart';
import 'package:campus_mate/chat/view/message_bubble.dart';
import 'package:campus_mate/chat/view/partner_message_row.dart';
import 'package:campus_mate/chat/view/system_message.dart';
import 'package:campus_mate/chat/view/trust_banner.dart';
import 'package:campus_mate/chat/view/trust_gate_sheet.dart';
import 'package:campus_mate/chat/view/trust_reveal_bubble.dart';
import 'package:campus_mate/chat/viewmodel/chat_room_ui_state.dart';
import 'package:campus_mate/chat/viewmodel/chat_room_view_model.dart';
import 'package:campus_mate/chat/viewmodel/conversations_view_model.dart';
import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/widgets/app_bottom_sheet.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/core/l10n/error_text.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/router/app_routes.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_motion.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/pair_game/model/data/pair_game_state.dart';
import 'package:campus_mate/pair_game/view/pair_game_nudge.dart';
import 'package:campus_mate/pair_game/view/pair_game_result_card.dart';
import 'package:campus_mate/pair_game/view/pair_game_room_card.dart';
import 'package:campus_mate/pair_game/view/pair_game_sheet.dart';
import 'package:campus_mate/safety/model/data/report_target.dart';
import 'package:campus_mate/safety/view/safety_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 채팅방(DESIGN.md 화면 14, pen `ioKLk`). 게이트 배너·시트(14b·14f·14g·14h)도 이 화면이 얹는다.
class ChatRoomScreen extends ConsumerStatefulWidget {
  const ChatRoomScreen({required this.matchId, super.key});

  final String matchId;

  @override
  ConsumerState<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends ConsumerState<ChatRoomScreen> {
  final ScrollController _scroll = ScrollController();

  /// 지금 보이는 우리 통할까? 카드(시작 줄 자리 또는 결과 줄 자리 — 한 방 한 판이라 늘 하나). 게임 버튼이 이리로 스크롤한다.
  final GlobalKey _gameCardKey = GlobalKey();

  /// 게임 안내 토스트를 입력줄 위로 올릴 때 입력줄 높이를 잰다(여러 줄을 쓰면 커진다).
  final GlobalKey _inputKey = GlobalKey();
  late final ChatRepository _repository;
  late final ConversationsViewModel _conversations;

  /// 이 화면이 살아 있는 동안 계속 지켜보므로(build 의 watch) 같은 인스턴스다. 닫을 때 쓰려고 잡아 둔다.
  late final ChatRoomViewModel _viewModel;
  late final AppLifecycleListener _lifecycle;
  bool _sheetShown = false;

  /// 시트 시각(`ChatRoom.promptAt`) 경계에 한 번 울린다(백로그 22). 시트는 상태가 바뀔 때만, 배너는 그릴 때만 시각을
  /// 보니 방에 머무는 동안 경계를 넘으면 아무것도 바뀌지 않았다.
  Timer? _reminderTimer;

  /// 차단 요청이 실패했을 때 입력 바 위에 띄우는 한 줄. 이 한 줄뿐이라 뷰모델을 따로 두지 않는다.
  Failure? _safetyError;

  /// 방이 실제로 보이는가 = 앱이 앞에 있고(hide/show) 이 방 위를 다른 화면이 덮지 않았다.
  /// 안 보이는 동안 상대 읽음을 묻지 않고 읽음도 찍지 않는다(카톡식 '1', [ChatRoomViewModel.setVisible]).
  bool _appShown = true;
  bool _routeOnTop = true;

  /// 첫 입장 안내 카드를 펼쳤는가. 목록 칸은 화면 밖으로 나가면 버려지니 화면이 들고 있다 —
  /// 방을 나갔다 들어오면 다시 접힌 채로 시작한다(영속 저장 안 함, 대장 결정 10-17).
  bool _introExpanded = false;

  @override
  void initState() {
    super.initState();
    // 화면을 닫는 순간에는 ref 를 쓸 수 없어 미리 잡아 둔다.
    _repository = ref.read(chatRepositoryProvider);
    _conversations = ref.read(conversationsViewModelProvider.notifier);
    _viewModel = ref.read(chatRoomViewModelProvider(widget.matchId).notifier);
    _scroll.addListener(_loadMoreAtTop);
    // 백그라운드에 있는 동안 온 메시지는 구독으로 오지 않는다 — 돌아오면 다시 읽는다(백로그 18).
    _lifecycle = AppLifecycleListener(
      onResume: _reconnect,
      onHide: () => _syncVisible(appShown: false),
      onShow: () => _syncVisible(appShown: true),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 위에 화면(상대 프로필 · 시트 · 다이얼로그)이 올라오고 내려갈 때마다 다시 불린다.
    _syncVisible(routeOnTop: ModalRoute.isCurrentOf(context) ?? true);
  }

  void _syncVisible({bool? appShown, bool? routeOnTop}) {
    _appShown = appShown ?? _appShown;
    _routeOnTop = routeOnTop ?? _routeOnTop;
    _viewModel.setVisible(_appShown && _routeOnTop);
  }

  @override
  void dispose() {
    _reminderTimer?.cancel();
    _lifecycle.dispose();
    _scroll.dispose();
    // 방을 나가면 상대 읽음 확인 · 읽음 묶음을 바로 멈춘다 — 뷰모델이 버려지기를 기다리지 않는다.
    _viewModel.setVisible(false);
    // 나갈 때 한 번 더 읽음을 찍는다(ERD §4) — 방에서 본 것이 목록에 안 읽은 채로 남지 않게.
    unawaited(_repository.markRead(widget.matchId).then((_) => _conversations.refresh()));
    super.dispose();
  }

  /// 리스트가 `reverse: true` 라 **끝에 닿는 것이 곧 맨 위**다.
  void _loadMoreAtTop() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
      unawaited(ref.read(chatRoomViewModelProvider(widget.matchId).notifier).loadMore());
    }
  }

  DateTime _now() => ref.read(chatRoomNowProvider)();

  void _reconnect() {
    if (mounted) {
      unawaited(_viewModel.reconnect());
    }
  }

  /// 방을 닫는 유일한 길(뒤로가기 · 나가기 뒤). 푸시·매칭 성사에서는 `go` 로 들어와
  /// **스택이 한 장뿐**이라 pop 할 것이 없다 — 그대로 pop 하면 디버그에서 assert 로 걸리고
  /// 릴리스에서는 빈 화면이 남는다. 그때는 대화 목록으로 내려보낸다.
  void _exit() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    GoRouter.maybeOf(context)?.go(AppRoutes.conversations);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatRoomViewModelProvider(widget.matchId));

    ref.listen(chatRoomViewModelProvider(widget.matchId), (previous, next) {
      if (next.hasLeft && previous?.hasLeft != true && context.mounted) {
        _exit();
        return;
      }
      if (next.room != null && !identical(next.room, previous?.room)) {
        _scheduleReminder(next.room!);
      }
      _maybeShowSheet(next);
    });

    final room = state.room;
    return PopScope(
      // 안드로이드 시스템 뒤로가기도 앱바 화살표와 같은 길로 보낸다(백로그 23).
      // 푸시로 연 방은 스택이 한 장이라 그냥 두면 go_router 가 pop 하지 못하고 앱이 닫힌다.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _exit();
        }
      },
      child: _buildRoom(context, state, room),
    );
  }

  Widget _buildRoom(BuildContext context, ChatRoomUiState state, ChatRoom? room) {
    // 제목 · 말풍선 옆 사진 · 14b 버튼이 모두 같은 14c 로 간다. 상대가 나간 방이면 14c 가 404 라 누를 곳이 없다.
    final openPartner = room == null || state.isPartnerGone
        ? null
        : () => context.push('${AppRoutes.partnerProfile}/${room.partner.profileId}');
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(color: AppColors.ink, onPressed: _exit),
        titleSpacing: 0,
        title: room == null ? null : _Title(room: room, onTap: openPartner),
        actions: [
          // pen `QEazm` 48×48 안 ellipsis 22. 누르면 드롭다운이 아니라 바텀시트다(pen `Lgdxu`).
          IconButton(
            icon: const Icon(AppIcons.ellipsis, size: 22, color: AppColors.ink),
            tooltip: context.l10n.commonMore,
            // 방을 못 읽어도 늘 누를 수 있다 — 나가기는 방을 못 읽어도 되어야 한다(main 동작 유지).
            onPressed: () => _openMenu(room?.partner),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (state.isDisconnected)
              TrustBanner(
                isMuted: true,
                icon: AppIcons.circleAlert,
                title: context.l10n.chatBannerDisconnectedTitle,
                caption: context.l10n.chatBannerDisconnectedCaption,
                actionLabel: context.l10n.commonRetry,
                onAction: _reconnect,
              )
            else
              _Banner(state: state, now: _now(), onAccept: _accept),
            Expanded(
              child: _MessageList(
                state: state,
                controller: _scroll,
                intro: state.showsIntroCardAt(_now())
                    ? ChatIntroCard(
                        hours: state.room!.gateHours,
                        askHours: state.room!.askHours,
                        expanded: _introExpanded,
                        onToggle: () => setState(() => _introExpanded = !_introExpanded),
                      )
                    : null,
                onBubbleLongPress: _openBubbleMenu,
                onViewProfile: openPartner,
                gameCardKey: _gameCardKey,
                onJoinGame: room == null ? null : () => unawaited(_playGame(room)),
              ),
            ),
            if ((_safetyError ?? state.error) != null) _ErrorLine(failure: (_safetyError ?? state.error)!),
            if (state.isPartnerGone)
              _PartnerGoneNotice(onLeave: _leave)
            else ...[
              // 새 방 안내 줄(pen `Pa9KQ`): 메시지가 3개 쌓이기 전 · 게임이 없을 때만. 누르면 게임 버튼과 같다.
              if (room != null && room.pairGame == null && !state.isLoading && state.messages.length < 3)
                PairGameNudge(onTap: () => unawaited(_openGame(room))),
              ChatInputBar(
                key: _inputKey,
                isSending: state.isSending,
                onSend: _viewModel.send,
                onGame: room == null ? null : () => unawaited(_openGame(room)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 방을 새로 읽을 때마다 경계 Timer 를 다시 맞춘다. 이미 지난 경계면 걸지 않는다 —
  /// 그때는 [_maybeShowSheet] 가 바로 판단한다.
  void _scheduleReminder(ChatRoom room) {
    _reminderTimer?.cancel();
    final wait = room.promptAt.difference(_now());
    if (wait <= Duration.zero) {
      return;
    }
    _reminderTimer = Timer(wait, () {
      if (!mounted) {
        return;
      }
      setState(() {});
      _maybeShowSheet(ref.read(chatRoomViewModelProvider(widget.matchId)));
    });
  }

  /// 시트 시각(`ChatRoom.promptAt`)이 지났고 아직 수락하지 않았으면 **방에 들어올 때마다** 시트가 뜬다(설계 §2.5).
  void _maybeShowSheet(ChatRoomUiState state) {
    if (_sheetShown || state.stageAt(_now()) != TrustGateStage.sheet) {
      return;
    }
    _sheetShown = true;
    final deadlineAt = state.room!.gate.deadlineAt;
    final gateHours = state.room!.gateHours;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      await showAppBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        // 16e-1 에서 바꾸고 돌아오면 방을 다시 읽는다 — 시트는 떠 있는 채로 새 아이디를 보여 준다.
        builder: (sheetContext) => Consumer(
          builder: (_, sheetRef, _) => TrustGateSheet(
            deadlineAt: deadlineAt,
            gateHours: gateHours,
            myKakaoId: sheetRef.watch(chatRoomViewModelProvider(widget.matchId).select((s) => s.room?.myKakaoId)),
            onChangeKakaoId: _changeKakaoId,
            onAccept: () {
              Navigator.of(sheetContext).pop();
              // 시트는 확인 다이얼로그를 거치지 않는다 — 공유할 아이디까지 보여 준 시트가
              // 이미 확인 절차다(pen `p0XJA6` 에 다이얼로그가 없다). 14g 배너는 그대로 한 번 더 묻는다.
              unawaited(_viewModel.acceptTrust());
            },
            onLeave: () {
              Navigator.of(sheetContext).pop();
              unawaited(_leave());
            },
          ),
        ),
      );
      // 스와이프로 닫든 버튼으로 닫든 14h 배너로 바뀐다.
      _viewModel.dismissSheet();
    });
  }

  /// 우리 통할까? 게임 버튼 · 안내 줄(설계 §6): 게임이 없으면 시트, 내 차례면 바로 문제 화면,
  /// 그 밖(기다리는 중 · 끝남 · 닫힘)은 그 카드로 스크롤한다(31-④ 모양은 pen 에 없어 마스터 그대로, 대장 결정 5).
  /// 이 세 상태는 왜 열리지 않는지 안내 토스트도 띄운다(info 아이콘 = pen Toast `I8UOWm`, 두 줄 가운데 · 입력줄 위, 대장 결정 12-13).
  Future<void> _openGame(ChatRoom room) async {
    switch (room.pairGame?.status) {
      case null:
        final start = await showAppBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          builder: (_) => PairGameSheet(matchId: widget.matchId),
        );
        if (start == true && mounted) {
          await _playGame(room);
        }
      case PairGameStatus.myTurn:
        await _playGame(room);
      case final PairGameStatus status:
        final l10n = context.l10n;
        showSafetyToast(
          ScaffoldMessenger.of(context),
          switch (status) {
            PairGameStatus.finished => l10n.pairGameToastFinished,
            PairGameStatus.closed => l10n.pairGameToastClosed,
            _ => l10n.pairGameToastWaiting(nickname: room.partner.nickname),
          },
          icon: AppIcons.info,
          textAlign: TextAlign.center,
          // 입력줄은 방 SafeArea 안이라 잰 높이에 아래 안전 영역이 없다 — 그대로 올린다.
          bottomInset: _inputKey.currentContext?.size?.height ?? 0,
        );
        await _scrollToGameCard();
    }
  }

  /// 문제 화면. 답을 다 보냈거나 보낸 답이 409(상대가 먼저 시작 · 그새 만료 · 이미 보냄)로 버려졌으면(true) 머리말을 다시 읽어 카드를 바꾼다.
  /// 중간에 뒤로 오면(null) 아무것도 저장되지 않았으니 다시 읽지 않는다.
  Future<void> _playGame(ChatRoom room) async {
    final played = await context.push<bool>(
      '${AppRoutes.chatRoom}/${widget.matchId}${AppRoutes.pairGame}',
      extra: room.partner.nickname,
    );
    if (played == true && mounted) {
      await _viewModel.refreshRoom();
    }
  }

  /// 카드가 화면에서 멀면 목록이 아직 만들지 않았다 — 한 화면씩 위(옛 줄)로 밀며 찾고(최대 20번), 찾으면 가운데로 옮긴다.
  Future<void> _scrollToGameCard() async {
    for (var step = 0; step < 20 && _gameCardKey.currentContext == null && _scroll.hasClients; step++) {
      final position = _scroll.position;
      if (position.pixels >= position.maxScrollExtent) {
        break;
      }
      _scroll.jumpTo(min(position.pixels + position.viewportDimension, position.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) {
        return;
      }
    }
    final card = _gameCardKey.currentContext;
    if (card == null || !card.mounted) {
      return;
    }
    await Scrollable.ensureVisible(
      card,
      alignment: 0.5,
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : AppMotion.standard,
      curve: AppMotion.standardCurve,
    );
  }

  /// 14f "변경" → 16e-1. 시트 위에 올리고, 저장하고 돌아왔을 때만(true) 방을 다시 읽는다.
  /// 방 머리말만 따로 읽는 공개 길이 없어 앱 복귀 때와 같은 [ChatRoomViewModel.reconnect] 를 쓴다.
  Future<void> _changeKakaoId() async {
    final saved = await context.push<bool>(AppRoutes.kakaoIdSettings);
    if (saved == true && mounted) {
      await _viewModel.reconnect();
    }
  }

  Future<void> _accept() async {
    if (!await confirmTrustAccept(context)) {
      return;
    }
    await _viewModel.acceptTrust();
  }

  /// 앱바 메뉴의 "나가기" 와 시트의 "거절하고 나가기" 가 **같은 다이얼로그·같은 호출**을 쓴다(결정 11).
  Future<void> _leave() async {
    if (!await confirmLeaveChat(context)) {
      return;
    }
    await _viewModel.leave();
  }

  /// ⋯ 바텀시트(pen `Lgdxu`). 지난 차단 실패 문구는 다음 동작을 고르면 지운다.
  /// [partner] 가 null 이면(방을 못 읽었다) 시트에 신고 · 차단 줄이 없어 나가기와 취소만 돌아온다.
  Future<void> _openMenu(ChatPartner? partner) async {
    setState(() => _safetyError = null);
    final action = await showChatRoomMenuSheet(context, canTargetPartner: partner != null);
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case ChatRoomMenuAction.report:
        await reportThenLeave(context, ref, ReportTarget.profile(partner!.profileId));
      case ChatRoomMenuAction.block:
        await _block(partner!);
      case ChatRoomMenuAction.leave:
        await _leave();
    }
  }

  /// 상대 말풍선 롱프레스(pen `I8fOcN`) → 팝업 "이 메시지 신고" → 신고 시트.
  Future<void> _openBubbleMenu(BuildContext bubbleContext, Message message) async {
    if (!await showBubbleReportMenu(bubbleContext, message) || !mounted) {
      return;
    }
    await reportThenLeave(context, ref, ReportTarget.message(message.id));
  }

  /// 14e 확인 → 차단 → 대화 목록(14c 와 같은 흐름). 실패하면 방에 남아 입력 바 위 한 줄로 알린다.
  Future<void> _block(ChatPartner partner) async {
    final failure = await blockThenLeave(
      context,
      ref,
      profileId: partner.profileId,
      nickname: partner.nickname,
    );
    if (failure != null && mounted) {
      setState(() => _safetyError = failure);
    }
  }
}

/// 앱바 가운데(pen `I1aI3M`). 통과하면 아바타가 실사진으로 바뀐다 — 그 순간만 `{motion.emphasis}`.
/// 누르면 상대 소개(14c)로 간다([onTap] null = 상대가 나간 방, 누를 수 없다).
class _Title extends StatelessWidget {
  const _Title({required this.room, required this.onTap});

  final ChatRoom room;
  final VoidCallback? onTap;

  /// pen `I1aI3M` 아바타 지름.
  static const double _faceSize = 32;

  @override
  Widget build(BuildContext context) {
    final url = room.partnerFaceUrl();
    final title = Row(
      children: [
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : AppMotion.emphasis,
          switchInCurve: AppMotion.emphasisCurve,
          child: PartnerFace(key: ValueKey(url), url: url, size: _faceSize),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            room.partner.nickname,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.navTitle.copyWith(color: AppColors.ink),
          ),
        ),
      ],
    );
    final open = onTap;
    if (open == null) {
      return title;
    }
    return Semantics(
      button: true,
      label: context.l10n.chatPartnerProfileOpen(nickname: room.partner.nickname),
      excludeSemantics: true,
      onTap: open,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: open, child: title),
    );
  }
}

/// 헤더 아래 배너. 어느 것이 뜨는지는 [ChatRoomUiState.stageAt] 한 곳에서 정한다.
class _Banner extends StatelessWidget {
  const _Banner({required this.state, required this.now, required this.onAccept});

  final ChatRoomUiState state;

  /// 화면이 그리는 순간의 시각. 경계를 넘을 때 화면이 다시 그려 이 값이 바뀐다(백로그 22).
  final DateTime now;
  final Future<void> Function() onAccept;

  @override
  Widget build(BuildContext context) {
    final room = state.room;
    if (room == null) {
      return const SizedBox.shrink();
    }
    switch (state.stageAt(now)) {
      case TrustGateStage.preAccept:
        return TrustBanner(
          title: context.l10n.chatBannerPreAcceptTitle,
          caption: context.l10n.chatBannerPreAcceptCaption(askHours: room.askHours, hours: room.gateHours),
          actionLabel: context.l10n.chatAccept,
          onAction: () => unawaited(onAccept()),
        );
      case TrustGateStage.waiting:
        return CountdownBuilder(
          deadlineAt: room.gate.deadlineAt,
          builder: (context, remaining) => TrustBanner(
            title: context.l10n.chatBannerWaitingTitle,
            caption: context.l10n.chatBannerWaitingCaption(countdown: countdownLabel(remaining)),
          ),
        );
      case TrustGateStage.ending:
        return CountdownBuilder(
          deadlineAt: room.gate.deadlineAt,
          builder: (context, remaining) => TrustBanner(
            isMuted: true,
            title: context.l10n.chatBannerEndingTitle(remaining: coarseRemainingLabel(context.l10n, remaining)),
            caption: context.l10n.chatBannerEndingCaption,
          ),
        );
      // 시트가 뜨는 중이거나(sheet), 통과했거나(revealed), 상대가 나갔거나(none) —
      // 셋 다 헤더 아래에 배너를 얹지 않는다.
      case TrustGateStage.sheet:
      case TrustGateStage.revealed:
      case TrustGateStage.none:
        return const SizedBox.shrink();
    }
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.state,
    required this.controller,
    required this.intro,
    required this.onBubbleLongPress,
    required this.onViewProfile,
    required this.gameCardKey,
    required this.onJoinGame,
  });

  final ChatRoomUiState state;
  final ScrollController controller;

  /// 첫 입장 안내 카드. 보일 조건이 아니면 null([ChatRoomUiState.showsIntroCardAt]).
  final Widget? intro;

  /// 상대 텍스트 말풍선을 길게 눌렀을 때. 말풍선 자리를 잴 수 있게 그 말풍선의 context 를 넘긴다.
  final void Function(BuildContext bubbleContext, Message message) onBubbleLongPress;

  /// 14b 카드의 "상대 프로필 보기" · 말풍선 옆 사진. 상대가 나간 방이면 null(14c 가 404).
  final VoidCallback? onViewProfile;

  /// 우리 통할까? 카드에 붙이는 키(게임 버튼이 스크롤할 곳).
  final GlobalKey gameCardKey;

  /// 「나도 하기」 카드 버튼. 방을 못 읽었으면 null.
  final VoidCallback? onJoinGame;

  @override
  Widget build(BuildContext context) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final room = state.room;
    if (room == null) {
      return const SizedBox.shrink();
    }
    final items = _items(context.l10n, room);
    if (items.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(AppSpacing.lg), child: _EmptyHint()));
    }
    final showsIntro = _showsIntro;
    // 카드가 보이는 방은 짧을 때 목록을 위로 붙인다(대장 결정 B, pen PI7Kg) — 안 보이는 방은 shrinkWrap 이 꺼져
    // 목록이 자리를 다 차지하므로 예전처럼 아래(최신)부터 쌓인다. 화면을 넘으면 어느 쪽이든 아래부터 보인다.
    return Align(
      alignment: Alignment.topCenter,
      child: ListView.separated(
        controller: controller,
        // 아래가 최신이다. 새 줄이 와도 스크롤을 붙잡고 있을 필요가 없다.
        reverse: true,
        shrinkWrap: showsIntro,
        // pen PI7Kg 목록 안쪽 사방 16. 카드가 없는 방은 종전 값 그대로(세로 12).
        padding: showsIntro
            ? const EdgeInsets.all(AppSpacing.md)
            : const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        itemCount: items.length,
        // index 번 줄(아래) 과 그 위 줄 사이. 같은 분 묶음 안은 4(pen `mmtWq` gap 4). 맨 위 카드 바로 아래는 pen 14.
        separatorBuilder: (context, index) => SizedBox(
          height: showsIntro && index == items.length - 2
              ? _introGap
              : (items[index].joinsAbove ? AppSpacing.xxs : AppSpacing.xs),
        ),
        itemBuilder: (context, index) => items[index].child,
      ),
    );
  }

  /// pen PI7Kg 목록 항목 사이 14(카드 ↔ 빈 방 문구 · 첫 줄). 간격 토큰(12 · 16) 사이 값이다.
  /// 메시지 줄 사이는 종전 8 그대로다(pen 14 와의 차이는 DESIGN §8.6 의 후속 항목).
  static const double _introGap = 14;

  /// 안내 카드를 실제로 끼우는가 — 대화의 맨 처음(첫 메시지보다 위)이라 맨 앞 줄까지 읽었을 때만.
  /// 이때 카드는 늘 목록의 마지막(맨 위) 칸이다 — 이전 페이지가 없으니 더 읽기 스피너도 없다.
  bool get _showsIntro => intro != null && !state.hasMore;

  /// 오래된 것부터 쌓고 마지막에 뒤집는다 — `reverse: true` 리스트는 0번이 맨 아래다.
  List<_ListItem> _items(AppLocalizations l10n, ChatRoom room) {
    final messages = state.messages;
    final items = <_ListItem>[];
    // 14b 카드는 메시지가 아니라 `matches.trust_passed_at` 에서 나온다 — 줄로 저장하지 않는다.
    // 상대가 나갔거나 나를 차단한 방(앱에는 둘 다 "나간 방")에는 통째로 그리지 않는다 — 서버가 아이디 · 실사진을
    // 내리지 않아 "아직 등록하지 않았어요" 로 잘못 읽히고, 14c 도 404 다(사용자 결정 09-27).
    // 나간 방이면 onViewProfile 이 null 이다(화면이 상대 소개 길을 막는다).
    final open = onViewProfile;
    final reveal = room.gate.passed && !state.isPartnerGone && open != null
        ? TrustRevealBubble(kakaoId: room.kakaoId, onViewProfile: open)
        : null;
    final revealIndex = _revealIndex(messages, state.revealAnchorAt);
    // 카드가 끼면 묶음이 끊긴다 — 카드 앞 줄도 자기 시각을 보인다.
    bool joinsAbove(int index) =>
        index > 0 && index < messages.length && index != revealIndex && _sameMinuteRun(l10n, messages[index - 1], messages[index]);
    // 안내 카드는 대화의 맨 처음(첫 메시지보다 위)이다. 빈 방 문구는 그 아래(폭 = 카드 폭, 가운데 정렬).
    if (_showsIntro) {
      items.add((child: intro!, joinsAbove: false));
      if (messages.isEmpty) {
        items.add((child: const _EmptyHint(), joinsAbove: false));
      }
    }
    DateTime? lastDay;
    for (var index = 0; index < messages.length; index++) {
      final message = messages[index];
      // 날짜가 바뀌는 줄이면 구분선도 카드 뒤로 간다 — 카드는 통과한 날에 속한다.
      if (reveal != null && index == revealIndex) {
        items.add((child: reveal, joinsAbove: false));
      }
      final day = DateUtils.dateOnly(message.createdAt);
      if (day != lastDay) {
        items.add((child: DateDivider(date: message.createdAt), joinsAbove: false));
        lastDay = day;
      }
      items.add((
        child: _bubble(l10n, room, message, showTime: !joinsAbove(index + 1), startsRun: !joinsAbove(index)),
        joinsAbove: joinsAbove(index),
      ));
    }
    if (reveal != null && revealIndex == messages.length) {
      items.add((child: reveal, joinsAbove: false));
    }
    if (state.isLoadingMore) {
      items.insert(0, (child: const Center(child: CircularProgressIndicator()), joinsAbove: false));
    }
    return items.reversed.toList();
  }

  /// 14b 카드는 그 시각보다 늦은 첫 줄 **앞**에 끼운다. 그런 줄이 없거나 통과 시각을 모르면
  /// (passed_at 을 내리기 전 서버) 대화 끝이다 = [messages] 의 길이.
  static int _revealIndex(List<Message> messages, DateTime? revealAt) {
    if (revealAt == null) {
      return messages.length;
    }
    final index = messages.indexWhere((message) => message.createdAt.isAfter(revealAt));
    return index < 0 ? messages.length : index;
  }

  /// 같은 사람이 같은 분에 보낸 연속 말풍선(pen `RvjRp` 메모 · `mmtWq`): 시각은 마지막 줄에만, 사이 4.
  /// "같은 분" 은 화면에 찍히는 시각("오후 2:15")이 같다는 뜻이다. 시스템 줄은 묶지 않는다.
  static bool _sameMinuteRun(AppLocalizations l10n, Message above, Message below) =>
      !above.isSystem &&
      !below.isSystem &&
      above.senderId == below.senderId &&
      DateUtils.isSameDay(above.createdAt, below.createdAt) &&
      timeLabel(l10n, above.createdAt) == timeLabel(l10n, below.createdAt);

  /// 우리 통할까? 시작 줄 · 결과 줄 자리(값표 6). 카드는 방 머리말 `pair_game` 상태로 그린다 — 한 방 한 판(DB unique)이라
  /// 두 줄 모두 방에 하나뿐이고, 카드도 둘 중 한 자리에만 선다. 머리말이 아직 모르면 서버 글자 줄만 둔다.
  Widget _gameSlot(AppLocalizations l10n, ChatRoom room, Message message) {
    final game = room.pairGame;
    final result = game?.result;
    if (message.kind == MessageKind.pairGameResult) {
      // 29-C ⑥ `KuSg7` 결과 카드
      return game?.status == PairGameStatus.finished && result != null
          ? _cardSlot(PairGameResultCard(result: result))
          : SystemMessage(body: message.body);
    }
    final join = onJoinGame;
    final card = switch (game?.status) {
      // 31-⑦ `claxu`: 끝난 판의 시작 줄 자리는 「결과는 아래에 있어요」 만.
      PairGameStatus.finished => SystemMessage(body: l10n.pairGameResultBelow),
      // 29-C ④ · ⑤: 시작 줄 → 12 → 카드(가운데).
      PairGameStatus.waitingPartner => _cardSlot(
          PairGameWaitingCard(partnerNickname: room.partner.nickname),
          above: SystemMessage(body: message.body),
        ),
      PairGameStatus.myTurn when join != null => _cardSlot(
          PairGameJoinCard(partnerNickname: room.partner.nickname, onJoin: join),
          above: SystemMessage(body: message.body),
        ),
      PairGameStatus.closed => _cardSlot(const PairGameClosedCard(), above: SystemMessage(body: message.body)),
      _ => null,
    };
    return card ?? SystemMessage(body: message.body);
  }

  /// 카드 칸 위아래 4 = 목록 간격 8 과 더해 pen Messages 간격 12.
  Widget _cardSlot(Widget card, {Widget? above}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Column(
        spacing: AppSpacing.sm,
        children: [?above, Center(child: KeyedSubtree(key: gameCardKey, child: card))],
      ),
    );
  }

  /// [startsRun] = 위 줄과 같은 분 묶음이 아니다 → 상대 줄이면 사진 · 닉네임을 붙인다(카카오톡처럼, pen `H9vQHd`).
  Widget _bubble(AppLocalizations l10n, ChatRoom room, Message message, {required bool showTime, required bool startsRun}) {
    if (message.kind == MessageKind.pairGame || message.kind == MessageKind.pairGameResult) {
      return _gameSlot(l10n, room, message);
    }
    if (message.isSystem) {
      return SystemMessage(body: message.body);
    }
    // 내 id 를 따로 들고 다니지 않는다 — 상대가 아니면 내 것이다.
    if (message.senderId != room.partner.profileId) {
      return MessageBubble(
        message: message,
        isMine: true,
        isUnread: state.isUnreadByPartner(message),
        showTime: showTime,
      );
    }
    // 신고 메뉴는 상대 말풍선에만 있다(pen `I8fOcN`). Builder 로 이 말풍선 행의 context 를 잡는다 —
    // 사진 · 닉네임 바깥이라 팝업이 다시 그리는 말풍선 자리와 맞는다.
    final bubble = Builder(
      builder: (bubbleContext) => MessageBubble(
        message: message,
        isMine: false,
        showTime: showTime,
        onLongPress: () => onBubbleLongPress(bubbleContext, message),
      ),
    );
    if (!startsRun) {
      return PartnerMessageRow.continued(bubble: bubble);
    }
    return PartnerMessageRow.first(
      nickname: room.partner.nickname,
      photoUrl: room.partnerFaceUrl(),
      onOpenProfile: onViewProfile,
      bubble: bubble,
    );
  }
}

/// 목록 한 칸. [joinsAbove] 면 바로 위 줄과 같은 분 묶음이라 간격이 4로 좁다.
typedef _ListItem = ({Widget child, bool joinsAbove});

/// 빈 방 문구(pen PI7Kg: 16/400 1.6 muted · 가운데 정렬). 안내 카드가 있으면 목록 안 카드 아래(폭 = 카드 폭),
/// 없으면 목록 자리 가운데에 안쪽 24 를 두고 놓인다(종전 그대로).
class _EmptyHint extends StatelessWidget {
  const _EmptyHint();

  @override
  Widget build(BuildContext context) {
    return Text(
      context.l10n.chatEmptyHint,
      textAlign: TextAlign.center,
      style: AppTypography.body.copyWith(color: AppColors.muted),
    );
  }
}

/// 상대가 나간 방의 입력 바 자리(결정 7 · 10, pen 14g `z5ULI` `EyXt8`): 안내 위, "채팅방 나가기" 아래.
/// **비활성 입력칸을 남겨 두지 않는다.** 눌러도 아무 일 없는 칸이 제일 나쁘다. 나가기는 ⋯ 메뉴와 같은 길이다.
class _PartnerGoneNotice extends StatelessWidget {
  const _PartnerGoneNotice({required this.onLeave});

  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    // pen EyXt8 #F7F7F7 · 여백 [16,16,28,16] · 간격 12.
    return ColoredBox(
      color: AppColors.surfaceSoft,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.sm,
            children: [
              // pen cCeY1 #FFF0F2 r12 여백 14 — 문구 14 / 보통 / #3F3F3F / 1.5.
              DecoratedBox(
                decoration: BoxDecoration(color: AppColors.primaryWash, borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    context.l10n.chatPartnerGoneNotice,
                    style: AppTypography.bodySmall.copyWith(color: AppColors.body, height: 1.5),
                  ),
                ),
              ),
              // pen eGGuN 52 · #FF385C · r14 · 16/700 흰 = AppButton 기본.
              AppButton(label: context.l10n.chatLeaveRoom, onPressed: onLeave),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.failure});

  final Failure failure;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xxs),
      child: Text(
        context.errorText(failure),
        textAlign: TextAlign.center,
        style: AppTypography.bodySmall.copyWith(color: AppColors.error),
      ),
    );
  }
}

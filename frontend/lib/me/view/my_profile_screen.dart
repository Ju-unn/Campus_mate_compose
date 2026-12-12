import 'package:campus_mate/billing/store/view/heart_balance_chip.dart';
import 'package:campus_mate/common/widgets/app_bottom_nav.dart';
import 'package:campus_mate/common/widgets/app_toast.dart';
import 'package:campus_mate/common/widgets/glass_bottom_nav.dart';
import 'package:campus_mate/core/l10n/error_text.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/router/app_routes.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/friend_review/view/my_friend_reviews_section.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/me/model/data/my_profile.dart';
import 'package:campus_mate/me/view/me_load_error.dart';
import 'package:campus_mate/me/view/me_toast.dart';
import 'package:campus_mate/me/view/profile_entry_row.dart';
import 'package:campus_mate/me/view/profile_hero.dart';
import 'package:campus_mate/me/viewmodel/avatar_regen_pick_view_model.dart' show openMyProfileScreens;
import 'package:campus_mate/me/viewmodel/my_profile_provider.dart';
import 'package:campus_mate/profile/avatar/viewmodel/avatar_generation_ui_state.dart';
import 'package:campus_mate/profile/avatar/viewmodel/avatar_generation_view_model.dart';
import 'package:campus_mate/referral/view/invite_friends_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 화면 15 내 프로필(pen `nkFJV`). 히어로(`l8p6X`) → 친구 초대(16i) → 입구 두 줄(15-4 · 15-5) → 지인 리뷰 칸(20c · 20e). 실사진 · 기본 정보 · 선호 조건 ·
/// 자기소개는 15-5 프로필 편집(`profile_manage_screen.dart`)으로 옮겼다(계획서 2026-09-28-me-profile.md N1).
/// 앱바 톱니가 설정(16)으로 가는 유일한 문이다(DESIGN §9 화면 15).
///
/// 히어로 알약이 15b 시트를 열고 다시 만들기를 맡긴다. 만드는 동안 알약을 끄고(15-2) 변환 중 안내를, 실패하면 15-3
/// 안내를 띄우고, 완성되면 내 프로필을 다시 읽는다(새 그림 · 잔액 · 비용). 뷰모델은 온보딩(04-3 · 05-12)과 같이 쓴다.
class MyProfileScreen extends ConsumerStatefulWidget {
  const MyProfileScreen({super.key});

  @override
  ConsumerState<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends ConsumerState<MyProfileScreen> with MeToastHost<MyProfileScreen> {
  /// 15-2 `fLkE8` — 04-3 토스트와 같은 도는 표시(loader-circle 16 자리). 만드는 동안 계속 떠 있다.
  static AppToast _generatingToast(AppLocalizations l10n) => AppToast(
        leading: const CircularProgressIndicator(strokeWidth: 2, color: AppColors.onInk),
        label: l10n.meProfileGeneratingToast,
      );

  /// 15-3 `k110R`(C7) — 하트는 완성된 뒤에만 빠진다(T2).
  static AppToast _failedToast(AppLocalizations l10n) => AppToast(
        leading: const Icon(AppIcons.alertTriangle, size: 16, color: AppColors.onInk),
        label: l10n.meProfileAvatarFailedToast,
      );

  late final AvatarGenerationViewModel _avatar;

  /// 상점이 열려 있는 동안 "+" 를 또 눌러도(같은 프레임의 연타 포함) 상점을 한 겹만 쌓는다(홈 `_openHeartStore` 와 같다).
  bool _openingStore = false;

  /// 하트 칩의 "+" → 하트 상점. 상점에서 돌아오면 잔액을 다시 읽는다 — 다시 읽는 동안 본문은 앞 값을 그대로 보인다.
  Future<void> _openHeartStore() async {
    if (_openingStore) return;
    _openingStore = true;
    try {
      await context.push(AppRoutes.heartStore);
    } finally {
      _openingStore = false;
    }
    if (mounted) ref.invalidate(myProfileProvider);
  }

  @override
  void initState() {
    super.initState();
    openMyProfileScreens++;
    // 화면을 닫는 순간에는 ref 를 쓸 수 없어 미리 잡아 둔다(05-12 와 같은 방식).
    _avatar = ref.read(avatarGenerationViewModelProvider.notifier);
    // 만드는 중에 떠났다 돌아왔으면 멈춘 폴링을 다시 잇는다(Review Focus 3). idle 에서 부르면 "기다리는 중" 으로 보고
    // 계속 묻기 시작하므로 만드는 중일 때만.
    if (ref.read(avatarGenerationViewModelProvider).isGenerating) {
      Future.microtask(_avatar.refreshStatus);
    }
  }

  @override
  void dispose() {
    // 뷰모델은 화면보다 오래 산다(온보딩과 같이 쓴다) — 떠나는 쪽이 직접 끊는다.
    _avatar.stopPolling();
    openMyProfileScreens--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(avatarGenerationViewModelProvider, _onAvatarChanged);
    final isGenerating = ref.watch(avatarGenerationViewModelProvider.select((state) => state.isGenerating));
    return Scaffold(
      // 유리 내비(pen `xtj0K`) 뒤로 본문이 이어진다 — 아래 여백은 본문 MediaQuery padding.bottom(알약 + 띄움 + safe area).
      extendBody: true,
      // pen `hwVQB` — 09b 첫 화면과 같은 관례: 제목 x20, 톱니 48 뒤 오른쪽 여백 8.
      appBar: AppBar(
        titleSpacing: 20,
        // 홈 앱바와 같다 — 제목은 칩 · 톱니가 쓰고 남는 폭을 차지하고, 글자를 키워 모자라면 줄이지 자르지 않는다("+" 로 칩이 22 넓어졌다).
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(context.l10n.meProfileTitle, style: AppTypography.navTitle.copyWith(color: AppColors.ink)),
        ),
        actions: [
          // 하트 잔액 칩 `MjtQA` — 톱니 바로 왼쪽, 사이 4(띠 오른쪽 끝 x300 · 톱니 x304). 칩은 잔액을 읽는 동안 · 못 읽으면 자리째 숨는다.
          // 사용자 요청(2026-10-12 "나 탭에도 위에 하트 잔여 및 + 버튼을 넣어줘, 메인탭처럼")으로 홈(`ihX4y`)처럼 "+" 를 켜고 하트 상점으로 간다.
          // pen `MjtQA` 는 아직 "+" 없음(81×44) — pen 동기화 필요.
          HeartBalanceChip(showPlus: true, onPlus: _openHeartStore),
          const SizedBox(width: AppSpacing.xxs),
          IconButton(
            tooltip: context.l10n.meProfileSettingsTooltip,
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            icon: const Icon(AppIcons.settings, size: 22, color: AppColors.ink),
            onPressed: () => context.push(AppRoutes.settings),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      bottomNavigationBar: const GlassBottomNav(current: AppTab.me),
      // 토스트는 한 번에 하나 — 만드는 동안은 변환 중 안내가 자리를 쥔다(그동안 알약이 꺼져 다른 안내가 생길 길이 없다).
      // 알약 자리는 Scaffold 가 **본문** MediaQuery 에 넣는다 — 화면 context(Scaffold 위)에서는 safe area 뿐이라 본문 안에서 읽는다.
      body: MeToastLayer(
        toast: isGenerating ? _generatingToast(context.l10n) : timedToast,
        child: Builder(builder: (bodyContext) => _body(isGenerating, MediaQuery.paddingOf(bodyContext).bottom)),
      ),
    );
  }

  /// 불러오는 중·실패는 pen 에 없는 상태다 — 가운데 로딩 / [MeLoadError](15-4 · 15-5 와 같은 모양, 계획서 N9).
  /// [navInset] 은 유리 내비 알약 자리(알약 + 띄움 + safe area).
  Widget _body(bool isGenerating, double navInset) {
    void retry() => ref.invalidate(myProfileProvider);
    // 본문이 유리 내비 뒤까지 이어진다 — 목록이 아닌 상태는 알약 자리를 비우고 그 위 영역 가운데에 둔다.
    Widget aboveNav(Widget child) => Padding(padding: EdgeInsets.only(bottom: navInset), child: child);
    return ref.watch(myProfileProvider).when(
          loading: () => aboveNav(const Center(child: CircularProgressIndicator())),
          error: (error, stackTrace) => aboveNav(MeLoadError(onRetry: retry)),
          data: (result) => result.when(
            onSuccess: (profile) => _ProfileContent(
              profile: profile,
              // 15-2 `EAqjZ` — 만드는 동안 알약은 꺼진다.
              onRegenerate: isGenerating ? null : () => context.push(AppRoutes.myAvatarRegen),
            ),
            onFailure: (_) => aboveNav(MeLoadError(onRetry: retry)),
          ),
        );
  }

  /// 만드는 중이 끝난 순간만 본다. 완성 → 새 그림 · 잔액 · 비용을 다시 읽는다. 실패 → 15-3 안내, 단 등록 자체가
  /// 거절돼 서버 문구가 있으면(402 — 시트를 연 사이 잔액이 줄었을 때 등) 그 문구를 같은 자리 · 모양으로.
  void _onAvatarChanged(AvatarGenerationUiState? previous, AvatarGenerationUiState next) {
    if (previous?.isGenerating != true || next.isGenerating) return;
    final error = next.error;
    switch (next.status) {
      case AvatarGenerationStatus.ready || AvatarGenerationStatus.fallback:
        ref.invalidate(myProfileProvider);
      case AvatarGenerationStatus.failed:
        showTimedToast(error == null ? _failedToast(context.l10n) : _alertToast(context.errorText(error)));
      default:
        break;
    }
  }

  static AppToast _alertToast(String message) =>
      AppToast(leading: const Icon(AppIcons.alertTriangle, size: 16, color: AppColors.onInk), label: message);
}

/// 본문 — 히어로 자리 `nrcYh`(위 8 · 좌우 16) → 히어로 → 44 → 친구 초대(`Gs6uV`) → 32 → 입구 두 줄(`sx7MA`, 사이 12) → 32 →
/// 지인 리뷰 칸(`Cux1p`) → 아래 40. 친구 초대 줄은 판 t5dirr 화면 `BU4tF`(본문 `f1q8p` gap 32)에서 더했다.
class _ProfileContent extends StatelessWidget {
  const _ProfileContent({required this.profile, required this.onRegenerate});

  final MyProfile profile;
  final VoidCallback? onRegenerate;

  /// 히어로 ↔ 첫 줄(친구 초대) = 히어로 자리 아래 20 + 본문 `rcsgx` 위 24.
  static const double _heroToFirstRow = 20 + AppSpacing.lg;

  /// 본문 `rcsgx` 아래 40(간격 토큰 xl 32 · xxl 48 사이).
  static const double _bottomPadding = 40;

  @override
  Widget build(BuildContext context) {
    return ListView(
      // 아래 40 밑에 알약 자리(pen `AjQZo` 하단 여백 98 = 알약 66 + 띄움 12 + safe area 20)를 더한다.
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        _bottomPadding + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        ProfileHero(profile: profile, onRegenerate: onRegenerate),
        const SizedBox(height: _heroToFirstRow),
        // 사용자 결정 12-12 — 설정 "친구 초대" 줄과 같은 16i 시트를 여는 두 번째 입구.
        ProfileEntryRow(
          icon: AppIcon3d.users,
          iconSize: 32, // pen `Gs6uV` 원 `zdZqS` 안 ui-3d-users 32(`I5Dw4` 와 같다)
          title: context.l10n.matchingSettingsInviteFriends,
          note: context.l10n.matchingSettingsInviteFriendsNote,
          onTap: () => showInviteFriendsSheet(context),
        ),
        const SizedBox(height: AppSpacing.xl), // 본문 `f1q8p` gap 32
        ProfileEntryRow(
          icon: AppIcon3d.mascotPeek,
          iconSize: 32, // pen `I5Dw4` 32 · 원 안 6,6
          title: context.l10n.meProfileCardPreviewTitle,
          note: context.l10n.meProfileCardPreviewNote,
          onTap: () => context.push(AppRoutes.myCardPreview),
        ),
        const SizedBox(height: AppSpacing.sm),
        ProfileEntryRow(
          icon: AppIcon3d.pencil,
          title: context.l10n.meProfileManageTitle,
          note: context.l10n.meProfileManageNote,
          onTap: () => context.push(AppRoutes.myProfileManage),
        ),
        const SizedBox(height: AppSpacing.xl), // 입구 줄 아래 32(N3)
        const MyFriendReviewsSection(), // 지인 리뷰 `Cux1p` → 20c · 20e
      ],
    );
  }
}

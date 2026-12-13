import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/app_snack_bar.dart';
import 'package:campus_mate/common/widgets/edit_app_bar.dart';
import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/common/widgets/retry_notice.dart';
import 'package:campus_mate/core/l10n/error_text.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/router/app_routes.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/fortune/model/data/fortune_today.dart';
import 'package:campus_mate/fortune/view/fortune_cookie_tapper.dart';
import 'package:campus_mate/fortune/view/fortune_images.dart';
import 'package:campus_mate/fortune/view/fortune_note_card.dart';
import 'package:campus_mate/fortune/viewmodel/fortune_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 깨기 · 결과 무대(pen `KK3NG` · `HNzf8`) — 시험이 크기 · 자리를 재는 표식.
const Key fortuneStageKey = ValueKey('fortune-stage');

/// 포춘쿠키 화면(설계서 §6.2 깨기 · §6.3 결과). 홈 카드가 push 로 연다 — 하단 내비 없음.
/// 오늘 이미 깼으면 깨기를 건너뛰고 결과(하트 알약 없음). 이 화면에서 깼으면 갈라짐이 끝난 뒤 결과로 바뀌고,
/// 이번에 하트를 받았을 때만 「하트 1개를 받았어요」 알약을 보인다.
/// pen `v5uGAP`(깨기) · `PWyK5`(결과) 값표(12-12)에 맞췄다. 글자 13 · 22 는 짝수 기준(DESIGN §3.2)으로 14 · 24 다.
class FortuneScreen extends ConsumerStatefulWidget {
  const FortuneScreen({super.key});

  @override
  ConsumerState<FortuneScreen> createState() => _FortuneScreenState();
}

class _FortuneScreenState extends ConsumerState<FortuneScreen> {
  /// 깨기 요청을 보냈다 — 응답이 와도 갈라짐이 끝날 때까지 쿠키를 둔다.
  bool _breaking = false;

  /// 이 화면에서 깼다.
  bool _cracked = false;

  Future<bool> _open() async {
    setState(() => _breaking = true);
    await ref.read(fortuneViewModelProvider.notifier).open();
    if (!mounted) return false;
    if (ref.read(fortuneViewModelProvider).today?.opened ?? false) return true;
    setState(() => _breaking = false);
    showAppSnackBar(ScaffoldMessenger.of(context), SnackBar(content: Text(context.appErrorText(AppError.tryLater))));
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // 깬 뒤 0시를 넘겨 아직 안 깬 새 날을 읽으면 깨기를 처음부터 — 깨기 요청 중(opening)의 닫힌 상태는 그대로 둔다.
    ref.listen(fortuneViewModelProvider, (_, next) {
      if (next.today?.opened == false && !next.opening && (_cracked || _breaking)) {
        setState(() {
          _cracked = false;
          _breaking = false;
        });
      }
    });
    final state = ref.watch(fortuneViewModelProvider);
    final today = state.today;
    final failure = state.failure;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: EditAppBar(title: context.l10n.fortuneTitle),
      body: SafeArea(
        top: false,
        child: switch (today) {
          null when failure != null => RetryNotice(
            message: context.errorText(failure),
            onRetry: () => ref.read(fortuneViewModelProvider.notifier).load(),
          ),
          null => const Center(child: CircularProgressIndicator()),
          _ when today.opened && (_cracked || !_breaking) => _ResultView(
            note: today.note!,
            rewarded: _cracked && today.heartsGranted > 0,
          ),
          _ => _BreakView(today: today, onOpen: _open, onCracked: () => setState(() => _cracked = true)),
        },
      ),
    );
  }
}

/// 본문(pen `wK0h8` · `c3fUy`) — 위 8 · 좌우 16 · 아래 28, 요소 사이 20. 작은 화면 · 큰 글씨면 스크롤한다.
class _Body extends StatelessWidget {
  const _Body({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      // 아래 28 은 pen 값(간격 토큰 밖).
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpacing.card, children: children),
    );
  }
}

/// 무대 — primary-wash · 모서리 24 · 폭 328 자유 배치(pen `KK3NG` 328×300 · `HNzf8` 328×220).
/// 360 보다 좁은 화면에서는 자리째 통째로 줄인다.
class _Stage extends StatelessWidget {
  const _Stage({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          key: fortuneStageKey,
          width: 328,
          height: height,
          decoration: BoxDecoration(color: AppColors.primaryWash, borderRadius: BorderRadius.circular(AppRadius.lg)),
          child: child,
        ),
      ),
    );
  }
}

/// 탭 링(pen `Aezhk` 72 · `fKgcC` 40) — 속 투명, 선 primary 2.
class _Ring extends StatelessWidget {
  const _Ring(this.size);

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.primary, width: 2)),
    );
  }
}

/// 깨기 — 윗줄(날짜 · 연속 칩) → 제목 → 무대(쿠키 · 탭 링 · 반짝임) → 누르는 법 → 하루 한 번.
class _BreakView extends StatelessWidget {
  const _BreakView({required this.today, required this.onOpen, required this.onCracked});

  final FortuneToday today;
  final Future<bool> Function() onOpen;
  final VoidCallback onCracked;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _Body(
      children: [
        // pen `MhHcv` 윗줄 — 양끝 정렬 · 세로 가운데. 큰 글씨에서 한 줄에 안 들어가면 칩이 다음 줄로 내려간다.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: AppSpacing.xs,
          children: [
            // pen `kPr7z` 13/600 muted.
            Text(
              l10n.fortuneDate(month: today.day.month, day: today.day.day),
              style: AppTypography.labelSmall.copyWith(color: AppColors.muted),
            ),
            // pen `PkhMU`(마스터 `WzXvK`, 채움만 primary-wash 로 덮어씀) [8,12] · flame 14 primary → 6 → 글자.
            if (today.streakDays > 0)
              _Pill(
                label: l10n.fortuneStreak(days: today.streakDays),
                leading: const Icon(AppIcons.flame, size: 14, color: AppColors.primary),
                gap: 6,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
              ),
          ],
        ),
        // pen `C9aDO` 22/800/1.35 ink — 굵기는 DESIGN 규칙(400~700)으로 700.
        Text(
          l10n.fortunePrompt,
          textAlign: TextAlign.center,
          style: AppTypography.headline.copyWith(color: AppColors.ink),
        ),
        _Stage(
          height: 300,
          child: Stack(
            children: [
              // pen `kJF9R` 200×156 (64,66), -6도 회전은 쿠키 안에서 한다.
              Positioned(left: 64, top: 66, child: FortuneCookieTapper(onOpen: onOpen, onCracked: onCracked)),
              // 장식은 누름을 받지 않는다 — 쿠키 위에 겹친 탭 링을 눌러도 쿠키가 받는다.
              const Positioned.fill(
                child: IgnorePointer(
                  child: Stack(
                    children: [
                      Positioned(left: 196, top: 176, child: Opacity(opacity: 0.35, child: _Ring(72))), // pen `Aezhk`
                      Positioned(left: 212, top: 192, child: Opacity(opacity: 0.7, child: _Ring(40))), // pen `fKgcC`
                      Positioned(left: 224, top: 204, child: Icon(AppIcons.pointer, size: 32, color: AppColors.ink)), // pen `m2U4d`
                      Positioned(left: 28, top: 28, child: Icon3d(AppIcon3d.sparkles, size: 30)), // pen `M2ateo`
                      Positioned(left: 262, top: 44, child: Icon3d(AppIcon3d.sparkles, size: 26)), // pen `CbEJc`
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // pen `e9LRXF` 가운데 · pointer 16 muted → 6 → 14/600 muted.
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(AppIcons.pointer, size: 16, color: AppColors.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                l10n.fortuneHow,
                textAlign: TextAlign.center,
                style: AppTypography.labelSmall.copyWith(color: AppColors.muted),
              ),
            ),
          ],
        ),
        // pen `Stpto` 12/400.
        Text(
          l10n.fortuneDisclaimerDaily,
          textAlign: TextAlign.center,
          // 대비 4.5:1 위해 pen 과 다름 — pen 은 disabled #929292(흰 바탕 약 3.1:1), 앱은 muted #6A6A6A(대장 결정 12-12).
          style: AppTypography.caption.copyWith(color: AppColors.muted),
        ),
      ],
    );
  }
}

/// 결과 — 열린 쿠키 + 하트 2 · 반짝임 2 가 0.6초 동안 살짝 떠오른다 → 쪽지 카드 → (받았으면) 하트 알약 → 오늘 카드 보러 가기.
/// 기기 "동작 줄이기" 면 떠오름 없이 처음부터 제자리.
class _ResultView extends StatefulWidget {
  const _ResultView({required this.note, required this.rewarded});

  final FortuneNote note;
  final bool rewarded;

  @override
  State<_ResultView> createState() => _ResultViewState();
}

class _ResultViewState extends State<_ResultView> with SingleTickerProviderStateMixin {
  late final _float = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _float.value = 1;
    } else if (_float.isDismissed) {
      _float.forward();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _Body(
      children: [
        // 무대 바탕은 그대로 두고 안의 쿠키 · 하트 · 반짝임만 떠오른다.
        _Stage(
          height: 220,
          child: AnimatedBuilder(
            animation: _float,
            builder: (context, child) {
              final t = Curves.easeOut.transform(_float.value);
              return Opacity(
                opacity: t,
                child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: child),
              );
            },
            child: const Stack(
              children: [
                // pen `ZKhOg` 260×138 (34,66), contain.
                Positioned(
                  left: 34,
                  top: 66,
                  child: Image(
                    image: AssetImage(fortuneCookieOpenAsset),
                    width: 260,
                    height: 138,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                ),
                Positioned(left: 146, top: 14, child: Icon3d(AppIcon3d.heart, size: 40)), // pen `vhmgz`
                Positioned(left: 104, top: 36, child: Icon3d(AppIcon3d.heart, size: 24)), // pen `q3Sc4`
                Positioned(left: 204, top: 26, child: Icon3d(AppIcon3d.sparkles, size: 28)), // pen `R0edDf`
                Positioned(left: 40, top: 30, child: Icon3d(AppIcon3d.sparkles, size: 24)), // pen `wGHW0`
              ],
            ),
          ),
        ),
        // pen `Diyac`(마스터 `fYmQn`).
        FortuneNoteCard(note: widget.note),
        // pen `hRF1A` 가운데 · `FMae8`(마스터 `Cf3u0`) [10,16] · 하트 20 → 8 → 14/700.
        if (widget.rewarded)
          Center(
            child: _Pill(
              label: l10n.fortuneRewardGot,
              leading: const Icon3d(AppIcon3d.heart, size: 20),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 10),
              weight: FontWeight.w700,
            ),
          ),
        // pen `jjDKX`(마스터 `HE8FZ`) 328×52 · 모서리 14.
        AppButton(label: l10n.fortuneGoToday, onPressed: () => context.go(AppRoutes.today)),
      ],
    );
  }
}

/// 분홍 알약 — primary-wash 채움 · primary-text 14 글자. 연속 칩(pen `WzXvK` [8,12] · 그림과 글 사이 6 · 14/600/1.2) ·
/// 받은 하트 알약(pen `Cf3u0` [10,16] · 그림과 글 사이 8 · 14/700).
class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.padding,
    this.leading,
    this.gap = AppSpacing.xs,
    this.weight = FontWeight.w600,
  });

  final String label;
  final EdgeInsets padding;
  final Widget? leading;
  final double gap;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(color: AppColors.primaryWash, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, SizedBox(width: gap)],
          Flexible(
            child: Text(
              label,
              style: AppTypography.labelSmall.copyWith(fontWeight: weight, color: AppColors.primaryText),
            ),
          ),
        ],
      ),
    );
  }
}

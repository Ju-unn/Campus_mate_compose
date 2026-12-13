import 'dart:async';

import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/widgets/alert_sheet.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/app_toast.dart';
import 'package:campus_mate/common/widgets/icon_3d.dart';
import 'package:campus_mate/common/widgets/muted_text_button.dart';
import 'package:campus_mate/core/l10n/error_text.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/pair_game/view/pair_game_card_frame.dart';
import 'package:campus_mate/pair_game/viewmodel/pair_game_play_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 게임 버튼 · 안내 줄을 눌렀을 때 뜨는 시트(pen `h11om`, 화면 29-C ② `D0D1c`). 방에 들어올 때 저절로 뜨지 않는다.
/// 「시작하기」 는 질문을 먼저 받아 본다 — 받았으면 true 로 닫히고(문제 화면은 채팅방이 연다),
/// 이번 주 3번을 다 썼으면(서버 409) 시트 위에 알림을 띄운다(31-⑤ `lLt5G` → 대장 결정 4). 「다음에 할게요」 는 false.
class PairGameSheet extends ConsumerStatefulWidget {
  const PairGameSheet({required this.matchId, super.key});

  final String matchId;

  @override
  ConsumerState<PairGameSheet> createState() => _PairGameSheetState();
}

class _PairGameSheetState extends ConsumerState<PairGameSheet> {
  /// 다른 화면 토스트와 같은 시간(heart_task_submit_screen).
  static const Duration _toastDuration = Duration(seconds: 3);

  bool _loading = false;
  String? _toast;
  Timer? _toastTimer;

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final provider = pairGamePlayViewModelProvider(widget.matchId);
    setState(() => _loading = true);
    await ref.read(provider.notifier).load();
    if (!mounted) {
      return;
    }
    setState(() => _loading = false);
    final state = ref.read(provider);
    if (state.questions.isNotEmpty) {
      Navigator.of(context).pop(true);
      return;
    }
    _showToast(
      state.weeklyLimit ? context.l10n.pairGameWeeklyLimit : context.errorText(state.failure ?? const UnknownFailure()),
    );
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toast = message);
    _toastTimer = Timer(_toastDuration, () {
      if (mounted) {
        setState(() => _toast = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // 받은 질문을 문제 화면이 이어 쓰게, 시트가 떠 있는 동안 문제 화면 뷰모델을 붙잡아 둔다.
    ref.watch(pairGamePlayViewModelProvider(widget.matchId));
    final l10n = context.l10n;
    final toast = _toast;
    return AlertSheet(
      children: [
        // pen `ULDad`: 그림 `Y9urLr` 48 + 12 + 제목 `h8hB4w` 20/700/1.5
        Row(
          spacing: AppSpacing.sm,
          children: [
            const Icon3d(pairGameCardArt, size: 48),
            Expanded(child: Text(l10n.pairGameTitle, style: AppTypography.navTitle.copyWith(letterSpacing: 0, color: AppColors.ink))),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        // pen `vm0mD` 14 / 1.55 muted
        Text(l10n.pairGameSheetBody, style: AppTypography.bodySmall.copyWith(color: AppColors.muted)),
        const SizedBox(height: AppSpacing.md),
        // pen `YHdZQ`
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              // pen `korsd` · `JoiOL` · `giCWW`
              _InfoRow(icon: AppIcon3d.heart, text: l10n.pairGameHeartsRule),
              _InfoRow(icon: AppIcon3d.chat, text: l10n.pairGameRoomOnly),
              _InfoRow(icon: AppIcon3d.calendar, text: l10n.pairGameLimitRule),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        // pen `OBI74`: `i1nOy` 시작하기 · 8 · `H3Jne` 다음에 할게요
        Stack(
          clipBehavior: Clip.none,
          children: [
            AppButton(label: l10n.pairGameStart, onPressed: _start, isLoading: _loading),
            // 31-⑤ Toast 래퍼: 버튼 위 15, 가로 가운데. 글이 길어 두 줄이 될 수 있다.
            Positioned(
              left: 0,
              right: 0,
              bottom: 52 + 15,
              child: ToastPresence(
                child: toast == null
                    ? null
                    : AppToast(
                        leading: const Icon(AppIcons.alertTriangle, size: 16, color: AppColors.onInk),
                        label: toast,
                      ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        MutedTextButton(label: l10n.pairGameLater, onPressed: () => Navigator.of(context).pop(false)),
      ],
    );
  }
}

/// 안내 상자 한 줄: 3D 20 + 8 + 14 / 1.5 body.
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final AppIcon3d icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: AppSpacing.xs,
      children: [
        Icon3d(icon, size: 20),
        Flexible(child: Text(text, style: AppTypography.bodySmall.copyWith(height: 1.5, color: AppColors.body))),
      ],
    );
  }
}

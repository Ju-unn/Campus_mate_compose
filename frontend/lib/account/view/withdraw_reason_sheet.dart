import 'package:campus_mate/account/model/data/withdrawal_reason.dart';
import 'package:campus_mate/chat/view/chat_input_bar.dart';
import 'package:campus_mate/common/widgets/app_button.dart';
import 'package:campus_mate/common/widgets/reason_radio_row.dart';
import 'package:campus_mate/common/widgets/text_action_button.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_radius.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:campus_mate/l10n/app_localizations.dart';
import 'package:campus_mate/safety/view/safety_sheet.dart';
import 'package:flutter/material.dart';

/// 직접 쓰기 칸. 테스트가 pen 크기(320×104)를 재는 데 쓴다.
const Key withdrawReasonOtherBoxKey = ValueKey('withdraw-reason-other-box');

/// 17 탈퇴 사유 시트(pen 28-B, ReasonSheet 마스터 `DQP21`)를 띄운다. 1차 확인 뒤 · 최종 확인 앞.
/// 「다음」은 고른 사유(안 골랐으면 건너뜀), 「건너뛰기」는 건너뜀을 돌려준다. 바깥 탭 · 아래로 끌어 닫으면 null — 탈퇴를 멈춘다.
Future<WithdrawalReason?> showWithdrawReasonSheet(BuildContext context) {
  return showSafetySheet<WithdrawalReason>(context, (_) => const WithdrawReasonSheet());
}

/// 시트 본문. 틀(여백 [12,20,28,20] · 위 모서리 24 · 손잡이 36×4 · 손잡이 아래 16)은 [SafetySheet] 와 같다.
/// 사유 영역(제목 → 4 → 부제 → 4 → 사유 48×7) → 16 → [기타면 직접 쓰기 칸 → 16] → 다음 52 → 4 → 건너뛰기 48.
/// 사용자 결정: 「다음」은 늘 켜짐(pen 도 같은 활성 색), 사유 7개는 그림 그대로.
class WithdrawReasonSheet extends StatefulWidget {
  const WithdrawReasonSheet({super.key});

  @override
  State<WithdrawReasonSheet> createState() => _WithdrawReasonSheetState();
}

class _WithdrawReasonSheetState extends State<WithdrawReasonSheet> {
  LeaveReason? _selected;

  // 기타에서 다른 사유로 옮겼다 돌아와도 쓴 글이 남는다 — 보낼 때 기타가 아니면 글을 빼는 일은 [WithdrawalReason] 이 한다.
  final TextEditingController _otherText = TextEditingController();

  @override
  void dispose() {
    _otherText.dispose();
    super.dispose();
  }

  WithdrawalReason _chosen() {
    final selected = _selected;
    if (selected == null) {
      return const WithdrawalReason.skipped();
    }
    return WithdrawalReason.chosen(selected, otherText: _otherText.text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SafetySheet(
      children: [
        // pen `XAyuZ` 18/700 lh1.2 자간 −0.18(= label 토큰).
        Text(l10n.accountWithdrawReasonTitle, style: AppTypography.label.copyWith(color: AppColors.ink)),
        const SizedBox(height: AppSpacing.xxs),
        // pen `P0ASx` 14/normal muted lh1.4.
        Text(l10n.accountWithdrawReasonSubtitle, style: AppTypography.bodySmall.copyWith(color: AppColors.muted, height: 1.4)),
        const SizedBox(height: AppSpacing.xxs),
        for (final reason in LeaveReason.values)
          ReasonRadioRow(
            label: _label(l10n, reason),
            isSelected: _selected == reason,
            onTap: () => setState(() => _selected = reason),
          ),
        const SizedBox(height: AppSpacing.md),
        if (_selected == LeaveReason.other) ...[
          _OtherTextBox(controller: _otherText),
          const SizedBox(height: AppSpacing.md),
        ],
        // pen 버튼 묶음 `y2UAYW` gap 4: Button `HE8FZ` 52 → TextButton `UqCmR` 48(폭 꽉, 좌우 12, muted 14/600).
        AppButton(label: l10n.commonNext, onPressed: () => Navigator.of(context).pop(_chosen())),
        const SizedBox(height: AppSpacing.xxs),
        TextActionButton(
          label: l10n.commonSkip,
          color: AppColors.muted,
          horizontalPadding: AppSpacing.sm,
          onPressed: () => Navigator.of(context).pop(const WithdrawalReason.skipped()),
        ),
      ],
    );
  }

  static String _label(AppLocalizations l10n, LeaveReason reason) => switch (reason) {
        LeaveReason.notMet => l10n.accountWithdrawReasonNotMet,
        LeaveReason.poorMatching => l10n.accountWithdrawReasonPoorMatching,
        LeaveReason.foundPartner => l10n.accountWithdrawReasonFoundPartner,
        LeaveReason.hardToUse => l10n.accountWithdrawReasonHardToUse,
        LeaveReason.cost => l10n.accountWithdrawReasonCost,
        LeaveReason.privacy => l10n.accountWithdrawReasonPrivacy,
        LeaveReason.other => l10n.accountWithdrawReasonOther,
      };
}

/// 직접 쓰기 칸(pen `zb5YR` = Textarea `Zhq9p`): 104 · surfaceSoft · 모서리 8 · outline 1 · 안쪽 12 · 간격 4,
/// 안내 14 muted lh1.55 → 빈 자리 → 글자 수 12 muted lh1.4. 200자는 코드포인트로 센다(서버 len()).
class _OtherTextBox extends StatelessWidget {
  const _OtherTextBox({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: withdrawReasonOtherBoxKey,
      // 높이는 최소값만 — 여러 줄을 쓰거나 글자를 키우면 칸이 늘어난다.
      constraints: const BoxConstraints(minHeight: 104),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(AppRadius.sm)),
      // 테두리를 decoration 에 두면 Container 가 테두리 두께만큼 여백을 더한다 — pen 여백 12 는 바깥선 기준이다.
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: AppColors.outline),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextField(
            controller: controller,
            maxLines: null,
            inputFormatters: [codePointLimitFormatter(WithdrawalReason.otherTextMax)],
            style: AppTypography.bodySmall.copyWith(color: AppColors.ink),
            decoration: InputDecoration.collapsed(
              hintText: context.l10n.accountWithdrawReasonOtherHint,
              hintStyle: AppTypography.bodySmall.copyWith(color: AppColors.muted),
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => Text(
              '${value.text.runes.length} / ${WithdrawalReason.otherTextMax}',
              style: AppTypography.caption.copyWith(color: AppColors.muted, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

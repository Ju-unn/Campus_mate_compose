import 'package:campus_mate_admin/fortune_messages/fortune_message_controller.dart';
import 'package:campus_mate_admin/fortune_messages/fortune_message_dialog.dart';
import 'package:campus_mate_admin/fortune_messages/fortune_message_item.dart';
import 'package:campus_mate_admin/theme/admin_colors.dart';
import 'package:campus_mate_admin/theme/admin_spacing.dart';
import 'package:campus_mate_admin/theme/admin_typography.dart';
import 'package:campus_mate_admin/widgets/admin_button.dart';
import 'package:campus_mate_admin/widgets/admin_dialog.dart';
import 'package:campus_mate_admin/widgets/admin_table.dart';
import 'package:campus_mate_admin/widgets/admin_toast.dart';
import 'package:campus_mate_admin/widgets/error_row.dart';
import 'package:campus_mate_admin/widgets/load_states.dart';
import 'package:campus_mate_admin/widgets/status_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 포춘쿠키 쪽지(`/fortune-messages`). pen 에 화면이 없어 공지사항 틀을 따른다: 내용 32 안쪽, 머리 줄([쪽지 넣기] 오른쪽 ·
/// 켜기/끄기 실패 줄 왼쪽) → 24 → 표(머리 44 · 줄 52 — 번호 80 · 주제 80 · 한마디 240 · 설명 330 · 상태 110 · [끄기]/[켜기] 남는 폭) → 안내.
/// 넣기 + 켜기/끄기만(지우기 · 글 고치기 없음, 사용자 결정 12-12). 켜기/끄기는 되돌릴 수 있어 확인 창 없이 바로 보낸다.
class FortuneMessageScreen extends ConsumerWidget {
  const FortuneMessageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(fortuneMessageListProvider);
    final controller = ref.read(fortuneMessageListProvider.notifier);
    final toggleFailure = list.toggleFailure;
    final Widget body;
    if (list.loading) {
      body = const LoadingBlock('쪽지를 불러오고 있어요');
    } else if (list.failed) {
      body = ErrorBlock('쪽지를 불러오지 못했어요', onRetry: controller.reload);
    } else if (list.items.isEmpty) {
      body = const EmptyBlock('넣은 쪽지가 없어요');
    } else {
      body = _Rows(list: list, onToggle: (message) => _toggle(context, controller, message));
    }
    return Padding(
      padding: const EdgeInsets.all(AdminSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // 긴 표 아래에 두면 안 보여서 머리 줄에 둔다
              Expanded(child: toggleFailure == null ? const SizedBox.shrink() : ErrorRow(toggleFailure.text)),
              AdminButton(label: '쪽지 넣기', onPressed: () => _create(context, controller)),
            ],
          ),
          const SizedBox(height: AdminSpacing.lg),
          Expanded(child: SingleChildScrollView(child: body)),
        ],
      ),
    );
  }

  Future<void> _create(BuildContext context, FortuneMessageListController controller) async {
    final done = await showAdminDialog<bool>(
      context,
      (_) => FortuneMessageCreateDialog(
        onSubmit: (topic, headline, body) => controller.create(topic: topic, headline: headline, body: body),
      ),
    );
    if (done == true && context.mounted) AdminToast.show(context, '쪽지를 넣었어요');
  }

  Future<void> _toggle(BuildContext context, FortuneMessageListController controller, FortuneMessage message) async {
    final active = !message.active;
    if (await controller.setActive(message, active: active) == null && context.mounted) AdminToast.show(context, active ? '쪽지를 켰어요' : '쪽지를 껐어요');
  }
}

class _Rows extends StatelessWidget {
  const _Rows({required this.list, required this.onToggle});

  final FortuneMessageListState list;
  final ValueChanged<FortuneMessage> onToggle;

  @override
  Widget build(BuildContext context) {
    final toggling = list.toggling;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminTable(
          key: const ValueKey('fortune-table'),
          columns: const [80, 80, 240, 330, 110, 100],
          fillLast: true, // 단추 칸이 남는 폭을 쓴다(최소 창 1280 에서도 넘치지 않게)
          heads: const ['번호', '주제', '한마디', '설명', '상태', ''],
          rows: [
            for (final message in list.items)
              AdminTableRow(
                rowKey: ValueKey('fortune-row-${message.id}'),
                cells: [
                  AdminCellText('${message.id}'),
                  AdminCellText(message.topic.label),
                  AdminCellText(message.headline),
                  AdminCellText(message.body),
                  message.active ? const StatusBadge('켜짐') : const StatusBadge('꺼짐', tone: StatusTone.neutral),
                  AdminButton(
                    label: message.active ? '끄기' : '켜기',
                    variant: AdminButtonVariant.secondary,
                    height: 36,
                    loading: toggling == message.id,
                    onPressed: toggling == null ? () => onToggle(message) : null,
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: AdminSpacing.lg),
        Text(
          '번호 순 · 꺼진 쪽지도 보여요 · 켜진 쪽지 ${list.activeCount}개',
          style: AdminTypography.xs.copyWith(height: AdminTypography.xsBox, color: AdminColors.muted),
        ),
      ],
    );
  }
}

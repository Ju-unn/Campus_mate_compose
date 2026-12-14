import 'package:campus_mate_admin/pair_game_questions/pair_game_question_controller.dart';
import 'package:campus_mate_admin/pair_game_questions/pair_game_question_dialog.dart';
import 'package:campus_mate_admin/pair_game_questions/pair_game_question_item.dart';
import 'package:campus_mate_admin/theme/admin_colors.dart';
import 'package:campus_mate_admin/theme/admin_spacing.dart';
import 'package:campus_mate_admin/theme/admin_typography.dart';
import 'package:campus_mate_admin/widgets/admin_button.dart';
import 'package:campus_mate_admin/widgets/admin_dialog.dart';
import 'package:campus_mate_admin/widgets/admin_table.dart';
import 'package:campus_mate_admin/widgets/admin_toast.dart';
import 'package:campus_mate_admin/widgets/load_states.dart';
import 'package:campus_mate_admin/widgets/status_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 우리 통할까 질문(`/pair-game-questions`, 12-12). pen 에 화면이 없어 공지 화면 틀을 따른다: 내용 32 안쪽, 머리 줄([질문 넣기] 오른쪽) → 24 →
/// 표(번호 80 · 주제 140 · A 220 · B 220 · 상태 120(켜짐 · 꺼짐 배지) · [끄기]/[켜기] 남는 폭) → 안내.
/// 지우기 · 글 고치기는 없다(사용자 결정). 번호 순이라 주제별로 모여 보인다(주제 번호 × 100 + 순번).
class PairGameQuestionScreen extends ConsumerWidget {
  const PairGameQuestionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(pairGameQuestionListProvider);
    final controller = ref.read(pairGameQuestionListProvider.notifier);
    final Widget body;
    if (list.loading) {
      body = const LoadingBlock('질문을 불러오고 있어요');
    } else if (list.failed) {
      body = ErrorBlock('질문을 불러오지 못했어요', onRetry: controller.reload);
    } else if (list.items.isEmpty) {
      body = const EmptyBlock('넣은 질문이 없어요');
    } else {
      body = _Rows(items: list.items, onToggle: (item) => _toggle(context, controller, item));
    }
    return Padding(
      padding: const EdgeInsets.all(AdminSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: AdminButton(label: '질문 넣기', onPressed: () => _create(context, controller)),
          ),
          const SizedBox(height: AdminSpacing.lg),
          Expanded(child: SingleChildScrollView(child: body)),
        ],
      ),
    );
  }

  Future<void> _create(BuildContext context, PairGameQuestionListController controller) async {
    final done = await showAdminDialog<bool>(
      context,
      (_) => PairGameQuestionCreateDialog(
        onSubmit: (topic, optionA, optionB) => controller.create(topic: topic, optionA: optionA, optionB: optionB),
      ),
    );
    if (done == true && context.mounted) AdminToast.show(context, '질문을 넣었어요');
  }

  Future<void> _toggle(BuildContext context, PairGameQuestionListController controller, PairGameQuestion item) async {
    final turnOn = !item.active;
    final done = await showAdminDialog<bool>(
      context,
      (_) => PairGameToggleDialog(question: item, onSubmit: () => controller.setActive(item, active: turnOn)),
    );
    if (done == true && context.mounted) AdminToast.show(context, turnOn ? '질문을 켰어요' : '질문을 껐어요');
  }
}

class _Rows extends StatelessWidget {
  const _Rows({required this.items, required this.onToggle});

  final List<PairGameQuestion> items;
  final ValueChanged<PairGameQuestion> onToggle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminTable(
          key: const ValueKey('pair-game-question-table'),
          columns: const [80, 140, 220, 220, 120, 120],
          fillLast: true, // 단추 칸이 남는 폭을 쓴다(최소 창 1280 에서도 넘치지 않게)
          heads: const ['번호', '주제', 'A', 'B', '상태', ''],
          rows: [
            for (final item in items)
              AdminTableRow(
                rowKey: ValueKey('pair-game-question-row-${item.id}'),
                cells: [
                  AdminCellText('${item.id}'),
                  AdminCellText(PairGameTopic.labelOf(item.topic)),
                  AdminCellText(item.optionA),
                  AdminCellText(item.optionB),
                  item.active ? const StatusBadge('켜짐') : const StatusBadge('꺼짐', tone: StatusTone.neutral),
                  AdminButton(
                    label: item.active ? '끄기' : '켜기',
                    variant: AdminButtonVariant.secondary,
                    height: 36,
                    onPressed: () => onToggle(item),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: AdminSpacing.lg),
        Text(
          '번호 순 · 꺼진 질문도 보여요 · 주제마다 켜진 질문이 5개는 있어야 해요',
          style: AdminTypography.xs.copyWith(height: AdminTypography.xsBox, color: AdminColors.muted),
        ),
      ],
    );
  }
}

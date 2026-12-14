import 'package:campus_mate_admin/api/admin_api.dart';
import 'package:campus_mate_admin/pair_game_questions/pair_game_question_item.dart';
import 'package:campus_mate_admin/reports/report_dialogs.dart';
import 'package:campus_mate_admin/theme/admin_colors.dart';
import 'package:campus_mate_admin/theme/admin_spacing.dart';
import 'package:campus_mate_admin/theme/admin_typography.dart';
import 'package:campus_mate_admin/widgets/admin_button.dart';
import 'package:campus_mate_admin/widgets/admin_field.dart';
import 'package:campus_mate_admin/widgets/admin_select.dart';
import 'package:campus_mate_admin/widgets/error_row.dart';
import 'package:flutter/material.dart';

/// 질문 넣기 대화상자. pen 에 없어 공지 쓰기 대화상자의 틀을 따른다: 폭 560 · 세로 16 — 제목 → 설명 → "주제" + 고르기 →
/// A 칸(20자) → B 칸(20자) → (오류 줄) → [취소] + [넣기]. A · B 가 비면(공백만 포함) [넣기]가 잠긴다.
/// 처리 중에는 입력 · 단추가 잠기고, 실패는 대화상자에 남는다(오류 줄). 성공하면 true 로 닫는다.
class PairGameQuestionCreateDialog extends StatefulWidget {
  const PairGameQuestionCreateDialog({super.key, required this.onSubmit});

  /// 성공이면 null, 실패면 그 실패
  final Future<AdminApiFailure?> Function(PairGameTopic topic, String optionA, String optionB) onSubmit;

  @override
  State<PairGameQuestionCreateDialog> createState() => _PairGameQuestionCreateDialogState();
}

class _PairGameQuestionCreateDialogState extends State<PairGameQuestionCreateDialog> {
  final TextEditingController _a = TextEditingController();
  final TextEditingController _b = TextEditingController();
  PairGameTopic _topic = PairGameTopic.date;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await widget.onSubmit(_topic, _a.text, _b.text);
    if (!mounted) return;
    if (failure == null) return Navigator.of(context).pop(true);
    setState(() {
      _busy = false;
      _error = pairGameCreateErrorText(failure);
    });
  }

  Widget _option(String key, String label, TextEditingController controller) {
    return AdminField(
      key: ValueKey(key),
      label: label,
      controller: controller,
      hint: '$label ($pairGameOptionMaxChars자까지)',
      maxChars: pairGameOptionMaxChars,
      enabled: !_busy,
      onChanged: (_) => setState(() {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _a.text.trim().isNotEmpty && _b.text.trim().isNotEmpty;
    return DialogFrame(
      dialogKey: const ValueKey('pair-game-question-dialog'),
      width: 560,
      busy: _busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dialogTitle('질문을 넣을까요?'),
          const SizedBox(height: AdminSpacing.md),
          dialogBody('넣으면 바로 새 게임에 나올 수 있어요. 넣은 뒤에는 고치거나 지울 수 없고 끄기만 할 수 있어요.'),
          const SizedBox(height: AdminSpacing.md),
          Text('주제', style: AdminTypography.xsStrong.copyWith(height: AdminTypography.xsBox, color: AdminColors.body)),
          const SizedBox(height: 6), // AdminField 라벨 → 칸과 같은 값
          Align(
            alignment: Alignment.centerLeft,
            child: AbsorbPointer(
              absorbing: _busy,
              child: AdminSelect<PairGameTopic>(
                key: const ValueKey('topic-select'),
                semanticLabel: '주제 고르기',
                options: [for (final topic in PairGameTopic.values) (topic, topic.label)],
                value: _topic,
                onChanged: (topic) => setState(() => _topic = topic),
              ),
            ),
          ),
          const SizedBox(height: AdminSpacing.sm),
          _option('pair-game-option-a', 'A', _a),
          const SizedBox(height: AdminSpacing.sm),
          _option('pair-game-option-b', 'B', _b),
          if (_error != null) ...[const SizedBox(height: AdminSpacing.xs), ErrorRow(_error!)],
          const SizedBox(height: AdminSpacing.md),
          dialogButtons(
            onCancel: _busy ? null : () => Navigator.of(context).pop(),
            confirm: AdminButton(label: '넣기', loading: _busy, onPressed: ready ? _submit : null),
          ),
        ],
      ),
    );
  }
}

/// 끄기 · 켜기 확인 대화상자(공지 지우기처럼 확인 → 실패는 대화상자 오류 줄). 사유 칸은 없다 — 되돌릴 수 있는 조치다.
/// 폭 480 — 제목 → 설명 → (오류 줄) → [취소] + 확인. 성공하면 true 로 닫는다.
class PairGameToggleDialog extends StatefulWidget {
  const PairGameToggleDialog({super.key, required this.question, required this.onSubmit});

  final PairGameQuestion question;

  /// 성공이면 null, 실패면 그 실패
  final Future<AdminApiFailure?> Function() onSubmit;

  @override
  State<PairGameToggleDialog> createState() => _PairGameToggleDialogState();
}

class _PairGameToggleDialogState extends State<PairGameToggleDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await widget.onSubmit();
    if (!mounted) return;
    if (failure == null) return Navigator.of(context).pop(true);
    setState(() {
      _busy = false;
      _error = pairGameToggleErrorText(failure);
    });
  }

  @override
  Widget build(BuildContext context) {
    final question = widget.question;
    final turnOff = question.active;
    final pair = '"${question.optionA} vs ${question.optionB}"';
    return DialogFrame(
      dialogKey: const ValueKey('pair-game-toggle-dialog'),
      width: 480,
      busy: _busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dialogTitle(turnOff ? '질문을 끌까요?' : '질문을 켤까요?'),
          const SizedBox(height: AdminSpacing.md),
          dialogBody(turnOff
              ? '$pair 질문이 새 게임에 나오지 않아요. 지난 게임 결과는 그대로이고, 다시 켤 수 있어요.'
              : '$pair 질문이 다시 새 게임에 나올 수 있어요.'),
          if (_error != null) ...[const SizedBox(height: AdminSpacing.xs), ErrorRow(_error!)],
          const SizedBox(height: AdminSpacing.md),
          dialogButtons(
            onCancel: _busy ? null : () => Navigator.of(context).pop(),
            confirm: AdminButton(label: turnOff ? '끄기' : '켜기', loading: _busy, onPressed: _submit),
          ),
        ],
      ),
    );
  }
}

import 'package:campus_mate_admin/fortune_messages/fortune_message_item.dart';
import 'package:campus_mate_admin/reports/report_dialogs.dart';
import 'package:campus_mate_admin/theme/admin_colors.dart';
import 'package:campus_mate_admin/theme/admin_spacing.dart';
import 'package:campus_mate_admin/theme/admin_typography.dart';
import 'package:campus_mate_admin/widgets/admin_button.dart';
import 'package:campus_mate_admin/widgets/admin_chip.dart';
import 'package:campus_mate_admin/widgets/admin_field.dart';
import 'package:campus_mate_admin/widgets/error_row.dart';
import 'package:flutter/material.dart';

/// 쪽지 넣기 대화상자. pen 에 없어 공지 쓰기 대화상자 틀을 따른다: 폭 560 · 세로 16 — 제목 → 설명 → "주제" + 칩 4개 →
/// 한마디 칸(40자) → 설명 칸(60자, 한 줄) → (오류 줄) → [취소] + [넣기]. 주제 · 한마디 · 설명이 다 차야 [넣기]가 열린다.
/// 처리 중에는 입력 · 단추가 잠기고, 실패는 대화상자에 남는다(이유에 맞는 실패 줄). 성공하면 true 로 닫는다.
class FortuneMessageCreateDialog extends StatefulWidget {
  const FortuneMessageCreateDialog({super.key, required this.onSubmit});

  /// 성공이면 null, 실패면 그 이유
  final Future<FortuneFailure?> Function(FortuneTopic topic, String headline, String body) onSubmit;

  @override
  State<FortuneMessageCreateDialog> createState() => _FortuneMessageCreateDialogState();
}

class _FortuneMessageCreateDialogState extends State<FortuneMessageCreateDialog> {
  final TextEditingController _headline = TextEditingController();
  final TextEditingController _body = TextEditingController();
  FortuneTopic? _topic;
  bool _busy = false;
  FortuneFailure? _failure;

  @override
  void dispose() {
    _headline.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _submit(FortuneTopic topic) async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    final failure = await widget.onSubmit(topic, _headline.text, _body.text);
    if (!mounted) return;
    if (failure == null) return Navigator.of(context).pop(true);
    setState(() {
      _busy = false;
      _failure = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final topic = _topic;
    final failure = _failure;
    final VoidCallback? submit = topic != null && _headline.text.trim().isNotEmpty && _body.text.trim().isNotEmpty ? () => _submit(topic) : null;
    return DialogFrame(
      dialogKey: const ValueKey('fortune-dialog'),
      width: 560,
      busy: _busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dialogTitle('쪽지를 넣을까요?'),
          const SizedBox(height: AdminSpacing.md),
          dialogBody('넣으면 바로 켜져 앱 포춘쿠키에 나와요. 넣은 뒤에는 고치거나 지울 수 없고 끄기만 할 수 있어요.'),
          const SizedBox(height: AdminSpacing.md),
          Text('주제', style: AdminTypography.xsStrong.copyWith(height: AdminTypography.xsBox, color: AdminColors.body)),
          const SizedBox(height: 6), // AdminField 라벨 → 칸과 같은 값
          Wrap(
            spacing: AdminSpacing.xs,
            runSpacing: AdminSpacing.xs,
            children: [
              for (final option in FortuneTopic.values)
                AdminChip(
                  key: ValueKey('fortune-topic-${option.name}'),
                  label: option.label,
                  selected: option == topic,
                  onTap: () {
                    if (!_busy) setState(() => _topic = option);
                  },
                ),
            ],
          ),
          const SizedBox(height: AdminSpacing.sm),
          AdminField(
            key: const ValueKey('fortune-headline'),
            label: '한마디',
            controller: _headline,
            hint: '한마디 (40자까지)',
            maxChars: 40,
            enabled: !_busy,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AdminSpacing.sm),
          AdminField(
            key: const ValueKey('fortune-body'),
            label: '설명',
            controller: _body,
            hint: '설명 (60자까지)',
            maxChars: 60,
            enabled: !_busy,
            onChanged: (_) => setState(() {}),
          ),
          if (failure != null) ...[const SizedBox(height: AdminSpacing.xs), ErrorRow(failure.text)],
          const SizedBox(height: AdminSpacing.md),
          dialogButtons(
            onCancel: _busy ? null : () => Navigator.of(context).pop(),
            confirm: AdminButton(label: '넣기', loading: _busy, onPressed: submit),
          ),
        ],
      ),
    );
  }
}

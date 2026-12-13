import 'package:campus_mate/chat/model/data/message_page.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 입력 바(pen `JgryI`). **텍스트만이다** — 사진·파일 버튼을 그리지 않는다(§13-13).
/// 상대가 나간 방에서는 이 위젯 자리가 안내 한 줄로 바뀐다(결정 7) — 여기에 비활성 칸을
/// 남겨 두지 않는다. 눌러도 아무 일 없는 칸이 제일 나쁘다.
class ChatInputBar extends StatefulWidget {
  const ChatInputBar({required this.onSend, required this.isSending, this.onGame, super.key});

  /// 보냈으면 true. false 면 비웠던 글을 입력칸에 되돌린다 — 인터넷이 끊겨도 다시 쓰지 않게(결함 A4).
  final Future<bool> Function(String body) onSend;

  /// 보내는 동안 버튼만 잠근다. 낙관적 갱신은 하지 않는다 — 되돌리는 코드가 더 길다.
  final bool isSending;

  /// 우리 통할까? 게임 버튼(pen bLB73 `THwC2`)을 누르면. null 이면 버튼을 그리지 않는다(방을 아직 못 읽음).
  final VoidCallback? onGame;

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 공백만 남은 입력은 보낼 수 없다 — 서버도 같은 판단을 한다(422).
  bool get _canSend => !widget.isSending && _controller.text.trim().isNotEmpty;

  Future<void> _send() async {
    if (!_canSend) {
      return;
    }
    final body = _controller.text.trim();
    _controller.clear();
    // 보내는 동안 새로 쓴 글이 있으면 덮지 않는다.
    if (!await widget.onSend(body) && mounted && _controller.text.isEmpty) {
      setState(() => _controller.value =
          TextEditingValue(text: body, selection: TextSelection.collapsed(offset: body.length)));
    }
  }

  @override
  Widget build(BuildContext context) {
    // pen JgryI 흰 바탕 · 위쪽 선만 #DDDDDD 1. 안쪽 [10,16,14,16] 은 화면 인스턴스 값(대장 Q4, 토큰 없음).
    // 선은 pen 처럼 여백을 먹지 않게 위에 덧그린다 — decoration 의 border 는 그 두께만큼 안쪽 여백을 늘린다.
    return Container(
      color: AppColors.canvas,
      foregroundDecoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.hairline))),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 14),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (widget.onGame case final onGame?) ...[
              _GameButton(onPressed: onGame),
              const SizedBox(width: AppSpacing.xs),
            ],
            Expanded(
              child: ConstrainedBox(
                // pen dT2J7 48 은 InputDecorator 최소 높이(누름칸 48)가 채운다 — 한 줄 글은 가운데, 줄이 늘면 120 까지.
                constraints: const BoxConstraints(maxHeight: 120),
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 4,
                  // 1,000자 상한(결정 8). 카운터는 두지 않는다 — 그 길이까지 쓰는 일이 드물다.
                  // **코드포인트로 센다**(백로그 21) — 서버 len()·DB `messages_body_length`(char_length)
                  // 가 그렇게 센다. maxLength·LengthLimitingTextInputFormatter 는 grapheme 으로 세서
                  // 합성 이모지를 넣으면 앱은 통과시키고 서버가 422 로 막는다.
                  inputFormatters: [_messageLimit],
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _send(),
                  style: AppTypography.body.copyWith(color: AppColors.ink),
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    hintText: context.l10n.chatInputHint,
                    // pen n1UArl 16 muted.
                    hintStyle: AppTypography.body.copyWith(color: AppColors.muted),
                    hintMaxLines: 1,
                    filled: true,
                    fillColor: AppColors.surfaceSoft,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xs,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            _SendButton(onPressed: _canSend ? _send : null),
          ],
        ),
      ),
    );
  }
}

/// 입력 바의 1,000자 상한. 만들 때마다 새 formatter 를 짓지 않게 한 번만 만든다.
final TextInputFormatter _messageLimit = codePointLimitFormatter(messageMaxLength);

/// 넘치면 앞 [max] 코드포인트만 남긴다. 입력 바(1,000) · 신고 시트 기타 메모(200) · 자기소개와 "이런 사람이 좋아요"(300)가
/// 같이 쓴다 — 모두 서버 len()·DB char_length 가 코드포인트로 센다.
/// runes 로 자르니 서로게이트 쌍이 반으로 갈리지 않는다(합성 이모지의 ZWJ 사이는 갈릴 수 있다).
/// `maxLength` 를 쓰지 않는 다른 이유: 상한보다 긴 옛 글(서버 1000자 시절 자기소개)에서 한 글자만 지워도
/// 앞 [max] 자로 잘라 버린다(2026-10-14 확인). 여기서는 그런 글을 지우며 고칠 수 있고, 늘리지만 못한다.
TextInputFormatter codePointLimitFormatter(int max) {
  return TextInputFormatter.withFunction((oldValue, newValue) {
    final oldLength = oldValue.text.runes.length;
    final newLength = newValue.text.runes.length;
    if (newLength <= max || newLength <= oldLength) {
      return newValue;
    }
    // 이미 가득 찬 글에 한 글자 더 넣으면 입력을 무시한다 — 끝 글자를 밀어내지 않고 커서도 제자리다
    // (옛 LengthLimitingTextInputFormatter 와 같은 동작). 상한을 넘긴 옛 글은 고른 글을 바꿔 넣어도 뒤를 자르지 않고 막는다.
    if (oldLength > max || (oldLength == max && oldValue.selection.isCollapsed)) {
      return oldValue;
    }
    final text = String.fromCharCodes(newValue.text.runes.take(max));
    // 커서는 입력한 자리에 두되 잘린 글 밖으로는 나가지 않게 한다.
    final offset = newValue.selection.end.clamp(0, text.length);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: offset));
  });
}

/// 우리 통할까? 게임 버튼(pen bLB73 `THwC2` 40×40 알약 primary-wash, 아이콘 `Hk1cY` gamepad-2 20 primary).
class _GameButton extends StatelessWidget {
  const _GameButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.l10n.pairGameTitle,
      // 원을 버튼 자신의 Material 이 칠해야 눌림 효과가 입력 바와 함께 움직인다(COMMON §4-2).
      child: Material(
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        color: AppColors.primaryWash,
        child: InkWell(
          onTap: onPressed,
          child: const SizedBox(
            width: 40,
            height: 40,
            child: Icon(AppIcons.game, size: 20, color: AppColors.primary),
          ),
        ),
      ),
    );
  }
}

/// 원형 40dp 전송 버튼(pen `S64lvQ`).
class _SendButton extends StatelessWidget {
  const _SendButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    // 꺼진 버튼도 탭을 삼킨다 — 안 그러면 탭이 앱 전체를 감싼 KeyboardDismissOnTap 으로 넘어가 쓰던 키보드가 내려간다.
    // 빈 탭은 화면 읽기에 알리지 않는다(excludeFromSemantics) — "보내기" 는 꺼진 버튼으로만 읽힌다.
    return GestureDetector(
      onTap: onPressed == null ? () {} : null,
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      child: _circle(context),
    );
  }

  Widget _circle(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: context.l10n.chatSend,
      // 원을 버튼 자신의 Material 이 칠해야 눌림 효과가 입력 바와 함께 움직인다(COMMON §4-2).
      child: Material(
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        color: onPressed == null ? AppColors.primaryDisabled : AppColors.primary,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              AppIcons.send,
              size: 18,
              color: onPressed == null ? AppColors.disabled : AppColors.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

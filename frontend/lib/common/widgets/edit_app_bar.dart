import 'package:campus_mate/core/theme/app_colors.dart';
import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:campus_mate/core/theme/app_spacing.dart';
import 'package:campus_mate/core/theme/app_typography.dart';
import 'package:flutter/material.dart';

/// 뒤로 화살표가 있는 보조 앱바 — 높이 56, 뒤로 48×48(arrow-left 22 ink), 뒤로와 제목 사이 4.
/// 기본은 pen AppBar · Sub `KH1hX`(나 탭 편집 15c `iq3jl` · 15-7 · 15-6, 03, 02-g, 06-4, 09c, 15e): 안쪽 12, 제목 18/700 ink.
/// [EditAppBar.nav] 는 뒤로 `B8pl1` 이 안쪽 8 에 붙고 제목이 20/700 ink 인 앱바(17b · 17c · 17g, 18b, 20c · 20e, 21, 22).
class EditAppBar extends StatelessWidget implements PreferredSizeWidget {
  const EditAppBar({this.title, this.onBack, this.backEnabled = true, this.centerTitle, this.actions, super.key})
    : _inset = AppSpacing.sm,
      _titleStyle = AppTypography.subNavTitle;

  const EditAppBar.nav({this.title, this.onBack, this.backEnabled = true, this.centerTitle, this.actions, super.key})
    : _inset = AppSpacing.xs,
      _titleStyle = AppTypography.navTitle;

  /// 없으면 화살표만 있다(03 · 02-g).
  final String? title;

  /// 뒤로를 누르면 할 일. 넘기면 되돌아갈 곳이 없어도 화살표를 보인다.
  /// 없으면 쌓인 화면을 pop 하고, 되돌아갈 곳이 없을 때(주소로 바로 연 경우)는 화살표를 숨긴다.
  final VoidCallback? onBack;

  /// false 면 화살표는 그대로 두고 누를 수만 없게 한다(03 확인 중 · 돌아가는 중).
  final bool backEnabled;

  final bool? centerTitle;
  final List<Widget>? actions;
  final double _inset;
  final TextStyle _titleStyle;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final onBack = this.onBack;
    final title = this.title;
    return AppBar(
      toolbarHeight: 56,
      backgroundColor: AppColors.canvas,
      automaticallyImplyLeading: false,
      leadingWidth: _inset + 48,
      titleSpacing: AppSpacing.xxs,
      centerTitle: centerTitle,
      leading: onBack != null || Navigator.of(context).canPop()
          ? Padding(
              padding: EdgeInsets.only(left: _inset),
              // leading 자리는 높이를 56 으로 꽉 채워 준다 — 가운데에 두어야 누름 칸이 pen 대로 48×48 이다.
              child: Center(
                child: IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                  onPressed: backEnabled ? onBack ?? () => Navigator.of(context).maybePop() : null,
                  icon: const Icon(AppIcons.arrowLeft, size: 22, color: AppColors.ink),
                ),
              ),
            )
          : null,
      title: title == null ? null : Text(title, style: _titleStyle.copyWith(color: AppColors.ink)),
      actions: actions,
    );
  }
}

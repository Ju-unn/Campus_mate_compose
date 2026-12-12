import 'dart:math' as math;

import 'package:campus_mate/core/haptics/haptics_gateway.dart';
import 'package:campus_mate/core/l10n/l10n_context.dart';
import 'package:campus_mate/core/theme/app_motion.dart';
import 'package:campus_mate/fortune/view/fortune_images.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const fortuneCookieKey = ValueKey('fortune-cookie');

/// 깨기 화면 쿠키 그림 폭(pen `kJF9R` 200×156). 그림 원본 600px = 이 폭의 3배(frontend CLAUDE.md §7.1).
const double fortuneCookieWidth = 200;

/// pen `kJF9R` 높이 — 그림(600×469)은 contain 으로 들어가고, 그림을 읽기 전에도 자리가 같다.
const double _cookieHeight = 156;

/// pen `kJF9R` -6도 회전.
const double _tilt = -6 * math.pi / 180;

/// 설계서 §6.2 움직임 시간.
const _shake = Duration(milliseconds: 300);
const _crack = Duration(milliseconds: 400);

/// 깨기 화면 가운데 쿠키(설계서 §6.2). 기다릴 때 1.0 ↔ 1.03 숨쉬기, 첫 누름은 좌우 흔들 0.3초 + 짧은 진동,
/// 두 번째 누름부터 [onOpen] 을 부르고(응답 전 다시 눌러도 또 부르지 않는다) 성공하면 갈라짐 0.4초(닫힌 → 열린 그림) 뒤 [onCracked].
/// 기기 "동작 줄이기" 면 숨쉬기 · 흔들 · 갈라짐 없이 성공 즉시 [onCracked].
class FortuneCookieTapper extends ConsumerStatefulWidget {
  const FortuneCookieTapper({required this.onOpen, required this.onCracked, super.key});

  /// 깨기 요청. 성공하면 true — 실패 안내는 부른 쪽이 띄운다.
  final Future<bool> Function() onOpen;
  final VoidCallback onCracked;

  @override
  ConsumerState<FortuneCookieTapper> createState() => _FortuneCookieTapperState();
}

class _FortuneCookieTapperState extends ConsumerState<FortuneCookieTapper> with TickerProviderStateMixin {
  late final _breath = AnimationController(vsync: this, duration: AppMotion.float);
  late final _shaking = AnimationController(vsync: this, duration: _shake);
  late final _cracking = AnimationController(vsync: this, duration: _crack);
  bool _shaken = false;
  bool _sending = false;
  bool _cracked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _breath.stop();
    } else if (!_breath.isAnimating && !_cracked) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    _shaking.dispose();
    _cracking.dispose();
    super.dispose();
  }

  Future<void> _onTap() async {
    final still = MediaQuery.disableAnimationsOf(context);
    if (!_shaken) {
      _shaken = true;
      if (!still) _shaking.forward(from: 0);
      await ref.read(hapticsGatewayProvider).selectionClick();
      return;
    }
    if (_sending || _cracked) return;
    setState(() => _sending = true);
    final opened = await widget.onOpen();
    if (!mounted) return;
    if (!opened) {
      setState(() => _sending = false);
      return;
    }
    setState(() => _cracked = true);
    _breath.stop();
    if (!still) await _cracking.forward(from: 0);
    if (mounted) widget.onCracked();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.l10n.fortuneHow,
      child: GestureDetector(
        key: fortuneCookieKey,
        behavior: HitTestBehavior.opaque,
        onTap: _onTap,
        // 누름 칸(200×156)은 그대로 두고 그림만 기운다.
        child: Transform.rotate(
          angle: _tilt,
          child: AnimatedBuilder(
            animation: Listenable.merge([_breath, _shaking, _cracking]),
            builder: (context, child) {
              final t = _shaking.value;
              // 세 번 왕복하며 잦아드는 흔들림(멈추면 0).
              final dx = _shaking.isAnimating ? math.sin(t * math.pi * 6) * 6 * (1 - t) : 0.0;
              final scale = 1 + 0.03 * Curves.easeInOut.transform(_breath.value);
              return Transform.translate(
                offset: Offset(dx, 0),
                child: Transform.scale(scale: scale, child: _cracked ? _open(_cracking.value) : child),
              );
            },
            child: Image.asset(
              fortuneCookieClosedAsset,
              width: fortuneCookieWidth,
              height: _cookieHeight,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ),
    );
  }

  /// 갈라짐 — 닫힌 그림이 살짝 부풀며 사라지고 열린 그림이 그 자리에 나타난다.
  Widget _open(double t) => SizedBox(
    width: fortuneCookieWidth,
    height: _cookieHeight,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Opacity(
          opacity: 1 - t,
          child: Transform.scale(
            scale: 1 + 0.08 * t,
            child: Image.asset(
              fortuneCookieClosedAsset,
              width: fortuneCookieWidth,
              height: _cookieHeight,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
          ),
        ),
        Opacity(
          opacity: t,
          child: Image.asset(fortuneCookieOpenAsset, width: fortuneCookieWidth, excludeFromSemantics: true),
        ),
      ],
    ),
  );
}

import 'dart:io';

import 'package:campus_mate/core/theme/app_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  test('DESIGN.md §5.3 화면별 이름은 같은 이름의 Lucide 아이콘을 쓴다', () {
    expect(AppIcons.house, LucideIcons.house);
    expect(AppIcons.heart, LucideIcons.heart);
    expect(AppIcons.messageCircle, LucideIcons.messageCircle);
    expect(AppIcons.userRound, LucideIcons.userRound);
    expect(AppIcons.x, LucideIcons.x);
    expect(AppIcons.badgeCheck, LucideIcons.badgeCheck);
    expect(AppIcons.graduationCap, LucideIcons.graduationCap);
    expect(AppIcons.mail, LucideIcons.mail);
    expect(AppIcons.send, LucideIcons.send);
    expect(AppIcons.userPlus, LucideIcons.userPlus);
    expect(AppIcons.pause, LucideIcons.pause);
    expect(AppIcons.flag, LucideIcons.flag);
    expect(AppIcons.userX, LucideIcons.userX);
    expect(AppIcons.settings, LucideIcons.settings);
    expect(AppIcons.bell, LucideIcons.bell);
    expect(AppIcons.arrowLeft, LucideIcons.arrowLeft);
    expect(AppIcons.clock, LucideIcons.clock);
    expect(AppIcons.ellipsis, LucideIcons.ellipsis);
    expect(AppIcons.camera, LucideIcons.camera);
    expect(AppIcons.creditCard, LucideIcons.creditCard);
    expect(AppIcons.lock, LucideIcons.lock);
    expect(AppIcons.users, LucideIcons.users);
    expect(AppIcons.chevronRight, LucideIcons.chevronRight);
    expect(AppIcons.check, LucideIcons.check);
    expect(AppIcons.arrowRight, LucideIcons.arrowRight);
    expect(AppIcons.arrowUpRight, LucideIcons.arrowUpRight);
    expect(AppIcons.hourglass, LucideIcons.hourglass);
    expect(AppIcons.imagePlus, LucideIcons.imagePlus);
    expect(AppIcons.images, LucideIcons.images);
    expect(AppIcons.timer, LucideIcons.timer);
    expect(AppIcons.timerOff, LucideIcons.timerOff);
    expect(AppIcons.shieldCheck, LucideIcons.shieldCheck);
    expect(AppIcons.phone, LucideIcons.phone);
    expect(AppIcons.contactRound, LucideIcons.contactRound);
    expect(AppIcons.trash2, LucideIcons.trash2);
    expect(AppIcons.eye, LucideIcons.eye);
    expect(AppIcons.flame, LucideIcons.flame);
    expect(AppIcons.pointer, LucideIcons.pointer);
    expect(AppIcons.mapPin, LucideIcons.mapPin);
    expect(AppIcons.alarmClock, LucideIcons.alarmClock);
    expect(AppIcons.game, LucideIcons.gamepad2);
  });

  test('우리 통할까? 코랄 3D 두 장은 기존 반짝임 · 투표와 다른 파일이고 assets/icons/ 에 있다', () {
    expect(AppIcon3d.sparklesCoral.asset, 'assets/icons/ui-3d-sparkles-coral.webp');
    expect(AppIcon3d.voteCoral.asset, 'assets/icons/ui-3d-vote-coral.webp');
    for (final icon in [AppIcon3d.sparklesCoral, AppIcon3d.voteCoral]) {
      expect(File(icon.asset).existsSync(), isTrue, reason: icon.asset);
    }
  });
}

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'crypto.dart';
import 'store.dart';

class PinWait implements Exception {
  PinWait(this.seconds);
  final int seconds;
}

/// 主题和应用密码，全部放在系统安全存储里。
class Settings extends ChangeNotifier {
  Settings(this.vault, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Vault vault;
  final DateTime Function() _now;
  String theme = 'night';
  bool hasPin = false;
  bool biometric = false;

  /// 离开多少秒后锁定；[lockOnExit] 是只在完全退出、重新打开时才要密码。
  static const lockOnExit = -1;
  int lockAfter = lockOnExit;

  /// 日记正文的字号，标题按比例放大。
  static const fontSizes = [11, 13, 15, 18, 21, 25, 30];
  static const fontNames = ['最小', '更小', '小', '标准', '大', '特大', '超大'];
  String get fontName => fontNames[fontSizes.indexOf(fontSize)];
  int fontSize = 18;

  /// 简洁列表：按年分段，每篇只显示日期、标题和摘要。
  bool simpleList = false;

  /// 每天最多自动检查一次新版本。
  bool autoUpdate = true;
  String? _pin; // 盐:摘要:位数

  static const newPinLength = 4;

  /// 1.0.3 及以前是 6 位，没有记位数；升级后旧密码要照样能解锁。
  int get pinLength {
    final p = _pin?.split(':');
    return p == null ? newPinLength : (p.length > 2 ? int.parse(p[2]) : 6);
  }

  int _fails = 0;
  int _waitUntil = 0;

  Future<void> load() async {
    theme = await vault.read('theme') ?? 'night';
    final f = int.tryParse(await vault.read('font_size') ?? '');
    fontSize = fontSizes.contains(f) ? f! : 18;
    simpleList = await vault.read('list_style') == 'simple';
    autoUpdate = await vault.read('update_auto') != '0';
    _pin = await vault.read('pin');
    hasPin = _pin != null;
    biometric = await vault.read('biometric') == '1';
    lockAfter = int.tryParse(await vault.read('lock_after') ?? '') ?? lockOnExit;
    _fails = int.tryParse(await vault.read('pin_fails') ?? '') ?? 0;
    _waitUntil = int.tryParse(await vault.read('pin_wait') ?? '') ?? 0;
  }

  Future<void> setTheme(String v) async {
    theme = v;
    notifyListeners();
    await vault.write('theme', v);
  }

  Future<void> setAutoUpdate(bool v) async {
    autoUpdate = v;
    notifyListeners();
    await vault.write('update_auto', v ? '1' : '0');
  }

  Future<void> setSimpleList(bool v) async {
    simpleList = v;
    notifyListeners();
    await vault.write('list_style', v ? 'simple' : 'month');
  }

  Future<void> setFontSize(int v) async {
    fontSize = v;
    notifyListeners();
    await vault.write('font_size', '$v');
  }

  Future<void> setBiometric(bool v) async {
    await vault.write('biometric', v ? '1' : '0');
    biometric = v;
    notifyListeners();
  }

  Future<void> setLockAfter(int v) async {
    lockAfter = v;
    notifyListeners();
    await vault.write('lock_after', '$v');
  }

  Future<void> setPin(String pin) async {
    final salt = randomBytes(16);
    final v = '${base64Encode(salt)}:${base64Encode(await hashPin(pin, salt))}:${pin.length}';
    await vault.write('pin', v);
    _pin = v;
    hasPin = true;
    notifyListeners();
  }

  Future<void> clearPin() async {
    await vault.delete('pin');
    await vault.write('biometric', '0');
    _pin = null;
    hasPin = biometric = false;
    notifyListeners();
  }

  /// 连错 5 次等 30 秒，之后每错一次加倍，最多 1 小时；重启 App 也不会清零。
  Future<bool> checkPin(String pin) async {
    final now = _now().millisecondsSinceEpoch;
    if (now < _waitUntil) {
      // 手机时间被往回调时，最多也只等 1 小时。
      final left = ((_waitUntil - now) / 1000).ceil();
      throw PinWait(left.clamp(1, 3600));
    }
    final p = _pin!.split(':');
    if (sameBytes(await hashPin(pin, base64Decode(p[0])), base64Decode(p[1]))) {
      if (_fails > 0) {
        _fails = 0;
        await vault.write('pin_fails', '0');
      }
      return true;
    }
    _fails++;
    await vault.write('pin_fails', '$_fails');
    if (_fails >= 5) {
      final secs = (30 * (1 << (_fails - 5).clamp(0, 7))).clamp(30, 3600);
      _waitUntil = now + secs * 1000;
      await vault.write('pin_wait', '$_waitUntil');
      throw PinWait(secs);
    }
    return false;
  }
}

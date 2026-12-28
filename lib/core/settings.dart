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
  int lockAfter = 0; // 秒
  String? _pin;
  int _fails = 0;
  int _waitUntil = 0;

  Future<void> load() async {
    theme = await vault.read('theme') ?? 'night';
    _pin = await vault.read('pin');
    hasPin = _pin != null;
    biometric = await vault.read('biometric') == '1';
    lockAfter = int.tryParse(await vault.read('lock_after') ?? '') ?? 0;
    _fails = int.tryParse(await vault.read('pin_fails') ?? '') ?? 0;
    _waitUntil = int.tryParse(await vault.read('pin_wait') ?? '') ?? 0;
  }

  Future<void> setTheme(String v) async {
    theme = v;
    notifyListeners();
    await vault.write('theme', v);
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
    final v = '${base64Encode(salt)}:${base64Encode(await hashPin(pin, salt))}';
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

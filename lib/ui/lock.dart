import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import 'common.dart';
import 'theme.dart';

/// 数字密码页：解锁、设置新密码、验证旧密码共用。
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.scheme, required this.title, required this.hint, required this.length, required this.onDone,
    this.onBiometric, this.onClose});
  final Scheme scheme;
  final String title, hint;
  final int length;

  /// 返回错误提示；返回 null 表示通过。
  final Future<String?> Function(String pin) onDone;
  final VoidCallback? onBiometric, onClose;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  String? _error;
  bool _busy = false;

  @override
  void didUpdateWidget(PinPad old) {
    super.didUpdateWidget(old);
    if (old.hint != widget.hint) {
      _pin = '';
      _error = null;
    }
  }

  Future<void> _tap(String d) async {
    if (_busy || _pin.length >= widget.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length < widget.length) return;
    _busy = true;
    String? err;
    try {
      err = await widget.onDone(_pin);
    } catch (_) {
      err = '没有成功，请再试一次';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _pin = '';
      _error = err;
    });
    if (err != null) HapticFeedback.heavyImpact();
  }

  Widget _key(String label, VoidCallback? onTap, {bool plain = false}) => SizedBox(
        width: 74,
        height: 74,
        child: Material(
          color: plain ? Colors.transparent : Colors.white.withValues(alpha: .1),
          shape: CircleBorder(side: plain ? BorderSide.none : BorderSide(color: Colors.white.withValues(alpha: .18))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Center(
                child: Text(label,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(color: Colors.white, fontSize: plain ? 15 : 31, fontWeight: plain ? FontWeight.w400 : FontWeight.w300))),
          ),
        ),
      );

  Widget _row(List<Widget> c) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < c.length; i++) ...[if (i > 0) const SizedBox(width: 24), c[i]]
      ]));

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Material(
          child: Stack(children: [
            Positioned.fill(child: Scenery(widget.scheme, ridge: 330, moon: const Alignment(.63, -.77), moonSize: 15)),
            SafeArea(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: 360,
                    child: Column(children: [
                      const SizedBox(height: 40),
                      Text(widget.title,
                          style: serifTitle.copyWith(color: Colors.white, fontSize: 38, letterSpacing: 8)),
                      const SizedBox(height: 10),
                      Text(_error ?? widget.hint,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Colors.white, fontSize: 14, fontWeight: _error == null ? FontWeight.w400 : FontWeight.w700)),
                      const SizedBox(height: 28),
                      Semantics(
                        label: '已输入 ${_pin.length} 位',
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          for (var i = 0; i < widget.length; i++)
                            Container(
                              width: 12,
                              height: 12,
                              margin: const EdgeInsets.symmetric(horizontal: 9),
                              decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i < _pin.length ? Colors.white : null,
                                  border: Border.all(color: Colors.white, width: 1.3)),
                            ),
                        ]),
                      ),
                      const SizedBox(height: 38),
                      for (final r in ['123', '456', '789']) _row([for (final d in r.split('')) _key(d, () => _tap(d))]),
                      _row([
                        widget.onBiometric != null
                            ? _key('指纹', widget.onBiometric, plain: true)
                            : widget.onClose != null
                                ? _key('取消', widget.onClose, plain: true)
                                : const SizedBox(width: 74),
                        _key('0', () => _tap('0')),
                        _key('删除', () {
                          if (!_busy && _pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
                        }, plain: true),
                      ]),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
}

Future<String?> verifyPin(Settings s, String pin) async {
  try {
    return await s.checkPin(pin) ? null : '密码不对，请重试';
  } on PinWait catch (w) {
    final t = w.seconds >= 60 ? '${(w.seconds / 60).ceil()} 分钟' : '${w.seconds} 秒';
    return '错误次数太多，请等 $t 后再试';
  }
}

/// 设置新密码（输入两遍）。改密码时先验证旧的。
class SetPinPage extends StatefulWidget {
  const SetPinPage({super.key, required this.change});
  final bool change;
  @override
  State<SetPinPage> createState() => _SetPinPageState();
}

class _SetPinPageState extends State<SetPinPage> {
  late int _step = widget.change ? 0 : 1;
  String _first = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return PinPad(
      scheme: Scheme.of(s.theme),
      title: _step == 0 ? '旧密码' : '新密码',
      length: _step == 0 ? s.pinLength : Settings.newPinLength,
      hint: const ['先输入现在的密码', '设置 4 位数字，忘了无法找回', '再输入一遍'][_step],
      onClose: () => Navigator.pop(context, false),
      onDone: (pin) async {
        if (_step == 0) {
          final e = await verifyPin(s, pin);
          if (e == null && mounted) setState(() => _step = 1);
          return e;
        }
        if (_step == 1) {
          setState(() {
            _first = pin;
            _step = 2;
          });
          return null;
        }
        if (pin != _first) return '两遍不一样，请再输入一遍';
        await s.setPin(pin);
        if (context.mounted) Navigator.pop(context, true);
        return null;
      },
    );
  }
}

class VerifyPinPage extends StatelessWidget {
  const VerifyPinPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return PinPad(
      scheme: Scheme.of(s.theme),
      title: '关闭密码',
      hint: '输入现在的密码',
      length: s.pinLength,
      onClose: () => Navigator.pop(context, false),
      onDone: (pin) async {
        final e = await verifyPin(s, pin);
        if (e == null && context.mounted) Navigator.pop(context, true);
        return e;
      },
    );
  }
}

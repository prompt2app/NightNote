import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/update.dart';
import '../core/version.dart';
import 'common.dart';
import 'theme.dart';

bool _showing = false;

/// 更新窗口同时只弹一个（自动提醒和手动检查可能碰到一起）。
Future<void> showUpdate(BuildContext context, Release r) async {
  if (_showing) return;
  _showing = true;
  try {
    await showSheet<void>(context, _UpdateSheet(r));
  } finally {
    _showing = false;
  }
}

/// 正在手动检查，设置页据此显示「正在检查…」。
final checkingUpdate = ValueNotifier(false);

/// 设置里手动点「检查更新」。
Future<void> checkUpdate(BuildContext context) async {
  if (checkingUpdate.value) return; // 连点只算一次
  checkingUpdate.value = true;
  final updater = AppScope.of(context).updater;
  try {
    final Release? r;
    try {
      r = await updater.check();
    } finally {
      checkingUpdate.value = false;
    }
    if (!context.mounted) return;
    r == null ? toast(context, '已经是最新版本 $appVersion') : await showUpdate(context, r);
  } catch (_) {
    if (context.mounted) toast(context, '没连上服务器，请检查网络后再试');
  }
}

enum _Stage { ask, loading, permission, ready }

class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet(this.release);
  final Release release;
  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> with WidgetsBindingObserver {
  late final _app = AppScope.of(context);
  _Stage _stage = _Stage.ask;
  int _got = 0, _total = 0;
  bool _patch = false;
  String? _error;
  UpdateTask? _task;
  File? _file;
  bool _opening = false;
  Completer<void>? _back;

  Release get r => widget.release;

  void _returned() {
    if (!(_back?.isCompleted ?? true)) _back!.complete();
  }

  /// 打开系统页面，直到用户回来都算「在外面办事」，不因为离开而马上上锁。
  Future<void> _outside(Future<void> Function() open) => _app.external(() async {
        final back = _back = Completer<void>();
        await open();
        await back.future.timeout(const Duration(minutes: 3), onTimeout: () {});
      });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _task?.cancel();
    _returned();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.resumed) _returned();
    // 从「允许安装」设置页回来，允许了就接着装。
    if (state == AppLifecycleState.resumed && _stage == _Stage.permission && await Updater.canInstall()) _install();
  }

  Future<void> _start() async {
    if (r.apk == null) {
      await Updater.openPage(r.page);
      return;
    }
    setState(() {
      _stage = _Stage.loading;
      _error = null;
      _got = _total = 0;
    });
    var shown = 0;
    final task = _task = UpdateTask((got, total, patch) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!mounted || (now - shown < 100 && got != total && got != 0)) return;
      shown = now;
      setState(() {
        _got = got;
        _total = total;
        _patch = patch;
      });
    });
    try {
      _file = await _app.updater.download(r, task);
      if (mounted) await _install();
    } on UpdateCancelled {
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.ask;
        _error = '没下载完，请检查网络后重试。';
      });
    }
  }

  Future<void> _install() async {
    if (_opening) return; // 系统安装窗口也只打开一次
    _opening = true;
    try {
      if (!await Updater.canInstall()) {
        if (mounted) setState(() => _stage = _Stage.permission);
        return;
      }
      if (mounted) setState(() => _stage = _Stage.ready);
      await _outside(() => Updater.install(_file!));
    } catch (_) {
      if (mounted) {
        setState(() {
          _stage = _Stage.ask;
          _error = '没能打开安装界面，请重试。';
        });
      }
    } finally {
      _opening = false;
    }
  }

  static String _mb(int b) => '${(b / 1048576).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    const text = TextStyle(fontSize: 14, height: 1.7, color: body2);
    Widget quiet(String t, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: SizedBox(width: double.infinity, height: 48, child: TextButton(onPressed: f, child: Text(t))));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SheetTitle('夜记 ${r.version} 可以更新了'),
      const SizedBox(height: 10),
      for (final n in r.notes.take(6))
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
                padding: const EdgeInsets.only(top: 9, right: 10),
                child: CircleAvatar(radius: 2.5, backgroundColor: Theme.of(context).colorScheme.primary)),
            Expanded(child: Text(n, style: text)),
          ]),
        ),
      const SizedBox(height: 8),
      if (_error != null) Text(_error!, style: const TextStyle(fontSize: 14, color: danger)),
      ...switch (_stage) {
        _Stage.ask => [
            const Text('更新后，日记和账目都会保留。', style: TextStyle(fontSize: 13, color: muted)),
            const SizedBox(height: 20),
            BigButton(_error == null ? '立即更新' : '重试', onTap: _start),
            quiet('以后再说', () {
              _app.updater.snooze(r);
              Navigator.pop(context);
            }),
          ],
        _Stage.loading => [
            const SizedBox(height: 10),
            ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(minHeight: 7, value: _total > 0 ? _got / _total : null, backgroundColor: hairline)),
            const SizedBox(height: 10),
            Text(
                _total > 0 && _got == _total
                    ? '正在准备安装'
                    : '${_patch ? '增量更新，只下载有变化的部分' : '正在下载安装包'}${_total > 0 ? '　${_mb(_got)} / ${_mb(_total)}' : ''}',
                style: const TextStyle(fontSize: 13, color: muted)),
            quiet('取消', () => Navigator.pop(context)),
          ],
        _Stage.permission => [
            const Text('安卓需要你允许夜记安装更新：在下一个页面打开夜记的「允许」开关，再返回这里。', style: text),
            const SizedBox(height: 20),
            BigButton('去允许', onTap: () => _outside(Updater.openInstallSettings)),
            quiet('以后再说', () => Navigator.pop(context)),
          ],
        _Stage.ready => [
            const Text('已下载好，请在系统弹出的窗口里点「更新」。', style: text),
            const SizedBox(height: 20),
            BigButton('安装', onTap: _install),
            quiet('以后再说', () => Navigator.pop(context)),
          ],
      },
    ]);
  }
}

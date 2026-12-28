import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/crypto.dart';
import '../core/models.dart';
import '../core/photos.dart';
import '../core/settings.dart';
import '../core/update.dart';
import '../core/version.dart';
import 'common.dart';
import 'font_sheet.dart';
import 'lock.dart';
import 'theme.dart';
import 'update_sheet.dart';

const _delays = {Settings.lockOnExit: '退出应用后', 0: '离开后立即', 60: '离开 1 分钟后', 300: '离开 5 分钟后', 1800: '离开 30 分钟后'};

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<bool> _open(BuildContext c, Widget p) async =>
      await Navigator.push<bool>(c, MaterialPageRoute(fullscreenDialog: true, builder: (_) => p)) ?? false;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), s = app.settings;
    return ListenableBuilder(
      listenable: Listenable.merge([s, app.store]),
      builder: (context, _) {
        final scheme = Scheme.of(s.theme);
        Widget row(String t, Widget trailing, VoidCallback? onTap) => InkWell(
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 54),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: hairline))),
                child: Row(children: [
                  Expanded(child: Text(t, style: const TextStyle(fontSize: 16))),
                  trailing,
                ]),
              ),
            );
        Widget value(String t) => Row(children: [
              Text(t, style: const TextStyle(fontSize: 14, color: muted)),
              const Icon(Icons.chevron_right, color: muted, size: 20),
            ]);
        Widget toggle(bool v, ValueChanged<bool> f) =>
            Switch(value: v, onChanged: f, activeTrackColor: scheme.deep, activeThumbColor: Colors.white);

        Future<void> setLock(bool on) async {
          if (on) {
            if (await _open(context, const SetPinPage(change: false)) && context.mounted) {
              toast(context, '密码已设置，下次打开时需要输入');
            }
          } else if (await _open(context, const VerifyPinPage())) {
            await s.clearPin();
          }
        }

        Future<void> setBio(bool on) async {
          if (on) {
            try {
              final auth = LocalAuthentication();
              if ((await auth.getAvailableBiometrics()).isEmpty) {
                if (context.mounted) toast(context, '请先在手机系统设置里录入指纹或面容');
                return;
              }
              final ok = await app.external(
                  () => auth.authenticate(localizedReason: '验证后就能用指纹或面容解锁', biometricOnly: true));
              if (!ok) return;
            } catch (_) {
              if (context.mounted) toast(context, '没有通过验证，请再试一次');
              return;
            }
          }
          await s.setBiometric(on);
        }

        return Scaffold(
          appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white),
          body: ListView(padding: const EdgeInsets.fromLTRB(28, 0, 28, 32), children: [
            Text('设置', style: serifTitle.copyWith(fontSize: 30)),
            const SizedBox(height: 8),
            row('主题', value(scheme.name), () => showSheet<void>(context, const _ThemeSheet())),
            row('日记列表', value(s.simpleList ? '简洁' : '按月'), () => showSheet<void>(context, const _ListStyleSheet())),
            row('日记字体大小', value(s.fontName), () => showModalBottomSheet<void>(
                context: context, backgroundColor: Colors.white, builder: (_) => FontSheet(s, sample: true))),
            const Padding(
                padding: EdgeInsets.only(top: 26, bottom: 2),
                child: Text('应用密码', style: TextStyle(fontSize: 13, color: muted))),
            row('打开时需要密码', toggle(s.hasPin, setLock), () => setLock(!s.hasPin)),
            if (s.hasPin) ...[
              row('用指纹或面容解锁', toggle(s.biometric, setBio), () => setBio(!s.biometric)),
              row('什么时候锁定', value(_delays[s.lockAfter] ?? ''), () async {
                final v = await pick(context, '什么时候锁定', _delays, s.lockAfter);
                if (v != null) await s.setLockAfter(v);
              }),
              row('修改密码', value(''), () async {
                if (await _open(context, const SetPinPage(change: true)) && context.mounted) toast(context, '密码已修改');
              }),
              if (Platform.isAndroid)
                const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text('手机锁屏后，再打开夜记总要输入密码。', style: TextStyle(fontSize: 13, color: muted))),
            ],
            const SizedBox(height: 24),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(children: [
                Positioned.fill(child: Scenery(scheme, ridge: 96, moon: const Alignment(.76, -.62), moonSize: 8)),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('换手机', style: serifTitle.copyWith(fontSize: 19, color: Colors.white)),
                    const SizedBox(height: 6),
                    const Padding(
                      padding: EdgeInsets.only(right: 44),
                      child: Text('把全部内容导出成一个加密文件，再到新手机上导入。新手机上已有的内容会保留。',
                          style: TextStyle(fontSize: 13, height: 1.65, color: Colors.white)),
                    ),
                    const SizedBox(height: 18),
                    Row(children: [
                      Expanded(
                          child: FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: Colors.white, foregroundColor: scheme.deep, minimumSize: const Size(0, 46)),
                              onPressed: () => app.store.count == 0
                                  ? toast(context, '还没有内容可以导出')
                                  : showSheet<void>(context, const _ExportSheet()),
                              child: const Text('导出备份'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: scheme.deep.withValues(alpha: .85), minimumSize: const Size(0, 46)),
                              onPressed: () => startImport(context),
                              child: const Text('导入备份'))),
                    ]),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 18),
            if (Updater.supported) ...[
              row('自动检查更新', toggle(s.autoUpdate, s.setAutoUpdate), () => s.setAutoUpdate(!s.autoUpdate)),
              ValueListenableBuilder(
                  valueListenable: checkingUpdate,
                  builder: (context, busy, _) =>
                      row('检查更新', value(busy ? '正在检查…' : appVersion), () => checkUpdate(context))),
              const SizedBox(height: 18),
            ],
            const Text('日记、图片和账目只存在这台手机里，不会上传。App 只在检查和下载更新时联网。卸载前请先导出备份。',
                style: TextStyle(fontSize: 13, height: 1.7, color: muted)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: muted),
                  onPressed: () => showLicensePage(context: context, applicationName: 'NightNote 夜记', applicationVersion: appVersion),
                  child: const Text('NightNote 夜记 $appVersion，开源许可', style: TextStyle(fontSize: 13))),
            ),
          ]),
        );
      },
    );
  }
}

class _ThemeSheet extends StatelessWidget {
  const _ThemeSheet();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Column(children: [
        const SheetTitle('主题'),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, box) => Wrap(spacing: 12, runSpacing: 16, children: [
            for (final t in schemes)
              Semantics(
                button: true,
                selected: t.id == s.theme,
                child: GestureDetector(
                  onTap: () => s.setTheme(t.id),
                  child: SizedBox(
                    width: ((box.maxWidth - 24) / 3).floorToDouble(),
                    child: Column(children: [
                      Container(
                        height: 150,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(width: 2, color: t.id == s.theme ? t.accent : Colors.transparent)),
                        child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Scenery(t, ridge: 92, moon: const Alignment(.3, -.5), moonSize: 7)),
                      ),
                      const SizedBox(height: 6),
                      Text(t.name,
                          style: TextStyle(
                              fontSize: 14,
                              color: t.id == s.theme ? t.accent : ink,
                              fontWeight: t.id == s.theme ? FontWeight.w600 : FontWeight.w400)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// 两种列表风格，各配一张小示意图。
class _ListStyleSheet extends StatelessWidget {
  const _ListStyleSheet();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final scheme = Scheme.of(s.theme);
        Widget bar(double w, double h, Color c) =>
            Container(width: w, height: h, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)));
        const line = Color(0xFFD5DAE8);
        Widget month() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (var i = 0; i < 14; i++) bar(3, 11, const [2, 7, 11].contains(i) ? scheme.accent : hairline),
              ]),
              for (final photo in const [true, false, true])
                Padding(
                  padding: const EdgeInsets.only(top: 13),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    bar(13, 15, scheme.accent),
                    const SizedBox(width: 9),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      bar(44, 6, ink),
                      const SizedBox(height: 5),
                      bar(56, 4, line),
                      const SizedBox(height: 4),
                      bar(40, 4, line),
                    ]),
                    const Spacer(),
                    if (photo) bar(22, 22, scheme.wash),
                  ]),
                ),
            ]);
        Widget simple() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              bar(34, 9, ink),
              for (var i = 0; i < 4; i++)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 6.5),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: hairline))),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    bar(15, 6, scheme.accent),
                    const SizedBox(width: 9),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      bar(const [52.0, 38.0, 46.0, 30.0][i], 6, ink),
                      const SizedBox(height: 5),
                      bar(72, 4, line),
                    ]),
                  ]),
                ),
            ]);
        Widget option(bool v, String name, String text, Widget picture) {
          final on = s.simpleList == v;
          return Expanded(
            child: Semantics(
              button: true,
              selected: on,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => s.setSimpleList(v),
                child: Column(children: [
                  Container(
                    height: 168,
                    width: double.infinity,
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(width: 2, color: on ? scheme.accent : hairline)),
                    child: ExcludeSemantics(child: picture),
                  ),
                  const SizedBox(height: 8),
                  Text(name,
                      style: TextStyle(
                          fontSize: 15, color: on ? scheme.accent : ink, fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
                  const SizedBox(height: 2),
                  Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, height: 1.5, color: muted)),
                ]),
              ),
            ),
          );
        }

        return Column(children: [
          const SheetTitle('日记列表'),
          const SizedBox(height: 18),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            option(false, '按月', '显示写过的日子和图片', month()),
            const SizedBox(width: 14),
            option(true, '简洁', '按年分段，只有文字', simple()),
          ]),
        ]);
      },
    );
  }
}

class _PasswordField extends StatefulWidget {
  const _PasswordField(this.controller, this.hint, {this.error, this.onSubmitted});
  final TextEditingController controller;
  final String hint;
  final String? error;
  final VoidCallback? onSubmitted;
  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: _hidden,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.visiblePassword,
        onSubmitted: (_) => widget.onSubmitted?.call(),
        decoration: InputDecoration(
          hintText: widget.hint,
          hintStyle: const TextStyle(color: Color(0xFF9AA0B5)),
          errorText: widget.error,
          errorMaxLines: 3,
          enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFCCD2E4))),
          suffixIcon: TextButton(
              onPressed: () => setState(() => _hidden = !_hidden), child: Text(_hidden ? '显示' : '隐藏')),
        ),
      );
}

class _ExportSheet extends StatefulWidget {
  const _ExportSheet();
  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  final _a = TextEditingController(), _b = TextEditingController();
  String? _errorA, _errorB;
  bool _busy = false, _delivered = false;
  File? _file;
  int _skipped = 0;
  final _name = '夜记备份-${dayKey(DateTime.now())}.diary';

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    setState(() {
      _errorA = _a.text.length < 6 ? '至少 6 个字符' : null;
      _errorB = _a.text != _b.text ? '两次输入的不一样' : null;
    });
    if (_errorA != null || _errorB != null) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final store = AppScope.of(context).store;
      final f = File('${(await getTemporaryDirectory()).path}/$_name');
      _skipped = await store.exportBackup(f, _a.text);
      if (mounted) setState(() => _file = f);
    } catch (_) {
      if (mounted) setState(() => _errorB = '导出没有成功，请检查手机空间后再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveFile() async {
    try {
      final uri = await AppScope.of(context).external(() => FilePicker.supportsSaveFileFromStream
          ? FilePicker.saveFileFromStream(
              fileName: _name, data: _file!.openRead().map((b) => b is Uint8List ? b : Uint8List.fromList(b)))
          : FilePicker.saveFile(fileName: _name, bytes: _file!.readAsBytesSync()));
      if (uri != null && mounted) setState(() => _delivered = true);
    } catch (_) {
      if (mounted) setState(() => _errorB = '没保存上，请换个位置再试');
    }
  }

  Future<void> _share() async {
    final app = AppScope.of(context);
    try {
      final r = await app.external(() => SharePlus.instance
          .share(ShareParams(files: [XFile(_file!.path, mimeType: 'application/octet-stream')])));
      if (r.status == ShareResultStatus.success && mounted) setState(() => _delivered = true);
    } catch (_) {
      if (mounted) setState(() => _errorB = '没发出去，请改用「保存到手机」');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final photos = app.store.photoIds.length;
    const text = TextStyle(fontSize: 14, height: 1.7, color: body2);
    if (_file != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SheetTitle(_delivered ? '备份已导出' : '备份做好了'),
        const SizedBox(height: 8),
        Text(_delivered ? '在新手机上装好夜记，打开设置，点「导入备份」，选这个文件。\n$_name' : '选一个地方存放。文件已加密，没有备份密码打不开。\n$_name', style: text),
        if (_skipped > 0) Text('有 $_skipped 张图片读不出来，没有放进备份。', style: const TextStyle(color: danger, fontSize: 13)),
        if (_errorB != null) Text(_errorB!, style: const TextStyle(color: danger, fontSize: 13)),
        const SizedBox(height: 22),
        if (_delivered)
          BigButton('完成', onTap: () => Navigator.pop(context))
        else ...[
          BigButton('保存到手机', onTap: _saveFile),
          const SizedBox(height: 6),
          SizedBox(width: double.infinity, height: 48, child: TextButton(onPressed: _share, child: const Text('发送到微信或其他 App'))),
        ],
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SheetTitle('给备份设个密码'),
      const SizedBox(height: 8),
      Text('在新手机上导入时要用。密码忘了无法找回，备份也打不开。${photos > 0 ? '\n包含 $photos 张图片，导出会慢一些。' : ''}', style: text),
      const SizedBox(height: 10),
      _PasswordField(_a, '备份密码', error: _errorA),
      const SizedBox(height: 8),
      _PasswordField(_b, '再输入一遍', error: _errorB, onSubmitted: _make),
      const SizedBox(height: 26),
      BigButton(_busy ? '正在加密' : '导出 ${app.store.diaries.length} 篇日记、${app.store.ledgers.length} 笔账', busy: _busy, onTap: _make),
    ]);
  }
}

Future<void> startImport(BuildContext context) async {
  final app = AppScope.of(context);
  try {
    // 不按扩展名过滤：安卓系统不认识 .diary，过滤后会选不中文件。
    final f = await app.external(() => FilePicker.pickFile());
    if (f == null) return;
    // 边读边写到缓存，带图片的备份可能很大。
    final copy = File('${(await getTemporaryDirectory()).path}/import.diary');
    try {
      final out = copy.openWrite();
      try {
        await out.addStream(f.readAsByteStream());
      } finally {
        await out.close();
      }
      if (context.mounted) await showSheet<void>(context, ImportSheet(f.name, copy));
    } finally {
      await PhotoPicker.cleanUp(copy.parent);
    }
  } catch (_) {
    if (context.mounted) toast(context, '读不了这个文件，请换个位置再试');
  }
}

class ImportSheet extends StatefulWidget {
  const ImportSheet(this.name, this.file, {super.key});
  final String name;
  final File file;
  @override
  State<ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<ImportSheet> {
  final _pw = TextEditingController();
  String? _error, _done;
  bool _busy = false;

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_busy) return;
    if (_pw.text.isEmpty) return setState(() => _error = '请输入备份密码');
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await AppScope.of(context).store.importBackup(widget.file, _pw.text);
      _done = [
        '新增 ${r.added} 条',
        if (r.updated > 0) '更新 ${r.updated} 条',
        if (r.kept > 0) '${r.kept} 条手机里已经有了',
        if (r.bad > 0) '${r.bad} 条内容有问题，没有导入',
      ].join('，');
    } on BackupException catch (e) {
      _error = switch (e.error) {
        BackupError.wrongPassword => '密码不对，请输入导出时设的备份密码。',
        BackupError.notBackup => '这不是夜记的备份文件，请重新选择。',
        BackupError.damaged => '文件不完整，请从旧手机重新导出一份。',
        BackupError.newerVersion => '这个备份来自更新的版本，请先更新夜记。',
      };
    } catch (_) {
      _error = '没有全部导入，请检查手机空间后再试一次。';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SheetTitle(_done == null ? '导入备份' : '导入完成'),
        const SizedBox(height: 8),
        Text(_done == null ? '${widget.name}\n同一条两边都有时，留下较新的那份。' : '$_done。',
            style: const TextStyle(fontSize: 14, height: 1.7, color: body2)),
        if (_done == null) ...[
          const SizedBox(height: 10),
          _PasswordField(_pw, '备份密码', error: _error, onSubmitted: _run),
        ],
        const SizedBox(height: 26),
        BigButton(_done != null ? '完成' : _busy ? '正在导入' : '导入',
            busy: _busy, onTap: _done != null ? () => Navigator.pop(context) : _run),
      ]);
}

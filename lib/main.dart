import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/photos.dart';
import 'core/settings.dart';
import 'core/store.dart';
import 'core/update.dart';
import 'ui/common.dart';
import 'ui/home.dart';
import 'ui/lock.dart';
import 'ui/theme.dart';

class DeviceVault implements Vault {
  // resetOnError 必须关掉：读取出错时它会清空钥匙，日记就再也打不开了。
  static const _s = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Noto Serif SC'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final vault = DeviceVault();
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/records');
  final cache = await getTemporaryDirectory();
  await PhotoPicker.cleanUp(cache);
  runApp(DiaryApp(store: Store(dir, vault), settings: Settings(vault), updater: Updater(vault, cache)));
}

class DiaryApp extends StatefulWidget {
  const DiaryApp({super.key, required this.store, required this.settings, required this.updater});
  final Store store;
  final Updater updater;
  final Settings settings;
  @override
  State<DiaryApp> createState() => _DiaryAppState();
}

class _DiaryAppState extends State<DiaryApp> with WidgetsBindingObserver {
  static const _screen = MethodChannel('nightnote/screen');
  final _auth = LocalAuthentication();
  bool _ready = false, _locked = false, _covered = false, _authing = false;
  Object? _error;
  int _external = 0;
  DateTime? _left;

  Settings get _s => widget.settings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _s.addListener(_refresh);
    // 手机锁屏后一定要重新输密码，不管「什么时候锁定」怎么选，也不管是不是正在选图片。
    _screen.setMethodCallHandler((call) async {
      if (call.method == 'off' && _ready && _s.hasPin && !_locked) _lock();
    });
    _load();
  }

  @override
  void dispose() {
    _screen.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    _s.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      await _s.load();
      await widget.store.load();
      if (!mounted) return;
      setState(() {
        _ready = true;
        _locked = _s.hasPin;
      });
      if (_locked) _biometric();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _lock() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _locked = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_ready || !_s.hasPin || _authing) return;
    if (state == AppLifecycleState.resumed) {
      final left = _left;
      _left = null;
      setState(() => _covered = false);
      if (left != null && !_locked) {
        // 正在选文件或分享时放宽到 3 分钟，免得选完文件又要解锁。
        final limit = _external > 0 && _s.lockAfter < 180 ? 180 : _s.lockAfter;
        final gone = DateTime.now().difference(left).inSeconds;
        if (_s.lockAfter != Settings.lockOnExit && (gone < 0 || gone >= limit)) _lock();
      }
      if (_locked) _biometric();
    } else {
      // 离开前盖住内容，最近任务里看不到日记。
      if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) _left ??= DateTime.now();
      setState(() => _covered = true);
    }
  }

  /// 锁定时按返回键直接退到桌面，不能动到下面的页面。
  @override
  Future<bool> didPopRoute() async {
    if (!_locked) return false;
    await SystemNavigator.pop();
    return true;
  }

  Future<void> _biometric() async {
    if (!_s.biometric || _authing) return;
    _authing = true;
    try {
      final ok = await _auth.authenticate(localizedReason: '解锁夜记', biometricOnly: true);
      if (ok && mounted) setState(() => _locked = false);
    } catch (_) {
      // 取消或不可用时，用数字密码。
    } finally {
      _authing = false;
      _left = null;
      if (mounted) setState(() => _covered = false);
    }
  }

  Future<T> _withExternal<T>(Future<T> Function() job) async {
    _external++;
    try {
      return await job();
    } finally {
      // 等 resumed 事件先处理完。
      Timer(const Duration(seconds: 1), () => _external--);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Scheme.of(_s.theme);
    return AppScope(
      store: widget.store,
      settings: _s,
      updater: widget.updater,
      external: _withExternal,
      locked: () => _locked,
      child: MaterialApp(
        title: '夜记',
        debugShowCheckedModeBanner: false,
        theme: themeFor(scheme),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: const [
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: _error != null
            ? _LoadError(_error!, _load)
            : _ready
                ? const HomePage()
                : Scaffold(backgroundColor: scheme.sky.first),
        builder: (context, child) => Stack(children: [
          ExcludeSemantics(
              excluding: _locked, child: ExcludeFocus(excluding: _locked, child: child!)),
          if (_locked)
            Positioned.fill(
              child: PinPad(
                scheme: scheme,
                title: '夜记',
                hint: '输入密码，翻开日记',
                length: _s.pinLength,
                onBiometric: _s.biometric ? _biometric : null,
                onDone: (pin) async {
                  final e = await verifyPin(_s, pin);
                  if (e == null && mounted) setState(() => _locked = false);
                  return e;
                },
              ),
            )
          else if (_covered)
            Positioned.fill(
                child: Scenery(scheme, ridge: 330, moon: const Alignment(.63, -.77), moonSize: 15)),
        ]),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError(this.error, this.retry);
  final Object error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('日记暂时打不开', style: serifTitle.copyWith(fontSize: 25)),
            const SizedBox(height: 10),
            Text(error is KeyMissing
                ? '这台手机里保存的解密钥匙不见了，日记文件还在，没有被改动。请先重启手机再试；还不行的话，需要重装 App 后用备份文件恢复。'
                : '读取失败，日记文件没有被改动。请重试，或重启手机后再打开。'),
            const SizedBox(height: 24),
            BigButton('重试', onTap: retry),
          ]),
        ),
      );
}

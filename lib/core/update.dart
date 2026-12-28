import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/services.dart';

import 'store.dart';
import 'version.dart';

/// 整个 App 只有这个文件会联网：读官网的版本文件、下载安装包。请求里不带任何日记、账目或设备信息。
const _hosts = ['prompt2app.cn', 'prompt2app.dev'];
const _testBase = String.fromEnvironment('UPDATE_BASE'); // 只给本地测试用

int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split('.').map((x) => int.tryParse(x) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

class Release {
  Release({required this.version, required this.notes, required this.apk, this.patch, this.sha256, required this.page});
  final String version;
  final List<String> notes;
  final Uri? apk, patch;
  final String? sha256;
  final Uri page;

  /// [base] 是读到版本文件的那个站点；下载也走同一个站点，国内走国内。
  static Release parse(Map<String, dynamic> j, Uri base, {String current = appVersion}) {
    const key = 'android-arm64';
    Uri? link(Object? v) {
      if (v is! String) return null;
      final u = Uri.parse(v);
      // 只认自家网站的地址，别的一律不下载。
      if (!_hosts.contains(u.host)) return null;
      return u.replace(scheme: base.scheme, host: base.host, port: base.hasPort ? base.port : null);
    }

    final patches = (j['patches'] as Map?)?[key] as Map?;
    final sha = (j['sha256'] as Map?)?[key];
    final hash = sha is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ? sha : null;
    return Release(
      version: j['version'] as String,
      notes: [for (final n in ((j['notes'] as Map?)?['zh'] as List? ?? const [])) if (n is String) n],
      apk: link((j['downloads'] as Map?)?[key]),
      patch: hash == null ? null : link(patches?[current]),
      sha256: hash,
      page: base.resolve('/apps/nightnote/'),
    );
  }

  bool get isNew => compareVersions(version, appVersion) > 0;
}

class UpdateCancelled implements Exception {}

class Updater {
  Updater(this.vault, this.cacheDir, {DateTime Function()? now}) : _now = now ?? DateTime.now;
  final Vault vault;
  final Directory cacheDir;
  final DateTime Function() _now;
  static const _channel = MethodChannel('nightnote/update');

  static bool get supported => Platform.isAndroid && Abi.current() == Abi.androidArm64;

  Directory get _dir => Directory('${cacheDir.path}/update');

  Future<Release?> check() async {
    final bases = _testBase.isNotEmpty ? [Uri.parse(_testBase)] : [for (final h in _hosts) Uri.https(h)];
    Object? error;
    for (final base in bases) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final text = await () async {
          final res = await (await client.getUrl(base.resolve('/apps/nightnote/latest.json'))).close();
          if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
          return res.transform(utf8.decoder).join();
        }()
            .timeout(const Duration(seconds: 12));
        await vault.write('update_last', '${_now().millisecondsSinceEpoch}');
        final r = Release.parse(jsonDecode(text) as Map<String, dynamic>, base);
        return r.isNew ? r : null;
      } catch (e) {
        error = e;
      } finally {
        client.close(force: true);
      }
    }
    throw error!;
  }

  /// 自动检查：一天最多一次；点过「以后再说」的版本三天内不再提醒。出错就当没有。
  Future<Release?> autoCheck() async {
    final now = _now().millisecondsSinceEpoch;
    final last = int.tryParse(await vault.read('update_last') ?? '') ?? 0;
    if ((now - last).abs() < const Duration(hours: 20).inMilliseconds) return null;
    try {
      final r = await check();
      if (r == null) return null;
      final s = (await vault.read('update_snooze') ?? '').split('@');
      if (s.length == 2 && s[0] == r.version) {
        final t = int.tryParse(s[1]) ?? 0;
        if ((now - t).abs() < const Duration(days: 3).inMilliseconds) return null;
      }
      return r;
    } catch (_) {
      return null;
    }
  }

  Future<void> snooze(Release r) => vault.write('update_snooze', '${r.version}@${_now().millisecondsSinceEpoch}');

  Future<void> cleanUp() async {
    try {
      if (await _dir.exists()) await _dir.delete(recursive: true);
    } catch (_) {}
  }

  /// 先试增量补丁：和手机里已装的安装包合成新包，校验一致才用；不行就下载完整安装包。
  Future<File> download(Release r, UpdateTask task) async {
    await _dir.create(recursive: true);
    final out = File('${_dir.path}/NightNote-${r.version}.apk');
    if (r.sha256 != null && await out.exists() && await _sha(out) == r.sha256) return out;
    if (r.patch != null) {
      final p = File('${out.path}.patch'), made = File('${out.path}.made');
      try {
        await _fetch(r.patch!, p, task, patch: true);
        final got = await _channel.invokeMethod<String>('applyPatch', {'patch': p.path, 'out': made.path});
        if (got == r.sha256) return await made.rename(out.path);
      } on UpdateCancelled {
        rethrow;
      } catch (_) {
        // 补丁不合适，下完整包。
      } finally {
        for (final f in [p, made]) {
          if (await f.exists()) await f.delete();
        }
      }
    }
    final part = File('${out.path}.part');
    await _fetch(r.apk!, part, task, patch: false);
    if (r.sha256 != null && await _sha(part) != r.sha256) {
      await part.delete();
      throw const FormatException('checksum');
    }
    return part.rename(out.path);
  }

  Future<String?> _sha(File f) => _channel.invokeMethod<String>('sha256', {'path': f.path});

  Future<void> _fetch(Uri url, File to, UpdateTask task, {required bool patch}) async {
    task._check();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    task._client = client;
    final sink = to.openWrite();
    try {
      final res = await (await client.getUrl(url)).close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final total = res.contentLength;
      var got = 0;
      task.onProgress(0, total, patch);
      await for (final chunk in res.timeout(const Duration(seconds: 30))) {
        task._check();
        sink.add(chunk);
        got += chunk.length;
        task.onProgress(got, total, patch);
      }
      await sink.flush();
      if (total > 0 && got != total) throw const HttpException('incomplete');
    } catch (_) {
      task._check(); // 取消时连接被掐断，也算取消
      rethrow;
    } finally {
      await sink.close();
      client.close(force: true);
    }
  }

  static Future<bool> canInstall() async => await _channel.invokeMethod<bool>('canInstall') ?? false;
  static Future<void> openInstallSettings() => _channel.invokeMethod('openSettings');
  static Future<void> install(File f) => _channel.invokeMethod('install', {'path': f.path});
  static Future<void> openPage(Uri u) => _channel.invokeMethod('openPage', {'url': '$u'});
}

class UpdateTask {
  UpdateTask(this.onProgress);
  final void Function(int got, int total, bool patch) onProgress;
  bool _cancelled = false;
  HttpClient? _client;

  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }

  void _check() {
    if (_cancelled) throw UpdateCancelled();
  }
}

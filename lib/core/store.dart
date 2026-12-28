import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'crypto.dart';
import 'models.dart';

/// 系统安全存储（钥匙串 / Keystore）的最小接口，方便测试替换。
abstract class Vault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class KeyMissing implements Exception {}

class ImportResult {
  int added = 0, updated = 0, kept = 0, bad = 0;
}

/// 每条记录一个加密文件，先写临时文件再改名，写到一半断电也不会弄坏旧内容。
class Store extends ChangeNotifier {
  Store(this.dir, this.vault);

  final Directory dir;
  final Vault vault;
  final Map<String, Record> _records = {};
  late Uint8List _key;
  int unreadable = 0;
  Future<void> _queue = Future.value();

  Future<void> load() async {
    await dir.create(recursive: true);
    final files = await dir.list().where((f) => f is File).cast<File>().toList();
    final data = files.where((f) => f.path.endsWith('.rec')).map((f) => f.path).toList();
    final saved = await vault.read('data_key');
    if (saved != null) {
      _key = base64Decode(saved);
    } else {
      // 有数据却没有钥匙时绝不能生成新钥匙，否则旧日记再也打不开。
      if (data.isNotEmpty) throw KeyMissing();
      _key = randomBytes(32);
      await vault.write('data_key', base64Encode(_key));
    }
    for (final f in files.where((f) => f.path.endsWith('.tmp'))) {
      await f.delete();
    }
    final key = _key;
    final loaded = await _readAll(data, key);
    unreadable = 0;
    for (final j in loaded) {
      try {
        final r = Record.fromJson(j!);
        _records[r.id] = r;
      } catch (_) {
        unreadable++;
      }
    }
    notifyListeners();
  }

  // 静态方法，避免把整个 Store 带进后台线程。
  static Future<List<Map<String, dynamic>?>> _readAll(List<String> paths, Uint8List key) =>
      Isolate.run(() async {
        final out = <Map<String, dynamic>?>[];
        for (final path in paths) {
          try {
            out.add(jsonDecode(utf8.decode(await open(await File(path).readAsBytes(), key))));
          } catch (_) {
            out.add(null);
          }
        }
        return out;
      });

  static int _newest(Record a, Record b) {
    final d = b.date.compareTo(a.date);
    return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
  }

  List<Diary> get diaries => _records.values.whereType<Diary>().toList()..sort(_newest);
  List<Ledger> get ledgers => _records.values.whereType<Ledger>().toList()..sort(_newest);
  int get count => _records.length;
  Record? find(String id) => _records[id];

  List<PersonSummary> get people {
    final map = <String, PersonSummary>{};
    for (final l in ledgers.where((l) => l.type.isGift)) {
      final p = map.putIfAbsent(l.person, () => PersonSummary(l.person));
      p.items.add(l);
      l.type == LedgerType.given ? p.given += l.cents : p.received += l.cents;
    }
    return map.values.toList(); // 按最近一次往来排序
  }

  /// 写入排队执行，保证同一篇的先后顺序。写成功后才更新列表。
  Future<void> _run(Future<void> Function() job) {
    final next = _queue.then((_) => job());
    _queue = next.catchError((_) {});
    return next;
  }

  Future<void> save(Record r) => _run(() async {
        await _write(r);
        notifyListeners();
      });

  Future<void> _write(Record r) async {
    final bytes = await seal(utf8.encode(jsonEncode(r.toJson())), _key);
    final tmp = File('${dir.path}/${r.id}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename('${dir.path}/${r.id}.rec');
    _records[r.id] = r;
  }

  Future<void> remove(String id) => _run(() async {
        final f = File('${dir.path}/$id.rec');
        if (await f.exists()) await f.delete();
        _records.remove(id);
        notifyListeners();
      });

  Future<Uint8List> exportBackup(String password) async {
    await _queue;
    return Backup.encode(_records.values.map((r) => r.toJson()).toList(), password);
  }

  /// 合并导入：没有的加进来；同一条两边都有时留较新的。
  Future<ImportResult> importBackup(Uint8List file, String password) async {
    final list = await Backup.decode(file, password);
    final res = ImportResult();
    await _run(() async {
      try {
        for (final j in list) {
          final Record r;
          try {
            r = Record.fromJson(Map<String, dynamic>.from(j as Map));
          } catch (_) {
            res.bad++;
            continue;
          }
          final old = _records[r.id];
          if (old != null && old.updatedAt >= r.updatedAt) {
            res.kept++;
            continue;
          }
          await _write(r);
          old == null ? res.added++ : res.updated++;
        }
      } finally {
        notifyListeners();
      }
    });
    return res;
  }
}

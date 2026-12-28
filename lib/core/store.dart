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
    await _dropOrphans();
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

  Directory get _photoDir => Directory('${dir.path}/photos');
  File _photoFile(String id) => File('${_photoDir.path}/$id.img');
  static List<String> _photosOf(Record? r) => r is Diary ? r.photos : const [];
  Set<String> get photoIds => {for (final r in _records.values) ..._photosOf(r)};

  /// 图片单独加密成一个文件，返回编号。之后要把编号存进日记，否则下次启动会被清掉。
  Future<String> addPhoto(Uint8List image) async {
    final id = newId(), key = _key;
    await _photoDir.create(recursive: true);
    final bytes = await _sealAway(image, key);
    final tmp = File('${_photoDir.path}/$id.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(_photoFile(id).path);
    return id;
  }

  Future<Uint8List> photo(String id) => _openAway(_photoFile(id).path, _key);

  static Future<Uint8List> _sealAway(Uint8List b, Uint8List key) => Isolate.run(() => seal(b, key));
  static Future<Uint8List> _openAway(String path, Uint8List key) =>
      Isolate.run(() async => Uint8List.fromList(await open(await File(path).readAsBytes(), key)));

  Future<void> _dropPhotos(Iterable<String> ids) async {
    for (final id in ids) {
      try {
        await _photoFile(id).delete();
      } catch (_) {
        // 没删掉的，下次启动时再清。
      }
    }
  }

  /// 清掉没有日记在用的图片。有读不出来的日记时不清，那些图片可能是它们的。
  Future<void> _dropOrphans() async {
    if (unreadable > 0 || !await _photoDir.exists()) return;
    final used = photoIds;
    await for (final f in _photoDir.list()) {
      final name = f.uri.pathSegments.last;
      if (name.endsWith('.img') && used.contains(name.substring(0, name.length - 4))) continue;
      try {
        await f.delete();
      } catch (_) {}
    }
  }

  Future<void> _write(Record r) async {
    final bytes = await seal(utf8.encode(jsonEncode(r.toJson())), _key);
    final tmp = File('${dir.path}/${r.id}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename('${dir.path}/${r.id}.rec');
    final keep = _photosOf(r).toSet(), old = _photosOf(_records[r.id]);
    _records[r.id] = r;
    await _dropPhotos(old.where((p) => !keep.contains(p)));
  }

  Future<void> remove(String id) => _run(() async {
        final f = File('${dir.path}/$id.rec');
        if (await f.exists()) await f.delete();
        await _dropPhotos(_photosOf(_records.remove(id)));
        notifyListeners();
      });

  /// 写到 [out]，返回读不出来、没能导出的图片数。
  Future<int> exportBackup(File out, String password) async {
    await _queue;
    final records = _records.values.map((r) => r.toJson()).toList();
    final photos = {for (final id in photoIds) id: _photoFile(id).path};
    if (photos.isNotEmpty) return Backup.writeFile(out, records, photos, _key, password);
    await out.writeAsBytes(await Backup.encode(records, password), flush: true);
    return 0;
  }

  /// 合并导入：没有的加进来；同一条两边都有时留较新的。
  Future<ImportResult> importBackup(File file, String password) async {
    final list = await Backup.readFile(file, password, _photoDir, _key);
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
        await _dropOrphans();
      } finally {
        notifyListeners();
      }
    });
    return res;
  }
}

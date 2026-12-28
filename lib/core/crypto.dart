import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

final _aes = AesGcm.with256bits();

/// 输出：nonce(12) + 密文 + 校验(16)
Future<Uint8List> seal(List<int> plain, List<int> key, {List<int> aad = const []}) async {
  final box = await _aes.encrypt(plain, secretKey: SecretKey(key), nonce: randomBytes(12), aad: aad);
  return box.concatenation();
}

Future<List<int>> open(Uint8List data, List<int> key, {List<int> aad = const []}) =>
    _aes.decrypt(SecretBox.fromConcatenation(data, nonceLength: 12, macLength: 16),
        secretKey: SecretKey(key), aad: aad);

Future<List<int>> hashPin(String pin, List<int> salt) async {
  final k = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 20000, bits: 256)
      .deriveKeyFromPassword(password: pin, nonce: salt);
  return k.extractBytes();
}

bool sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a[i] ^ b[i];
  }
  return d == 0;
}

enum BackupError { notBackup, damaged, wrongPassword, newerVersion }

class BackupException implements Exception {
  BackupException(this.error);
  final BackupError error;
}

/// 备份文件（版本 1，没有图片时用，旧版 App 也能导入）：
/// "100DIARY" | 版本(1) | 内存KiB(4) | 轮数(4) | 盐(16) | AES-256-GCM 密文 | SHA-256(以上全部)
/// 前 33 字节参与认证；末尾摘要用来区分「文件损坏」和「密码不对」。
class Backup {
  static final _magic = ascii.encode('100DIARY');
  static const _head = 33;
  static const _memory = 19456, _rounds = 2;

  static Future<Uint8List> encode(List<Map<String, dynamic>> records, String password) =>
      Isolate.run(() async {
        final head = BytesBuilder()
          ..add(_magic)
          ..addByte(1)
          ..add(_u32(_memory))
          ..add(_u32(_rounds))
          ..add(randomBytes(16));
        final h = head.toBytes();
        final plain = gzip.encode(utf8.encode(jsonEncode({'app': '100diary', 'records': records})));
        final body = await seal(plain, await _derive(password, h.sublist(17), _memory, _rounds), aad: h);
        final out = Uint8List.fromList([...h, ...body]);
        return Uint8List.fromList([...out, ...(await Sha256().hash(out)).bytes]);
      });

  /// 带图片的备份（版本 2），边读边写，不把所有图片一起放进内存：
  /// 头部 33 字节同上 | 若干块：长度(4) + 密文 | SHA-256(以上全部)
  /// 第一块是记录，之后每块一张图（编号 16 字节 + 图片），最后一块为空，表示完整结束。
  /// 每块的认证数据是头部加序号，不能调换顺序。返回读不出来、没能放进去的图片数。
  static Future<int> writeFile(File out, List<Map<String, dynamic>> records, Map<String, String> photos,
          List<int> photoKey, String password) =>
      Isolate.run(() async {
        final h = Uint8List.fromList(
            [..._magic, 2, ..._u32(_memory), ..._u32(_rounds), ...randomBytes(16)]);
        final key = await _derive(password, h.sublist(17), _memory, _rounds);
        final f = await out.open(mode: FileMode.write);
        final hash = Sha256().newHashSink();
        var index = 0, skipped = 0;
        Future<void> put(List<int> b) async {
          hash.add(b);
          await f.writeFrom(b);
        }

        Future<void> chunk(List<int> plain) async {
          final c = await seal(plain, key, aad: [...h, ..._u32(index++)]);
          await put(_u32(c.length));
          await put(c);
        }

        try {
          await put(h);
          await chunk(gzip.encode(utf8.encode(jsonEncode({'app': '100diary', 'records': records}))));
          for (final p in photos.entries) {
            final List<int> image;
            try {
              image = await open(await File(p.value).readAsBytes(), photoKey);
            } catch (_) {
              skipped++;
              continue;
            }
            await chunk((BytesBuilder(copy: false)..add(_unhex(p.key))..add(image)).takeBytes());
          }
          await chunk(const []);
          hash.close();
          await f.writeFrom((await hash.hash()).bytes);
          await f.flush();
        } finally {
          await f.close();
        }
        return skipped;
      });

  /// 读两种版本的备份。图片用本机钥匙重新加密，写进 [photoDir]；已经有的不覆盖。
  static Future<List<dynamic>> readFile(File file, String password, Directory photoDir, List<int> photoKey) =>
      Isolate.run(() async {
        final f = await file.open();
        try {
          final size = await f.length();
          final start = await f.read(9);
          if (start.length < 9 || !sameBytes(start.sublist(0, 8), _magic)) {
            throw BackupException(BackupError.notBackup);
          }
          if (start[8] == 1) return await _decode(await file.readAsBytes(), password);
          if (start[8] != 2) throw BackupException(BackupError.newerVersion);
          final end = size - 32;
          if (end < _head + 32) throw BackupException(BackupError.damaged);

          await f.setPosition(0);
          final hash = Sha256().newHashSink();
          for (var left = end; left > 0;) {
            final b = await f.read(left < 1 << 20 ? left : 1 << 20);
            if (b.isEmpty) throw BackupException(BackupError.damaged);
            hash.add(b);
            left -= b.length;
          }
          hash.close();
          if (!sameBytes((await hash.hash()).bytes, await f.read(32))) throw BackupException(BackupError.damaged);

          await f.setPosition(0);
          final h = await f.read(_head);
          final key = await _keyOf(h, password);
          var at = _head, index = 0;
          Future<List<int>> chunk() async {
            if (at + 4 > end) throw BackupException(BackupError.damaged);
            final n = ByteData.sublistView(await f.read(4)).getUint32(0);
            at += 4 + n;
            if (n < 28 || at > end) throw BackupException(BackupError.damaged);
            final data = await f.read(n);
            try {
              return await open(data, key, aad: [...h, ..._u32(index)]);
            } on SecretBoxAuthenticationError {
              throw BackupException(index == 0 ? BackupError.wrongPassword : BackupError.damaged);
            } finally {
              index++;
            }
          }

          final records = _records(await chunk());
          while (true) {
            final c = await chunk();
            if (c.isEmpty) return records;
            if (c.length <= 16) throw BackupException(BackupError.damaged);
            final path = '${photoDir.path}/${_hex(c.sublist(0, 16))}';
            if (await File('$path.img').exists()) continue;
            await photoDir.create(recursive: true);
            final tmp = File('$path.tmp');
            await tmp.writeAsBytes(await seal(c.sublist(16), photoKey), flush: true);
            await tmp.rename('$path.img');
          }
        } finally {
          await f.close();
        }
      });

  static Future<List<dynamic>> _decode(Uint8List file, String password) async {
    if (file.length < _head + 28 + 32) throw BackupException(BackupError.damaged);
    final out = Uint8List.fromList(file.sublist(0, file.length - 32));
    if (!sameBytes((await Sha256().hash(out)).bytes, file.sublist(file.length - 32))) {
      throw BackupException(BackupError.damaged);
    }
    final h = out.sublist(0, _head);
    final key = await _keyOf(h, password);
    try {
      return _records(await open(out.sublist(_head), key, aad: h));
    } on SecretBoxAuthenticationError {
      throw BackupException(BackupError.wrongPassword);
    }
  }

  static List<dynamic> _records(List<int> plain) {
    try {
      return (jsonDecode(utf8.decode(gzip.decode(plain))) as Map)['records'] as List;
    } catch (_) {
      throw BackupException(BackupError.damaged);
    }
  }

  static Future<List<int>> _keyOf(Uint8List h, String password) {
    final v = ByteData.sublistView(h);
    final memory = v.getUint32(9), rounds = v.getUint32(13);
    // 参数来自文件，限制上限，避免恶意文件耗尽内存。
    if (memory < 8 || memory > 262144 || rounds < 1 || rounds > 10) {
      throw BackupException(BackupError.damaged);
    }
    return _derive(password, h.sublist(17), memory, rounds);
  }

  static String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  static List<int> _unhex(String s) =>
      [for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)];

  static Uint8List _u32(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();

  static Future<List<int>> _derive(String pw, List<int> salt, int memory, int rounds) async {
    final k = await Argon2id(memory: memory, iterations: rounds, parallelism: 1, hashLength: 32)
        .deriveKeyFromPassword(password: pw, nonce: salt);
    return k.extractBytes();
  }
}

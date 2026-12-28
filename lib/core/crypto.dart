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

/// 备份文件：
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

  static Future<List<dynamic>> decode(Uint8List file, String password) => Isolate.run(() async {
        if (file.length < 9 || !sameBytes(file.sublist(0, 8), _magic)) {
          throw BackupException(BackupError.notBackup);
        }
        if (file[8] != 1) throw BackupException(BackupError.newerVersion);
        if (file.length < _head + 28 + 32) throw BackupException(BackupError.damaged);
        final out = Uint8List.fromList(file.sublist(0, file.length - 32));
        if (!sameBytes((await Sha256().hash(out)).bytes, file.sublist(file.length - 32))) {
          throw BackupException(BackupError.damaged);
        }
        final h = out.sublist(0, _head);
        final v = ByteData.sublistView(h);
        final memory = v.getUint32(9), rounds = v.getUint32(13);
        // 参数来自文件，限制上限，避免恶意文件耗尽内存。
        if (memory < 8 || memory > 262144 || rounds < 1 || rounds > 10) {
          throw BackupException(BackupError.damaged);
        }
        final List<int> plain;
        try {
          plain = await open(out.sublist(_head), await _derive(password, h.sublist(17), memory, rounds), aad: h);
        } on SecretBoxAuthenticationError {
          throw BackupException(BackupError.wrongPassword);
        }
        try {
          return (jsonDecode(utf8.decode(gzip.decode(plain))) as Map)['records'] as List;
        } catch (_) {
          throw BackupException(BackupError.damaged);
        }
      });

  static Uint8List _u32(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();

  static Future<List<int>> _derive(String pw, List<int> salt, int memory, int rounds) async {
    final k = await Argon2id(memory: memory, iterations: rounds, parallelism: 1, hashLength: 32)
        .deriveKeyFromPassword(password: pw, nonce: salt);
    return k.extractBytes();
  }
}

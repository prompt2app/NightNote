import 'dart:io';
import 'dart:typed_data';

import 'package:diary100/core/crypto.dart';
import 'package:diary100/core/models.dart';
import 'package:diary100/core/settings.dart';
import 'package:diary100/core/store.dart';
import 'package:diary100/core/update.dart';
import 'package:diary100/core/version.dart';
import 'package:flutter_test/flutter_test.dart';

class MemVault implements Vault {
  final m = <String, String>{};
  @override
  Future<String?> read(String k) async => m[k];
  @override
  Future<void> write(String k, String v) async => m[k] = v;
  @override
  Future<void> delete(String k) async => m.remove(k);
}

Diary diary(String id, String body, {int at = 1}) =>
    Diary(id: id, date: DateTime(2026, 12, 27), createdAt: 1, updatedAt: at, title: '', body: body);

void main() {
  late Directory a, b;
  setUp(() {
    a = Directory.systemTemp.createTempSync('diary_a');
    b = Directory.systemTemp.createTempSync('diary_b');
  });
  tearDown(() {
    a.deleteSync(recursive: true);
    b.deleteSync(recursive: true);
  });

  test('重开后内容还在，磁盘上看不到明文', () async {
    final v = MemVault(), id = newId();
    final s = Store(a, v);
    await s.load();
    await s.save(diary(id, 'PLAINTEXT 羊肉汤'));
    final raw = String.fromCharCodes(File('${a.path}/$id.rec').readAsBytesSync());
    expect(raw.contains('PLAINTEXT'), false);
    final again = Store(a, v);
    await again.load();
    expect(again.diaries.single.body, 'PLAINTEXT 羊肉汤');
    await again.remove(id);
    expect(a.listSync(), isEmpty);
  });

  test('钥匙丢失时报错，不生成新钥匙；坏文件保留', () async {
    final v = MemVault();
    final s = Store(a, v);
    await s.load();
    await s.save(diary(newId(), 'x'));
    final empty = MemVault();
    await expectLater(Store(a, empty).load(), throwsA(isA<KeyMissing>()));
    expect(empty.m, isEmpty);
    final bad = File('${a.path}/${newId()}.rec')..writeAsBytesSync(List.filled(60, 7));
    final t = Store(a, v);
    await t.load();
    expect((t.unreadable, t.count, bad.existsSync()), (1, 1, true));
  });

  test('换手机：导出后在另一台导入，合并时留较新的', () async {
    final old = Store(a, MemVault()), phone = Store(b, MemVault());
    await old.load();
    await phone.load();
    final same = newId(), newer = newId(), mine = newId();
    await old.save(diary(same, '旧手机改过', at: 5));
    await old.save(diary(newer, '旧手机的旧稿', at: 1));
    await old.save(Ledger(id: newId(), date: DateTime(2026, 5, 1), createdAt: 1, updatedAt: 1,
        type: LedgerType.received, cents: 80050, category: '结婚', person: '老周'));
    await phone.save(diary(same, '新手机旧稿', at: 2));
    await phone.save(diary(newer, '新手机改过', at: 9));
    await phone.save(diary(mine, '只在新手机'));
    final file = await old.exportBackup('密码abc123');
    final r = await phone.importBackup(file, '密码abc123');
    expect((r.added, r.updated, r.kept, r.bad), (1, 1, 1, 0));
    expect((phone.find(same) as Diary).body, '旧手机改过');
    expect((phone.find(newer) as Diary).body, '新手机改过');
    expect(phone.find(mine), isNotNull);
    expect(phone.people.single.received, 80050);

    Matcher fails(BackupError e) => throwsA(isA<BackupException>().having((x) => x.error, 'error', e));
    await expectLater(phone.importBackup(file, 'wrong'), fails(BackupError.wrongPassword));
    await expectLater(phone.importBackup(Uint8List.fromList(file.sublist(0, file.length - 9)), '密码abc123'), fails(BackupError.damaged));
    await expectLater(phone.importBackup(Uint8List.fromList(List.filled(500, 65)), 'x'), fails(BackupError.notBackup));
  });

  test('外来数据的编号不能当路径用', () {
    final j = diary(newId(), 'x').toJson()..['id'] = '../../evil';
    expect(() => Record.fromJson(j), throwsFormatException);
  });

  test('密码：连错 5 次要等，重启也不清零', () async {
    final v = MemVault();
    var now = DateTime(2026, 12, 27, 9);
    final s = Settings(v, now: () => now);
    await s.load();
    await s.setPin('123456');
    expect(v.m['pin']!.contains('123456'), false);
    for (var i = 0; i < 4; i++) {
      expect(await s.checkPin('000000'), false);
    }
    await expectLater(s.checkPin('000000'), throwsA(isA<PinWait>()));
    final again = Settings(v, now: () => now);
    await again.load();
    await expectLater(again.checkPin('123456'), throwsA(isA<PinWait>()));
    now = now.add(const Duration(seconds: 31));
    expect(await again.checkPin('123456'), true);
  });

  test('新密码 4 位，旧版的 6 位密码升级后仍能解锁', () async {
    final v = MemVault(), s = Settings(v);
    await s.load();
    await s.setPin('1234');
    expect((s.pinLength, await s.checkPin('1234')), (4, true));
    await s.setPin('123456');
    v.m['pin'] = v.m['pin']!.split(':').take(2).join(':'); // 1.0.3 的存法
    final old = Settings(v);
    await old.load();
    expect((old.pinLength, await old.checkPin('123456')), (6, true));
  });

  test('字体大小会记住，存坏了回到标准', () async {
    final v = MemVault();
    await Settings(v).setFontSize(25);
    final s = Settings(v);
    await s.load();
    expect(s.fontSize, 25);
    v.m['font_size'] = '999';
    await s.load();
    expect(s.fontSize, 18);
  });

  test('默认退出应用才锁定，自己选过的时间保留', () async {
    final v = MemVault(), s = Settings(v);
    await s.load();
    expect(s.lockAfter, Settings.lockOnExit);
    v.m['lock_after'] = '0';
    await s.load();
    expect(s.lockAfter, 0);
  });

  test('版本文件：只认自家网站，没有校验值就不用补丁', () {
    Release parse(Map<String, dynamic> extra) => Release.parse({
          'version': '1.0.10',
          'notes': {'zh': ['a']},
          'downloads': {'android-arm64': 'https://prompt2app.dev/downloads/N.apk'},
          'patches': {'android-arm64': {'1.0.6': 'https://prompt2app.dev/downloads/N.p2apatch'}},
          ...extra,
        }, Uri.https('prompt2app.cn'), current: '1.0.6');
    final r = parse({'sha256': {'android-arm64': 'a' * 64}});
    expect('${r.apk} ${r.patch}', 'https://prompt2app.cn/downloads/N.apk https://prompt2app.cn/downloads/N.p2apatch');
    expect(parse({}).patch, null);
    expect(parse({'downloads': {'android-arm64': 'https://evil.example/x.apk'}}).apk, null);
    expect(compareVersions('1.0.10', '1.0.9') > 0, true);
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
  });

  test('金额', () {
    expect((parseCents('12.5'), parseCents('0'), parseCents('1.234'), parseCents('.5')), (1250, null, null, 50));
    expect((money(123456789), money(80000)), ('¥1,234,567.89', '¥800'));
  });
}

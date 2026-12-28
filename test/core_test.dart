import 'dart:io';
import 'dart:typed_data';

import 'package:diary100/core/crypto.dart';
import 'package:diary100/core/diary_body.dart';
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
    final f = File('${a.path}/x.diary');
    await old.exportBackup(f, '密码abc123');
    final file = f.readAsBytesSync();
    expect(file[8], 1); // 没有图片时，旧版 App 也能导入
    Future<ImportResult> load(List<int> bytes, String pw) =>
        phone.importBackup(File('${b.path}/y.diary')..writeAsBytesSync(bytes), pw);
    final r = await load(file, '密码abc123');
    expect((r.added, r.updated, r.kept, r.bad), (1, 1, 1, 0));
    expect((phone.find(same) as Diary).body, '旧手机改过');
    expect((phone.find(newer) as Diary).body, '新手机改过');
    expect(phone.find(mine), isNotNull);
    expect(phone.people.single.received, 80050);

    Matcher fails(BackupError e) => throwsA(isA<BackupException>().having((x) => x.error, 'error', e));
    await expectLater(load(file, 'wrong'), fails(BackupError.wrongPassword));
    await expectLater(load(Uint8List.fromList(file.sublist(0, file.length - 9)), '密码abc123'), fails(BackupError.damaged));
    await expectLater(load(Uint8List.fromList(List.filled(500, 65)), 'x'), fails(BackupError.notBackup));
  });

  test('图片：加密存放，删图删日记时跟着删，没人用的下次启动清掉', () async {
    final v = MemVault(), s = Store(a, v), id = newId();
    await s.load();
    final img = Uint8List.fromList('PLAINTEXT'.codeUnits);
    final p1 = await s.addPhoto(img), p2 = await s.addPhoto(img), lost = await s.addPhoto(img);
    Set<String> files() => {for (final f in Directory('${a.path}/photos').listSync()) f.uri.pathSegments.last.split('.').first};
    Diary d(List<String> p) =>
        Diary(id: id, date: DateTime(2026, 12, 28), createdAt: 1, updatedAt: 1, title: '', body: '', photos: p);
    expect(String.fromCharCodes(File('${a.path}/photos/$p1.img').readAsBytesSync()).contains('PLAINTEXT'), false);
    await s.save(d([p1, p2]));
    expect((d([p1, p2]).isEmpty, d([p1, p2]).heading), (false, '2 张图片'));
    expect(files(), {p1, p2, lost});
    final bad = File('${a.path}/${newId()}.rec')..writeAsBytesSync(List.filled(60, 7));
    await Store(a, v).load();
    expect(files(), {p1, p2, lost}); // 有读不出的日记时不清
    bad.deleteSync();
    final again = Store(a, v);
    await again.load();
    expect(files(), {p1, p2});
    expect(await again.photo(p1), img);
    await again.save(d([p2]));
    expect(files(), {p2});
    await again.remove(id);
    expect(files(), isEmpty);
    expect(() => Record.fromJson(d(['../evil']).toJson()), throwsFormatException);
  });

  test('正文里的图片：存取不变样，插入、移动、删除不丢字', () {
    List<Object> show(DiaryBody b) => [b.texts, b.photos];
    DiaryBody again(DiaryBody b) {
      final (body, at) = b.compose();
      return DiaryBody.parse(body, b.photos, at);
    }

    const parts = ['', 'a', '\n', 'a\n\nb', '\nc', 'd\n'];
    for (final x in parts) {
      for (final y in parts) {
        for (final z in parts) {
          final b = DiaryBody([x, y, z], ['p', 'q']);
          expect(show(again(b)), show(b));
          String words(DiaryBody b) => b.texts.join().replaceAll('\n', '');
          for (final f in [(DiaryBody b) => b.up(1), (b) => b.down(0), (b) => b.remove(0), (b) => b.insert(1, 1, ['r', 's'])]) {
            final c = DiaryBody([x, y, z], ['p', 'q']);
            f(c);
            expect(words(c), words(b));
            expect(c.texts.length, c.photos.length + 1);
          }
        }
      }
    }
    // 旧日记和坏位置：都放末尾
    for (final at in [null, [9, 9], [2, 1], [1]]) {
      expect(show(DiaryBody.parse('abc', ['p', 'q'], at)), [['abc', '', ''], ['p', 'q']]);
    }
    final b = DiaryBody(['一\n二\n', '', '三'], ['p', 'q']);
    b.up(0);
    expect(show(b), [['一', '二\n', '三'], ['p', 'q']]);
    b.insert(0, 1, ['r']);
    expect(show(b), [['一', '', '二\n', '三'], ['r', 'p', 'q']]);
    b.up(1);
    expect(b.photos, ['p', 'r', 'q']);
    b.down(2);
    expect((b.texts.last, b.canDown(2), b.canUp(0)), ('', false, true));
    final d = Diary(id: newId(), date: DateTime(2026), createdAt: 1, updatedAt: 1, title: '', body: 'ab', photos: [newId()], photoAt: [1]);
    expect((Record.fromJson(d.toJson()) as Diary).photoAt, [1]);
    expect((Record.fromJson(d.toJson()..remove('photoAt')) as Diary).photoAt, null);
  });

  test('带图片的备份：换手机能还原，坏图跳过，损坏和密码错能分清', () async {
    final old = Store(a, MemVault()), phone = Store(b, MemVault());
    await old.load();
    await phone.load();
    final big = randomBytes(300000), small = randomBytes(10);
    final p = [await old.addPhoto(big), await old.addPhoto(small), await old.addPhoto(small)];
    final id = newId();
    await old.save(Diary(id: id, date: DateTime(2026, 12, 28), createdAt: 1, updatedAt: 1, title: '', body: 'x', photos: p));
    File('${a.path}/photos/${p[2]}.img').writeAsBytesSync(List.filled(50, 1));
    final f = File('${a.path}/x.diary');
    expect(await old.exportBackup(f, 'secret1'), 1);
    final bytes = f.readAsBytesSync();
    Future<ImportResult> load(List<int> x, String pw) => phone.importBackup(File('${b.path}/y.diary')..writeAsBytesSync(x), pw);
    Matcher fails(BackupError e) => throwsA(isA<BackupException>().having((x) => x.error, 'error', e));
    await expectLater(load(bytes, 'wrong'), fails(BackupError.wrongPassword));
    await expectLater(load(bytes.sublist(0, 200000), 'secret1'), fails(BackupError.damaged));
    await expectLater(load([...bytes]..[8] = 3, 'secret1'), fails(BackupError.newerVersion));
    expect((await load(bytes, 'secret1')).added, 1);
    expect((phone.find(id) as Diary).photos, p);
    expect(await phone.photo(p[0]), big);
    expect(await phone.photo(p[1]), small);
    // 手机里的图丢了，再导一次能找回
    File('${b.path}/photos/${p[0]}.img').deleteSync();
    expect((await load(bytes, 'secret1')).kept, 1);
    expect(await phone.photo(p[0]), big);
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
    expect(Settings.fontNames.length, Settings.fontSizes.length);
    await Settings(v).setFontSize(25);
    final s = Settings(v);
    await s.load();
    expect(s.fontSize, 25);
    v.m['font_size'] = '999';
    await s.load();
    expect(s.fontSize, 18);
  });

  test('列表风格默认按月，选了简洁会记住', () async {
    final v = MemVault(), s = Settings(v);
    await s.load();
    expect(s.simpleList, false);
    await s.setSimpleList(true);
    final again = Settings(v);
    await again.load();
    expect(again.simpleList, true);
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

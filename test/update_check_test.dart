import 'dart:async';
import 'dart:io';

import 'package:diary100/core/settings.dart';
import 'package:diary100/core/store.dart';
import 'package:diary100/core/update.dart';
import 'package:diary100/ui/common.dart';
import 'package:diary100/ui/update_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Vault implements Vault {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String value) async {}
  @override
  Future<void> delete(String key) async {}
}

class _SlowUpdater extends Updater {
  _SlowUpdater(Vault v) : super(v, Directory.systemTemp);
  int calls = 0;
  final answer = Completer<Release?>();
  @override
  Future<Release?> check() {
    calls++;
    return answer.future;
  }
}

void main() => testWidgets('连点检查更新：只查一次，只弹一个窗口', (t) async {
      final v = _Vault(), u = _SlowUpdater(v);
      await t.pumpWidget(AppScope(
        store: Store(Directory.systemTemp, v),
        settings: Settings(v),
        updater: u,
        external: <T>(job) => job(),
        locked: () => false,
        child: MaterialApp(
            home: Scaffold(
                body: Builder(builder: (c) => TextButton(onPressed: () => checkUpdate(c), child: const Text('检查')))))),
      );
      for (var i = 0; i < 4; i++) {
        await t.tap(find.text('检查'));
        await t.pump();
      }
      expect(u.calls, 1);
      expect(checkingUpdate.value, true);
      u.answer.complete(Release(version: '9.9.9', notes: const ['x'], apk: null, page: Uri.parse('https://prompt2app.cn/')));
      await t.pumpAndSettle();
      expect(find.text('夜记 9.9.9 可以更新了'), findsOneWidget);
      expect(checkingUpdate.value, false);
    });

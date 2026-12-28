import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/store.dart';
import '../core/update.dart';
import 'theme.dart';

/// 全局依赖。lock 用来在打开系统文件选择器时暂时不自动锁定。
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.store, required this.settings, required this.updater, required this.external, required this.locked, required super.child});
  final Store store;
  final Settings settings;
  final Updater updater;
  final Future<T> Function<T>(Future<T> Function()) external;
  final bool Function() locked;

  static AppScope of(BuildContext c) => c.getInheritedWidgetOfExactType<AppScope>()!;
  @override
  bool updateShouldNotify(AppScope o) => false;
}

const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
const _months = ['一月', '二月', '三月', '四月', '五月', '六月', '七月', '八月', '九月', '十月', '十一月', '十二月'];
String monthName(int m) => _months[m - 1];
String weekday(DateTime d) => weekdays[d.weekday - 1];
DateTime today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// 日记列表跟着日记字号变；太大放不下、太小看不清，所以有上下限。
double listTitleSize(int font) => font.toDouble().clamp(12, 24);
double listTextSize(int font) => (font * 14 / 18).clamp(11, 19);

const serifTitle = TextStyle(fontFamily: serif, fontWeight: FontWeight.w700, color: ink);

void toast(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

class BigButton extends StatelessWidget {
  const BigButton(this.label, {super.key, this.onTap, this.busy = false});
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 52,
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: Scheme.of(AppScope.of(context).settings.theme).deep,
              disabledBackgroundColor: busy ? body2 : null,
              disabledForegroundColor: busy ? Colors.white : null,
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          onPressed: busy ? null : onTap,
          child: Text(label),
        ),
      );
}

Future<T?> showSheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: SafeArea(
            top: false,
            child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(28, 30, 28, 22), child: child)),
      ),
    );

class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Align(alignment: Alignment.centerLeft, child: Text(text, style: serifTitle.copyWith(fontSize: 25)));
}

/// 从一组选项里挑一个。
Future<T?> pick<T>(BuildContext context, String title, Map<T, String> options, T current) => showSheet<T>(
    context,
    Builder(
        builder: (c) => Column(children: [
              SheetTitle(title),
              const SizedBox(height: 10),
              for (final e in options.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.value),
                  trailing: e.key == current ? Icon(Icons.check, color: Theme.of(c).colorScheme.primary) : null,
                  onTap: () => Navigator.pop(c, e.key),
                ),
            ])));

Future<bool> confirm(BuildContext context, String title, String text, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(title, style: serifTitle.copyWith(fontSize: 21)),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              style: TextButton.styleFrom(foregroundColor: danger),
              child: Text(action)),
        ],
      ),
    ) ??
    false;

Future<DateTime?> pickDay(BuildContext context, DateTime current) {
  final t = today();
  return showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(1950),
      lastDate: current.isAfter(t) ? current : t);
}

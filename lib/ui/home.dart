import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/update.dart';
import 'common.dart';
import 'diary_editor.dart';
import 'ledger.dart';
import 'photos.dart';
import 'search.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'update_sheet.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  int _tab = 0; // 0 日记 1 记账
  int _view = 0; // 记账里：0 花销 1 人情
  bool _checking = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer(const Duration(seconds: 3), () async {
      if (mounted) await AppScope.of(context).updater.cleanUp(); // 上次更新留下的安装包
      _remind();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !(_timer?.isActive ?? true)) _remind();
  }

  /// 有新版本时提醒。只在首页弹出，不打断写日记；锁着的时候也不弹。
  Future<void> _remind() async {
    if (_checking || !mounted) return;
    final app = AppScope.of(context);
    if (!Updater.supported || !app.settings.autoUpdate) return;
    if (app.locked()) {
      // 解锁以后再提醒
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 4), _remind);
      return;
    }
    if (!_canShow(app)) return;
    _checking = true;
    try {
      final r = await app.updater.autoCheck();
      if (r != null && mounted && _canShow(app)) await showUpdate(context, r);
    } finally {
      _checking = false;
    }
  }

  bool _canShow(AppScope app) => !app.locked() && (ModalRoute.of(context)?.isCurrent ?? false);

  void _go(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  void _add() => _go(_tab == 0
      ? const DiaryEditor()
      : LedgerEditor(type: _view == 0 ? LedgerType.spend : LedgerType.received));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([app.store, app.settings]),
          builder: (context, _) {
            final now = today();
            final scheme = Scheme.of(app.settings.theme);
            final diaries = app.store.diaries, ledgers = app.store.ledgers;
            bool thisMonth(Record r) => r.date.year == now.year && r.date.month == now.month;
            final spent = ledgers
                .where((l) => thisMonth(l) && l.type == LedgerType.spend)
                .fold(0, (a, l) => a + l.cents);
            final sub = _tab == 0
                ? '${now.year} 年'
                : '${now.year} 年，这个月花了 ${money(spent)}';
            return Stack(children: [
              CustomScrollView(key: PageStorageKey('$_tab-$_view'), slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _Header(
                    scheme: scheme,
                    top: MediaQuery.paddingOf(context).top,
                    month: monthName(now.month),
                    sub: sub,
                    short: _tab == 0 ? '日记' : '记账',
                    onSearch: () => _go(const SearchPage()),
                    onSettings: () => _go(const SettingsPage()),
                  ),
                ),
                if (app.store.unreadable > 0)
                  SliverToBoxAdapter(
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(28, 4, 28, 12),
                          child: Text('有 ${app.store.unreadable} 条记录读不出来，文件已原样保留。可以导入备份找回。',
                              style: const TextStyle(color: danger, fontSize: 13)))),
                if (_tab == 0) ..._diarySlivers(diaries, now, scheme, app.settings.simpleList),
                if (_tab == 1) ...[
                  SliverToBoxAdapter(child: _ViewSwitch(_view, (v) => setState(() => _view = v))),
                  ...ledgerSlivers(context, app.store, _view, now, _go),
                ],
                SliverToBoxAdapter(child: SizedBox(height: 110 + MediaQuery.paddingOf(context).bottom)),
              ]),
              Positioned(left: 0, right: 0, bottom: 0, child: _bottom(scheme)),
            ]);
          },
        ),
      ),
    );
  }

  Widget _bottom(Scheme scheme) => Container(
        padding: EdgeInsets.fromLTRB(22, 26, 22, 14 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Colors.white.withValues(alpha: 0), Colors.white], stops: const [0, .4])),
        child: Row(children: [
          Container(
            height: 54,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(color: const Color(0xFFEFF1F7), borderRadius: BorderRadius.circular(27)),
            child: Row(children: [
              for (var i = 0; i < 2; i++)
                Semantics(
                  selected: _tab == i,
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _tab = i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 68,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: _tab == i ? Colors.white : Colors.white.withValues(alpha: 0),
                          borderRadius: BorderRadius.circular(22)),
                      child: Text(const ['日记', '记账'][i],
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                              fontSize: 15,
                              color: _tab == i ? scheme.accent : body2,
                              fontWeight: _tab == i ? FontWeight.w600 : FontWeight.w400)),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(27), boxShadow: const [
                BoxShadow(color: Color(0x33000000), blurRadius: 22, offset: Offset(0, 9))
              ]),
              child: SizedBox(
                height: 54,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: scheme.deep,
                      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  onPressed: _add,
                  icon: Icon(_tab == 0 ? Icons.edit_outlined : Icons.add, size: 20),
                  label: Text(_tab == 0 ? '写日记' : '记一笔', textScaler: TextScaler.noScaling),
                ),
              ),
            ),
          ),
        ]),
      );

  List<Widget> _diarySlivers(List<Diary> all, DateTime now, Scheme scheme, bool simple) {
    if (all.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 28, 28, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('今天过得怎么样？', style: serifTitle.copyWith(fontSize: 24)),
              const SizedBox(height: 8),
              const Text('写一句也行。日记只存在这台手机里。', style: TextStyle(color: body2, height: 1.7)),
              const SizedBox(height: 14),
              TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => startImport(context),
                  child: const Text('换了新手机？导入备份')),
            ]),
          ),
        )
      ];
    }
    if (simple) {
      final years = <int, List<Diary>>{};
      for (final d in all) {
        years.putIfAbsent(d.date.year, () => []).add(d);
      }
      return [
        for (final (n, e) in years.entries.indexed) ...[
          SliverToBoxAdapter(child: _YearTitle(e.key, first: n == 0)),
          SliverList.builder(
            itemCount: e.value.length,
            itemBuilder: (c, i) => _SimpleRow(e.value[i], onTap: () => _go(DiaryEditor(diary: e.value[i]))),
          ),
        ]
      ];
    }
    final months = <String, List<Diary>>{};
    for (final d in all) {
      months.putIfAbsent('${d.date.year}-${d.date.month}', () => []).add(d);
    }
    return [
      for (final list in months.values) ...[
        SliverToBoxAdapter(child: _MonthBar(list, now, scheme)),
        SliverList.builder(
          itemCount: list.length,
          itemBuilder: (c, i) => DiaryRow(list[i],
              showDay: i == 0 || list[i - 1].date != list[i].date,
              onTap: () => _go(DiaryEditor(diary: list[i]))),
        ),
      ]
    ];
  }
}

/// 所在列表要监听设置，改字号后才会重画。
class DiaryRow extends StatelessWidget {
  const DiaryRow(this.d, {super.key, required this.onTap, this.showDay = true, this.fullDate = false});
  final Diary d;
  final VoidCallback onTap;
  final bool showDay, fullDate;

  @override
  Widget build(BuildContext context) {
    final font = AppScope.of(context).settings.fontSize;
    return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 52, child: showDay ? DayMark(d.date, fullDate: fullDate) : null),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.heading,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: serifTitle.copyWith(fontSize: listTitleSize(font), height: 1.4)),
                if (d.excerpt.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(d.excerpt,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: listTextSize(font), height: 1.7, color: body2)),
                  ),
              ]),
            ),
            if (d.photos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 14, top: 3),
                child: SizedBox.square(dimension: 64, child: Photo(d.photos.first, radius: 10)),
              ),
          ]),
        ),
      );
  }
}

class _YearTitle extends StatelessWidget {
  const _YearTitle(this.year, {required this.first});
  final int year;
  final bool first;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(28, first ? 4 : 28, 28, 6),
        child: Text('$year 年', style: serifTitle.copyWith(fontSize: 22)),
      );
}

/// 简洁列表的一行：日期、标题、一行摘要。
class _SimpleRow extends StatelessWidget {
  const _SimpleRow(this.d, {required this.onTap});
  final Diary d;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final font = AppScope.of(context).settings.fontSize;
    final title = listTitleSize(font), day = (title * .84).clamp(12.0, 18.0);
    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 28),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: hairline))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(day) * 2.7 + 16,
            child: Text('${d.date.month}/${d.date.day}',
                maxLines: 1,
                semanticsLabel: '${d.date.month} 月 ${d.date.day} 日',
                style: TextStyle(fontFamily: serif, fontSize: day, color: Theme.of(context).colorScheme.primary)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.heading,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: serifTitle.copyWith(fontSize: title, height: 1.4)),
              if (d.excerpt.isNotEmpty)
                Text(d.excerpt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: listTextSize(font), height: 1.7, color: body2)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class DayMark extends StatelessWidget {
  const DayMark(this.date, {super.key, this.fullDate = false});
  final DateTime date;
  final bool fullDate;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${date.day}',
            style: TextStyle(
                fontFamily: serif, fontSize: 29, height: 1, color: Theme.of(context).colorScheme.primary)),
        const SizedBox(height: 5),
        Text(fullDate ? '${date.year % 100}/${date.month}' : date == today() ? '今天' : weekday(date),
            style: const TextStyle(fontSize: 12, color: muted)),
      ]);
}

/// 每一天一根小竖条，写过的有颜色。
class _MonthBar extends StatelessWidget {
  const _MonthBar(this.list, this.now, this.scheme);
  final List<Diary> list;
  final DateTime now;
  final Scheme scheme;

  @override
  Widget build(BuildContext context) {
    final m = list.first.date;
    final current = m.year == now.year && m.month == now.month;
    final days = list.map((d) => d.date.day).toSet();
    return Padding(
      padding: EdgeInsets.fromLTRB(28, current ? 6 : 24, 28, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!current)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(monthName(m.month), style: serifTitle.copyWith(fontSize: 24)),
              const SizedBox(width: 10),
              Text('${m.year} 年', style: const TextStyle(fontSize: 13, color: muted)),
            ]),
          ),
        Semantics(
          label: '${m.month} 月写了 ${days.length} 天',
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (var i = 1; i <= DateTime(m.year, m.month + 1, 0).day; i++)
              Container(
                width: 5,
                height: 20,
                decoration: BoxDecoration(
                    color: days.contains(i)
                        ? (current && i == now.day ? scheme.accent : scheme.wash)
                        : hairline,
                    borderRadius: BorderRadius.circular(3)),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch(this.value, this.onChanged);
  final int value;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
        child: Row(children: [
          for (var i = 0; i < 2; i++)
            TextButton(
              onPressed: () => onChanged(i),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(56, 44)),
              child: Text(const ['花销', '人情往来'][i],
                  style: value == i
                      ? serifTitle.copyWith(fontSize: 22)
                      : const TextStyle(fontFamily: serif, fontSize: 18, color: muted, fontWeight: FontWeight.w400)),
            ),
        ]),
      );
}

class _Header extends SliverPersistentHeaderDelegate {
  _Header({required this.scheme, required this.top, required this.month, required this.sub, required this.short,
    required this.onSearch, required this.onSettings});
  final Scheme scheme;
  final double top;
  final String month, sub, short;
  final VoidCallback onSearch, onSettings;

  @override
  double get maxExtent => top + 226;
  @override
  double get minExtent => top + 78;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final t = (shrink / (maxExtent - minExtent)).clamp(0.0, 1.0);
    return Stack(fit: StackFit.expand, clipBehavior: Clip.hardEdge, children: [
      Positioned(
          left: 0, right: 0, top: -shrink * .35, height: maxExtent,
          child: Scenery(scheme, ridge: 150, moon: const Alignment(.24, -.2), moonSize: 13)),
      Positioned(
        left: 28,
        top: top + 26,
        child: IgnorePointer(
          child: Opacity(
            opacity: (1 - t * 2).clamp(0, 1),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(month, style: serifTitle.copyWith(color: Colors.white, fontSize: 43, height: 1.2, letterSpacing: 3)),
                const SizedBox(height: 6),
                Text(sub, style: const TextStyle(color: Colors.white, fontSize: 13)),
              ]),
            ),
          ),
        ),
      ),
      Positioned(
        left: 28,
        top: top + 8,
        child: IgnorePointer(
          child: Opacity(
            opacity: (t * 2 - 1).clamp(0, 1),
            child: Text(short, textScaler: TextScaler.noScaling, style: serifTitle.copyWith(color: Colors.white, fontSize: 22)),
          ),
        ),
      ),
      Positioned(
        right: 14,
        top: top + 2 + 24 * (1 - t),
        child: Row(children: [
          IconButton(onPressed: onSearch, tooltip: '搜索', color: Colors.white, icon: const Icon(Icons.search)),
          IconButton(onPressed: onSettings, tooltip: '设置', color: Colors.white, icon: const Icon(Icons.tune)),
        ]),
      ),
      Positioned(
        left: 0, right: 0, bottom: -1, height: 27,
        child: const DecoratedBox(
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26)))),
      ),
    ]);
  }

  @override
  bool shouldRebuild(_Header o) => true;
}

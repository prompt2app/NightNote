import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/store.dart';
import 'common.dart';
import 'home.dart';
import 'theme.dart';

const _amount = TextStyle(fontFamily: serif, fontSize: 19, fontWeight: FontWeight.w700, color: ink);

List<Widget> ledgerSlivers(
    BuildContext context, Store store, int view, DateTime now, void Function(Widget) go) {
  Widget empty(String t, String p) => SliverToBoxAdapter(
      child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t, style: serifTitle.copyWith(fontSize: 21)),
            const SizedBox(height: 8),
            Text(p, style: const TextStyle(color: body2, height: 1.7)),
          ])));

  if (view == 1) {
    final people = store.people;
    if (people.isEmpty) {
      return [empty('还没有人情账', '记下谁随了多少礼，等对方办事时翻一翻，就知道该回多少。')];
    }
    final got = people.fold(0, (a, p) => a + p.received), gave = people.fold(0, (a, p) => a + p.given);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 6, 28, 12),
          child: Text('共收礼 ${money(got)}，随礼 ${money(gave)}', style: const TextStyle(color: body2, fontSize: 14)),
        ),
      ),
      SliverList.builder(
        itemCount: people.length,
        itemBuilder: (c, i) {
          final p = people[i], last = p.items.first;
          return InkWell(
            onTap: () => go(PersonPage(p.name)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 13),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: serifTitle.copyWith(fontSize: 19)),
                    const SizedBox(height: 3),
                    Text('${last.date.year}/${last.date.month}/${last.date.day} ${last.category}',
                        style: const TextStyle(fontSize: 13, color: muted)),
                  ]),
                ),
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (p.received > 0) _pair('收礼', p.received),
                  if (p.given > 0) _pair('随礼', p.given),
                ]),
              ]),
            ),
          );
        },
      ),
    ];
  }

  final all = store.ledgers.where((l) => l.type == LedgerType.spend).toList();
  if (all.isEmpty) return [empty('还没有花销', '点下面的「记一笔」，填个金额就行。')];
  final months = <String, List<Ledger>>{};
  for (final l in all) {
    months.putIfAbsent('${l.date.year}-${l.date.month}', () => []).add(l);
  }
  return [
    for (final list in months.values) ...[
      SliverToBoxAdapter(child: _MonthHead(list, now)),
      SliverList.builder(
        itemCount: list.length,
        itemBuilder: (c, i) => LedgerRow(list[i],
            showDay: i == 0 || list[i - 1].date != list[i].date,
            onTap: () => go(LedgerEditor(ledger: list[i]))),
      ),
    ]
  ];
}

Widget _pair(String label, int cents) => Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: const TextStyle(fontSize: 13, color: muted)),
      const SizedBox(width: 8),
      Text(money(cents), style: _amount.copyWith(fontSize: 17)),
    ]);

/// 月份小结：合计，加上花得最多的几类。
class _MonthHead extends StatelessWidget {
  const _MonthHead(this.list, this.now);
  final List<Ledger> list;
  final DateTime now;
  @override
  Widget build(BuildContext context) {
    final m = list.first.date, current = m.year == now.year && m.month == now.month;
    final sums = <String, int>{};
    for (final l in list) {
      sums[l.category] = (sums[l.category] ?? 0) + l.cents;
    }
    final top = sums.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = list.fold(0, (a, l) => a + l.cents);
    return Padding(
      padding: EdgeInsets.fromLTRB(28, current ? 4 : 26, 28, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!current)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(monthName(m.month), style: serifTitle.copyWith(fontSize: 24)),
              const SizedBox(width: 10),
              Text('${m.year} 年，共 ${money(total)}', style: const TextStyle(fontSize: 13, color: muted)),
            ]),
          ),
        Text(top.take(3).map((e) => '${e.key} ${money(e.value)}').join('　'),
            style: const TextStyle(fontSize: 14, color: body2)),
      ]),
    );
  }
}

class LedgerRow extends StatelessWidget {
  const LedgerRow(this.l, {super.key, required this.onTap, this.showDay = true, this.fullDate = false});
  final Ledger l;
  final VoidCallback onTap;
  final bool showDay, fullDate;

  @override
  Widget build(BuildContext context) {
    final sub = [if (l.type.isGift) l.type.label, if (l.note.isNotEmpty) l.note].join('，');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 11),
        child: Row(children: [
          SizedBox(width: 52, child: showDay ? DayMark(l.date, fullDate: fullDate) : null),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.type.isGift ? '${l.person} ${l.category}' : l.category,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: serifTitle.copyWith(fontSize: 18)),
              if (sub.isNotEmpty)
                Text(sub,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, height: 1.6, color: body2)),
            ]),
          ),
          const SizedBox(width: 12),
          Text(money(l.cents), style: _amount),
        ]),
      ),
    );
  }
}

/// 和某个人的全部往来。
class PersonPage extends StatelessWidget {
  const PersonPage(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    void go(Widget p) => Navigator.push(context, MaterialPageRoute(builder: (_) => p));
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final p = store.people.where((p) => p.name == name).firstOrNull ?? PersonSummary(name);
          Widget total(String label, int v) => Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: const TextStyle(fontSize: 13, color: muted)),
                  const SizedBox(height: 2),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(money(v), style: _amount.copyWith(fontSize: 28))),
                ]),
              );
          return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: serifTitle.copyWith(fontSize: 32)),
                const SizedBox(height: 18),
                Row(children: [total('对方随我', p.received), const SizedBox(width: 16), total('我随对方', p.given)]),
              ]),
            ),
            for (final l in p.items) LedgerRow(l, fullDate: true, onTap: () => go(LedgerEditor(ledger: l))),
            if (p.items.isEmpty)
              const Padding(padding: EdgeInsets.all(28), child: Text('没有往来记录了。', style: TextStyle(color: body2))),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 0),
              child: BigButton('给$name记一笔', onTap: () => go(LedgerEditor(type: LedgerType.given, person: name))),
            ),
          ]);
        },
      ),
    );
  }
}

class LedgerEditor extends StatefulWidget {
  const LedgerEditor({super.key, this.ledger, this.type = LedgerType.spend, this.person = ''});
  final Ledger? ledger;
  final LedgerType type;
  final String person;
  @override
  State<LedgerEditor> createState() => _LedgerEditorState();
}

class _LedgerEditorState extends State<LedgerEditor> {
  late LedgerType _type = widget.ledger?.type ?? widget.type;
  late DateTime _date = widget.ledger?.date ?? today();
  late String _category = widget.ledger?.category ?? _options.first;
  late final _cents = TextEditingController(
      text: widget.ledger == null ? '' : money(widget.ledger!.cents).replaceAll(RegExp('[¥,]'), ''));
  late final _person = TextEditingController(text: widget.ledger?.person ?? widget.person);
  late final _note = TextEditingController(text: widget.ledger?.note);
  String? _amountError, _personError;
  bool _busy = false;

  List<String> get _options => _type.isGift ? giftCategories : spendCategories;

  bool get _dirty {
    final l = widget.ledger;
    if (l == null) return _cents.text.isNotEmpty || _note.text.isNotEmpty || _person.text != widget.person;
    return parseCents(_cents.text) != l.cents || _note.text != l.note || _person.text != l.person ||
        _date != l.date || _category != l.category || _type != l.type;
  }

  @override
  void dispose() {
    _cents.dispose();
    _person.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cents = parseCents(_cents.text), person = _person.text.trim();
    setState(() {
      _amountError = cents == null ? '请填金额' : null;
      _personError = _type.isGift && person.isEmpty ? '请填对方是谁' : null;
    });
    if (_amountError != null || _personError != null) return;
    setState(() => _busy = true);
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      await AppScope.of(context).store.save(Ledger(
          id: widget.ledger?.id ?? newId(),
          date: _date,
          createdAt: widget.ledger?.createdAt ?? now,
          updatedAt: now,
          type: _type,
          cents: cents!,
          category: _category,
          person: _type.isGift ? person : '',
          note: _note.text.trim()));
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, '没保存上，请检查手机空间');
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, '删除这笔账？', '删除后无法恢复。', '删除')) return;
    if (!mounted) return;
    try {
      await AppScope.of(context).store.remove(widget.ledger!.id);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) toast(context, '没删掉，请再试一次');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), accent = Theme.of(context).colorScheme.primary;
    final typed = _person.text.trim();
    final known = _type.isGift
        ? app.store.people.where((p) => p.name != typed && p.name.contains(typed)).take(6).toList()
        : const <PersonSummary>[];
    final match = app.store.people.where((p) => p.name == typed).firstOrNull;

    Widget chips(List<String> labels, String? selected, void Function(String) tap) => Wrap(spacing: 9, runSpacing: 9, children: [
          for (final c in labels)
            Semantics(
              button: true,
              selected: c == selected,
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => tap(c),
                child: Ink(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(
                      color: c == selected ? accent : const Color(0xFFF0F2F8), borderRadius: BorderRadius.circular(20)),
                  child: Text(c, style: TextStyle(fontSize: 14, color: c == selected ? Colors.white : ink)),
                ),
              ),
            ),
        ]);
    InputDecoration line(String hint, [String? err]) => InputDecoration(
        hintText: hint,
        errorText: err,
        hintStyle: const TextStyle(color: Color(0xFF9AA0B5)),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFCCD2E4))));
    Widget label(String t) => Padding(
        padding: const EdgeInsets.only(top: 26, bottom: 10),
        child: Text(t, style: const TextStyle(fontSize: 13, color: muted)));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (!_dirty || await confirm(context, '不保存就离开？', '刚才填的内容会丢失。', '离开')) {
          if (context.mounted) Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          centerTitle: true,
          title: Text(widget.ledger == null ? '记一笔' : '改账目', style: serifTitle.copyWith(fontSize: 19)),
          actions: [
            if (widget.ledger != null)
              IconButton(onPressed: _delete, tooltip: '删除', color: body2, icon: const Icon(Icons.delete_outline, size: 22)),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(28, 8, 28, 24), children: [
                chips([for (final t in LedgerType.values) t.label], _type.label, (v) {
                  setState(() {
                    _type = LedgerType.values.firstWhere((t) => t.label == v);
                    if (!_options.contains(_category)) _category = _options.first;
                  });
                }),
                const SizedBox(height: 18),
                TextField(
                  controller: _cents,
                  autofocus: widget.ledger == null,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    TextInputFormatter.withFunction((o, n) => RegExp(r'^\d{0,8}(\.\d{0,2})?$').hasMatch(n.text) ? n : o)
                  ],
                  style: TextStyle(fontFamily: serif, fontSize: 44, color: accent, height: 1.2),
                  decoration: line('0', _amountError).copyWith(
                      prefixText: '¥ ', prefixStyle: TextStyle(fontFamily: serif, fontSize: 28, color: accent)),
                ),
                if (_type.isGift) ...[
                  label(_type == LedgerType.received ? '谁随的礼' : '随给谁'),
                  TextField(
                      controller: _person,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 17),
                      decoration: line('姓名', _personError)),
                  if (match != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text('以前的往来：对方随我 ${money(match.received)}，我随对方 ${money(match.given)}',
                          style: TextStyle(fontSize: 13, color: accent)),
                    ),
                  if (known.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: chips([for (final p in known) p.name], null, (v) => setState(() => _person.text = v)),
                    ),
                ],
                label(_type.isGift ? '什么事' : '花在哪'),
                chips(_options, _category, (v) => setState(() => _category = v)),
                label('日期'),
                InkWell(
                  onTap: () async {
                    final d = await pickDay(context, _date);
                    if (d != null && mounted) setState(() => _date = d);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Expanded(
                          child: Text('${_date.year} 年 ${_date.month} 月 ${_date.day} 日 ${_date == today() ? '今天' : weekday(_date)}',
                              style: const TextStyle(fontSize: 17))),
                      const Icon(Icons.expand_more, color: muted),
                    ]),
                  ),
                ),
                label('备注'),
                TextField(controller: _note, maxLines: null, style: const TextStyle(fontSize: 17), decoration: line('可以不填')),
              ]),
            ),
            Padding(
                padding: const EdgeInsets.fromLTRB(28, 8, 28, 14),
                child: BigButton(_busy ? '正在保存' : '保存', busy: _busy, onTap: _save)),
          ]),
        ),
      ),
    );
  }
}

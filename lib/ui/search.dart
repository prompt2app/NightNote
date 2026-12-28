import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import 'common.dart';
import 'diary_editor.dart';
import 'home.dart';
import 'ledger.dart';
import 'theme.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), store = app.store;
    void go(Widget p) => Navigator.push(context, MaterialPageRoute(builder: (_) => p));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        titleSpacing: 0,
        title: TextField(
          autofocus: true,
          onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
              hintText: '搜日记、人名、花销', hintStyle: TextStyle(color: muted), border: InputBorder.none),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([store, app.settings]),
        builder: (context, _) {
          if (_q.isEmpty) return const SizedBox();
          bool has(String s) => s.toLowerCase().contains(_q);
          final d = store.diaries.where((d) => has(d.title) || has(d.body)).toList();
          final l = store.ledgers.where((l) => has(l.person) || has(l.note) || has(l.category)).toList();
          if (d.isEmpty && l.isEmpty) {
            return const Padding(
                padding: EdgeInsets.all(28), child: Text('没有找到。换个词试试，比如人名或地点。', style: TextStyle(color: body2)));
          }
          Widget head(String t) =>
              Padding(padding: const EdgeInsets.fromLTRB(28, 18, 28, 4), child: Text(t, style: const TextStyle(color: muted, fontSize: 13)));
          return ListView.builder(
            itemCount: d.length + l.length + 2,
            itemBuilder: (c, i) {
              if (i == 0) return d.isEmpty ? const SizedBox() : head('日记 ${d.length} 篇');
              if (i <= d.length) {
                final x = d[i - 1];
                return DiaryRow(x, fullDate: true, onTap: () => go(DiaryEditor(diary: x)));
              }
              if (i == d.length + 1) return l.isEmpty ? const SizedBox() : head('账目 ${l.length} 笔');
              final Ledger x = l[i - d.length - 2];
              return LedgerRow(x, fullDate: true, onTap: () => go(LedgerEditor(ledger: x)));
            },
          );
        },
      ),
    );
  }
}

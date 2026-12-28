import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import 'common.dart';
import 'theme.dart';

/// 日记正文和日记列表共用一个字号。从设置页打开时看不到日记，带一段示例。
class FontSheet extends StatelessWidget {
  const FontSheet(this.settings, {super.key, this.sample = false});
  final Settings settings;
  final bool sample;
  static const _names = Settings.fontNames;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          const sizes = Settings.fontSizes;
          final i = sizes.indexOf(settings.fontSize);
          Widget step(String tip, double size, int to) => IconButton(
              onPressed: to < 0 || to >= sizes.length ? null : () => settings.setFontSize(sizes[to]),
              icon: Text('A',
                  semanticsLabel: tip,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontFamily: serif, fontSize: size, color: to < 0 || to >= sizes.length ? muted : ink)));
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Expanded(child: Text('字体大小', style: serifTitle.copyWith(fontSize: 21))),
                  Text(_names[i], style: const TextStyle(fontSize: 15, color: body2)),
                ]),
                const SizedBox(height: 10),
                if (sample)
                  SizedBox(
                    height: 110,
                    width: double.infinity,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('降温了，煮了一锅羊肉汤',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: serifTitle.copyWith(fontSize: listTitleSize(settings.fontSize), height: 1.4)),
                      const SizedBox(height: 4),
                      Text('晚上一家人围着锅吃，窗户上全是水汽。',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: serif, fontSize: settings.fontSize.toDouble(), height: 1.6, color: ink)),
                    ]),
                  ),
                Row(children: [
                  step('缩小', 17, i - 1),
                  Expanded(
                    child: Slider(
                      value: i.toDouble(),
                      max: sizes.length - 1.0,
                      divisions: sizes.length - 1,
                      semanticFormatterCallback: (v) => _names[v.round()],
                      onChanged: (v) {
                        if (v.round() != i) settings.setFontSize(sizes[v.round()]);
                      },
                    ),
                  ),
                  step('放大', 28, i + 1),
                ]),
              ]),
            ),
          );
        },
      );
}

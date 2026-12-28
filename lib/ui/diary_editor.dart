import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/photos.dart';
import '../core/settings.dart';
import 'common.dart';
import 'photos.dart';
import 'theme.dart';

class DiaryEditor extends StatefulWidget {
  const DiaryEditor({super.key, this.diary});
  final Diary? diary;
  @override
  State<DiaryEditor> createState() => _DiaryEditorState();
}

class _DiaryEditorState extends State<DiaryEditor> with WidgetsBindingObserver {
  late final _title = TextEditingController(text: widget.diary?.title);
  late final _body = TextEditingController(text: widget.diary?.body);
  final _bodyFocus = FocusNode();
  late DateTime _date = widget.diary?.date ?? today();
  late final String _id = widget.diary?.id ?? newId();
  late final int _created = widget.diary?.createdAt ?? DateTime.now().millisecondsSinceEpoch;
  late String _saved = _snapshot();
  late final _store = AppScope.of(context).store;
  late final _settings = AppScope.of(context).settings;
  Timer? _timer;
  String _status = '';
  bool _deleted = false;
  late List<String> _photos = widget.diary?.photos ?? const [];
  Future<void>? _adding;

  String _snapshot() => '${dayKey(_date)}\u0000${_title.text}\u0000${_body.text}\u0000${_photos.join(',')}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _title.addListener(_changed);
    _body.addListener(_changed);
    _settings.addListener(_restyle);
  }

  void _restyle() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) _save();
  }

  void _changed() {
    if (_snapshot() == _saved) return;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 700), _save);
    setState(() => _status = '');
  }

  Future<bool> _save() async {
    _timer?.cancel();
    final snap = _snapshot();
    if (_deleted || snap == _saved) return true;
    final d = Diary(
        id: _id, date: _date, createdAt: _created, updatedAt: DateTime.now().millisecondsSinceEpoch,
        title: _title.text, body: _body.text, photos: _photos);
    try {
      if (d.isEmpty) {
        // 新建后什么都没写就不留空日记；已有的日记被清空时保留原文，删除要走删除按钮。
        if (widget.diary == null) await _store.remove(_id);
      } else {
        await _store.save(d);
      }
      _saved = snap;
      if (mounted) setState(() => _status = d.isEmpty ? '' : '已保存');
      return true;
    } catch (_) {
      if (mounted) setState(() => _status = '没保存上，请检查手机空间');
      return false;
    }
  }

  void _addPhotos({required bool camera}) {
    if (_adding != null) return;
    final room = Diary.maxPhotos - _photos.length;
    if (room <= 0) return toast(context, '一篇最多放 ${Diary.maxPhotos} 张图片');
    _adding = _pickAndAdd(camera, room).whenComplete(() => _adding = null);
  }

  Future<void> _pickAndAdd(bool camera, int room) async {
    FocusScope.of(context).unfocus();
    final app = AppScope.of(context);
    final files = <XFile>[];
    var failed = 0;
    try {
      files.addAll(await app.external(() => PhotoPicker.pick(camera: camera, limit: room)));
      if (files.isEmpty) return;
      if (mounted) setState(() => _status = '正在加入图片…');
      for (final f in files.take(room)) {
        try {
          final id = await _store.addPhoto(await PhotoPicker.shrink(f));
          _photos = [..._photos, id];
          if (mounted) setState(() {});
        } catch (_) {
          failed++;
        }
      }
    } catch (_) {
      if (mounted) toast(context, camera ? '相机打不开，请检查相机权限' : '相册打不开，请再试一次');
      return;
    } finally {
      for (final f in files) {
        await PhotoPicker.discard(f);
      }
    }
    if (mounted) setState(() => _status = '');
    await _save();
    if (!mounted) return;
    if (failed > 0) {
      toast(context, '有 $failed 张图片没加上，可能是格式不支持或手机空间不够');
    } else if (files.length > room) {
      toast(context, '一篇最多放 ${Diary.maxPhotos} 张图片，多选的没有加入');
    }
  }

  Future<void> _view(int i) async {
    FocusScope.of(context).unfocus();
    final id = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => PhotoViewer(_photos, i)));
    if (id == null || !mounted) return;
    // 已有的日记只剩这一张图时，删图就是删日记。
    final last = widget.diary != null && _photos.length == 1 && _title.text.trim().isEmpty && _body.text.trim().isEmpty;
    if (!await confirm(context, '删除这张图片？', last ? '这篇日记没有别的内容，会一起删除，无法恢复。' : '删除后无法恢复。', '删除')) return;
    if (last) return _deleteNow();
    setState(() => _photos = _photos.where((p) => p != id).toList());
    await _save();
  }

  Future<void> _close() async {
    await _adding;
    if (await _save()) {
      if (mounted) Navigator.pop(context);
    } else if (mounted && await confirm(context, '还没保存', '手机空间可能不够。现在离开，刚才写的内容会丢失。', '仍然离开')) {
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, '删除这篇日记？', '删除后无法恢复。', '删除')) return;
    await _deleteNow();
  }

  Future<void> _deleteNow() async {
    await _adding;
    _deleted = true;
    _timer?.cancel();
    try {
      await _store.remove(_id);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      _deleted = false;
      if (mounted) toast(context, '没删掉，请再试一次');
    }
  }

  @override
  void dispose() {
    _settings.removeListener(_restyle);
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    final size = scaler.scale(_settings.fontSize.toDouble()), line = (size * 2.2).roundToDouble();
    final titleSize = (size * 1.22).roundToDouble();
    TextStyle style(double s, FontWeight w) =>
        TextStyle(fontFamily: serif, fontSize: s, height: line / s, fontWeight: w, color: ink, leadingDistribution: TextLeadingDistribution.even);
    StrutStyle strut(double s) =>
        StrutStyle(fontFamily: serif, fontSize: s, height: line / s, forceStrutHeight: true, leadingDistribution: TextLeadingDistribution.even);
    InputDecoration deco(String hint) => InputDecoration(
        hintText: hint, hintStyle: const TextStyle(color: Color(0xFF9AA0B5)), border: InputBorder.none, isCollapsed: true);
    final count = _title.text.trim().characters.length + _body.text.replaceAll(RegExp(r'\s'), '').characters.length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _close();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            SizedBox(
              height: 50,
              child: Row(children: [
                const SizedBox(width: 10),
                IconButton(onPressed: _close, tooltip: '返回', icon: const Icon(Icons.arrow_back_ios_new, size: 20)),
                Expanded(
                    child: Text(_status,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: _status.startsWith('没') ? danger : muted))),
                IconButton(
                    onPressed: () {
                      FocusScope.of(context).unfocus();
                      showModalBottomSheet<void>(
                          context: context,
                          backgroundColor: Colors.white,
                          barrierColor: Colors.black12, // 调的时候要看得见正文的变化
                          builder: (_) => _FontSheet(_settings));
                    },
                    tooltip: '字体大小',
                    color: body2,
                    icon: const Icon(Icons.format_size, size: 22)),
                if (widget.diary != null)
                  IconButton(onPressed: _delete, tooltip: '删除', color: body2, icon: const Icon(Icons.delete_outline, size: 22)),
                TextButton(onPressed: _close, child: const Text('完成', style: TextStyle(fontSize: 16))),
                const SizedBox(width: 10),
              ]),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  onTap: _bodyFocus.requestFocus,
                  behavior: HitTestBehavior.opaque,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(30, 10, 30, 24),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final d = await pickDay(context, _date);
                          if (d == null || !mounted) return;
                          setState(() => _date = d);
                          _save();
                        },
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${_date.day}', style: TextStyle(fontFamily: serif, fontSize: 58, height: 1.15, color: accent)),
                          const SizedBox(width: 14),
                          Text('${_date.year} 年 ${_date.month} 月\n${weekday(_date)}${_date == today() ? '，今天' : ''}',
                              style: const TextStyle(fontSize: 13, height: 1.6, color: muted)),
                          const Icon(Icons.expand_more, size: 20, color: muted),
                        ]),
                      ),
                      const SizedBox(height: 14),
                      CustomPaint(
                        painter: _Lines(line),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: (_photos.isEmpty ? ((box.maxHeight - 130) / line).floor().clamp(4, 100) : 4) * line, minWidth: double.infinity),
                          child: MediaQuery.withNoTextScaling(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              TextField(
                                controller: _title,
                                maxLines: null,
                                textInputAction: TextInputAction.next,
                                keyboardType: TextInputType.text,
                                onSubmitted: (_) => _bodyFocus.requestFocus(),
                                cursorHeight: titleSize * 1.2,
                                style: style(titleSize, FontWeight.w700),
                                strutStyle: strut(titleSize),
                                decoration: deco('标题'),
                              ),
                              TextField(
                                controller: _body,
                                focusNode: _bodyFocus,
                                autofocus: widget.diary == null,
                                maxLines: null,
                                keyboardType: TextInputType.multiline,
                                cursorHeight: size * 1.25,
                                style: style(size, FontWeight.w400),
                                strutStyle: strut(size),
                                decoration: deco('今天发生了什么'),
                              ),
                            ]),
                          ),
                        ),
                      ),
                      if (_photos.isNotEmpty)
                        Padding(padding: const EdgeInsets.only(top: 20), child: PhotoGrid(_photos, onTap: _view)),
                    ]),
                  ),
                ),
              ),
            ),
            Container(
              height: 50,
              padding: const EdgeInsets.only(left: 18, right: 30),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: hairline))),
              child: Row(children: [
                IconButton(
                    onPressed: () => _addPhotos(camera: false),
                    tooltip: '从相册选图片',
                    color: body2,
                    icon: const Icon(Icons.image_outlined, size: 23)),
                IconButton(
                    onPressed: () => _addPhotos(camera: true),
                    tooltip: '拍照',
                    color: body2,
                    icon: const Icon(Icons.photo_camera_outlined, size: 23)),
                const Spacer(),
                Text('$count 字', style: const TextStyle(fontSize: 13, color: muted)),
              ]),
            ),
          ]),
        ),
        ),
      ),
    );
  }
}

class _FontSheet extends StatelessWidget {
  const _FontSheet(this.settings);
  final Settings settings;
  static const _names = ['小', '标准', '大', '特大', '超大'];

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

class _Lines extends CustomPainter {
  _Lines(this.line);
  final double line;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = hairline
      ..strokeWidth = 1;
    for (var y = line; y <= size.height + 1; y += line) {
      canvas.drawLine(Offset(0, y - .5), Offset(size.width, y - .5), p);
    }
  }

  @override
  bool shouldRepaint(_Lines o) => o.line != line;
}

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/store.dart';
import 'common.dart';
import 'theme.dart';

/// 读取时才解密，明文只在内存里。
@immutable
class PhotoImage extends ImageProvider<PhotoImage> {
  const PhotoImage(this.store, this.id);
  final Store store;
  final String id;

  @override
  Future<PhotoImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(PhotoImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async =>
      decode(await ui.ImmutableBuffer.fromUint8List(await store.photo(id)));

  @override
  bool operator ==(Object other) => other is PhotoImage && other.id == id && other.store == store;
  @override
  int get hashCode => Object.hash(store, id);
}

/// 填满所在区域的缩略图。
class Photo extends StatelessWidget {
  const Photo(this.id, {super.key, this.radius = 12});
  final String id;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: const Color(0xFFEFF1F7),
          child: LayoutBuilder(builder: (context, box) {
            // 裁切显示，留一些余量，长图也不会糊。
            final px = (box.biggest.longestSide * MediaQuery.devicePixelRatioOf(context) * 1.5).round();
            return Image(
              image: ResizeImage(PhotoImage(AppScope.of(context).store, id),
                  width: px, height: px, policy: ResizeImagePolicy.fit),
              fit: BoxFit.cover,
              width: box.maxWidth,
              height: box.maxHeight,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  const Center(child: Icon(Icons.broken_image_outlined, color: muted, semanticLabel: '图片读不出来')),
            );
          }),
        ),
      );
}

/// 正文里的图片：占满宽度，按原比例完整显示。
class InlinePhoto extends StatelessWidget {
  const InlinePhoto(this.id, {super.key, required this.label, required this.onTap, required this.onMenu});
  final String id, label;
  final VoidCallback onTap, onMenu;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final empty = SizedBox(width: box.maxWidth, height: box.maxWidth * .75);
        return Stack(children: [
          Semantics(
            button: true,
            label: label,
            child: GestureDetector(
              onTap: onTap,
              onLongPress: onMenu,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: const Color(0xFFEFF1F7),
                  child: Image(
                    image: ResizeImage(PhotoImage(AppScope.of(context).store, id),
                        width: (box.maxWidth * MediaQuery.devicePixelRatioOf(context)).round()),
                    width: box.maxWidth,
                    fit: BoxFit.fitWidth,
                    gaplessPlayback: true,
                    frameBuilder: (_, child, frame, _) => frame == null ? empty : child,
                    errorBuilder: (_, _, _) => Stack(alignment: Alignment.center, children: [
                      empty,
                      const Icon(Icons.broken_image_outlined, color: muted, semanticLabel: '图片读不出来'),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 4,
            top: 4,
            child: IconButton(
              onPressed: onMenu,
              tooltip: '移动或删除图片',
              icon: const DecoratedBox(
                decoration: BoxDecoration(color: Color(0x80000000), shape: BoxShape.circle),
                child: Padding(padding: EdgeInsets.all(5), child: Icon(Icons.more_horiz, size: 20, color: Colors.white)),
              ),
            ),
          ),
        ]);
      });
}

/// 看大图：左右翻，双指或双击放大。点删除时把编号交还给编辑页处理。
class PhotoViewer extends StatefulWidget {
  const PhotoViewer(this.ids, this.index, {super.key});
  final List<String> ids;
  final int index;
  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final _page = PageController(initialPage: widget.index);
  late int _i = widget.index;
  final _zoom = TransformationController();
  bool _zoomed = false;
  Offset _tap = Offset.zero;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final z = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (z != _zoomed) setState(() => _zoomed = z);
    });
  }

  @override
  void dispose() {
    _page.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _toggle() => _zoom.value = _zoomed
      ? Matrix4.identity()
      : (Matrix4.identity()
        ..translateByDouble(-_tap.dx * 1.5, -_tap.dy * 1.5, 0, 1)
        ..scaleByDouble(2.5, 2.5, 1, 1));

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          PageView.builder(
            controller: _page,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            itemCount: widget.ids.length,
            onPageChanged: (i) => setState(() {
              _i = i;
              _zoom.value = Matrix4.identity();
            }),
            itemBuilder: (context, i) => GestureDetector(
              onDoubleTapDown: (d) => _tap = d.localPosition,
              onDoubleTap: _toggle,
              child: InteractiveViewer(
                transformationController: i == _i ? _zoom : null,
                panEnabled: _zoomed,
                maxScale: 5,
                minScale: 1,
                child: SizedBox.expand(
                  child: Image(
                    image: PhotoImage(store, widget.ids[i]),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Center(
                        child: Text('这张图片读不出来，可以导入备份找回', style: TextStyle(color: Colors.white70))),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Row(children: [
              const SizedBox(width: 6),
              IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: '返回',
                  color: Colors.white,
                  icon: const Icon(Icons.arrow_back_ios_new, size: 20)),
              Expanded(
                  child: Text(widget.ids.length > 1 ? '${_i + 1} / ${widget.ids.length}' : '',
                      textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15))),
              IconButton(
                  onPressed: () => Navigator.pop(context, widget.ids[_i]),
                  tooltip: '删除图片',
                  color: Colors.white,
                  icon: const Icon(Icons.delete_outline, size: 22)),
              const SizedBox(width: 6),
            ]),
          ),
        ]),
      ),
    );
  }
}

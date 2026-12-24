import 'dart:math' as math;

import 'package:flutter/material.dart';

import '/backend/supabase/repositories/tag_repository.dart';
import '/components/post_media_frame/post_media_frame.dart'
    show mediaAspectRatio;
import '/components/stickers/sticker_answers.dart';
import '/components/stickers/sticker_layer.dart';

/// A name on a photo. The small arrow points at the person.
class TagLabel extends StatelessWidget {
  const TagLabel({
    super.key,
    required this.name,
    required this.spot,
    required this.ratio,
    this.onTap,
    this.onRemove,
  });

  final String name;
  final TagSpot spot;
  final double? ratio;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          final media = mediaRect(size, ratio, BoxFit.contain);
          final point = Offset(
            media.left + spot.x * media.width,
            media.top + spot.y * media.height,
          );
          // Close to the lower edge the name goes above the person.
          final above = point.dy > size.height - 48;
          return CustomSingleChildLayout(
            delegate: _AtPoint(point, above),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: CustomPaint(
                painter: _Bubble(point, above, size.width),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      10, above ? 5 : 11, onRemove == null ? 10 : 4,
                      above ? 11 : 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: stickerText(context, 12.5,
                                  weight: FontWeight.w500)
                              .copyWith(color: Colors.white),
                        ),
                      ),
                      if (onRemove != null)
                        GestureDetector(
                          key: ValueKey('remove-tag-$name'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onRemove,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6),
                            child: Icon(Icons.close_rounded,
                                color: Colors.white, size: 16),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
}

double _left(double point, double width, double room) =>
    (point - width / 2).clamp(4.0, math.max(4.0, room - width - 4));

class _AtPoint extends SingleChildLayoutDelegate {
  const _AtPoint(this.point, this.above);

  final Offset point;
  final bool above;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: math.max(1, constraints.maxWidth - 8));

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
        _left(point.dx, child.width, size.width),
        above ? point.dy - child.height : point.dy,
      );

  @override
  bool shouldRelayout(_AtPoint old) => old.point != point || old.above != above;
}

class _Bubble extends CustomPainter {
  const _Bubble(this.point, this.above, this.room);

  final Offset point;
  final bool above;
  final double room;

  @override
  void paint(Canvas canvas, Size size) {
    const tip = 6.0;
    final paint = Paint()..color = const Color(0xD9141414);
    final body = Rect.fromLTRB(
        0, above ? 0 : tip, size.width, size.height - (above ? tip : 0));
    canvas.drawRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(8)), paint);
    final double x = (point.dx - _left(point.dx, size.width, room))
        .clamp(14.0, math.max<double>(14, size.width - 14));
    final edge = above ? body.bottom : body.top;
    canvas.drawPath(
      Path()
        ..moveTo(x - tip, edge)
        ..lineTo(x, above ? size.height : 0)
        ..lineTo(x + tip, edge)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_Bubble old) =>
      old.point != point || old.above != above || old.room != room;
}

/// Finds out the shape of a picture, which decides where a name lies on it.
class ImageRatio extends StatefulWidget {
  const ImageRatio({
    super.key,
    required this.image,
    required this.builder,
    this.start,
  });

  final ImageProvider image;
  final double? start;
  final Widget Function(BuildContext context, double? ratio) builder;

  @override
  State<ImageRatio> createState() => _ImageRatioState();
}

class _ImageRatioState extends State<ImageRatio> {
  late double? _ratio = widget.start;
  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) {
    final ratio = mediaAspectRatio(info.image.width, info.image.height);
    info.dispose();
    if (mounted && ratio != _ratio) setState(() => _ratio = ratio);
  }, onError: (_, __) {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream?.removeListener(_listener);
    _stream = widget.image.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _ratio);
}

/// The names on one photo of a post.
class PhotoTags extends StatelessWidget {
  const PhotoTags({
    super.key,
    required this.postId,
    required this.position,
    required this.ratio,
  });

  final String postId;
  final int position;
  final double? ratio;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: TagRepository.instance,
        builder: (context, _) => Stack(
          fit: StackFit.expand,
          children: [
            for (final tag in TagRepository.instance.of(postId) ?? const [])
              if (tag.spot case final spot? when spot.position == position)
                TagLabel(
                  key: ValueKey('tag-${tag.person.id}'),
                  name: tag.person.username,
                  spot: spot,
                  ratio: ratio,
                  onTap: () => openStickerProfile(context, tag.person.username),
                ),
          ],
        ),
      );
}

import 'package:flutter/material.dart';

import '/backend/supabase/repositories/post_media_repository.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/components/stickers/sticker_layer.dart';
import '/components/tags/photo_tags.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'post_media_frame.dart';

/// All photos and videos of a post, one next to the other. The first one sets
/// the height; the others are shown whole inside it. A post with only one
/// looks exactly like [PostMediaFrame].
class PostCarousel extends StatefulWidget {
  const PostCarousel({
    super.key,
    required this.postId,
    this.photoUrl = '',
    this.videoUrl = '',
    this.thumbnailUrl = '',
    this.expanded = false,
    this.showTags = false,
    this.borderRadius = 20,
    this.onTap,
    this.onDoubleTap,
    this.overlays = const <Widget>[],
  });

  final String postId;

  /// The first one, as stored on the post.
  final String photoUrl;
  final String videoUrl;
  final String thumbnailUrl;
  final bool expanded;

  /// Names of tagged people, at their places.
  final bool showTags;
  final double borderRadius;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final List<Widget> overlays;

  @override
  State<PostCarousel> createState() => _PostCarouselState();
}

class _PostCarouselState extends State<PostCarousel> {
  final _pages = PageController();
  int _page = 0;
  double? _ratio;

  String get _firstUrl =>
      widget.videoUrl.isNotEmpty ? widget.videoUrl : widget.photoUrl;

  @override
  void initState() {
    super.initState();
    _ratio = MediaAspectRatioCache.read(_firstUrl);
  }

  @override
  void didUpdateWidget(covariant PostCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.videoUrl.isNotEmpty
        ? oldWidget.videoUrl
        : oldWidget.photoUrl;
    if (before != _firstUrl) _ratio = MediaAspectRatioCache.read(_firstUrl);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  late final _changes = Listenable.merge([
    PostMediaRepository.instance,
    StickerRepository.instance,
  ]);

  Widget Function(double? ratio)? _stickers(int page, bool video) {
    final stickers = [
      for (final sticker in StickerRepository.instance.ofPost(widget.postId))
        if (sticker.position == page) sticker,
    ];
    final tags = widget.showTags && !video;
    if (stickers.isEmpty && !tags) return null;
    return (ratio) => Stack(
          fit: StackFit.expand,
          children: [
            if (stickers.isNotEmpty)
              StickerLayer(
                stickers: stickers,
                ratio: ratio,
                insets: video ? kVideoStickerInsets : EdgeInsets.zero,
              ),
            if (tags)
              PhotoTags(postId: widget.postId, position: page, ratio: ratio),
          ],
        );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _changes,
        builder: (context, _) {
          final others = PostMediaRepository.instance.of(widget.postId);
          if (others.isEmpty) {
            return PostMediaFrame(
              photoUrl: widget.photoUrl,
              videoUrl: widget.videoUrl,
              thumbnailUrl: widget.thumbnailUrl,
              expanded: widget.expanded,
              borderRadius: widget.borderRadius,
              onTap: widget.onTap,
              onDoubleTap: widget.onDoubleTap,
              above: _stickers(0, widget.videoUrl.isNotEmpty),
              overlays: widget.overlays,
            );
          }
          return LayoutBuilder(
            builder: (context, box) => _carousel(context, others, box),
          );
        },
      );

  Widget _carousel(
    BuildContext context,
    List<PostMediaItem> others,
    BoxConstraints box,
  ) {
    final screen = MediaQuery.sizeOf(context);
    final size = postMediaFrameSize(
      width: box.hasBoundedWidth ? box.maxWidth : screen.width,
      // Leaves room for the dots.
      maxHeight: screen.height * 0.78 - 22,
      mediaRatio: _ratio,
      expanded: widget.expanded,
    );
    final count = others.length + 1;
    final page = _page.clamp(0, count - 1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.fromSize(
          size: size,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  key: PageStorageKey('post-carousel-${widget.postId}'),
                  controller: _pages,
                  // The next one is ready before it is swiped to.
                  allowImplicitScrolling: true,
                  itemCount: count,
                  onPageChanged: (value) => setState(() => _page = value),
                  itemBuilder: (_, i) {
                    final item = i == 0 ? null : others[i - 1];
                    return PostMediaFrame(
                      key: ValueKey(i),
                      photoUrl: item == null
                          ? widget.photoUrl
                          : functions.bunnyCDNImagePath(item.photoUrl),
                      videoUrl: item == null
                          ? widget.videoUrl
                          : functions.bunnyCDNVideoPath(item.videoUrl),
                      thumbnailUrl: item == null
                          ? widget.thumbnailUrl
                          : functions.bunnyCDNImagePath(item.thumbnailUrl),
                      aspectRatio: item?.ratio,
                      size: size,
                      borderRadius: 0,
                      onTap: widget.onTap,
                      onDoubleTap: widget.onDoubleTap,
                      above: _stickers(
                          i, item?.isVideo ?? widget.videoUrl.isNotEmpty),
                      onRatio: i > 0
                          ? null
                          : (ratio) {
                              if (mounted) setState(() => _ratio = ratio);
                            },
                    );
                  },
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: IgnorePointer(
                    child: Semantics(
                      label: context.uiText('{0} of {1}', [page + 1, count]),
                      excludeSemantics: true,
                      child: Container(
                        key: const Key('post-carousel-number'),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xB3000000),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '${page + 1}/$count',
                          style: const TextStyle(
                            color: Colors.white,
                            fontFamily: 'Poppins',
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ...widget.overlays,
              ],
            ),
          ),
        ),
        SizedBox(
          height: 22,
          child: Row(
            key: const Key('post-carousel-dots'),
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < count; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == page ? 7 : 6,
                  height: i == page ? 7 : 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == page
                        ? FlutterFlowTheme.of(context).primary
                        : const Color(0xFF4A4A4A),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Marks a post with several photos or videos in a grid.
class SeveralMediaBadge extends StatelessWidget {
  const SeveralMediaBadge({super.key, required this.postId});

  final String postId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: PostMediaRepository.instance,
        builder: (context, _) =>
            PostMediaRepository.instance.of(postId).isEmpty
                ? const SizedBox.shrink()
                : Icon(
                    Icons.filter_none_rounded,
                    key: Key('several-media-$postId'),
                    semanticLabel:
                        context.uiText('Several photos or videos'),
                    color: Colors.white,
                    size: 18,
                    shadows: const [
                      Shadow(color: Color(0x99000000), blurRadius: 6),
                    ],
                  ),
      );
}

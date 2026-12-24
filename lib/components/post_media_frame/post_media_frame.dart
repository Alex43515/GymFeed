import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '/backend/media/photo_sizes.dart';
import '/custom_code/widgets/feed_video_player.dart';
import '/custom_code/widgets/media_request_headers.dart';

/// Tallest and widest shapes a post may take in a list (3:4 and 1.91:1).
const double kMinPostAspectRatio = 3 / 4;
const double kMaxPostAspectRatio = 1.91;

/// Used only until the real shape is known.
const double kFallbackPostAspectRatio = 4 / 5;

bool _isUsableRatio(double? ratio) =>
    ratio != null && ratio.isFinite && ratio > 0;

/// Width divided by height, or null when either side is missing.
double? mediaAspectRatio(num? width, num? height) {
  if (width == null || height == null || width <= 0 || height <= 0) return null;
  return width / height;
}

/// Size of the box that holds a post's media.
///
/// The box follows the media, so nothing is cut off. Only shapes outside
/// 3:4–1.91:1 differ from the box; those are shown whole on the
/// app's dark card colour.
/// [expanded] (the single post page) keeps the media's own shape, limited only
/// by [maxHeight] so that the buttons stay on screen.
Size postMediaFrameSize({
  required double width,
  required double maxHeight,
  required double? mediaRatio,
  bool expanded = false,
}) {
  final ratio =
      _isUsableRatio(mediaRatio) ? mediaRatio! : kFallbackPostAspectRatio;
  final frameRatio =
      expanded ? ratio : ratio.clamp(kMinPostAspectRatio, kMaxPostAspectRatio);
  final height = width / frameRatio;
  return Size(width, height > maxHeight ? maxHeight : height);
}

/// Remembers measured shapes so a post does not resize when scrolled back to.
class MediaAspectRatioCache {
  MediaAspectRatioCache._();

  static const _capacity = 500;
  static final Map<String, double> _ratios = <String, double>{};

  static double? read(String url) => _ratios[url];

  static void write(String url, double ratio) {
    if (url.isEmpty || !_isUsableRatio(ratio)) return;
    _ratios.remove(url);
    _ratios[url] = ratio;
    if (_ratios.length > _capacity) _ratios.remove(_ratios.keys.first);
  }

  @visibleForTesting
  static void clear() => _ratios.clear();
}

/// Shows a post's photo or video whole, in a box shaped like the media.
class PostMediaFrame extends StatefulWidget {
  const PostMediaFrame({
    super.key,
    this.photoUrl = '',
    this.videoUrl = '',
    this.thumbnailUrl = '',
    this.aspectRatio,
    this.expanded = false,
    this.size,
    this.borderRadius = 20,
    this.onTap,
    this.onDoubleTap,
    this.onRatio,
    this.above,
    this.overlays = const <Widget>[],
  });

  final String photoUrl;
  final String videoUrl;
  final String thumbnailUrl;

  /// Stored width / height, when the server knows it.
  final double? aspectRatio;
  final bool expanded;

  /// A fixed box, when several share one.
  final Size? size;
  final double borderRadius;

  /// Without a handler, tapping a photo opens it full screen.
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  /// Called when the real shape was measured.
  final ValueChanged<double>? onRatio;

  /// Lies on the photo or video itself. Gets its shape once that is known.
  final Widget Function(double? ratio)? above;
  final List<Widget> overlays;

  @override
  State<PostMediaFrame> createState() => _PostMediaFrameState();
}

/// Pixels a photo really needs on this screen. A larger one is made smaller
/// once, while it is opened, instead of roughly on every frame. That keeps
/// edges clean and takes far less memory.
int postPhotoPixels(
  BuildContext context, {
  required Size frame,
  required double? mediaRatio,
}) {
  final ratio =
      _isUsableRatio(mediaRatio) ? mediaRatio! : frame.width / frame.height;
  final shown = math.min(frame.width, frame.height * ratio);
  return math.max(1, (shown * MediaQuery.devicePixelRatioOf(context)).round());
}

/// Gets the next post's photo or video cover ready before it is on screen.
Future<void> preparePostStill(
  BuildContext context, {
  required String url,
  required double width,
  String videoUrl = '',
}) async {
  if (url.isEmpty) return;
  final ratio =
      MediaAspectRatioCache.read(videoUrl.isEmpty ? url : videoUrl);
  final pixels = postPhotoPixels(
    context,
    frame: postMediaFrameSize(
      width: width,
      maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      mediaRatio: ratio,
    ),
    mediaRatio: ratio,
  );
  final address = photoFor(url, pixels);
  await precacheImage(
    ResizeImage(
      CachedNetworkImageProvider(address,
          headers: gymFeedMediaHeaders(address)),
      width: pixels,
    ),
    context,
    onError: (_, __) {},
  );
}

class _PostMediaFrameState extends State<PostMediaFrame> {
  double? _measured;
  bool _videoMeasured = false;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  bool get _isVideo => widget.videoUrl.isNotEmpty;
  String get _stillUrl => _isVideo ? widget.thumbnailUrl : widget.photoUrl;
  String get _cacheKey => _isVideo ? widget.videoUrl : widget.photoUrl;
  double? get _ratio =>
      _measured ??
      (_isUsableRatio(widget.aspectRatio) ? widget.aspectRatio : null);

  @override
  void initState() {
    super.initState();
    _measured = MediaAspectRatioCache.read(_cacheKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measureStill();
  }

  @override
  void didUpdateWidget(covariant PostMediaFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrl == widget.photoUrl &&
        oldWidget.videoUrl == widget.videoUrl &&
        oldWidget.thumbnailUrl == widget.thumbnailUrl) {
      return;
    }
    _stopMeasuring();
    _videoMeasured = false;
    _measured = MediaAspectRatioCache.read(_cacheKey);
    _measureStill();
  }

  @override
  void dispose() {
    _stopMeasuring();
    super.dispose();
  }

  void _stopMeasuring() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _measureStill() {
    if (_listener != null || _measured != null || _stillUrl.isEmpty) return;
    // The stored shape of an older video can be lying down; its poster is not.
    if (!_isVideo && _ratio != null) return;
    // Small: only its shape is needed.
    final small = photoFor(_stillUrl, 400);
    final stream = ResizeImage(
      CachedNetworkImageProvider(small, headers: gymFeedMediaHeaders(small)),
      width: 400,
    ).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, _) {
        final ratio = mediaAspectRatio(info.image.width, info.image.height);
        info.dispose();
        // The video itself is more reliable than its poster.
        if (ratio != null && !_videoMeasured) _setMeasured(ratio);
      },
      onError: (_, __) {},
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _onVideoRatio(double ratio) {
    if (!_isUsableRatio(ratio)) return;
    _videoMeasured = true;
    _setMeasured(ratio);
  }

  void _setMeasured(double ratio) {
    MediaAspectRatioCache.write(_cacheKey, ratio);
    if (!mounted) return;
    final current = _ratio;
    if (current != null && (current - ratio).abs() < 0.01) return;
    setState(() => _measured = ratio);
    widget.onRatio?.call(ratio);
  }

  void _openFullScreen() {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => FullScreenPostMedia(
          photoUrl: widget.photoUrl,
          videoUrl: widget.videoUrl,
          thumbnailUrl: widget.thumbnailUrl,
        ),
      ),
    );
  }

  Widget _still(BoxFit fit, Size frame) {
    final pixels = postPhotoPixels(context, frame: frame, mediaRatio: _ratio);
    final address = photoFor(_stillUrl, pixels);
    return CachedNetworkImage(
      imageUrl: address,
      memCacheWidth: pixels,
      filterQuality: FilterQuality.medium,
      httpHeaders: gymFeedMediaHeaders(address),
      fit: fit,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (_, __) => PhotoPreview(url: _stillUrl),
      errorWidget: (_, __, ___) => const SizedBox.shrink(),
    );
  }

  Widget _media(Size frame) {
    final ratio = _ratio;
    final frameRatio = frame.width / frame.height;
    final fills = ratio != null && (ratio - frameRatio).abs() / ratio < 0.01;
    // `cover` avoids a hairline gap when the shapes match; otherwise nothing
    // may be cropped.
    final fit = fills ? BoxFit.cover : BoxFit.contain;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_isVideo)
          FeedVideoPlayer(
            videoUrl: widget.videoUrl,
            thumbnailUrl: widget.thumbnailUrl.isEmpty
                ? null
                : photoFor(
                    widget.thumbnailUrl,
                    postPhotoPixels(context, frame: frame, mediaRatio: ratio),
                  ),
            thumbnailPixels:
                postPhotoPixels(context, frame: frame, mediaRatio: ratio),
            thumbnailPreview: PhotoPreview(url: widget.thumbnailUrl),
            borderRadius: 0,
            fit: fit,
            backgroundColor: Colors.transparent,
            onTap: widget.onTap,
            onDoubleTap: widget.onDoubleTap,
            onAspectRatio: _onVideoRatio,
            onFullScreen: _openFullScreen,
          )
        else if (widget.photoUrl.isNotEmpty)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap ?? _openFullScreen,
            onDoubleTap: widget.onDoubleTap,
            child: _still(fit, frame),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = MediaQuery.sizeOf(context);
        final width =
            constraints.hasBoundedWidth ? constraints.maxWidth : screen.width;
        final frame = widget.size ??
            postMediaFrameSize(
              width: width,
              maxHeight: screen.height * 0.78,
              mediaRatio: _ratio,
              expanded: widget.expanded,
            );
        return SizedBox(
          key: const Key('post-media-frame'),
          width: frame.width,
          height: frame.height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            child: ColoredBox(
              color: const Color(0xFF151515),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _media(frame),
                  if (widget.above case final above?) above(_ratio),
                  ...widget.overlays,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The whole photo (with pinch to zoom) or video on a black screen.
class FullScreenPostMedia extends StatelessWidget {
  const FullScreenPostMedia({
    super.key,
    this.photoUrl = '',
    this.videoUrl = '',
    this.thumbnailUrl = '',
  });

  final String photoUrl;
  final String videoUrl;
  final String thumbnailUrl;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (videoUrl.isNotEmpty)
              FeedVideoPlayer(
                videoUrl: videoUrl,
                thumbnailUrl: thumbnailUrl.isEmpty ? null : thumbnailUrl,
                borderRadius: 0,
                fit: BoxFit.contain,
              )
            else
              InteractiveViewer(
                maxScale: 4,
                child: CachedNetworkImage(
                  imageUrl: photoUrl,
                  httpHeaders: gymFeedMediaHeaders(photoUrl),
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  errorWidget: (_, __, ___) => const Icon(
                    Icons.image_not_supported_outlined,
                    color: Colors.white54,
                  ),
                ),
              ),
            Positioned(
              top: 8,
              left: 8,
              child: IconButton.filled(
                key: const Key('post-media-close'),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0x99000000),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

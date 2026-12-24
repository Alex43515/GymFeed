import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '/backend/media/video_file_size.dart';
import '/backend/media/video_still.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/components/post_media_frame/post_media_frame.dart'
    show mediaAspectRatio;
import '/components/stickers/sticker_screen.dart';
import '/custom_code/actions/index.dart' as actions;
import '/custom_code/widgets/media_request_headers.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/uploaded_file.dart';
import 'create_ui.dart';
import 'video_cover_screen.dart';
import 'media_edit_screen.dart';
import 'photos_filter_screen.dart';
import 'post_media_controller.dart';

/// The person's own photos and videos, separate so that tests can replace it.
class PostMediaSource {
  const PostMediaSource();

  /// Up to [most] photos, ready for editing.
  Future<List<Uint8List>> photos(int most) async {
    final picker = ImagePicker();
    // The phone's own choice of several needs a limit of at least two.
    final picked = most > 1
        ? await picker.pickMultiImage(limit: most)
        : [
            if (await picker.pickImage(source: ImageSource.gallery)
                case final one?)
              one,
          ];
    final photos = <Uint8List>[];
    for (final file in picked.take(most)) {
      final bytes = kIsWeb
          ? await file.readAsBytes()
          : (await actions.compressImage(file.path))?.bytes;
      if (bytes != null && bytes.isNotEmpty) photos.add(bytes);
    }
    if (photos.length < picked.length && photos.length < most) {
      throw PartlyAdded(photos);
    }
    return photos;
  }

  Future<FFUploadedFile?> video(BuildContext context) =>
      actions.pickAndPrepareVideo(context);

  /// A browser has no tool that takes pictures out of a video.
  bool get covers => !kIsWeb;

  Future<Uint8List?> cover(BuildContext context, Uint8List video) =>
      chooseVideoCover(context, video);

  Future<Uint8List?> edit(BuildContext context, Uint8List photo) =>
      editPhoto(context, photo);

  /// The same, asking for a photo to lay on it right away.
  Future<Uint8List?> addPhoto(BuildContext context, Uint8List photo) =>
      editPhoto(context, photo, addPicture: true);

  /// A picture of a video that has no cover yet.
  Future<Uint8List?> still(Uint8List video) => videoStill(video);

  Future<List<MediaSticker>?> stickers(
    BuildContext context, {
    required List<StickerPicture> pictures,
    required List<MediaSticker> stickers,
    required Future<StickerPicture?> Function(BuildContext context, int page)
    addPhoto,
  }) => placeStickers(
    context,
    pictures: pictures,
    stickers: stickers,
    addPhoto: addPhoto,
  );

  Future<(PhotoLook, List<Uint8List>)?> filter(
    BuildContext context,
    List<Uint8List> photos,
    PhotoLook start,
  ) => choosePhotosFilter(context, photos, start: start);
}

/// Some of the chosen photos could not be read.
class PartlyAdded implements Exception {
  const PartlyAdded(this.photos);
  final List<Uint8List> photos;
}

/// A still picture of a photo or video, to put something on it.
Future<StickerPicture> mediaPicture(
  PostMediaDraft draft,
  PostMediaSource source,
) async {
  final item = draft.item, video = draft.video;
  final photo = draft.photo ?? draft.cover;
  if (photo != null) {
    return StickerPicture(
      image: ResizeImage(MemoryImage(photo), width: 1080),
      isVideo: draft.isVideo,
      canAddPhoto: !draft.isVideo,
    );
  }
  if (video != null) {
    final still = await source.still(video);
    final size = shownVideoSize(video);
    return StickerPicture(
      image: still == null ? null : MemoryImage(still),
      ratio: mediaAspectRatio(size?.$1, size?.$2),
      isVideo: true,
    );
  }
  final url = item == null
      ? ''
      : functions.bunnyCDNImagePath(
          item.isVideo ? item.thumbnailUrl : item.photoUrl,
        );
  return StickerPicture(
    image: url.isEmpty
        ? null
        : CachedNetworkImageProvider(url, headers: gymFeedMediaHeaders(url)),
    ratio: item?.ratio,
    isVideo: draft.isVideo,
  );
}

/// Adds photos and videos to a post and shows them in the order in which they
/// will appear.
class PostMediaPicker extends StatefulWidget {
  const PostMediaPicker({
    super.key,
    required this.controller,
    this.source = const PostMediaSource(),
  });

  final PostMediaController controller;
  final PostMediaSource source;

  @override
  State<PostMediaPicker> createState() => _PostMediaPickerState();
}

class _PostMediaPickerState extends State<PostMediaPicker> {
  bool _busy = false;
  PhotoLook _look = plainLook;

  PostMediaController get _media => widget.controller;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      debugPrint('Post media was not added: $error');
      if (mounted) _say('This could not be added. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.uiText(text))));

  Future<void> _addPhotos() => _run(() async {
    List<Uint8List> photos;
    try {
      photos = await widget.source.photos(_media.room);
    } on PartlyAdded catch (error) {
      photos = error.photos;
      if (mounted) _say('Some photos could not be opened.');
    }
    if (photos.isEmpty || !mounted) return;
    // One photo opens for editing at once. Several are added first, and each
    // can be tapped.
    if (photos.length == 1) {
      final edited = await widget.source.edit(context, photos.single);
      if (edited == null) return;
      photos = [edited];
    }
    if (mounted) _media.addPhotos(photos);
  });

  Future<void> _addVideo() => _run(() async {
    final file = await widget.source.video(context);
    final bytes = file?.bytes;
    if (bytes == null || bytes.isEmpty || !mounted) return;
    _media.addVideo(bytes, file!.name ?? 'gymfeed-video.mp4');
  });

  Future<void> _filterAll() => _run(() async {
    final photos = _media.photos;
    final chosen = await widget.source.filter(context, [
      for (final draft in photos) _media.plainPhoto(draft),
    ], _media.sharesFilter ? _look : plainLook);
    if (chosen == null || !mounted) return;
    _look = chosen.$1;
    _media.filterPhotos(photos, chosen.$2);
  });

  Future<void> _stickers() => _run(() async {
    final drafts = _media.drafts;
    final pictures = await Future.wait(
      drafts.map((draft) => mediaPicture(draft, widget.source)),
    );
    if (!mounted) return;
    final stickers = await widget.source.stickers(
      context,
      pictures: pictures,
      stickers: _media.stickers,
      addPhoto: (context, page) async {
        final draft = drafts[page], photo = draft.photo;
        if (photo == null) return null;
        final edited = await widget.source.addPhoto(context, photo);
        if (edited == null || identical(edited, photo) || !mounted) return null;
        _media.changePhoto(draft, edited);
        return mediaPicture(draft, widget.source);
      },
    );
    if (stickers != null && mounted) _media.changeStickers(stickers);
  });

  Future<void> _tap(PostMediaDraft draft) async {
    if (draft.state == PostMediaState.failed) return _media.retry(draft);
    final video = draft.video;
    if (video != null && widget.source.covers) {
      return _run(() async {
        final cover = await widget.source.cover(context, video);
        if (cover != null && mounted) _media.changeCover(draft, cover);
      });
    }
    final photo = draft.photo;
    if (photo == null) return;
    await _run(() async {
      final edited = await widget.source.edit(context, photo);
      if (edited != null && mounted && !identical(edited, photo)) {
        _media.changePhoto(draft, edited);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _media,
    builder: (context, _) {
      final theme = FlutterFlowTheme.of(context);
      final full = _media.room < 1;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_media.isEmpty) ...[
            _strip(theme),
            const SizedBox(height: 8),
            Text(
              context.uiText(
                _media.drafts.length > 1
                    ? '{0} of {1}. Hold one to move it.'
                    : '{0} of {1}. Add more and people can swipe through them.',
                [_media.drafts.length, PostMediaController.most],
              ),
              key: const Key('post-media-count'),
              style: _small(theme),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                KeyedSubtree(
                  key: const Key('post-media-stickers'),
                  child: createChip(
                    context,
                    label: switch (_media.stickers.length) {
                      0 => context.uiText('Add a sticker'),
                      final count => context.uiText('Stickers ({0})', [count]),
                    },
                    selected: false,
                    onTap: _busy ? () {} : _stickers,
                  ),
                ),
                if (_media.photos.length > 1)
                  KeyedSubtree(
                    key: const Key('post-media-filter-all'),
                    child: createChip(
                      context,
                      label: context.uiText('Filter for all photos'),
                      selected: false,
                      onTap: _busy ? () {} : _filterAll,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              Expanded(
                child: _add(
                  theme,
                  key: const Key('post-media-add-photos'),
                  icon: Icons.image_outlined,
                  label: 'Photos',
                  onTap: full || _busy ? null : _addPhotos,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _add(
                  theme,
                  key: const Key('post-media-add-video'),
                  icon: Icons.videocam_outlined,
                  label: 'Video',
                  onTap: full || _busy ? null : _addVideo,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            context.uiText('From longer videos you choose up to 60 seconds.'),
            textAlign: TextAlign.center,
            style: _small(theme),
          ),
        ],
      );
    },
  );

  TextStyle _small(FlutterFlowTheme theme) => theme.bodySmall.override(
    fontFamily: 'Poppins',
    color: kCreateHint,
    fontSize: 12,
    letterSpacing: 0,
    fontWeight: FontWeight.normal,
  );

  Widget _add(
    FlutterFlowTheme theme, {
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) => Opacity(
    opacity: onTap == null ? 0.4 : 1,
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(kCreateFieldRadius),
      onTap: onTap,
      child: Container(
        height: 60,
        decoration: BoxDecoration(
          color: kCreateSurface,
          borderRadius: BorderRadius.circular(kCreateFieldRadius),
          border: Border.all(color: kCreateStroke),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: theme.primary, size: 20),
            const SizedBox(width: 8),
            Text(
              context.uiText(label),
              style: theme.bodyMedium.override(
                fontFamily: 'Poppins',
                color: theme.tertiary,
                fontSize: 14,
                letterSpacing: 0,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _strip(FlutterFlowTheme theme) => SizedBox(
    height: 116,
    child: ReorderableListView.builder(
      key: const Key('post-media-strip'),
      scrollDirection: Axis.horizontal,
      buildDefaultDragHandles: false,
      itemCount: _media.drafts.length,
      proxyDecorator: (child, _, __) =>
          Material(type: MaterialType.transparency, child: child),
      onReorderStart: (_) => HapticFeedback.selectionClick(),
      onReorderItem: _media.move,
      itemBuilder: (context, i) {
        final draft = _media.drafts[i];
        return ReorderableDelayedDragStartListener(
          key: ValueKey(draft.id),
          index: i,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: _tile(theme, draft, i),
          ),
        );
      },
    ),
  );

  Widget _tile(FlutterFlowTheme theme, PostMediaDraft draft, int index) =>
      Semantics(
        button: true,
        label: context.uiText(draft.isVideo ? 'Video' : 'Photo'),
        child: GestureDetector(
          key: Key('post-media-$index'),
          onTap: () => _tap(draft),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(kCreateFieldRadius),
            child: SizedBox(
              width: 92,
              height: 116,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _picture(draft),
                  if (draft.isVideo && draft.state == PostMediaState.ready)
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.play_circle_fill_rounded,
                            color: Colors.white,
                            size: 30,
                          ),
                          if (draft.video != null && widget.source.covers)
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xB3000000),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                context.uiText('Cover'),
                                style: _small(
                                  theme,
                                ).copyWith(color: Colors.white, fontSize: 10.5),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (draft.state != PostMediaState.ready)
                    ColoredBox(
                      color: Colors.black.withValues(alpha: 0.5),
                      child: Center(child: _state(theme, draft)),
                    ),
                  if (index == 0 && _media.drafts.length > 1)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        color: const Color(0xB3000000),
                        child: Text(
                          context.uiText('Shown first'),
                          textAlign: TextAlign.center,
                          style: _small(
                            theme,
                          ).copyWith(color: Colors.white, fontSize: 10.5),
                        ),
                      ),
                    ),
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: Semantics(
                      button: true,
                      label: context.uiText('Remove'),
                      child: GestureDetector(
                        key: Key('post-media-remove-$index'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _media.remove(draft),
                        child: const Padding(
                          padding: EdgeInsets.fromLTRB(10, 6, 6, 10),
                          child: CircleAvatar(
                            radius: 11,
                            backgroundColor: Color(0xB3000000),
                            child: Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 15,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _state(FlutterFlowTheme theme, PostMediaDraft draft) =>
      draft.state == PostMediaState.failed
      ? Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.refresh_rounded, color: theme.error, size: 26),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  context.uiText('Try again'),
                  style: _small(
                    theme,
                  ).copyWith(color: Colors.white, fontSize: 11),
                ),
              ),
            ),
          ],
        )
      : SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            // A photo is one short request without steps in between.
            value: draft.video == null || draft.progress == 0
                ? null
                : draft.progress,
            strokeWidth: 2.5,
            color: theme.primary,
            backgroundColor: Colors.white24,
          ),
        );

  Widget _picture(PostMediaDraft draft) {
    const empty = ColoredBox(color: kCreateSurfaceAlt);
    final photo = draft.photo ?? draft.cover;
    if (photo != null) {
      return Image.memory(
        photo,
        fit: BoxFit.cover,
        cacheWidth: 360,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => empty,
      );
    }
    final item = draft.item;
    final url = item == null
        ? ''
        : functions.bunnyCDNImagePath(
            item.isVideo ? item.thumbnailUrl : item.photoUrl,
          );
    if (url.isEmpty) return empty;
    return CachedNetworkImage(
      imageUrl: url,
      httpHeaders: gymFeedMediaHeaders(url),
      fit: BoxFit.cover,
      placeholder: (_, __) => empty,
      errorWidget: (_, __, ___) => empty,
    );
  }
}

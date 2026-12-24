import 'dart:async';

import 'package:flutter/material.dart';

import '/backend/media/post_outbox.dart';
import '/custom_code/widgets/create_ui.dart';
import '/custom_code/widgets/post_drafting.dart' show PostPicture;
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';

/// Shows on Home what is being shared right now, and takes up again what an
/// earlier visit to the app did not finish.
class PostOutboxBar extends StatefulWidget {
  const PostOutboxBar({super.key, required this.onPublished, this.outbox});

  final VoidCallback onPublished;
  final PostOutbox? outbox;

  @override
  State<PostOutboxBar> createState() => _PostOutboxBarState();
}

class _PostOutboxBarState extends State<PostOutboxBar>
    with WidgetsBindingObserver {
  late final PostOutbox _outbox = widget.outbox ?? PostOutbox.instance;
  late int _published = _outbox.published;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _outbox.addListener(_changed);
    unawaited(_outbox.resume());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _outbox.removeListener(_changed);
    super.dispose();
  }

  /// The connection may be back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _outbox.retryAll();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_published == _outbox.published) return;
    _published = _outbox.published;
    widget.onPublished();
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
          SnackBar(content: Text(context.uiText('Your post is shared.'))));
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final post in _outbox.posts)
            Padding(
              key: ValueKey(post.draft.id),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: createCard(context, child: _row(context, post)),
            ),
        ],
      );

  Widget _row(BuildContext context, OutgoingPost post) {
    final theme = FlutterFlowTheme.of(context);
    final first = post.media.drafts.firstOrNull;
    final item = first?.item;
    TextStyle style(double size, Color color, FontWeight weight) =>
        theme.bodyMedium.override(
          fontFamily: 'Poppins',
          color: color,
          fontSize: size,
          letterSpacing: 0,
          fontWeight: weight,
        );
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        PostPicture(
          bytes: first?.photo ?? first?.cover,
          url: item == null
              ? ''
              : (item.isVideo ? item.thumbnailUrl : item.photoUrl),
          isVideo: first?.isVideo ?? false,
          size: 44,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.uiText(post.failed
                    ? 'Your post was not shared.'
                    : 'Sharing your post…'),
                style: style(13.5, theme.tertiary, FontWeight.w500),
              ),
              if (!post.failed) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    // Photos have no steps in between.
                    value: post.progress > 0 && post.progress < 1
                        ? post.progress
                        : null,
                    minHeight: 4,
                    color: theme.primary,
                    backgroundColor: kCreateSurfaceAlt,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (post.failed) ...[
          TextButton(
            key: const Key('outbox-retry'),
            onPressed: () => _outbox.retry(post),
            child: Text(context.uiText('Try again'),
                style: style(13, theme.primary, FontWeight.w600)),
          ),
          IconButton(
            key: const Key('outbox-to-drafts'),
            tooltip: context.uiText('Move to drafts'),
            onPressed: () => _toDrafts(post),
            icon: const Icon(Icons.close_rounded, color: kCreateHint, size: 20),
          ),
        ],
      ]),
    );
  }

  Future<void> _toDrafts(OutgoingPost post) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final done = context.uiText('Saved in drafts.');
    final failed = context.uiText(
        'The draft was not saved. Check the free space on your phone.');
    try {
      await _outbox.keepAsDraft(post);
      messenger?.showSnackBar(SnackBar(content: Text(done)));
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }
}

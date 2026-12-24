import 'package:flutter/material.dart';

import '/backend/backend.dart';
import '/backend/supabase/repositories/tag_repository.dart';
import '/components/stickers/sticker_answers.dart';
import '/components/stickers/sticker_layer.dart';
import '/components/tags/mention_suggestions.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';

Future<void> showTaggedPeople(BuildContext context, PostsRecord post) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StickerSheet(
        title: 'People in this post',
        child: TaggedUsersWidget(
          postId: post.reference.id,
          authorId: post.postUser?.id ?? '',
        ),
      ),
    );

/// Everyone tagged on a post. Whoever is one of them can take their name off.
class TaggedUsersWidget extends StatefulWidget {
  const TaggedUsersWidget(
      {super.key, required this.postId, required this.authorId});

  final String postId;
  final String authorId;

  @override
  State<TaggedUsersWidget> createState() => _TaggedUsersWidgetState();
}

class _TaggedUsersWidgetState extends State<TaggedUsersWidget> {
  TagRepository get _repository => TagRepository.instance;
  bool _failed = false, _removing = false;

  @override
  void initState() {
    super.initState();
    if (_repository.of(widget.postId) == null) _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      await _repository.load(widget.postId);
    } catch (error) {
      debugPrint('Tagged people failed: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _removeMe() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final done = context.uiText('Your name is off this post.');
    final failed = context.uiText('This was not saved. Try again.');
    setState(() => _removing = true);
    var text = done;
    try {
      await _repository.removeMe(widget.postId);
    } catch (error) {
      debugPrint('The tag was not removed: $error');
      text = failed;
    }
    if (mounted) navigator.pop();
    messenger.showSnackBar(SnackBar(content: Text(context.uiText(text))));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _repository,
        builder: (context, _) {
          final tags = _repository.of(widget.postId);
          final me = _repository.server.user;
          if (tags == null || tags.isEmpty) {
            return SizedBox(
              height: 120,
              child: Center(
                child: tags != null
                    ? Text(context.uiText('No one tagged yet'),
                        style: stickerText(context, 14, muted: true))
                    : _failed
                        ? TextButton(
                            onPressed: _load,
                            child: Text(
                              context.uiText(
                                  'This could not be loaded. Try again.'),
                              style: stickerText(context, 14, muted: true),
                            ),
                          )
                        : CircularProgressIndicator(
                            color: FlutterFlowTheme.of(context).primary),
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final tag in tags)
                PersonRow(
                  person: tag.person,
                  onTap: () {
                    final navigator = Navigator.of(context);
                    final under = navigator.context;
                    navigator.pop();
                    openStickerProfile(under, tag.person.username);
                  },
                ),
              if (me != widget.authorId && tags.any((t) => t.person.id == me))
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextButton(
                    key: const Key('remove-my-tag'),
                    onPressed: _removing ? null : _removeMe,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFFF5A62),
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(context.uiText('Remove me from this post')),
                  ),
                ),
            ],
          );
        },
      );
}

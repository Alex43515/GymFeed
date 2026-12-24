import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '/backend/backend.dart';
import '/backend/supabase/supabase_records.dart' show supaUserRef;
import '/backend/supabase/repositories/tag_repository.dart';
import '/components/stickers/sticker_layer.dart' show mediaRect, stickerText;
import '/components/stickers/sticker_screen.dart' show StickerPicture;
import '/components/tags/choose_person.dart';
import '/components/tags/mention_suggestions.dart';
import '/components/tags/photo_tags.dart';
import '/custom_code/widgets/create_ui.dart';
import '/custom_code/widgets/post_media_controller.dart';
import '/custom_code/widgets/post_media_picker.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';

/// Tagging on the photos of [media].
Future<void> openTagPeople(BuildContext context, PostMediaController media) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => TagUsersWidget(media: media)),
    );

/// Who is on a post. A tap on a photo puts a name there.
class TagUsersWidget extends StatefulWidget {
  const TagUsersWidget({
    super.key,
    this.media,
    this.reference = supaUserRef,
  });

  /// Replaced in tests, which have no Firebase.
  final DocumentReference? Function(String id) reference;

  static String routeName = 'TagUsers';
  static String routePath = 'tagUsers';

  final PostMediaController? media;

  @override
  State<TagUsersWidget> createState() => _TagUsersWidgetState();
}

class _TagUsersWidgetState extends State<TagUsersWidget> {
  final _people = <String, Person>{};
  late final _drafts = widget.media?.drafts ?? const <PostMediaDraft>[];
  late final Future<List<StickerPicture>> _pictures = Future.wait([
    for (final draft in _drafts) mediaPicture(draft, const PostMediaSource()),
  ]);
  int _page = 0;

  PostMediaController? get _media => widget.media;

  @override
  void initState() {
    super.initState();
    for (final reference in FFAppState().taggedUsers) {
      _loadPerson(reference);
    }
  }

  Future<void> _loadPerson(DocumentReference reference) async {
    try {
      final user = await UsersRecord.getDocumentOnce(reference);
      if (!mounted) return;
      setState(() => _people[reference.id] = Person(
            id: reference.id,
            username: user.username,
            name: user.displayName,
            photo: user.photoUrl,
          ));
    } catch (error) {
      debugPrint('A tagged person could not be loaded: $error');
    }
  }

  /// Asks who it is and puts the name at [spot], given as parts of the photo.
  Future<void> _add([(PostMediaDraft, Offset)? spot]) async {
    final person = await choosePerson(context);
    if (person == null || !mounted) return;
    final reference = widget.reference(person.id);
    if (reference == null) return;
    final state = FFAppState();
    final there = state.taggedUsers.any((one) => one.id == person.id);
    if (!there && state.taggedUsers.length >= 20) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(context.uiText('You can tag up to 20 people.'))));
      return;
    }
    setState(() => _people[person.id] = person);
    if (!there) state.update(() => state.addToTaggedUsers(reference));
    if (spot != null) {
      _media?.placeTag(person.id, spot.$1, spot.$2.dx, spot.$2.dy);
    }
  }

  void _remove(String id) {
    FFAppState().update(
        () => FFAppState().taggedUsers.removeWhere((one) => one.id == id));
    _media?.removeTag(id);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<FFAppState>();
    final theme = FlutterFlowTheme.of(context);
    final tagged = FFAppState().taggedUsers.toList();
    final photos = _drafts.any((draft) => !draft.isVideo);
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0A),
        foregroundColor: theme.tertiary,
        centerTitle: true,
        title: Text(context.uiText('Tag people'),
            style: stickerText(context, 17, weight: FontWeight.w600)),
        actions: [
          TextButton(
            key: const Key('tag-users-done'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.uiText('Done'),
                style: stickerText(context, 14.5, weight: FontWeight.w600)
                    .copyWith(color: theme.primary)),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
          children: [
            if (_drafts.isNotEmpty) ...[
              _photos(tagged.map((one) => one.id).toSet()),
              const SizedBox(height: 12),
            ],
            Text(
              context.uiText(photos
                  ? 'Tap the photo where the person is. They will be notified.'
                  : 'Tagged people are linked to the post and receive a notification.'),
              textAlign: TextAlign.center,
              style: stickerText(context, 13, muted: true),
            ),
            const SizedBox(height: 16),
            for (final reference in tagged)
              if (_people[reference.id] case final person?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: kCreateSurface,
                    borderRadius: BorderRadius.circular(kCreateRadius),
                    child: PersonRow(
                      person: person,
                      trailing: IconButton(
                        key: ValueKey('untag-${person.id}'),
                        tooltip: context.uiText('Remove tag'),
                        onPressed: () => _remove(person.id),
                        icon: const Icon(Icons.close_rounded,
                            color: kCreateHint, size: 20),
                      ),
                    ),
                  ),
                ),
            TextButton.icon(
              key: const Key('add-tagged-people'),
              onPressed: _add,
              style: TextButton.styleFrom(
                foregroundColor: theme.tertiary,
                backgroundColor: kCreateSurfaceAlt,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(kCreateRadius)),
              ),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
              label: Text(context.uiText(
                  photos ? 'Add without a place' : 'Add people')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photos(Set<String> tagged) {
    final media = _media!;
    return FutureBuilder<List<StickerPicture>>(
      future: _pictures,
      builder: (context, snapshot) {
        final pictures = snapshot.data;
        return Column(
          children: [
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.5,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: ColoredBox(
                  color: const Color(0xFF141414),
                  child: pictures == null
                      ? const Center(child: CircularProgressIndicator())
                      : ListenableBuilder(
                          listenable: media,
                          builder: (context, _) => PageView.builder(
                            itemCount: _drafts.length,
                            onPageChanged: (page) =>
                                setState(() => _page = page),
                            itemBuilder: (context, i) => _TagPhoto(
                              picture: pictures[i],
                              tags: [
                                for (final MapEntry(:key, :value)
                                    in media.tagsOn(_drafts[i]).entries)
                                  if (tagged.contains(key))
                                    if (_people[key] case final person?)
                                      (person, value),
                              ],
                              onTap: _drafts[i].isVideo
                                  ? null
                                  : (spot) => _add((_drafts[i], spot)),
                              onRemove: _remove,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            if (_drafts.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  context.uiText('{0} of {1}', [_page + 1, _drafts.length]),
                  style: stickerText(context, 12.5, muted: true),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TagPhoto extends StatelessWidget {
  const _TagPhoto({
    required this.picture,
    required this.tags,
    required this.onTap,
    required this.onRemove,
  });

  final StickerPicture picture;
  final List<(Person, TagSpot)> tags;
  final ValueChanged<Offset>? onTap;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final image = picture.image;
    if (image == null) {
      return const Center(
          child: Icon(Icons.videocam_rounded, color: kCreateHint, size: 40));
    }
    return ImageRatio(
      image: image,
      start: picture.ratio,
      builder: (context, ratio) => LayoutBuilder(
        builder: (context, box) => Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              key: const Key('tag-photo'),
              behavior: HitTestBehavior.opaque,
              onTapUp: onTap == null || ratio == null
                  ? null
                  : (tap) {
                      final media =
                          mediaRect(box.biggest, ratio, BoxFit.contain);
                      if (!media.contains(tap.localPosition)) return;
                      final at = tap.localPosition - media.topLeft;
                      onTap!(Offset(
                          at.dx / media.width, at.dy / media.height));
                    },
              child: Image(image: image, fit: BoxFit.contain),
            ),
            for (final (person, spot) in tags)
              TagLabel(
                key: ValueKey('tag-${person.id}'),
                name: person.username,
                spot: spot,
                ratio: ratio,
                onRemove: () => onRemove(person.id),
              ),
          ],
        ),
      ),
    );
  }
}

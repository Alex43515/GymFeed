import 'dart:async';
import '/backend/supabase/repositories/tag_repository.dart';
import '/components/tags/mention_suggestions.dart';
import '/pages/posts/tag_users/tag_users_widget.dart' show openTagPeople;
import '/custom_code/widgets/post_media_controller.dart';
import '/custom_code/widgets/post_media_picker.dart';
import '/backend/supabase/repositories/post_media_repository.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/flutter_flow/app_localization.dart';
import 'package:flutter/material.dart';

import '/backend/backend.dart';
import '/backend/supabase/repositories/post_repository.dart';
import '/backend/supabase/supabase_records.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/pages/posts/tag_users/tag_users_widget.dart';
import '/workout/schedule_training/workout_location_picker.dart';

class EditPostWidget extends StatefulWidget {
  const EditPostWidget({super.key, this.post});

  final PostsRecord? post;

  static const String routeName = 'EditPost';
  static const String routePath = 'editPost';

  @override
  State<EditPostWidget> createState() => _EditPostWidgetState();
}

class _EditPostWidgetState extends State<EditPostWidget> {
  static const _green = Color(0xFF0EEA78);
  static const _surface = Color(0xFF151515);
  static const _border = Color(0xFF2A2A2A);

  late final TextEditingController _caption;
  late final TextEditingController _location;
  late final TextEditingController _foodTitle;
  late final TextEditingController _foodDescription;
  late final TextEditingController _recipe;
  late final TextEditingController _nutritionFacts;
  late final TextEditingController _cookingTime;
  late final TextEditingController _mealType;
  late final TextEditingController _calories;
  late final TextEditingController _protein;
  late final TextEditingController _fats;
  late final TextEditingController _carbs;
  late final TextEditingController _ctaText;
  late final TextEditingController _ctaLink;
  final _media = PostMediaController();

  /// What the post has first now, stored on the post itself.
  PostMediaItem? _first;

  /// Null while it loads. Without the others nothing may be changed, or they
  /// would be lost.
  bool? _mediaKnown;
  late bool _ctaEnabled;
  late final Future<void> _tagsLoaded;
  bool _saving = false;

  Future<void>? _mediaLoaded;
  List<Map<String, dynamic>> _tagRows = const [];

  PostsRecord? get _post => widget.post;
  bool get _isFood => _post?.foodPost ?? false;

  @override
  void initState() {
    super.initState();
    final post = _post;
    _caption = TextEditingController(text: post?.postCaption ?? '');
    _location = TextEditingController(text: post?.location ?? '');
    _foodTitle = TextEditingController(text: post?.postTitleFood ?? '');
    _foodDescription =
        TextEditingController(text: post?.postDescriptionFood ?? '');
    _recipe = TextEditingController(text: post?.recepie ?? '');
    _nutritionFacts = TextEditingController(text: post?.nutritionFacts ?? '');
    _cookingTime = TextEditingController(text: post?.cookingTime ?? '');
    _mealType = TextEditingController(text: post?.mealType ?? '');
    _calories = TextEditingController(
      text: post != null && post.hasCalories() ? '${post.calories}' : '',
    );
    _protein = TextEditingController(
      text: post != null && post.hasProtein() ? '${post.protein}' : '',
    );
    _fats = TextEditingController(text: post?.fats ?? '');
    _carbs = TextEditingController(text: post?.carbs ?? '');
    _ctaText = TextEditingController(text: post?.callToActionText ?? '');
    _ctaLink = TextEditingController(text: post?.callToActionLink ?? '');
    _ctaEnabled = post?.callToActionEnabled ?? false;
    if (post != null) _mediaLoaded = _loadMedia(post);
    FFAppState().taggedUsers = post?.taggedUsers.toList() ?? [];
    _tagsLoaded = _loadTags();
  }

  Future<void> _loadMedia(PostsRecord post) async {
    final video =
        post.postVideo.isNotEmpty ? post.postVideo : post.postVideoFood;
    final photo =
        post.postPhoto.isNotEmpty ? post.postPhoto : post.postPhotoFood;
    if (video.isNotEmpty || photo.isNotEmpty) {
      _first = PostMediaItem(
        photoUrl: video.isEmpty ? photo : '',
        videoUrl: video,
        thumbnailUrl: post.videoThumbnail,
      );
    }
    try {
      final (others, stickers) = await (
        PostMediaRepository.instance.load(post.reference.id),
        StickerRepository.instance.loadPost(post.reference.id),
      ).wait;
      if (!mounted) return;
      _media.start([if (_first != null) _first!, ...others],
          stickers: stickers);
      setState(() => _mediaKnown = true);
    } catch (error) {
      debugPrint('Post media could not be loaded: $error');
      if (mounted) setState(() => _mediaKnown = false);
    }
  }

  Future<void> _loadTags() async {
    final postId = _post?.reference.id;
    if (postId == null || postId.isEmpty) return;
    final tags = await TagRepository.instance.load(postId);
    _tagRows = [for (final tag in tags) tagRow(tag.person.id, tag.spot)];
    FFAppState().taggedUsers = [
      for (final tag in tags)
        if (supaUserRef(tag.person.id) case final DocumentReference person?)
          person,
    ];
    await _mediaLoaded;
    if (!mounted) return;
    if (_mediaKnown == true) _media.restoreTags(_tagRows);
    setState(() {});
  }

  /// Who is tagged now. Without the photos the places stay as they were.
  List<Map<String, dynamic>> _tags() {
    final people = FFAppState().taggedUsers.map((person) => person.id);
    if (_mediaKnown == true) return _media.tagRows(people);
    final before = {for (final row in _tagRows) row['user_id']: row};
    return [for (final id in people) before[id] ?? tagRow(id, null)];
  }

  @override
  void dispose() {
    _media.dispose();
    for (final controller in <TextEditingController>[
      _caption,
      _location,
      _foodTitle,
      _foodDescription,
      _recipe,
      _nutritionFacts,
      _cookingTime,
      _mealType,
      _calories,
      _protein,
      _fats,
      _carbs,
      _ctaText,
      _ctaLink,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  int _number(TextEditingController controller) =>
      int.tryParse(controller.text.trim()) ?? 0;

  Future<void> _save() async {
    final post = _post;
    if (_saving || post == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      await _tagsLoaded;
      List<PostMediaItem>? items;
      if (_media.changed) {
        items = _media.isEmpty ? const [] : await _media.finish();
        if (!mounted) return;
        if (items == null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(context.uiText(
                  'Not everything was uploaded. Tap it to try again.'))));
          return setState(() => _saving = false);
        }
      }
      final first = items?.firstOrNull;
      await PostRepository().updatePost(
        post.reference.id,
        caption: _caption.text.trim(),
        location: _location.text.trim(),
        foodTitle: _isFood ? _foodTitle.text.trim() : null,
        foodDescription: _isFood ? _foodDescription.text.trim() : null,
        recipe: _isFood ? _recipe.text.trim() : null,
        nutritionFacts: _isFood ? _nutritionFacts.text.trim() : null,
        cookingTime: _isFood ? _cookingTime.text.trim() : null,
        mealType: _isFood ? _mealType.text.trim() : null,
        calories: _isFood ? _number(_calories) : null,
        protein: _isFood ? _number(_protein) : null,
        fats: _isFood ? _fats.text.trim() : null,
        carbs: _isFood ? _carbs.text.trim() : null,
        replaceMedia: items != null && !identical(first, _first),
        otherMedia: items?.skip(1).toList(),
        stickers: _media.stickersChanged ? _media.stickers : null,
        photoUrl: first == null || first.isVideo ? null : first.photoUrl,
        videoUrl: first != null && first.isVideo ? first.videoUrl : null,
        videoThumbnail: (first?.thumbnailUrl ?? '').isEmpty
            ? null
            : first!.thumbnailUrl,
        videoAssetId: first?.videoAssetId,
        callToActionEnabled: _ctaEnabled,
        callToActionText: _ctaText.text.trim(),
        callToActionLink: _ctaLink.text.trim(),
        tags: _tags(),
      );
      FFAppState().taggedUsers = [];
      if (mounted) context.pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text(context.uiText('Could not save this post. Try again.'))),
      );
      setState(() => _saving = false);
    }
  }

  Future<void> _pickLocation() async {
    final place = await showGymFeedLocationPicker(
      context,
      title: context.uiText('Post location'),
      subtitle: context.uiText('Search for a place, city, restaurant, gym, or address.'),
    );
    if (place != null && mounted)
      setState(() => _location.text = place.address);
  }

  Future<void> _delete() async {
    final post = _post;
    if (post == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _surface,
        title: Text(context.uiText('Delete post?'),
            style: TextStyle(color: Colors.white)),
        content: Text(context.uiText('This removes the post from GymFeed.'),
            style: TextStyle(color: Color(0xFFAAAAAA))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.uiText('Cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.uiText('Delete'),
                style: TextStyle(color: Color(0xFFFF5C68))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await PostRepository().deletePost(post.reference.id);
    if (mounted) context.pop('deleted');
  }

  @override
  Widget build(BuildContext context) {
    final post = _post;
    if (post == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(context.uiText('Post not found'),
              style: TextStyle(color: Colors.white)),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leadingWidth: 88,
        leading: TextButton(
          onPressed: _saving ? null : () => context.pop(false),
          child: Text(context.uiText('Cancel'),
              style: TextStyle(color: Colors.white)),
        ),
        title: Text(
          _isFood
              ? context.uiText('Edit food post')
              : context.uiText('Edit post'),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            key: const Key('save-post-edit'),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _green,
                    ),
                  )
                : Text(
                    context.uiText('Save'),
                    style: TextStyle(
                      color: _green,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          children: [
            switch (_mediaKnown) {
              null => const SizedBox(
                  height: 116,
                  child: Center(
                      child: CircularProgressIndicator(color: _green))),
              true => PostMediaPicker(controller: _media),
              false => Text(
                  context.uiText(
                      'Photos and videos cannot be changed right now.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF9A9A9A))),
            },
            const SizedBox(height: 18),
            _field(context.uiText('Caption'), _caption, maxLines: 4),
            MentionSuggestions(controller: _caption),
            InkWell(
              key: const Key('edit-post-location-picker'),
              onTap: _pickLocation,
              child: IgnorePointer(
                child: _field('Location', _location,
                    icon: Icons.location_on_outlined),
              ),
            ),
            _actionRow(),
            Material(type: MaterialType.transparency, child: ListTile(
              key: const Key('edit-post-tags'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading:
                  const Icon(Icons.person_add_alt_1_rounded, color: _green),
              title: Text(context.uiText('Tag people'),
                  style: TextStyle(color: Colors.white)),
              subtitle: Text(
                  context.uiText(
                      '{0} selected', [FFAppState().taggedUsers.length]),
                  style: const TextStyle(color: Color(0xFF888888))),
              trailing: const Icon(Icons.chevron_right_rounded,
                  color: Color(0xFF888888)),
              onTap: () async {
                await openTagPeople(context, _media);
                if (mounted) setState(() {});
              },
            )),
            if (_isFood) ...[
              Padding(
                padding: EdgeInsets.only(top: 10, bottom: 14),
                child: Row(
                  children: [
                    Icon(Icons.restaurant_rounded, color: _green),
                    SizedBox(width: 9),
                    Text(
                      context.uiText('Meal details'),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              _field(context.uiText('Meal name'), _foodTitle),
              _field(context.uiText('Description'), _foodDescription, maxLines: 3),
              _field(context.uiText('Recipe and preparation'), _recipe, maxLines: 7),
              _field(context.uiText('Nutrition facts'), _nutritionFacts, maxLines: 4),
              Row(
                children: [
                  Expanded(child: _field(context.uiText('Meal type'), _mealType)),
                  const SizedBox(width: 12),
                  Expanded(child: _field(context.uiText('Cooking time'), _cookingTime)),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: _field(
                      'Calories',
                      _calories,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _field(
                      context.uiText('Protein (g)'),
                      _protein,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _field('Fat', _fats)),
                  const SizedBox(width: 12),
                  Expanded(child: _field('Carbs', _carbs)),
                ],
              ),
            ],
            const SizedBox(height: 20),
            OutlinedButton.icon(
              key: const Key('delete-post-from-editor'),
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline_rounded),
              label: Text(context.uiText('Delete post')),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFF5C68),
                minimumSize: const Size.fromHeight(52),
                side: const BorderSide(color: Color(0xFF5A242A)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionRow() {
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          Material(type: MaterialType.transparency, child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _ctaEnabled,
            activeColor: _green,
            title: Text(context.uiText('Call to action'),
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
            subtitle: Text(context.uiText('Show a link button below this post'),
                style: TextStyle(color: Color(0xFF888888), fontSize: 12)),
            onChanged: (value) => setState(() => _ctaEnabled = value),
          )),
          if (_ctaEnabled) ...[
            _field(context.uiText('Button text'), _ctaText),
            _field(context.uiText('Link URL'), _ctaLink, keyboardType: TextInputType.url),
          ],
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    int maxLines = 1,
    IconData? icon,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: TextField(
        key: Key('edit-${label.toLowerCase().replaceAll(' ', '-')}'),
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        textCapitalization: TextCapitalization.sentences,
        style: const TextStyle(color: Colors.white, fontSize: 15),
        cursorColor: _green,
        decoration: InputDecoration(
          labelText: context.uiText(label),
          labelStyle: const TextStyle(color: Color(0xFF9A9A9A)),
          prefixIcon: icon == null ? null : Icon(icon, color: _green),
          filled: true,
          fillColor: _surface,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: const BorderSide(color: _border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: const BorderSide(color: _green),
          ),
        ),
      ),
    );
  }
}


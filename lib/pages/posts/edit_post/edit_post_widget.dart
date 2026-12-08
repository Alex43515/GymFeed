import '/flutter_flow/app_localization.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '/backend/backend.dart';
import '/backend/supabase/repositories/post_repository.dart';
import '/backend/supabase/supabase.dart';
import '/backend/supabase/supabase_records.dart';
import '/custom_code/widgets/feed_video_player.dart';
import '/custom_code/widgets/upload_progress_screen.dart';
import '/custom_code/actions/index.dart' as actions;
import '/flutter_flow/custom_functions.dart' as functions;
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
  late String _photoUrl;
  late String _videoUrl;
  late String _thumbnailUrl;
  String? _videoAssetId;
  bool _mediaChanged = false;
  bool _mediaUploading = false;
  late bool _ctaEnabled;
  late final Future<void> _tagsLoaded;
  bool _saving = false;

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
    _photoUrl = post == null
        ? ''
        : (post.postPhoto.isNotEmpty ? post.postPhoto : post.postPhotoFood);
    _videoUrl = post == null
        ? ''
        : (post.postVideo.isNotEmpty ? post.postVideo : post.postVideoFood);
    _thumbnailUrl = post?.videoThumbnail ?? '';
    FFAppState().taggedUsers = post?.taggedUsers.toList() ?? [];
    _tagsLoaded = _loadTags();
  }

  Future<void> _loadTags() async {
    final postId = _post?.reference.id;
    if (postId == null || postId.isEmpty) return;
    final rows = await supabase
        .from('post_tags')
        .select('user_id')
        .eq('post_id', postId);
    final references = (rows as List)
        .whereType<Map>()
        .map((row) => (row['user_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .map(supaUserRef)
        .whereType<DocumentReference>()
        .toList(growable: false);
    FFAppState().taggedUsers = references;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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
        replaceMedia: _mediaChanged,
        photoUrl: _photoUrl.trim().isEmpty ? null : _photoUrl.trim(),
        videoUrl: _videoUrl.trim().isEmpty ? null : _videoUrl.trim(),
        videoThumbnail:
            _thumbnailUrl.trim().isEmpty ? null : _thumbnailUrl.trim(),
        videoAssetId: _videoAssetId,
        callToActionEnabled: _ctaEnabled,
        callToActionText: _ctaText.text.trim(),
        callToActionLink: _ctaLink.text.trim(),
        taggedUserIds: FFAppState()
            .taggedUsers
            .map((reference) => reference.id)
            .toList(growable: false),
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

  Future<void> _replacePhoto() async {
    if (_mediaUploading) return;
    setState(() => _mediaUploading = true);
    try {
      final path = await actions.pickImage();
      if (path == null || path.isEmpty) return;
      final compressed = await actions.compressImage(path);
      if (compressed?.bytes == null || compressed!.bytes!.isEmpty) return;
      if (!mounted) return;
      final result = await showUploadProgress(
        context,
        imageBytes: compressed.bytes!,
        imageFileName: compressed.name ?? 'post-photo.jpg',
      );
      if (!mounted || result?.imageUrl == null) return;
      setState(() {
        _photoUrl = result!.imageUrl!;
        _videoUrl = '';
        _thumbnailUrl = '';
        _videoAssetId = null;
        _mediaChanged = true;
      });
    } finally {
      if (mounted) setState(() => _mediaUploading = false);
    }
  }

  Future<void> _replaceVideo() async {
    if (_mediaUploading) return;
    setState(() => _mediaUploading = true);
    try {
      final file = await actions.pickAndPrepareVideo();
      if (file?.bytes == null || file!.bytes!.isEmpty || !mounted) return;
      final result = await showUploadProgress(
        context,
        videoBytes: file.bytes!,
        videoTitle: 'GymFeed post video',
        videoFileName: file.name ?? 'gymfeed-video.mp4',
      );
      if (!mounted || result?.videoPlaylistUrl == null) return;
      setState(() {
        _photoUrl = '';
        _videoUrl = result!.videoPlaylistUrl!;
        _thumbnailUrl = result.videoThumbnailUrl ?? '';
        _videoAssetId = result.videoAssetId;
        _mediaChanged = true;
      });
    } finally {
      if (mounted) setState(() => _mediaUploading = false);
    }
  }

  Future<void> _pickLocation() async {
    final place = await showGymFeedLocationPicker(
      context,
      title: 'Post location',
      subtitle: 'Search for a place, city, restaurant, gym, or address.',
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
    final photo = functions.bunnyCDNImagePath(_photoUrl);
    final video = functions.bunnyCDNVideoPath(_videoUrl);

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
            _mediaPreview(photo: photo, video: video, post: post),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                    child: _mediaButton(
                        Icons.image_outlined, 'Replace image', _replacePhoto)),
                const SizedBox(width: 10),
                Expanded(
                    child: _mediaButton(Icons.videocam_outlined,
                        'Replace video', _replaceVideo)),
              ],
            ),
            if (_photoUrl.isNotEmpty || _videoUrl.isNotEmpty)
              TextButton.icon(
                key: const Key('remove-post-media'),
                onPressed: _mediaUploading
                    ? null
                    : () => setState(() {
                          _photoUrl = '';
                          _videoUrl = '';
                          _thumbnailUrl = '';
                          _videoAssetId = null;
                          _mediaChanged = true;
                        }),
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(context.uiText('Remove media')),
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFFF6B6B)),
              ),
            const SizedBox(height: 18),
            _field('Caption', _caption, maxLines: 4),
            InkWell(
              key: const Key('edit-post-location-picker'),
              onTap: _pickLocation,
              child: IgnorePointer(
                child: _field('Location', _location,
                    icon: Icons.location_on_outlined),
              ),
            ),
            _actionRow(),
            ListTile(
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
                await context.pushNamed(TagUsersWidget.routeName);
                if (mounted) setState(() {});
              },
            ),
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
              _field('Meal name', _foodTitle),
              _field('Description', _foodDescription, maxLines: 3),
              _field('Recipe and preparation', _recipe, maxLines: 7),
              _field('Nutrition facts', _nutritionFacts, maxLines: 4),
              Row(
                children: [
                  Expanded(child: _field('Meal type', _mealType)),
                  const SizedBox(width: 12),
                  Expanded(child: _field('Cooking time', _cookingTime)),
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
                      'Protein (g)',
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

  Widget _mediaButton(
      IconData icon, String label, Future<void> Function() action) {
    return OutlinedButton.icon(
      onPressed: _mediaUploading ? null : action,
      icon: _mediaUploading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: _green))
          : Icon(icon),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: _green,
        minimumSize: const Size.fromHeight(48),
        side: const BorderSide(color: _border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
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
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _ctaEnabled,
            activeColor: _green,
            title: Text(context.uiText('Call to action'),
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
            subtitle: Text(context.uiText('Show a link button below this post'),
                style: TextStyle(color: Color(0xFF888888), fontSize: 12)),
            onChanged: (value) => setState(() => _ctaEnabled = value),
          ),
          if (_ctaEnabled) ...[
            _field('Button text', _ctaText),
            _field('Link URL', _ctaLink, keyboardType: TextInputType.url),
          ],
        ],
      ),
    );
  }

  Widget _mediaPreview({
    required String photo,
    required String video,
    required PostsRecord post,
  }) {
    return AspectRatio(
      aspectRatio: 1.25,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ColoredBox(
          color: _surface,
          child: video.isNotEmpty
              ? FeedVideoPlayer(
                  videoUrl: video,
                  thumbnailUrl: _thumbnailUrl.isNotEmpty
                      ? functions.bunnyCDNImagePath(_thumbnailUrl)
                      : (photo.isEmpty ? null : photo),
                  borderRadius: 20,
                )
              : photo.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: photo,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const ColoredBox(color: _surface),
                      errorWidget: (_, __, ___) => const _MissingMediaPreview(),
                    )
                  : const _MissingMediaPreview(),
        ),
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
          labelText: label,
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

class _MissingMediaPreview extends StatelessWidget {
  const _MissingMediaPreview();

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.image_not_supported_outlined,
              color: Color(0xFF777777),
              size: 38,
            ),
            SizedBox(height: 8),
            Text(
              context.uiText('Media unavailable'),
              style: TextStyle(color: Color(0xFF999999)),
            ),
          ],
        ),
      );
}

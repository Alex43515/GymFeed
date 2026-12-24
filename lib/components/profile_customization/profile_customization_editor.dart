import '/flutter_flow/app_localization.dart';
import 'dart:typed_data';
import 'package:cached_network_image/cached_network_image.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/flutter_flow/flutter_flow_theme.dart';
import 'profile_header_backdrop.dart';
import 'profile_palette_picker.dart';
import 'profile_training_stats.dart';
import '/components/founding_badge/founding_badge.dart';
import '/workout/routines/workout_routine_store.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '/backend/supabase/repositories/post_repository.dart';
import '/backend/supabase/repositories/profile_customization_repository.dart';

class ProfileCustomizationEditor extends StatefulWidget {
  const ProfileCustomizationEditor(
      {super.key,
      this.repository,
      this.postsLoader,
      this.displayName = '',
      this.username = '',
      this.avatarUrl = ''});
  final String displayName, username, avatarUrl;
  final ProfileCustomizationRepository? repository;
  final Future<List<Map<String, dynamic>>> Function(DateTime? before)?
      postsLoader;
  @override
  State<ProfileCustomizationEditor> createState() =>
      _ProfileCustomizationEditorState();
}

class _ProfileCustomizationEditorState
    extends State<ProfileCustomizationEditor> {
  late final ProfileCustomizationRepository _repo;
  String? _editingUserId;
  final _tagline = TextEditingController();
  ProfileCustomization _style = const ProfileCustomization();
  final _pins = <String>[];
  final _stats = <String>[];
  String _badgeStyle = 'gold', _badgeColor = '', _badgeAnimation = '';
  int _section = 0;
  DateTime? _before;
  bool _loadingPosts = false;
  String? _postsError;
  Color get _green => FlutterFlowTheme.of(context).primary;
  Map<String, dynamic> _trainingStats = {};
  final _posts = <Map<String, dynamic>>[];
  Uint8List? _image;
  bool _loading = true, _saving = false, _allowed = false, _morePosts = true;
  String? _error;
  String get _uid => _repo.currentUserId ?? '';
  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ProfileCustomizationRepository();
    _load();
  }

  @override
  void dispose() {
    _tagline.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final uid = _uid;
      _editingUserId ??= uid;
      final allowed = await _repo.canCustomize();
      final style = await _repo.load(uid);
      final history = await WorkoutRoutineStore.loadHistory();
      final unit = await WorkoutRoutineStore.loadWeightUnit();
      if (!mounted || uid != _uid) return;
      setState(() {
        _allowed = allowed;
        _style = style;
        _badgeStyle = style.badgeStyle;
        _badgeColor = style.badgeColor;
        _badgeAnimation = style.badgeAnimation;
        _stats
          ..clear()
          ..addAll(style.statsShown);
        _trainingStats = buildProfileTrainingStats(history, unit);
        _pins
          ..clear()
          ..addAll(style.pinnedPostIds);
        _tagline.text = style.tagline;
        _loading = false;
      });
      if (allowed) await _loadPosts(includePins: true);
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = 'Could not load customization. Please retry.';
        });
    }
  }

  Future<void> _loadPosts({bool includePins = false}) async {
    if (_loadingPosts) return;
    final uid = _uid;
    setState(() {
      _loadingPosts = true;
      _postsError = null;
    });
    try {
      final repository = PostRepository();
      final page = widget.postsLoader?.call(_before) ??
          repository.byUser(uid, limit: 25, before: _before);
      final results = await Future.wait([
        page,
        if (includePins && _pins.isNotEmpty && widget.postsLoader == null)
          repository.postsByAuthorAndIds(uid, List.of(_pins)),
      ]);
      if (!mounted || uid != _uid) return;
      final rows = results.first;
      setState(() {
        if (rows.isNotEmpty) {
          _before = DateTime.tryParse(rows.last['created_at'].toString());
        }
        final seen = _posts.map((row) => row['id']).toSet();
        _posts.addAll(
            results.expand((rows) => rows).where((row) => seen.add(row['id'])));
        if (results.length > 1) {
          final available = results.last.map((row) => row['id']).toSet();
          _pins.removeWhere((id) => !available.contains(id));
        }
        _morePosts = rows.length == 25 && _before != null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _postsError = 'Could not load your posts.');
      }
    } finally {
      if (mounted) setState(() => _loadingPosts = false);
    }
  }

  ProfileCustomization get _draft => ProfileCustomization(
      background: _style.background,
      accent: _style.accent,
      coverPath: _style.coverPath,
      gradient: _style.gradient,
      tagline: _tagline.text,
      pinnedPostIds: List.of(_pins),
      badgeStyle: _badgeStyle,
      badgeColor: _badgeColor,
      badgeAnimation: _badgeAnimation,
      statsShown: List.of(_stats),
      statsSnapshot: _stats.any(
              (k) => ['sessions', 'streak', 'volume', 'heaviest'].contains(k))
          ? {
              for (final key in [..._stats, 'unit', 'shared_at'])
                if (_trainingStats.containsKey(key)) key: _trainingStats[key]
            }
          : {});
  void _change(
          {String? background,
          String? accent,
          String? cover,
          String? gradient}) =>
      setState(() => _style = ProfileCustomization(
          background: background ?? _style.background,
          accent: accent ?? _style.accent,
          coverPath: cover ?? _style.coverPath,
          gradient: gradient ?? _style.gradient));
  Future<void> _pick() async {
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 1400, imageQuality: 85);
      if (file == null) return;
      final codec = await ui.instantiateImageCodec(await file.readAsBytes(),
          targetWidth: 1200, allowUpscaling: false);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      final bytes = data!.buffer.asUint8List();
      if (bytes.length > 5242880) throw StateError('large');
      if (mounted) setState(() => _image = bytes);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(context.uiText('Choose a smaller image, up to 5 MB.'))));
    }
  }

  Future<void> _save() async {
    if (_saving || (_stats.isNotEmpty && _stats.length != 3)) return;
    setState(() => _saving = true);
    try {
      if (_uid != _editingUserId) throw StateError('Account changed.');
      await _repo.save(_draft, image: _image);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(context.uiText(
                'Could not save your profile. Your changes are still here; try again.'))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static const _surface = Color(0xFF171717);
  static const _border = Color(0xFF303030);
  static const _muted = Color(0xFFB5B5B5);
  static const _palette = [
    '#FFFFFF',
    '#E9F7EF',
    '#EAF0FF',
    '#F3ECFF',
    '#FFF0F3',
    '#FFF5DA',
    '#D8C4AB',
    '#FFC084',
    '#F78C9B',
    '#C6A8FF',
    '#72D5F5',
    '#0FE26D',
    '#176D43',
    '#0F766E',
    '#2457C5',
    '#7041A6',
    '#9F2849',
    '#131820',
  ];
  static const _badgeIcons = [
    Icons.pause_rounded,
    Icons.favorite_outline,
    Icons.blur_on_rounded,
    Icons.bolt_rounded,
    Icons.air_rounded,
    Icons.waves_rounded,
    Icons.light_mode_outlined,
    Icons.flare_rounded,
    Icons.auto_awesome_rounded,
    Icons.arrow_forward_rounded,
    Icons.gradient_rounded,
  ];

  Widget _panel({
    required String title,
    required String subtitle,
    required List<Widget> children,
    String? count,
  }) =>
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _surface,
          border: Border.all(color: _border),
          borderRadius: BorderRadius.circular(20),
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(context.uiText(title),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700))),
            if (count != null)
              Text(count,
                  style: TextStyle(color: _green, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 4),
          Text(context.uiText(subtitle),
              style: const TextStyle(fontSize: 12, color: _muted)),
          const SizedBox(height: 16),
          ...children,
        ]),
      );

  Widget _badge({bool onDark = false}) => FoundingBadge(
        userId: _uid,
        badgeStyle: _badgeStyle,
        accentColor: profileColor(_style.accent),
        color: _badgeColor.isEmpty ? null : profileColor(_badgeColor),
        animation: _draft.effectiveBadgeAnimation,
        onDark: onDark,
      );

  Widget _preview() {
    final ink =
        ProfileHeaderBackdrop.inkFor(_draft, hasLocalImage: _image != null);
    final accent = profileColor(_style.accent);
    final avatar = functions.bunnyCDNImagePath(widget.avatarUrl);
    return ProfileHeaderBackdrop(
      style: _draft,
      bytes: _image,
      radius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 15, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                widget.username.isEmpty
                    ? context.uiText('Profile preview')
                    : '@${widget.username}',
                textAlign: TextAlign.center,
                style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 66,
                height: 66,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: accent, width: 3)),
                child: ClipOval(
                  child: ColoredBox(
                    color: const Color(0xFF242424),
                    child: avatar.isEmpty
                        ? const Icon(Icons.person_rounded,
                            color: Colors.white, size: 28)
                        : CachedNetworkImage(
                            imageUrl: avatar,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => const Icon(
                                Icons.person_rounded,
                                color: Colors.white)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (widget.displayName.isNotEmpty)
              Text(widget.displayName,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
            if (_tagline.text.trim().isNotEmpty)
              Text(_tagline.text.trim(),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink, fontSize: 12)),
            const SizedBox(height: 8),
            Center(child: _badge(onDark: ink == Colors.white)),
            const SizedBox(height: 10),
            Center(
                child: DecoratedBox(
              decoration: BoxDecoration(
                  color: accent, borderRadius: BorderRadius.circular(10)),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 7),
                child: Text(context.uiText('Edit profile'),
                    style: TextStyle(
                        color: profileInk(accent),
                        fontWeight: FontWeight.w700,
                        fontSize: 11)),
              ),
            )),
            const SizedBox(height: 10),
            Center(
                child: Text(context.uiText('Posts'),
                    style: TextStyle(
                        color: ink,
                        fontSize: 11,
                        fontWeight: FontWeight.w600))),
            Center(
                child: Container(
                    width: 45,
                    height: 3,
                    margin: const EdgeInsets.only(top: 3),
                    color: accent)),
          ],
        ),
      ),
    );
  }

  List<Widget> _appearance() {
    final hasCover = _image != null || _style.coverPath.isNotEmpty;
    return [
      _preview(),
      const SizedBox(height: 14),
      _panel(
        title: 'Profile background',
        subtitle:
            'Covers the full profile header. Your photo is visible on your profile.',
        children: [
          Row(children: [
            Expanded(
                child: FilledButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 21),
              label: Text(hasCover
                  ? context.uiText('Change photo')
                  : context.uiText('Add cover photo')),
            )),
            if (hasCover) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () {
                  _image = null;
                  _change(cover: '');
                },
                child: Text(context.uiText('Remove')),
              ),
            ],
          ]),
          const SizedBox(height: 14),
          if (hasCover)
            Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                  context.uiText(
                      'These colors show when the cover photo is removed.'),
                  style: TextStyle(color: _muted, fontSize: 12)),
            ),
          Wrap(spacing: 8, children: [
            ChoiceChip(
              label: Text(context.uiText('Solid color')),
              selected: _style.gradient.isEmpty,
              onSelected: (_) => _change(gradient: ''),
            ),
            ChoiceChip(
              label: Text(context.uiText('Gradient')),
              selected: _style.gradient.isNotEmpty,
              onSelected: (_) {
                if (_style.gradient.isEmpty) {
                  _change(
                      gradient: _style.background == '#EAF0FF'
                          ? '#F3ECFF'
                          : '#EAF0FF');
                }
              },
            ),
          ]),
          const SizedBox(height: 12),
          ProfilePalettePicker(
            label: _style.gradient.isEmpty ? 'Background color' : 'Start color',
            colors: _palette,
            selected: _style.background,
            onChanged: (value) => _change(background: value),
          ),
          if (_style.gradient.isNotEmpty)
            ProfilePalettePicker(
              label: 'End color',
              colors: _palette,
              selected: _style.gradient,
              onChanged: (value) => _change(gradient: value),
            ),
        ],
      ),
      const SizedBox(height: 12),
      _panel(
        title: 'Profile highlights',
        subtitle:
            'Changes the avatar ring, primary profile button and active tab underline.',
        children: [
          ProfilePalettePicker(
            label: 'Highlight color',
            colors: {...ProfileCustomization.accents, ..._palette}.toList(),
            selected: _style.accent,
            onChanged: (value) => _change(accent: value),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _panel(
        title: 'Motto',
        subtitle: 'A short line under your name on your profile.',
        children: [
          TextField(
            controller: _tagline,
            onChanged: (_) => setState(() {}),
            maxLength: 100,
            maxLines: 2,
            decoration: InputDecoration(
                hintText: context.uiText('Your current training focus')),
          ),
        ],
      ),
      const SizedBox(height: 12),
      TextButton.icon(
        onPressed: _reset,
        icon: const Icon(Icons.restart_alt_rounded),
        label: Text(context.uiText('Reset appearance')),
      ),
    ];
  }

  void _reset() {
    setState(() {
      _style = const ProfileCustomization();
      _image = null;
      _tagline.clear();
    });
  }

  List<Widget> _badgeSettings() => [
        _panel(
          title: 'Founding badge',
          subtitle: 'See how your color and motion look together.',
          children: [
            Container(
              padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF101010),
                border: Border.all(color: _border),
                borderRadius: BorderRadius.circular(15),
              ),
              alignment: Alignment.center,
              child: _badge(onDark: true),
            ),
            const SizedBox(height: 16),
            Text(context.uiText('Badge animation'),
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(spacing: 7, runSpacing: 5, children: [
              for (final (index, entry)
                  in ProfileCustomization.badgeAnimations.entries.indexed)
                ChoiceChip(
                  avatar: Icon(_badgeIcons[index], size: 16),
                  label: Text(context.uiText(entry.value)),
                  selected: _draft.effectiveBadgeAnimation == entry.key,
                  onSelected: (_) =>
                      setState(() => _badgeAnimation = entry.key),
                ),
            ]),
          ],
        ),
        const SizedBox(height: 12),
        _panel(
          title: 'Badge color',
          subtitle: 'Pick a finish, use the palette or set a custom color.',
          children: [
            Wrap(spacing: 8, children: [
              for (final finish in const {
                'gold': 'Gold',
                'silver': 'Metallic silver'
              }.entries)
                ChoiceChip(
                  label: Text(context.uiText(finish.value)),
                  selected: _badgeColor.isEmpty && _badgeStyle == finish.key,
                  onSelected: (_) => setState(() {
                    _badgeAnimation = _draft.effectiveBadgeAnimation;
                    _badgeStyle = finish.key;
                    _badgeColor = '';
                  }),
                ),
            ]),
            const SizedBox(height: 10),
            ProfilePalettePicker(
              label: 'Badge color',
              colors: [
                '#E8B339',
                '#DCE6EF',
                ..._palette.where((hex) => hex != '#FFFFFF'),
                '#FFFFFF'
              ],
              selected: _badgeColor,
              onChanged: (value) => setState(() => _badgeColor = value),
            ),
          ],
        ),
      ];

  Widget _check(bool selected) => Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? _green : const Color(0xBB171717),
          border: Border.all(color: selected ? _green : Colors.white54),
        ),
        child: selected
            ? const Icon(Icons.check_rounded, size: 17, color: Colors.black)
            : null,
      );

  Widget _postCard(Map<String, dynamic> row) {
    final id = row['id'].toString();
    final selected = _pins.contains(id);
    final thumb = (row['video_thumbnail'] as String? ?? '').trim();
    final photo =
        (row['legacy_photo_url'] ?? row['photo_url']) as String? ?? '';
    final thumbnail =
        functions.bunnyCDNImagePath(thumb.isEmpty ? photo : thumb);
    final video =
        ((row['legacy_video_url'] ?? row['video_url']) as String? ?? '')
            .isNotEmpty;
    final caption = (row['caption'] as String? ?? '').trim();
    final foodTitle = (row['food_title'] as String? ?? '').trim();
    final title = caption.isNotEmpty
        ? caption
        : foodTitle.isNotEmpty
            ? foodTitle
            : context.uiText('Post from {0}',
                [row['created_at'].toString().split('T').first]);
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: Material(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
              color: selected ? _green : _border, width: selected ? 2 : 1),
        ),
        color: const Color(0xFF232323),
        child: InkWell(
          key: ValueKey('pin-$id'),
          onTap: () => _toggle(_pins, id, 'Unpin a post to select another.'),
          child: Stack(fit: StackFit.expand, children: [
            if (thumbnail.isNotEmpty)
              CachedNetworkImage(
                imageUrl: thumbnail,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const Icon(
                    Icons.image_not_supported_outlined,
                    color: _muted),
              )
            else
              Icon(video ? Icons.movie_outlined : Icons.notes_rounded,
                  color: _muted),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
                decoration: const BoxDecoration(
                    gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xE6000000)],
                )),
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w500)),
              ),
            ),
            Positioned(top: 6, right: 6, child: _check(selected)),
            if (video && thumbnail.isNotEmpty)
              const Positioned(
                  top: 7,
                  left: 6,
                  child: Icon(Icons.play_circle_fill_rounded,
                      size: 19, color: Colors.white)),
          ]),
        ),
      ),
    );
  }

  void _toggle(List<String> values, String option, String limitMessage) {
    if (values.contains(option)) {
      setState(() => values.remove(option));
    } else if (values.length < 3) {
      setState(() => values.add(option));
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.uiText(limitMessage))));
    }
  }

  List<Widget> _highlights() {
    final posts = _posts;
    return [
      _panel(
        title: 'Pinned posts',
        subtitle:
            'Tap a thumbnail to pin or unpin it. Pinned posts appear first.',
        count: '${_pins.length}/3',
        children: [
          if (posts.isNotEmpty)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 135,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: .84,
              ),
              itemCount: posts.length,
              itemBuilder: (_, index) => _postCard(posts[index]),
            ),
          if (_loadingPosts)
            const Padding(
                padding: EdgeInsets.all(14),
                child: Center(child: CircularProgressIndicator()))
          else if (_postsError != null)
            TextButton(
                onPressed: () => _loadPosts(includePins: true),
                child: Text(context
                    .uiText('{0} Retry', [context.uiText(_postsError ?? '')])))
          else if (posts.isEmpty)
            Text(context.uiText('Your posts will appear here.'),
                style: TextStyle(color: _muted))
          else if (_morePosts)
            TextButton(
                onPressed: _loadPosts,
                child: Text(context.uiText('Load more posts'))),
        ],
      ),
      const SizedBox(height: 12),
      _panel(
        title: 'Profile statistics',
        subtitle:
            'Select 3 to show on your profile. Clear all to restore the default stats.',
        count: '${_stats.length}/3',
        children: [
          for (final entry in profileStatLabels.entries)
            Semantics(
              selected: _stats.contains(entry.key),
              child: Material(type: MaterialType.transparency, child: ListTile(
                key: ValueKey('stat-${entry.key}'),
                minTileHeight: 47,
                contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                title: Text(context.uiText(entry.value),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w500)),
                trailing: _check(_stats.contains(entry.key)),
                onTap: () => _toggle(_stats, entry.key,
                    'Uncheck a statistic to select another.'),
              )),
            ),
          if (_stats.isNotEmpty && _stats.length < 3)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                  context.uiText(
                      'Select 3 statistics or clear your selection to save.'),
                  style: TextStyle(color: Color(0xFFFFCA86), fontSize: 12)),
            ),
          if (_stats.isNotEmpty)
            TextButton(
                onPressed: () => setState(_stats.clear),
                child: Text(context.uiText('Clear selection'))),
          Text(
              context.uiText(
                  'Training stats use up to 100 sessions saved on this device and refresh when you save.'),
              style: TextStyle(color: _muted, fontSize: 11)),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final scheme = ColorScheme.dark(
      primary: theme.primary,
      onPrimary: Colors.black,
      surface: _surface,
      outline: _border,
      secondaryContainer: const Color(0xFF163625),
      onSecondaryContainer: theme.primary,
    );
    final canSave = !_loading &&
        !_saving &&
        _allowed &&
        (_stats.isEmpty || _stats.length == 3);
    return Theme(
      data: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        chipTheme: ChipThemeData(
          side: const BorderSide(color: _border),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
          backgroundColor: const Color(0xFF1A1A1A),
        ),
        fontFamily: 'Poppins',
        scaffoldBackgroundColor: theme.primaryBackground,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF101010),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: _border)),
        ),
      ),
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: theme.primaryBackground,
          surfaceTintColor: theme.primaryBackground,
          foregroundColor: theme.tertiary,
          title: Text(context.uiText('Customize profile'),
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: FilledButton(
                  onPressed: canSave ? _save : null,
                  child: Text(_saving
                      ? context.uiText('Saving…')
                      : context.uiText('Save'))),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: TextButton(
                        onPressed: _load,
                        child: Text(context.uiText(
                            '{0} Retry', [context.uiText(_error ?? '')]))))
                : !_allowed
                    ? Center(
                        child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                            context.uiText(
                                'Profile customization is a Founding Member perk.'),
                            textAlign: TextAlign.center),
                      ))
                    : SafeArea(
                        top: false,
                        child: AbsorbPointer(
                          absorbing: _saving,
                          child: Column(children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                              child: Row(children: [
                                for (final (index, title) in const [
                                  'Theme',
                                  'Badge',
                                  'Highlights'
                                ].indexed)
                                  Expanded(
                                      child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 2),
                                    child: ChoiceChip(
                                      showCheckmark: false,
                                      label: Center(
                                          child: Text(context.uiText(title),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis)),
                                      selected: _section == index,
                                      onSelected: (_) =>
                                          setState(() => _section = index),
                                    ),
                                  )),
                              ]),
                            ),
                            Expanded(
                                child: ListView(
                              key: PageStorageKey('customization-$_section'),
                              padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                              children: switch (_section) {
                                1 => _badgeSettings(),
                                2 => _highlights(),
                                _ => _appearance(),
                              },
                            )),
                          ]),
                        ),
                      ),
      ),
    );
  }
}

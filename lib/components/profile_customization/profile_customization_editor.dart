import 'dart:typed_data';
import 'profile_training_stats.dart';
import '/components/founding_badge/founding_badge.dart';
import '/workout/routines/workout_routine_store.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '/backend/supabase/repositories/post_repository.dart';
import '/backend/supabase/repositories/profile_customization_repository.dart';

Color profileColor(String hex) =>
    Color(int.parse(hex.substring(1), radix: 16) | 0xFF000000);

class ProfileCover extends StatelessWidget {
  const ProfileCover({super.key, required this.style, this.bytes});
  final ProfileCustomization style;
  final Uint8List? bytes;
  @override
  Widget build(BuildContext context) => ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 145,
        width: double.infinity,
        decoration: BoxDecoration(
            color: profileColor(style.background),
            gradient: style.gradient.isEmpty
                ? null
                : LinearGradient(colors: [
                    profileColor(style.background),
                    profileColor(style.gradient)
                  ])),
        child: bytes != null
            ? Image.memory(bytes!, fit: BoxFit.cover)
            : style.coverUrl.isNotEmpty
                ? Image.network(style.coverUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink())
                : null,
      ));
}

class ProfileCustomizationEditor extends StatefulWidget {
  const ProfileCustomizationEditor(
      {super.key, this.repository, this.postsLoader});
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
  String _badgeStyle = 'gold';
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
      if (allowed) await _loadPosts();
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = 'Could not load customization. Please retry.';
        });
    }
  }

  Future<void> _loadPosts() async {
    final before = _posts.isEmpty
        ? null
        : DateTime.tryParse(_posts.last['created_at'].toString());
    final rows = await (widget.postsLoader?.call(before) ??
        PostRepository().byUser(_uid,
            limit: 25,
            before: _posts.isEmpty
                ? null
                : DateTime.tryParse(_posts.last['created_at'].toString())));
    if (mounted)
      setState(() {
        _posts.addAll(rows);
        _morePosts = rows.length == 25;
      });
  }

  ProfileCustomization get _draft => ProfileCustomization(
      background: _style.background,
      accent: _style.accent,
      coverPath: _style.coverPath,
      gradient: _style.gradient,
      tagline: _tagline.text,
      pinnedPostIds: List.of(_pins),
      badgeStyle: _badgeStyle,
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
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Choose a smaller image, up to 5 MB.')));
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (_uid != _editingUserId) throw StateError('Account changed.');
      await _repo.save(_draft, image: _image);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Could not save your profile. Your changes are still here; try again.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _palette(String title, List<String> colors, String selected,
          void Function(String) change) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 8, children: [
          for (final color in colors)
            InkWell(
                key: ValueKey('$title-$color'),
                onTap: () => change(color),
                child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                        color: profileColor(color),
                        shape: BoxShape.circle,
                        border: Border.all(
                            color:
                                color == selected ? Colors.black : Colors.grey,
                            width: color == selected ? 3 : 1)),
                    child: color == selected
                        ? Icon(Icons.check,
                            color: profileColor(color).computeLuminance() > .4
                                ? Colors.black
                                : Colors.white)
                        : null))
        ]),
        const SizedBox(height: 20),
      ]);
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF6F7F8),
        appBar: AppBar(title: const Text('Customize profile'), actions: [
          TextButton(
              onPressed: _loading || _saving || !_allowed ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save'))
        ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: TextButton(
                        onPressed: _load, child: Text('$_error Retry')))
                : !_allowed
                    ? const Center(
                        child: Text(
                            'Profile customization is a Founding Member perk.'))
                    : AbsorbPointer(
                        absorbing: _saving,
                        child: ListView(
                            padding: const EdgeInsets.all(20),
                            children: [
                              const Text(
                                  'Founding Member · Your profile, your style',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold)),
                              const Text(
                                  'Your cover and motto are visible on your public profile.'),
                              const SizedBox(height: 18),
                              ProfileCover(style: _draft, bytes: _image),
                              Center(
                                  child: FoundingBadge(
                                      userId: _uid,
                                      badgeStyle: _badgeStyle,
                                      accentColor:
                                          profileColor(_style.accent))),
                              if (_tagline.text.isNotEmpty)
                                Center(
                                    child: Text(_tagline.text,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color:
                                                profileColor(_style.accent)))),
                              const SizedBox(height: 12),
                              Wrap(spacing: 10, children: [
                                OutlinedButton.icon(
                                    onPressed: _pick,
                                    icon: const Icon(Icons.image_outlined),
                                    label: const Text('Choose cover')),
                                TextButton(
                                    onPressed: () {
                                      setState(() => _image = null);
                                      _change(cover: '');
                                    },
                                    child: const Text('Remove cover'))
                              ]),
                              _palette(
                                  'Background color',
                                  ProfileCustomization.backgrounds,
                                  _style.background,
                                  (v) => _change(background: v)),
                              SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Two-color gradient'),
                                  value: _style.gradient.isNotEmpty,
                                  onChanged: (v) =>
                                      _change(gradient: v ? '#EAF0FF' : '')),
                              if (_style.gradient.isNotEmpty)
                                _palette(
                                    'Second color',
                                    ProfileCustomization.backgrounds,
                                    _style.gradient,
                                    (v) => _change(gradient: v)),
                              _palette(
                                  'Accent color',
                                  ProfileCustomization.accents,
                                  _style.accent,
                                  (v) => _change(accent: v)),
                              DropdownButtonFormField<String>(
                                  value: _badgeStyle,
                                  decoration: const InputDecoration(
                                      labelText: 'Founding badge style'),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'gold', child: Text('Gold')),
                                    DropdownMenuItem(
                                        value: 'silver',
                                        child: Text('Metallic silver')),
                                    DropdownMenuItem(
                                        value: 'glow',
                                        child: Text('Animated accent'))
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _badgeStyle = v!)),
                              SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text(
                                      'Choose your 3 profile statistics'),
                                  value: _stats.isNotEmpty,
                                  onChanged: (v) => setState(() {
                                        _stats..clear();
                                        if (v)
                                          _stats.addAll([
                                            'posts',
                                            'followers',
                                            'following'
                                          ]);
                                      })),
                              if (_stats.isNotEmpty) ...[
                                const Text(
                                    'Selected training stats become public when you Save. They use up to 100 sessions saved on this device, not an all-time record. Saving again refreshes them.'),
                                for (var i = 0; i < 3; i++)
                                  DropdownButtonFormField<String>(
                                      value: _stats[i],
                                      items: [
                                        for (final entry
                                            in profileStatLabels.entries)
                                          if (entry.key == _stats[i] ||
                                              !_stats.contains(entry.key))
                                            DropdownMenuItem(
                                                value: entry.key,
                                                child: Text(entry.value))
                                      ],
                                      onChanged: (v) =>
                                          setState(() => _stats[i] = v!)),
                              ],
                              TextField(
                                  controller: _tagline,
                                  onChanged: (_) => setState(() {}),
                                  maxLength: 100,
                                  decoration: const InputDecoration(
                                      labelText: 'Motto',
                                      hintText: 'Your current training focus')),
                              const SizedBox(height: 18),
                              const Text('Pinned posts · up to 3',
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold)),
                              Wrap(spacing: 8, children: [
                                for (final id in _pins)
                                  InputChip(
                                      label: const Text('Pinned post'),
                                      onDeleted: () =>
                                          setState(() => _pins.remove(id)))
                              ]),
                              for (final post in _posts)
                                CheckboxListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                        (post['caption'] ?? '')
                                                .toString()
                                                .trim()
                                                .isEmpty
                                            ? 'Post from ${post['created_at'].toString().split('T').first}'
                                            : post['caption'].toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis),
                                    value:
                                        _pins.contains(post['id'].toString()),
                                    onChanged: (value) {
                                      final id = post['id'].toString();
                                      setState(() {
                                        if (value == true &&
                                            _pins.length < 3 &&
                                            !_pins.contains(id))
                                          _pins.add(id);
                                        else if (value == false)
                                          _pins.remove(id);
                                      });
                                    }),
                              if (_morePosts)
                                TextButton(
                                    onPressed: () async {
                                      try {
                                        await _loadPosts();
                                      } catch (_) {
                                        if (mounted)
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(const SnackBar(
                                                  content: Text(
                                                      'Could not load more posts. Try again.')));
                                      }
                                    },
                                    child: const Text('Load more posts')),
                              TextButton(
                                  onPressed: () => setState(() {
                                        _style = const ProfileCustomization();
                                        _image = null;
                                        _tagline.clear();
                                        _pins.clear();
                                        _stats.clear();
                                        _badgeStyle = 'gold';
                                      }),
                                  child: const Text('Reset to default')),
                            ])),
      );
}

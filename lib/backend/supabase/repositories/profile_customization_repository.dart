import 'dart:typed_data';
import 'package:uuid/uuid.dart';
import '/backend/supabase/supabase.dart';

class ProfileCustomization {
  const ProfileCustomization(
      {this.background = '#FFFFFF',
      this.accent = '#176D43',
      this.coverPath = '',
      this.tagline = '',
      this.gradient = '',
      this.pinnedPostIds = const [],
      this.badgeStyle = 'gold',
      this.badgeColor = '',
      this.badgeAnimation = '',
      this.statsShown = const [],
      this.statsSnapshot = const {}});
  static const backgrounds = [
    '#FFFFFF',
    '#E9F7EF',
    '#EAF0FF',
    '#F3ECFF',
    '#FFF0F3',
    '#FFF5DA'
  ];
  static const accents = [
    '#176D43',
    '#2457C5',
    '#7041A6',
    '#B12D53',
    '#916600',
    '#0F766E',
    '#A14C00',
    '#A52626'
  ];
  static const badgeAnimations = {
    'none': 'Still',
    'pulse': 'Pulse',
    'fade': 'Fade in & out',
    'pop': 'Pop',
    'float': 'Float',
    'sway': 'Sway',
    'glow': 'Glow',
    'shine': 'Shine sweep',
    'sparkle': 'Twinkling star',
    'slide': 'Slide in',
    'reveal': 'Curtain reveal',
  };
  static bool isColor(String value) =>
      RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value);

  static String _color(Object? value, String fallback) =>
      value is String && isColor(value) ? value.toUpperCase() : fallback;

  final String background, accent, coverPath, tagline;
  final String gradient;
  final List<String> pinnedPostIds;
  final String badgeStyle;
  final String badgeColor, badgeAnimation;
  String get effectiveBadgeAnimation =>
      badgeAnimations.containsKey(badgeAnimation)
          ? badgeAnimation
          : (badgeStyle == 'glow' ? 'fade' : 'none');
  final List<String> statsShown;
  final Map<String, dynamic> statsSnapshot;
  factory ProfileCustomization.fromJson(Map<String, dynamic> row) =>
      ProfileCustomization(
          background: _color(row['background_color'], '#FFFFFF'),
          accent: _color(row['accent_color'], '#176D43'),
          coverPath: row['cover_path'] as String? ?? '',
          tagline: row['tagline'] as String? ?? '',
          badgeStyle: row['badge_style'] as String? ?? 'gold',
          badgeColor: _color(row['badge_color'], ''),
          badgeAnimation: row['badge_animation'] as String? ?? '',
          statsShown: (row['stats_shown'] as List? ?? []).cast<String>(),
          statsSnapshot:
              Map<String, dynamic>.from(row['stats_snapshot'] as Map? ?? {}),
          gradient: _color(row['gradient_color'], ''),
          pinnedPostIds:
              (row['pinned_post_ids'] as List? ?? []).cast<String>());
  Map<String, dynamic> toJson() => {
        'background_color': background,
        'accent_color': accent,
        'cover_path': coverPath,
        'tagline': tagline.trim(),
        'gradient_color': gradient,
        'pinned_post_ids': pinnedPostIds,
        'badge_style': badgeStyle,
        'badge_color': badgeColor,
        'badge_animation': badgeAnimation,
        'stats_shown': statsShown,
        'stats_snapshot': statsSnapshot
      };
  String get coverUrl => coverPath.isEmpty
      ? ''
      : '${SupaFlow.supabaseUrl}/storage/v1/object/public/profile-covers/$coverPath';
}

class ProfileCustomizationRepository {
  ProfileCustomizationRepository({SupabaseClient? client}) : _client = client;
  final SupabaseClient? _client;
  SupabaseClient get _db => _client ?? supabase;
  String? get currentUserId => _db.auth.currentUser?.id;
  Future<ProfileCustomization> load(String uid) async {
    final row = await _db
        .from('profile_customizations')
        .select()
        .eq('user_id', uid)
        .maybeSingle();
    return row == null
        ? const ProfileCustomization()
        : ProfileCustomization.fromJson(row);
  }

  Future<bool> canCustomize() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return false;
    return await _db
            .from('founding_members')
            .select('user_id')
            .eq('user_id', uid)
            .maybeSingle() !=
        null;
  }

  Future<void> save(ProfileCustomization style, {Uint8List? image}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null || !await canCustomize())
      throw StateError('Founding membership required.');
    if (!ProfileCustomization.isColor(style.background) ||
        !ProfileCustomization.isColor(style.accent) ||
        (style.gradient.isNotEmpty &&
            !ProfileCustomization.isColor(style.gradient)) ||
        (style.badgeColor.isNotEmpty &&
            !ProfileCustomization.isColor(style.badgeColor)) ||
        (style.badgeAnimation.isNotEmpty &&
            !ProfileCustomization.badgeAnimations
                .containsKey(style.badgeAnimation)) ||
        style.tagline.trim().runes.length > 100)
      throw ArgumentError('Invalid customization');
    var path = style.coverPath;
    final previous = await load(uid);
    if (image != null) {
      if (image.length > 5242880)
        throw ArgumentError('Cover must be smaller than 5 MB.');
      path = '$uid/${const Uuid().v4()}.png';
      await _db.storage.from('profile-covers').uploadBinary(path, image,
          fileOptions: const FileOptions(contentType: 'image/png'));
    }
    if (_db.auth.currentUser?.id != uid) throw StateError('Account changed.');
    try {
      await _db
          .from('profile_customizations')
          .upsert({'user_id': uid, ...style.toJson(), 'cover_path': path});
    } catch (_) {
      if (image != null) {
        try {
          await _db.storage.from('profile-covers').remove([path]);
        } catch (_) {}
      }
      rethrow;
    }
    if (previous.coverPath.isNotEmpty &&
        previous.coverPath != path &&
        previous.coverPath.startsWith('$uid/')) {
      try {
        await _db.storage.from('profile-covers').remove([previous.coverPath]);
      } catch (_) {}
    }
  }
}

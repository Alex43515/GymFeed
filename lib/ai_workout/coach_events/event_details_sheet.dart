import '/flutter_flow/app_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '/auth/firebase_auth/auth_util.dart';
import '/custom_code/widgets/feed_video_player.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';

import '/backend/supabase/repositories/training_repository.dart';

Future<void> showGymFeedEventDetails(
  BuildContext context,
  Training training, {
  bool? initiallyJoined,
  ValueChanged<bool>? onJoinedChanged,
  VoidCallback? onDeleted,
  TrainingRepository? repository,
  String? currentUserId,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _EventDetailsSheet(
      training: training,
      initiallyJoined: initiallyJoined ?? training.joinedByMe,
      onJoinedChanged: onJoinedChanged,
      onDeleted: onDeleted,
      repository: repository ?? TrainingRepository(),
      currentUserId: currentUserId ?? currentUserUid,
    ),
  );
}

class _EventDetailsSheet extends StatefulWidget {
  const _EventDetailsSheet({
    required this.training,
    required this.initiallyJoined,
    required this.repository,
    required this.currentUserId,
    this.onJoinedChanged,
    this.onDeleted,
  });
  final Training training;
  final bool initiallyJoined;
  final ValueChanged<bool>? onJoinedChanged;
  final VoidCallback? onDeleted;
  final TrainingRepository repository;
  final String currentUserId;

  @override
  State<_EventDetailsSheet> createState() => _EventDetailsSheetState();
}

class _EventDetailsSheetState extends State<_EventDetailsSheet> {
  static const _green = Color(0xFF0EEA78);
  late bool _joined;
  bool _working = false;
  late Future<List<Map<String, dynamic>>> _participants;

  bool get _isOwner =>
      widget.currentUserId.isNotEmpty &&
      widget.currentUserId == widget.training.userId;

  @override
  void initState() {
    super.initState();
    _joined = widget.initiallyJoined;
    _participants = widget.repository.participants(widget.training.id);
  }

  Future<void> _toggle() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      if (_joined) {
        await widget.repository.leave(widget.training.id);
      } else {
        await widget.repository.join(widget.training.id);
      }
      if (!mounted) return;
      setState(() {
        _joined = !_joined;
        _participants = widget.repository.participants(widget.training.id);
      });
      widget.onJoinedChanged?.call(_joined);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _delete() async {
    if (!_isOwner || _working) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.uiText('Delete event?')),
        content:
            Text(context.uiText('This event will be removed for everyone.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.uiText('Cancel')),
          ),
          TextButton(
            key: const Key('confirm-delete-event'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.uiText('Delete'),
                style: const TextStyle(color: Color(0xFFFF6B6B))),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _working) return;
    setState(() => _working = true);
    try {
      await widget.repository.delete(widget.training.id);
    } catch (_) {
      if (mounted) {
        setState(() => _working = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              context.uiText('Could not delete this event. Please try again.')),
        ));
      }
      return;
    }
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
    widget.onDeleted?.call();
  }

  Future<void> _maps() async {
    final lat = widget.training.locationLat;
    final lng = widget.training.locationLng;
    if (lat == null || lng == null) return;
    await launchUrl(
      Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': '$lat,$lng',
      }),
      mode: LaunchMode.externalApplication,
    );
  }

  String _schedule() {
    final date = widget.training.startsAt?.toLocal();
    if (date != null) {
      String two(int value) => value.toString().padLeft(2, '0');
      return '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)}:${two(date.minute)}';
    }
    return '${widget.training.trainingDateRaw} ${widget.training.trainingTimeRaw}'
        .trim();
  }

  TextStyle _style(double size,
          {Color color = Colors.white, FontWeight weight = FontWeight.w500}) =>
      TextStyle(
          fontFamily: 'Poppins',
          fontSize: size,
          color: color,
          fontWeight: weight);

  @override
  Widget build(BuildContext context) {
    final training = widget.training;
    final videoUrl = functions.bunnyCDNVideoPath(training.videoUrl.trim());
    final isOwnProfile = training.authorId.isNotEmpty &&
        training.authorId == widget.currentUserId;
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .93),
      decoration: const BoxDecoration(
        color: Color(0xFF101010),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
        children: [
          Align(
            child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                    color: const Color(0xFF555555),
                    borderRadius: BorderRadius.circular(99))),
          ),
          const SizedBox(height: 18),
          if (training.backgroundImage.trim().isNotEmpty ||
              (videoUrl.isEmpty && training.coverUrl.isNotEmpty))
            ClipRRect(
              key: const Key('event-cover-image'),
              borderRadius: BorderRadius.circular(20),
              child: Image.network(training.coverUrl,
                  height: 230,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
                child: Text(
                    training.category.isEmpty
                        ? context.uiText('Workout event')
                        : context.uiText(training.category),
                    style: _style(12, color: _green, weight: FontWeight.w700))),
            if (_isOwner)
              IconButton(
                key: const Key('delete-event'),
                tooltip: context.uiText('Delete event'),
                onPressed: _working ? null : _delete,
                icon: const Icon(Icons.delete_outline_rounded,
                    color: Color(0xFFFF6B6B)),
              ),
            IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: Colors.white)),
          ]),
          Text(
              training.title.isEmpty
                  ? context.uiText('GymFeed workout')
                  : training.title,
              style: _style(26, weight: FontWeight.w700)),
          const SizedBox(height: 14),
          _line(Icons.calendar_month_rounded,
              _schedule().isEmpty ? context.uiText('Schedule not set') : _schedule()),
          _line(
              Icons.speed_rounded,
              training.difficultyLevel.isEmpty
                  ? context.uiText('All levels')
                  : context.uiText(training.difficultyLevel)),
          _line(
              Icons.timer_outlined,
              training.duration > 0
                  ? context.uiText('{0} minutes', [training.duration])
                  : context.uiText('Flexible duration')),
          if (training.locationLat != null && training.locationLng != null)
            InkWell(
              key: const Key('event-google-maps-link'),
              onTap: _maps,
              child: _line(
                  Icons.location_on_outlined, context.uiText('Open location in Google Maps'),
                  color: _green, trailing: Icons.open_in_new_rounded),
            ),
          const SizedBox(height: 18),
          InkWell(
            key: const Key('event-creator-profile'),
            borderRadius: BorderRadius.circular(12),
            onTap: isOwnProfile || training.authorUsername.isNotEmpty
                ? () => context.pushNamed(
                      isOwnProfile
                          ? ProfileWidget.routeName
                          : ProfileOtherWidget.routeName,
                      queryParameters: {
                        if (!isOwnProfile) 'username': training.authorUsername,
                      },
                    )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.uiText('Created by'),
                    style: _style(12, color: const Color(0xFF858585))),
                const SizedBox(height: 8),
                Row(children: [
                  CircleAvatar(
                    radius: 23,
                    backgroundColor: const Color(0xFF173A25),
                    backgroundImage: training.authorPhotoUrl.isEmpty
                        ? null
                        : NetworkImage(training.authorPhotoUrl),
                    child: training.authorPhotoUrl.isEmpty
                        ? const Icon(Icons.person_rounded, color: _green)
                        : null,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(
                            training.authorDisplayName.isEmpty
                                ? context.uiText('GymFeed member')
                                : training.authorDisplayName,
                            style: _style(14, weight: FontWeight.w700)),
                        if (training.authorUsername.isNotEmpty)
                          Text('@${training.authorUsername}',
                              style: _style(11, color: _green)),
                      ])),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _participants,
            builder: (context, snapshot) {
              final rows = snapshot.data ?? const <Map<String, dynamic>>[];
              return Container(
                key: const Key('event-participants-section'),
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                    color: const Color(0xFF171717),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFF292929))),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          context.uiText('{0} {1} joined', [
                            rows.length,
                            context.uiText(rows.length == 1 ? 'person' : 'people')
                          ]),
                          style: _style(14, weight: FontWeight.w700)),
                      if (rows.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final row in rows) _participant(row),
                        ]),
                      ],
                    ]),
              );
            },
          ),
          if (training.description?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 18),
            Text(context.uiText('About'),
                style: _style(15, weight: FontWeight.w700)),
            const SizedBox(height: 7),
            Text(training.description!,
                style: _style(13, color: const Color(0xFFC4C4C4))),
          ],
          if (videoUrl.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(context.uiText('Event video'),
                style: _style(15, weight: FontWeight.w700)),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: ColoredBox(
                key: const Key('event-video-section'),
                color: Colors.black,
                child: SizedBox(
                  height: 280,
                  width: double.infinity,
                  child: FeedVideoPlayer(
                    key: ValueKey('event-video-${training.id}'),
                    videoUrl: videoUrl,
                    thumbnailUrl: training.videoThumbnail,
                    borderRadius: 20,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('event-details-join-button'),
            onPressed: _working ? null : _toggle,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(55),
              backgroundColor: _joined ? const Color(0xFF292929) : _green,
              foregroundColor: _joined ? Colors.white : const Color(0xFF07150D),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(27)),
            ),
            child: _working
                ? const CircularProgressIndicator(strokeWidth: 2, color: _green)
                : Text(
                    _joined
                        ? context.uiText('Leave event')
                        : context.uiText('Join event'),
                    style: _style(14,
                        color: _joined ? Colors.white : const Color(0xFF07150D),
                        weight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _participant(Map<String, dynamic> row) {
    final profile = row['profile'] is Map
        ? Map<String, dynamic>.from(row['profile'] as Map)
        : const <String, dynamic>{};
    final username = (profile['username'] ?? context.uiText('Member')).toString();
    final photo = (profile['photo_url'] ?? '').toString();
    return Chip(
      avatar: CircleAvatar(
          backgroundImage: photo.isEmpty ? null : NetworkImage(photo),
          backgroundColor: const Color(0xFF173A25),
          child: photo.isEmpty
              ? const Icon(Icons.person, size: 14, color: _green)
              : null),
      label: Text('@$username', style: _style(11)),
      backgroundColor: const Color(0xFF222222),
      side: BorderSide.none,
    );
  }

  Widget _line(IconData icon, String value,
      {Color color = Colors.white, IconData? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        Icon(icon, color: const Color(0xFF8B8B8B), size: 19),
        const SizedBox(width: 10),
        Expanded(child: Text(value, style: _style(13, color: color))),
        if (trailing != null) Icon(trailing, color: color, size: 17),
      ]),
    );
  }
}

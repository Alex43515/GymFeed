import '/flutter_flow/app_localization.dart';
import '/components/first_run/tour_anchor.dart';
import '/ai_workout/coach_home/coach_section_switcher.dart';
import '/ai_workout/coach_events/event_details_sheet.dart';
import '/backend/supabase/repositories/training_repository.dart';
import '/backend/supabase/supabase.dart';
import '/components/nav_bar/nav_bar_widget.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';
import 'package:flutter/material.dart';

class CoachEventsWidget extends StatefulWidget {
  const CoachEventsWidget(
      {super.key, this.trainingsLoader, this.initialEventId});

  static String routeName = 'coachEvents';
  static String routePath = 'coachEvents';

  final Future<List<Training>> Function()? trainingsLoader;
  final String? initialEventId;

  @override
  State<CoachEventsWidget> createState() => _CoachEventsWidgetState();
}

class _CoachEventsWidgetState extends State<CoachEventsWidget> {
  static const _background = Color(0xFF0B0B0B);
  static const _surface = Color(0xFF151515);
  static const _border = Color(0xFF262626);
  static const _muted = Color(0xFF8B8B8B);
  static const _filters = ['All', 'Full body', 'Cardio', 'Cross-Fit', 'Legs'];

  late Future<List<Training>> _future;
  final Map<String, bool> _joined = {};
  final TextEditingController _searchController = TextEditingController();
  String _filter = 'All';
  String _scope = 'Discover';
  String _query = '';
  bool _searching = false;

  String? get _currentUserId {
    try {
      return supabase.auth.currentUser?.id;
    } catch (_) {
      // Widget tests can inject data without booting the Supabase singleton.
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
    final eventId = widget.initialEventId;
    if (eventId != null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _openReminderEvent(eventId));
    }
  }

  Future<void> _openReminderEvent(String id) async {
    try {
      final event = await TrainingRepository().get(id);
      if (event != null && mounted) await _openEvent(event);
    } catch (error) {
      debugPrint('Could not open event from reminder: $error');
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<Training>> _load() async {
    if (widget.trainingsLoader != null) return widget.trainingsLoader!();
    final repository = TrainingRepository();
    final uid = _currentUserId;
    final groups = await Future.wait<List<Training>>([
      repository.upcomingEvents(DateTime.now()),
      repository.feed(limit: 100),
      if (uid != null) repository.joinedByCurrentUser(limit: 100),
      if (uid != null) repository.byUser(uid, limit: 100),
    ]);
    final unique = <String, Training>{};
    for (final group in groups) {
      for (final training in group) {
        unique[training.id] = training;
      }
    }
    return unique.values.toList(growable: false);
  }

  int _compareEvents(Training a, Training b, DateTime now) {
    int group(DateTime? date) =>
        date == null ? 2 : (date.isBefore(now) ? 1 : 0);
    final aGroup = group(a.startsAt);
    final bGroup = group(b.startsAt);
    if (aGroup != bGroup) return aGroup.compareTo(bGroup);
    final oldest = DateTime.fromMillisecondsSinceEpoch(0);
    final aDate = a.startsAt ?? a.createdAt ?? oldest;
    final bDate = b.startsAt ?? b.createdAt ?? oldest;
    final dateOrder =
        aGroup == 0 ? aDate.compareTo(bDate) : bDate.compareTo(aDate);
    return dateOrder == 0 ? a.id.compareTo(b.id) : dateOrder;
  }

  Future<void> _refresh() async {
    _future = _load();
    setState(() {});
    await _future;
  }

  Future<void> _openEvent(Training training) => showGymFeedEventDetails(
        context,
        training,
        initiallyJoined: _joined[training.id] ?? training.joinedByMe,
        onJoinedChanged: (value) {
          if (mounted) setState(() => _joined[training.id] = value);
        },
        onDeleted: () {
          if (!mounted) return;
          setState(() {
            _joined.remove(training.id);
            _future = _load();
          });
        },
      );

  void _selectSection(CoachSection section) {
    switch (section) {
      case CoachSection.coach:
        context.goNamed(CoachHomeWidget.routeName);
        return;
      case CoachSection.train:
        context.goNamed(TrainingHomeWidget.routeName);
        return;
      case CoachSection.events:
        return;
    }
  }

  bool _matches(Training training) {
    final haystack =
        '${training.title} ${training.description ?? ''} ${training.authorUsername} ${training.authorDisplayName}'
            .toLowerCase();
    final normalizedCategory =
        training.category.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final normalizedFilter =
        _filter.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final filterMatches = switch (_filter) {
      'All' => true,
      _ => normalizedCategory == normalizedFilter,
    };
    final uid = _currentUserId;
    final joined = _joined[training.id] ?? training.joinedByMe;
    final scopeMatches = switch (_scope) {
      'Joined' => joined,
      'Created' => uid != null && training.userId == uid,
      _ => true,
    };
    final words = _query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty);
    return scopeMatches && filterMatches && words.every(haystack.contains);
  }

  String _scheduleLabel(Training training) {
    final start = training.startsAt;
    if (start != null) {
      final local = start.toLocal();
      return '${context.uiDate('EEE, MMM d', local)} · '
          '${context.uiDate('jm', local)}';
    }
    final parts = [training.trainingDateRaw, training.trainingTimeRaw]
        .where((value) => value.trim().isNotEmpty)
        .join(' · ');
    return parts.isEmpty ? context.uiText('Schedule to be confirmed') : parts;
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _searchController.clear();
        _query = '';
      }
    });
  }

  Future<void> _toggleJoined(Training training) async {
    final wasJoined = _joined[training.id] ?? training.joinedByMe;
    setState(() => _joined[training.id] = !wasJoined);
    try {
      if (wasJoined) {
        await TrainingRepository().leave(training.id);
      } else {
        await TrainingRepository().join(training.id);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _joined[training.id] = wasJoined);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                context.uiText('Could not update this event. Try again.'))),
      );
    }
  }

  TextStyle _text({
    double size = 14,
    Color color = Colors.white,
    FontWeight weight = FontWeight.w400,
    double height = 1.3,
  }) =>
      TextStyle(
        fontFamily: 'Poppins',
        fontSize: size,
        color: color,
        fontWeight: weight,
        height: height,
      );

  Widget _upcomingCard(Training training) {
    final image = training.coverUrl;
    final joined = _joined[training.id] ?? training.joinedByMe;
    return GestureDetector(
      key: ValueKey('upcoming-event-${training.id}'),
      onTap: () => _openEvent(training),
      child: Container(
        width: 238,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _border),
          image: image.isEmpty
              ? null
              : DecorationImage(
                  image: NetworkImage(image),
                  fit: BoxFit.cover,
                  colorFilter: const ColorFilter.mode(
                      Color(0x99101010), BlendMode.darken),
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _scheduleLabel(training),
                    style: _text(size: 11, color: const Color(0xFFC9C9C9)),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: joined
                        ? const Color(0xFF1FE276)
                        : const Color(0xFF232323),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    joined ? context.uiText('JOINED') : context.uiText('OPEN'),
                    style: _text(
                      size: 9,
                      color: joined ? const Color(0xFF070707) : Colors.white,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              training.title.isEmpty
                  ? context.uiText('Training event')
                  : training.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _text(size: 18, weight: FontWeight.w700, height: 1.15),
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  const Icon(Icons.speed_rounded, size: 14, color: _muted),
                  const SizedBox(width: 5),
                  Text(
                      training.difficultyLevel.isEmpty
                          ? context.uiText('All levels')
                          : training.difficultyLevel,
                      style: _text(size: 11, color: _muted)),
                  const SizedBox(width: 12),
                  const Icon(Icons.schedule_rounded, size: 14, color: _muted),
                  const SizedBox(width: 5),
                  Text(
                      training.duration > 0
                          ? '${training.duration} min'
                          : context.uiText('Flexible'),
                      style: _text(size: 11, color: _muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _eventCard(Training training, int index) {
    final theme = FlutterFlowTheme.of(context);
    final image = training.coverUrl;
    final joined = _joined[training.id] ?? training.joinedByMe;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        key: ValueKey('event-card-${training.id}'),
        color: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openEvent(training),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 142,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    image.isEmpty
                        ? DecoratedBox(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF163A27), Color(0xFF101010)],
                              ),
                            ),
                            child: Icon(
                              index.isEven
                                  ? Icons.fitness_center_rounded
                                  : Icons.directions_run_rounded,
                              color: theme.primary.withValues(alpha: 0.72),
                              size: 42,
                            ),
                          )
                        : Image.network(
                            image,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const ColoredBox(
                              color: Color(0xFF17281E),
                              child: Icon(Icons.fitness_center_rounded,
                                  color: Color(0xFF1FE276), size: 40),
                            ),
                          ),
                    if (training.videoUrl.trim().isNotEmpty)
                      const Center(
                        child: Icon(Icons.play_circle_fill_rounded,
                            size: 42,
                            color: Colors.white,
                            shadows: [
                              Shadow(color: Colors.black, blurRadius: 6)
                            ]),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        training.category.isEmpty
                            ? context.uiText('Workout')
                            : training.category,
                        style: _text(
                            size: 11,
                            color: theme.primary,
                            weight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      training.title.isEmpty
                          ? context.uiText('GymFeed workout')
                          : training.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _text(size: 17, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      training.description?.isNotEmpty == true
                          ? training.description!
                          : '${context.uiText(training.difficultyLevel.isEmpty ? 'All levels' : training.difficultyLevel)} · '
                              '${training.duration > 0 ? '${training.duration} min' : context.uiText('Flexible')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _text(size: 12, color: _muted),
                    ),
                    const SizedBox(height: 13),
                    SizedBox(
                      width: double.infinity,
                      height: 42,
                      child: FilledButton(
                        onPressed: () => _toggleJoined(training),
                        style: FilledButton.styleFrom(
                          backgroundColor:
                              joined ? const Color(0xFF242424) : theme.primary,
                          foregroundColor:
                              joined ? Colors.white : const Color(0xFF080808),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text(
                            joined
                                ? context.uiText('Joined')
                                : context.uiText('Join'),
                            style: _text(
                              size: 13,
                              color: joined
                                  ? Colors.white
                                  : const Color(0xFF080808),
                              weight: FontWeight.w700,
                            )),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Nobody has posted an event yet: invite the user to host the first one.
  Widget _noEventsYet() => Padding(
        key: const Key('events-empty-host-first'),
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
        child: Column(
          children: [
            const Icon(Icons.event_available_rounded, color: _muted, size: 34),
            const SizedBox(height: 10),
            Text(
              context.uiText(
                  'No events near you yet. Founding members can host the first one.'),
              textAlign: TextAlign.center,
              style: _text(size: 14),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('events-empty-create-button'),
              onPressed: () =>
                  context.pushNamed(ScheduleTrainingWidget.routeName),
              style: FilledButton.styleFrom(
                backgroundColor: FlutterFlowTheme.of(context).primary,
                foregroundColor: const Color(0xFF080808),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(context.uiText('Create event'),
                  style: _text(
                      size: 13,
                      color: const Color(0xFF080808),
                      weight: FontWeight.w700)),
            ),
          ],
        ),
      );

  Widget _loadingCard({double height = 210}) => Container(
        height: height,
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _border),
        ),
        alignment: Alignment.center,
        child: const SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
              strokeWidth: 2.2, color: Color(0xFF1FE276)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final horizontal =
        media.size.width > 640 ? (media.size.width - 600) / 2 : 20.0;

    return MediaQuery(
      data: media.copyWith(
          textScaler: media.textScaler.clamp(maxScaleFactor: 1.35)),
      child: Scaffold(
        backgroundColor: _background,
        bottomNavigationBar: const NavBarWidget(selectPageIndex: 3),
        body: SafeArea(
          child: FutureBuilder<List<Training>>(
            future: _future,
            builder: (context, snapshot) {
              final all = snapshot.data ?? const <Training>[];
              final now = DateTime.now();
              final visible = all.where(_matches).toList()
                ..sort((a, b) => _compareEvents(a, b, now));
              final upcoming = visible
                  .where(
                      (training) => training.startsAt?.isBefore(now) == false)
                  .toList();
              return RefreshIndicator(
                onRefresh: _refresh,
                color: FlutterFlowTheme.of(context).primary,
                backgroundColor: _surface,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 110),
                  children: [
                    CoachSectionSwitcher(
                      selected: CoachSection.events,
                      onSelected: _selectSection,
                    ),
                    const SizedBox(height: 22),
                    TourAnchor(
                      id: 'events-page',
                      child: Text(context.uiText('Upcoming activities'),
                          style: _text(size: 21, weight: FontWeight.w700)),
                    ),
                    const SizedBox(height: 10),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      _loadingCard(height: 180)
                    else if (upcoming.isNotEmpty)
                      SizedBox(
                        height: 180,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: upcoming.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 12),
                          itemBuilder: (_, index) =>
                              _upcomingCard(upcoming[index]),
                        ),
                      ),
                    const SizedBox(height: 25),
                    Row(
                      children: [
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: _searching
                                ? TextField(
                                    key: const ValueKey('event-search-input'),
                                    controller: _searchController,
                                    autofocus: true,
                                    onChanged: (value) =>
                                        setState(() => _query = value),
                                    textInputAction: TextInputAction.search,
                                    style: _text(size: 14),
                                    decoration: InputDecoration(
                                      hintText: context.uiText(
                                          'Search events, hosts, workouts…'),
                                      hintStyle: _text(size: 12, color: _muted),
                                      isDense: true,
                                      filled: true,
                                      fillColor: _surface,
                                      prefixIcon: const Icon(
                                          Icons.search_rounded,
                                          color: _muted,
                                          size: 20),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide:
                                            const BorderSide(color: _border),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide:
                                            const BorderSide(color: _border),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: BorderSide(
                                            color: FlutterFlowTheme.of(context)
                                                .primary),
                                      ),
                                    ),
                                  )
                                : Align(
                                    key: const ValueKey('event-list-title'),
                                    alignment: Alignment.centerLeft,
                                    child: Text(context.uiText('Events'),
                                        style: _text(
                                            size: 22, weight: FontWeight.w700)),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          key: const ValueKey('event-search-toggle'),
                          tooltip: context.uiText('Search events'),
                          onPressed: _toggleSearch,
                          icon: Icon(
                            _searching
                                ? Icons.close_rounded
                                : Icons.search_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      key: const ValueKey('event-scope-tabs'),
                      children:
                          const ['Discover', 'Joined', 'Created'].map((scope) {
                        final selected = scope == _scope;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                                right: scope == 'Created' ? 0 : 8),
                            child: ChoiceChip(
                              key: ValueKey('event-scope-$scope'),
                              label: SizedBox(
                                width: double.infinity,
                                child: Text(context.uiText(scope), textAlign: TextAlign.center),
                              ),
                              selected: selected,
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _scope = scope),
                              selectedColor:
                                  FlutterFlowTheme.of(context).primary,
                              backgroundColor: _surface,
                              side: BorderSide(
                                  color: selected
                                      ? FlutterFlowTheme.of(context).primary
                                      : _border),
                              labelStyle: _text(
                                size: 11,
                                color:
                                    selected ? const Color(0xFF080808) : _muted,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 42,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _filters.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, index) {
                          final value = _filters[index];
                          final selected = value == _filter;
                          return ChoiceChip(
                            key: ValueKey('event-filter-$value'),
                            label: Text(context.uiText(value)),
                            selected: selected,
                            onSelected: (_) => setState(() => _filter = value),
                            showCheckmark: false,
                            selectedColor: FlutterFlowTheme.of(context).primary,
                            backgroundColor: _surface,
                            side: BorderSide(
                                color: selected
                                    ? FlutterFlowTheme.of(context).primary
                                    : _border),
                            labelStyle: _text(
                              size: 12,
                              color:
                                  selected ? const Color(0xFF080808) : _muted,
                              weight: FontWeight.w600,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      _loadingCard(height: 300)
                    else if (snapshot.hasError)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 50),
                        child: Text(
                          context.uiText(
                              'Events could not load. Pull down to retry.'),
                          textAlign: TextAlign.center,
                          style: _text(color: _muted),
                        ),
                      )
                    else if (all.isEmpty)
                      _noEventsYet()
                    else if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 50),
                        child: Text(
                          _query.trim().isNotEmpty
                              ? context.uiText(
                                  'No events match “{0}”.', [_query.trim()])
                              : context.uiText('No events match this filter.'),
                          textAlign: TextAlign.center,
                          style: _text(color: _muted),
                        ),
                      )
                    else
                      ...visible.asMap().entries.map(
                            (entry) => _eventCard(entry.value, entry.key),
                          ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

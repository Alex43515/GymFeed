import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '/flutter_flow/app_localization.dart';
import '/workout/guides/exercise_guide.dart' show exerciseGuideKey;
import '/workout/routines/workout_routine_models.dart';
import '/workout/routines/workout_routine_store.dart';
import '/workout/routines/workout_units.dart';
import 'exercise_progress.dart';

const _bg = Color(0xFF090909);
const _surface = Color(0xFF151515);
const _border = Color(0xFF292929);
const _muted = Color(0xFF9A9A9A);
const _green = Color(0xFF1FE276);

TextStyle _text(double size,
        {Color color = Colors.white, FontWeight weight = FontWeight.w400}) =>
    TextStyle(
        fontFamily: 'Poppins',
        fontSize: size,
        color: color,
        fontWeight: weight,
        height: 1.35);

BoxDecoration get _card => BoxDecoration(
      color: _surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _border),
    );

Future<void> openExerciseProgress(BuildContext context, String exerciseName) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'exercise-progress'),
      builder: (_) => ExerciseProgressWidget(exerciseName: exerciseName),
    ));

String exerciseRecordValue(
        ExerciseRecordKind kind, double value, WorkoutWeightUnit unit) =>
    switch (kind) {
      ExerciseRecordKind.weight ||
      ExerciseRecordKind.oneRepMax =>
        _weight(value, unit),
      ExerciseRecordKind.reps => '${value.round()}',
      ExerciseRecordKind.time => workoutMinutesLabel(value.round()),
    };

String _weight(double kilograms, WorkoutWeightUnit unit) {
  // One decimal is enough to read; stored values keep their precision.
  final rounded = (unit.fromKg(kilograms) * 10).round() / 10;
  return '${formatWorkoutNumber(rounded)} ${unit.name}';
}

Widget _scaffold(BuildContext context, String title, Widget body) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
          textScaler:
              MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3)),
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          surfaceTintColor: Colors.transparent,
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
          title: Text(title, style: _text(16, weight: FontWeight.w700)),
        ),
        body: SafeArea(top: false, child: body),
      ),
    );

/// Every exercise that has a completed set, most recent first.
class WorkoutProgressWidget extends StatefulWidget {
  const WorkoutProgressWidget({super.key});

  @override
  State<WorkoutProgressWidget> createState() => _WorkoutProgressWidgetState();
}

class _WorkoutProgressWidgetState extends State<WorkoutProgressWidget> {
  List<(String, List<ExerciseSession>)>? _exercises;
  WorkoutWeightUnit _unit = WorkoutWeightUnit.lb;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final unit = await WorkoutRoutineStore.loadWeightUnit();
    final history = await WorkoutRoutineStore.loadHistory();
    final names = <String, String>{};
    for (final workout in history) {
      for (final exercise in workout.exercises) {
        if (exercise.sets.any((set) => set.completed)) {
          names.putIfAbsent(
              exerciseGuideKey(exercise.name), () => exercise.name);
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _unit = unit;
      _exercises = [
        for (final name in names.values) (name, exerciseSessions(history, name))
      ];
    });
  }

  String _best(BuildContext context, List<ExerciseSession> sessions) {
    final latest = sessions.last;
    if (latest.isTimed) {
      return workoutMinutesLabel(
          sessions.map((session) => session.topSeconds).reduce(math.max));
    }
    final weight = sessions.map((s) => s.topWeight).reduce(math.max);
    return weight > 0
        ? _weight(weight, _unit)
        : context.uiText(
            '{0} reps', [sessions.map((s) => s.topReps).reduce(math.max)]);
  }

  @override
  Widget build(BuildContext context) {
    final exercises = _exercises;
    return _scaffold(
      context,
      context.uiText('Exercise progress'),
      exercises == null
          ? const Center(child: CircularProgressIndicator(color: _green))
          : exercises.isEmpty
              ? Center(
                  child: Text(
                      context.uiText('Completed workouts will appear here.'),
                      style: _text(13, color: _muted)))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  itemCount: exercises.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final (name, sessions) = exercises[index];
                    return InkWell(
                      key: ValueKey('progress-exercise-$name'),
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => openExerciseProgress(context, name),
                      child: Container(
                        padding: const EdgeInsets.all(15),
                        decoration: _card,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name,
                                      style:
                                          _text(14, weight: FontWeight.w700)),
                                  Text(
                                      context.uiText(
                                          'Workouts: {0}', [sessions.length]),
                                      style: _text(11, color: _muted)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(context.uiText('Best'),
                                    style: _text(10, color: _muted)),
                                Text(_best(context, sessions),
                                    style: _text(14, weight: FontWeight.w700)),
                              ],
                            ),
                            const Icon(Icons.chevron_right_rounded,
                                color: _muted),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

enum _Metric { weight, oneRepMax, volume, reps, totalReps, time }

class ExerciseProgressWidget extends StatefulWidget {
  const ExerciseProgressWidget({super.key, required this.exerciseName});

  final String exerciseName;

  @override
  State<ExerciseProgressWidget> createState() => _ExerciseProgressWidgetState();
}

class _ExerciseProgressWidgetState extends State<ExerciseProgressWidget> {
  List<ExerciseSession>? _sessions;
  List<_Metric> _metrics = const [];
  _Metric _metric = _Metric.weight;
  WorkoutWeightUnit _unit = WorkoutWeightUnit.lb;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final unit = await WorkoutRoutineStore.loadWeightUnit();
    final all = exerciseSessions(
        await WorkoutRoutineStore.loadHistory(), widget.exerciseName);
    // Minutes and kilograms cannot share a chart: follow the latest session.
    final sessions = all.isEmpty
        ? all
        : all.where((s) => s.isTimed == all.last.isTimed).toList();
    final metrics = sessions.isEmpty
        ? const <_Metric>[]
        : sessions.last.isTimed
            ? const [_Metric.time]
            : sessions.any((s) => s.topWeight > 0)
                ? [
                    _Metric.weight,
                    if (sessions.any((s) => s.oneRepMax > 0)) _Metric.oneRepMax,
                    _Metric.volume,
                  ]
                : const [_Metric.reps, _Metric.totalReps];
    if (!mounted) return;
    setState(() {
      _unit = unit;
      _sessions = sessions;
      _metrics = metrics;
      if (metrics.isNotEmpty) _metric = metrics.first;
    });
  }

  String _label(_Metric metric) => context.uiText(switch (metric) {
        _Metric.weight => 'Top weight',
        _Metric.oneRepMax => 'Est. 1RM',
        _Metric.volume => 'Volume',
        _Metric.reps => 'Most reps',
        _Metric.totalReps => 'Total reps',
        _Metric.time => 'Longest time',
      });

  double _value(_Metric metric, ExerciseSession session) => switch (metric) {
        _Metric.weight => _unit.fromKg(session.topWeight),
        _Metric.oneRepMax => _unit.fromKg(session.oneRepMax),
        _Metric.volume => _unit.fromKg(session.volume),
        _Metric.reps => session.topReps.toDouble(),
        _Metric.totalReps => session.totalReps.toDouble(),
        _Metric.time => session.topSeconds / 60,
      };

  String _format(_Metric metric, double value) {
    final number = metric == _Metric.volume
        ? '${value.round()}'
        : formatWorkoutNumber((value * 10).round() / 10);
    return switch (metric) {
      _Metric.reps || _Metric.totalReps => number,
      _Metric.time => '$number min',
      _ => '$number ${_unit.name}',
    };
  }

  String _date(DateTime date) =>
      MaterialLocalizations.of(context).formatShortMonthDay(date.toLocal());

  /// Sessions that have a value for the chosen metric; a set of 15 reps, for
  /// example, has no 1RM estimate and must not be drawn as zero.
  List<ExerciseSession> get _plotted => _sessions!
      .where((session) => _value(_metric, session) > 0)
      .toList(growable: false);

  Widget _tile(_Metric metric) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: _card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_label(metric),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _text(10, color: _muted)),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                    _format(
                        metric,
                        _sessions!
                            .map((session) => _value(metric, session))
                            .reduce(math.max)),
                    style: _text(16, weight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      );

  Widget _chart(List<ExerciseSession> sessions) {
    final values = sessions.map((s) => _value(_metric, s)).toList();
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final pad = high == low ? math.max(1.0, high * .1) : (high - low) * .2;
    // Real time on the axis, so a month without training looks like one.
    double x(ExerciseSession session) =>
        session.date.difference(sessions.first.date).inMinutes / 1440;
    final lastX = math.max(x(sessions.last), .01);
    return LineChart(
      key: const ValueKey('exercise-progress-chart'),
      LineChartData(
        minX: -lastX * .04,
        maxX: lastX * 1.04,
        minY: math.max(0, low - pad),
        maxY: high + pad,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: Color(0xFF242424), strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 38,
              // The padded edges are not round numbers, so they stay unlabelled.
              getTitlesWidget: (value, meta) =>
                  value == meta.min || value == meta.max
                      ? const SizedBox.shrink()
                      : Text(formatWorkoutNumber((value * 10).round() / 10),
                          style: _text(10, color: _muted)),
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchSpotThreshold: 28,
          getTouchedSpotIndicator: (_, indexes) => [
            for (final _ in indexes)
              TouchedSpotIndicatorData(
                const FlLine(color: Color(0xFF5A5A5A), strokeWidth: 1),
                FlDotData(
                    getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                        radius: 6,
                        color: _green,
                        strokeWidth: 2,
                        strokeColor: _surface)),
              ),
          ],
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipColor: (_) => const Color(0xFF2A2A2A),
            getTooltipItems: (spots) => [
              for (final spot in spots)
                LineTooltipItem(
                  '${_format(_metric, spot.y)}\n',
                  _text(13, weight: FontWeight.w700),
                  children: [
                    TextSpan(
                        text: _date(sessions[spot.spotIndex].date),
                        style: _text(10, color: const Color(0xFFC2C2C2))),
                  ],
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (final (index, session) in sessions.indexed)
                FlSpot(x(session), values[index]),
            ],
            color: _green,
            barWidth: 2,
            isStrokeCapRound: true,
            dotData: FlDotData(
                getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                    radius: 4,
                    color: _green,
                    strokeWidth: 2,
                    strokeColor: _surface)),
          ),
        ],
      ),
    );
  }

  String _setLabel(CompletedSet set) {
    final effort = workoutEffortLabel(set.effort);
    final result = set.isTimed
        ? workoutMinutesLabel(set.durationSeconds!)
        : set.weightKg > 0
            ? '${_weight(set.weightKg, _unit)} × ${set.reps}'
            : context.uiText('{0} reps', [set.reps]);
    return effort == null ? result : '$result · ${context.uiText(effort)}';
  }

  @override
  Widget build(BuildContext context) {
    final sessions = _sessions;
    if (sessions == null) {
      return _scaffold(context, widget.exerciseName,
          const Center(child: CircularProgressIndicator(color: _green)));
    }
    if (sessions.isEmpty) {
      return _scaffold(
        context,
        widget.exerciseName,
        Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
                context.uiText(
                    'Finish a workout with this exercise to see your progress.'),
                textAlign: TextAlign.center,
                style: _text(13, color: _muted)),
          ),
        ),
      );
    }
    final plotted = _plotted;
    return _scaffold(
      context,
      widget.exerciseName,
      ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          Text(context.uiText('Your best'),
              style: _text(13, weight: FontWeight.w700)),
          const SizedBox(height: 9),
          Row(children: [
            for (final (index, metric) in _metrics.indexed) ...[
              if (index > 0) const SizedBox(width: 9),
              _tile(metric),
            ],
          ]),
          const SizedBox(height: 20),
          if (_metrics.length > 1) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final metric in _metrics)
                  ChoiceChip(
                    key: ValueKey('progress-metric-${metric.name}'),
                    label: Text(_label(metric)),
                    selected: metric == _metric,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _metric = metric),
                    backgroundColor: _surface,
                    selectedColor: _green,
                    side: const BorderSide(color: _border),
                    labelStyle: _text(11,
                        color: metric == _metric ? _bg : _muted,
                        weight: FontWeight.w600),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            decoration: _card,
            child: plotted.length < 2
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 34),
                    child: Text(
                        context.uiText(
                            'The chart appears after two workouts with this exercise.'),
                        textAlign: TextAlign.center,
                        style: _text(12, color: _muted)),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                          '${context.uiText('Last time')}: ${_format(_metric, _value(_metric, plotted.last))}',
                          style: _text(12, weight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      SizedBox(height: 190, child: _chart(plotted)),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_date(plotted.first.date),
                              style: _text(10, color: _muted)),
                          Text(_date(plotted.last.date),
                              style: _text(10, color: _muted)),
                        ],
                      ),
                    ],
                  ),
          ),
          if (_metrics.contains(_Metric.oneRepMax)) ...[
            const SizedBox(height: 8),
            Text(
                context.uiText(
                    'Est. 1RM is the weight you could probably lift once, estimated from sets of up to 12 reps.'),
                style: _text(10, color: _muted)),
          ],
          const SizedBox(height: 22),
          Text(context.uiText('All workouts'),
              style: _text(13, weight: FontWeight.w700)),
          for (final session in sessions.reversed)
            Container(
              margin: const EdgeInsets.only(top: 9),
              padding: const EdgeInsets.all(14),
              decoration: _card,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                      width: 74,
                      child: Text(_date(session.date),
                          style: _text(11, color: _muted))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final set in session.sets)
                          Text(_setLabel(set),
                              textAlign: TextAlign.end,
                              style: _text(12, weight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

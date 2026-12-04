import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '/backend/supabase/repositories/coach_activity_repository.dart';

typedef BodyScanHistoryLoader = Future<List<BodyScanEntry>> Function(
    int offset, int limit);

class BodyScanHistoryWidget extends StatefulWidget {
  const BodyScanHistoryWidget({super.key, this.loader});
  final BodyScanHistoryLoader? loader;
  @override
  State<BodyScanHistoryWidget> createState() => _BodyScanHistoryWidgetState();
}

class _BodyScanHistoryWidgetState extends State<BodyScanHistoryWidget> {
  final _scans = <BodyScanEntry>[];
  bool _loading = false, _more = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await (widget.loader?.call(_scans.length, 25) ??
          CoachActivityRepository().bodyScans(offset: _scans.length));
      if (!mounted) return;
      setState(() {
        _scans.addAll(rows);
        _more = rows.length == 25;
      });
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Could not load your scans. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _metric(BodyScanEntry scan, String key, String unit) {
    final value = scan.result[key];
    return value is num ? '${value.toStringAsFixed(1)}$unit' : '—';
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: Theme.of(context).copyWith(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF090909),
            appBarTheme: const AppBarTheme(
                backgroundColor: Color(0xFF090909),
                foregroundColor: Colors.white)),
        child: Scaffold(
          appBar: AppBar(title: const Text('Body scan history')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            const Text(
                'Open any saved scan to see its full report. Photo-based AI estimates are not medical measurements.',
                style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 16),
            if (_scans.isEmpty && !_loading && _error == null)
              const Text('No saved body scans yet.',
                  style: TextStyle(color: Colors.white)),
            for (var i = 0; i < _scans.length; i++)
              Card(
                color: const Color(0xFF161616),
                child: ListTile(
                  key: ValueKey('body-scan-${_scans[i].id}'),
                  title: Text(
                      '${DateFormat.yMMMd().add_jm().format(_scans[i].createdAt)}${i == 0 ? ' · Latest' : ''}',
                      style: const TextStyle(color: Colors.white)),
                  subtitle: Text(
                      'Body fat: ${_metric(_scans[i], 'body_fat', '%')} · Weight: ${_metric(_scans[i], 'weight_kg', ' kg')}\nLean mass: ${_metric(_scans[i], 'lean_mass_kg', ' kg')}',
                      style: const TextStyle(color: Colors.white70)),
                  trailing:
                      const Icon(Icons.chevron_right, color: Color(0xFF1FE276)),
                  onTap: () => Navigator.of(context).pop(_scans[i]),
                ),
              ),
            if (_loading)
              const Center(
                  child: CircularProgressIndicator(color: Color(0xFF1FE276))),
            if (_error != null) ...[
              Text(_error!, style: const TextStyle(color: Colors.white)),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ] else if (_more && !_loading)
              TextButton(
                  onPressed: _load, child: const Text('Load more scans')),
          ]),
        ),
      );
}

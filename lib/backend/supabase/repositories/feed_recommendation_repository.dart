import '/backend/supabase/supabase.dart';
import '/custom_code/widgets/feed_watch_progress.dart';

/// Captures the signed-in viewer so a pending playback cannot be attributed to
/// the next account on a shared device.
FeedWatchCallback? recommendationWatch({
  String? postId,
  String? trainingId,
}) {
  final client = supabase;
  final viewer = client.auth.currentUser?.id;
  if (viewer == null) return null;
  return (watchedMs, durationMs, skipped) async {
    if (client.auth.currentUser?.id != viewer) return;
    try {
      await client.rpc('record_feed_video_watch', params: {
        'p_post_id': postId,
        'p_training_id': trainingId,
        'p_watched_ms': watchedMs,
        'p_duration_ms': durationMs,
        'p_skipped': skipped,
      });
    } catch (_) {
      // Logging is best effort, including on releases before the migration.
    }
  };
}

bool recommendationRpcMissing(Object error) =>
    error is PostgrestException && error.code == 'PGRST202';

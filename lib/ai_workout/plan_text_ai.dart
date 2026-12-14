import 'package:flutter/foundation.dart' show debugPrint;

import '/backend/supabase/ai_service.dart';

typedef PlanTextAiCall = Future<String?> Function(
    List<Map<String, dynamic>> messages, int maxTokens);

/// Fills [missing] in small parallel batches while a plan is being created.
/// Items without a usable answer are asked for once more, so one bad answer
/// costs neither the plan nor the rest of the texts. Never call this from a
/// screen: opening a meal or an exercise must not start a paid request.
Future<Map<String, V>> fillPlanTexts<T, V>({
  required Map<String, T> missing,
  required int batchSize,
  required Future<Map<String, V>> Function(List<T> batch) ask,
}) async {
  final found = <String, V>{};
  for (var attempt = 0; attempt < 2; attempt++) {
    final open = [
      for (final entry in missing.entries)
        if (!found.containsKey(entry.key)) entry.value
    ];
    final results = await Future.wait([
      for (var start = 0; start < open.length; start += batchSize)
        () async {
          try {
            return await ask(open.skip(start).take(batchSize).toList())
                .timeout(const Duration(seconds: 45));
          } catch (error) {
            debugPrint('Plan texts unavailable: $error');
            return <String, V>{};
          }
        }(),
    ]);
    results.forEach(found.addAll);
  }
  return found;
}

/// One JSON request for plan texts (exercise guides, recipes), with the same
/// provider order as the plan itself.
Future<String?> askPlanTextAi(
    List<Map<String, dynamic>> messages, int maxTokens) async {
  final ai = AiService();
  try {
    final result = await ai.openAiChat(
      messages,
      model: await ai.openAiModelFor(AiFeature.starterPlan),
      maxTokens: maxTokens,
      temperature: 0.2,
      jsonObject: true,
    );
    if (result != null && result.trim().isNotEmpty) return result;
  } catch (error) {
    debugPrint('Plan text provider failed, using fallback: $error');
  }
  return ai.geminiChat(messages,
      maxTokens: maxTokens, temperature: 0.2, jsonObject: true);
}

/// Trimmed, non-empty strings without list markers: screens add their own.
List<String> planTextList(dynamic raw,
        {required int limit, required int maxLength}) =>
    raw is! List
        ? const []
        : raw
            .whereType<String>()
            .map((text) =>
                text.trim().replaceFirst(RegExp(r'^(\d+[.)]|[-•])\s+'), ''))
            .where((text) => text.isNotEmpty && text.length <= maxLength)
            .take(limit)
            .toList(growable: false);

String stripJsonFence(String raw) => raw
    .trim()
    .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
    .replaceFirst(RegExp(r'\s*```$'), '');

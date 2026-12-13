import 'package:flutter/foundation.dart' show debugPrint;

import '/backend/supabase/ai_service.dart';

typedef PlanTextAiCall = Future<String?> Function(
    List<Map<String, dynamic>> messages, int maxTokens);

/// One short JSON request for plan texts (exercise guides, recipes), with the
/// same provider order as the plan itself.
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

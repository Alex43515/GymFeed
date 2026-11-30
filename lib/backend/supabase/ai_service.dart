import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '/backend/supabase/supabase.dart';

enum AiFeature {
  aiCoach('ai_coach'),
  equipmentScan('equipment_scan'),
  bodyScan('body_scan'),
  foodScan('food_scan'),
  starterPlan('starter_plan'),
  liveCoach('live_coach');

  const AiFeature(this.key);
  final String key;
}

/// All AI calls go through the `ai-proxy` Edge Function, which holds the OpenAI
/// and Gemini keys server-side. `functions.invoke` attaches the caller's Supabase
/// JWT automatically, so only signed-in users can spend against the keys.
///
/// Replaces:
///   - lib/backend/gemini/gemini.dart (hardcoded Gemini key, retired 1.5 models)
///   - the OpenAI groups in lib/backend/api_requests/api_calls.dart (hardcoded key)
class AiService {
  AiService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;
  SupabaseClient get _db => _client ?? supabase;
  static const String _geminiTextModel = 'gemini-3.6-flash';
  // Vision is only the fallback for the Coach scanners. Flash-Lite is the
  // lowest-cost current GA Gemini model and is more than capable of the small
  // structured extraction payloads used here.
  static const String _geminiVisionModel = 'gemini-3.5-flash-lite';
  static const defaultOpenAiModel = 'gpt-6-luna';
  static const defaultEquipmentModel = 'gpt-6.2-sol';

  /// Read the current assignment on every new call so edits apply to open apps.
  /// Keep the scan or plan usable if the setting cannot be fetched.
  Future<String> openAiModelFor(AiFeature feature) async {
    try {
      final row = await _db
          .from('ai_model_settings')
          .select('model')
          .eq('feature', feature.key)
          .maybeSingle()
          .timeout(const Duration(seconds: 3));
      final model = row?['model'];
      if (model is String && model.trim().isNotEmpty) return model.trim();
      // Internal builds work before the additive Live Coach setting migration.
      // Until its own row exists, inherit the remotely configurable Coach model.
      if (feature == AiFeature.liveCoach) {
        return openAiModelFor(AiFeature.aiCoach);
      }
    } catch (_) {
      debugPrint(
          'AI model setting unavailable for ${feature.key}; using the default.');
    }
    return feature == AiFeature.equipmentScan
        ? defaultEquipmentModel
        : defaultOpenAiModel;
  }

  Future<Map<String, dynamic>> _invoke(
      String path, Map<String, dynamic> body) async {
    final res = await _db.functions.invoke('ai-proxy/$path', body: body);
    final data = res.data;
    if (res.status >= 400) {
      throw Exception('ai-proxy $path failed (${res.status}): $data');
    }
    if (data is Map<String, dynamic>) return data;
    if (data is String && data.isNotEmpty) {
      return jsonDecode(data) as Map<String, dynamic>;
    }
    return const {};
  }

  // --------------------------------------------------------------- Gemini

  Future<String?> geminiGenerateText(String prompt) async {
    final json = await _invoke(
      'gemini/v1beta/models/$_geminiTextModel:generateContent',
      {
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
      },
    );
    return _geminiText(json);
  }

  /// OpenAI-style chat input rendered through Gemini. This is used as the
  /// resilient fallback for long-running premium plan generation.
  Future<String?> geminiChat(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool jsonObject = false,
    Map<String, dynamic>? jsonSchema,
  }) async {
    final system = messages
        .where((message) => message['role'] == 'system')
        .map((message) => message['content']?.toString() ?? '')
        .where((content) => content.isNotEmpty)
        .join('\n\n');
    final contents = messages
        .where((message) => message['role'] != 'system')
        .map((message) => {
              'role': message['role'] == 'assistant' ? 'model' : 'user',
              'parts': [
                {'text': message['content']?.toString() ?? ''}
              ],
            })
        .toList();
    final json = await _invoke(
      'gemini/v1beta/models/${model ?? _geminiTextModel}:generateContent',
      {
        if (system.isNotEmpty)
          'system_instruction': {
            'parts': [
              {'text': system}
            ]
          },
        'contents': contents,
        'generationConfig': {
          if (maxTokens != null) 'maxOutputTokens': maxTokens,
          if (temperature != null) 'temperature': temperature,
          if (jsonObject || jsonSchema != null)
            'responseMimeType': 'application/json',
          if (jsonSchema != null) 'responseJsonSchema': jsonSchema,
        },
      },
    );
    return _geminiText(json);
  }

  Future<String?> geminiTextFromImage(
    String prompt, {
    Uint8List? imageBytes,
    String? imageBase64,
    String mimeType = 'image/jpeg',
    String? model,
    int? maxTokens,
    bool jsonObject = false,
  }) async {
    final b64 =
        imageBase64 ?? (imageBytes != null ? base64Encode(imageBytes) : null);
    if (b64 == null) {
      throw ArgumentError(
          'geminiTextFromImage requires imageBytes or imageBase64');
    }
    final json = await _invoke(
      'gemini/v1beta/models/${model ?? _geminiVisionModel}:generateContent',
      {
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {'mime_type': mimeType, 'data': b64}
              }
            ]
          }
        ],
        'generationConfig': {
          if (maxTokens != null) 'maxOutputTokens': maxTokens,
          if (jsonObject) 'responseMimeType': 'application/json',
        },
      },
    );
    return _geminiText(json);
  }

  // --------------------------------------------------------------- OpenAI

  /// Read binary audio directly: functions_client v2 tries to UTF-8 decode
  /// audio/mpeg. The request still uses our authenticated proxy, never an
  /// OpenAI key. A short-lived HTTP client is closed on timeout/cancellation.
  Future<Uint8List> openAiSpeech(
    String text, {
    required http.Client httpClient,
  }) async {
    if (text.trim().isEmpty || text.length > 280) {
      throw ArgumentError('Invalid speech length');
    }
    var session = _db.auth.currentSession;
    if (session == null) throw StateError('Sign in to use the AI voice');
    if ((session.expiresAt ?? 0) <=
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + 15) {
      session =
          (await _db.auth.refreshSession().timeout(const Duration(seconds: 3)))
              .session;
    }
    if (session == null) throw StateError('Voice session expired');
    final response = await httpClient.post(
      Uri.parse(
          '${SupaFlow.supabaseUrl}/functions/v1/ai-proxy/openai/v1/audio/speech'),
      headers: {
        'apikey': SupaFlow.supabaseKey,
        'Authorization': 'Bearer ${session.accessToken}',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': 'gpt-4o-mini-tts',
        'voice': 'cedar',
        'input': text,
        'instructions':
            'Speak with a natural, refined British Received Pronunciation accent, like a warm gentleman with dry understated wit. Calm, conversational, lightly amused; never robotic, exaggerated, shouting or cruel. Deliver the practical advice clearly before the joke. Speak exactly the supplied words; do not add commentary.',
        'response_format': 'mp3',
        'speed': 1.0,
      }),
    );
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 ||
        !type.startsWith('audio/') ||
        response.bodyBytes.isEmpty ||
        response.bodyBytes.length > 1024 * 1024) {
      throw StateError('AI voice unavailable (${response.statusCode})');
    }
    return response.bodyBytes;
  }

  /// messages: [{'role': 'user', 'content': '...'}, ...]
  Future<String?> openAiChat(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    String? reasoningEffort,
    bool jsonObject = false,
    Map<String, dynamic>? jsonSchema,
  }) async {
    final selectedModel = model ?? defaultOpenAiModel;
    final isGpt6 = selectedModel.startsWith('gpt-6');
    final usesReasoningParameters = isGpt6 ||
        selectedModel.startsWith('gpt-5') ||
        selectedModel.startsWith('o1') ||
        selectedModel.startsWith('o3') ||
        selectedModel.startsWith('o4');
    // Luna defaults to medium reasoning. Keep existing non-reasoning flows
    // explicit and preserve the requested effort for Coach and the other scans.
    final effectiveReasoningEffort = reasoningEffort ??
        (isGpt6
            ? (selectedModel.startsWith('gpt-6-luna') ? 'none' : 'low')
            : null);
    final json = await _invoke(
      'openai/v1/chat/completions',
      {
        'model': selectedModel,
        // Do not opt Coach requests into provider-side stored completions.
        // This does not remove the provider's separate abuse-monitoring retention.
        'store': false,
        'messages': messages,
        if (maxTokens != null && usesReasoningParameters)
          'max_completion_tokens': maxTokens,
        if (maxTokens != null && !usesReasoningParameters)
          'max_tokens': maxTokens,
        // Reasoning models do not accept every sampling parameter supported by
        // GPT-4o models, so keep temperature off those requests.
        if (temperature != null && !usesReasoningParameters)
          'temperature': temperature,
        if (usesReasoningParameters && effectiveReasoningEffort != null)
          'reasoning_effort': effectiveReasoningEffort,
        if (jsonSchema != null)
          'response_format': {
            'type': 'json_schema',
            'json_schema': {
              'name': 'gymfeed_coach_plan',
              'strict': true,
              'schema': jsonSchema,
            },
          }
        else if (jsonObject)
          'response_format': const {'type': 'json_object'},
      },
    );
    final choices = json['choices'];
    if (choices is List && choices.isNotEmpty) {
      return choices.first['message']?['content'] as String?;
    }
    return null;
  }

  /// Sends a public image URL to an OpenAI vision-capable chat model. Keeping
  /// this in [AiService] means the mobile client still talks only to the
  /// authenticated `ai-proxy` Edge Function and never receives provider keys.
  Future<String?> openAiTextFromImage(
    String prompt, {
    required String imageUrl,
    String? model,
    String detail = 'auto',
    int maxTokens = 1200,
    String? reasoningEffort,
    bool jsonObject = true,
  }) {
    return openAiChat(
      [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': prompt},
            {
              'type': 'image_url',
              'image_url': {'url': imageUrl, 'detail': detail},
            },
          ],
        }
      ],
      model: model,
      maxTokens: maxTokens,
      temperature: reasoningEffort == null ? 0.1 : null,
      reasoningEffort: reasoningEffort,
      jsonObject: jsonObject,
    );
  }

  // --------------------------------------------------------------- helpers

  String? _geminiText(Map<String, dynamic> json) {
    final candidates = json['candidates'];
    if (candidates is List && candidates.isNotEmpty) {
      final parts = candidates.first['content']?['parts'];
      if (parts is List && parts.isNotEmpty) {
        return parts.first['text'] as String?;
      }
    }
    return null;
  }
}

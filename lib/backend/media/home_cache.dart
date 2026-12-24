import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The posts Home showed last, so that the next opening is not empty while the
/// server answers. Only for the account that saw them, and only for two days.
class HomeCache {
  const HomeCache();

  static const _key = 'home_first_posts';
  static const _keep = Duration(days: 2);

  Future<void> save(String userId, List<Map<String, dynamic>> rows) async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode({
          'user': userId,
          'at': DateTime.now().millisecondsSinceEpoch,
          'rows': rows,
        }),
      );
    } catch (error) {
      debugPrint('Home was not kept: $error');
    }
  }

  Future<List<Map<String, dynamic>>?> read(String userId) async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(_key);
      if (text == null) return null;
      final kept = jsonDecode(text) as Map<String, dynamic>;
      final age = DateTime.now().millisecondsSinceEpoch - (kept['at'] as int);
      if (kept['user'] != userId || age < 0 || age > _keep.inMilliseconds) {
        return null;
      }
      final rows = (kept['rows'] as List).cast<Map<String, dynamic>>();
      return rows.isEmpty ? null : rows;
    } catch (error) {
      debugPrint('The kept Home could not be read: $error');
      return null;
    }
  }
}

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class PuzzlePersistence {
  static const _k = 'puzzle_save_v1';

  static Future<Map<String, dynamic>?> load() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString(_k);
    if (s == null) return null;
    try {
      return jsonDecode(s) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(Map<String, dynamic> json) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_k, jsonEncode(json));
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_k);
  }
}

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'file_safe.dart';

/// Persists [GameSettings] to a JSON file so the seed and other params
/// survive app restarts.
class SettingsStorage {
  SettingsStorage._();

  /// Constructor for a test double. The default constructor is private, so a
  /// fake in another library could not otherwise subclass this to avoid the
  /// filesystem.
  @visibleForTesting
  SettingsStorage.forTesting();

  static SettingsStorage? _instance;
  static SettingsStorage get instance => _instance ??= SettingsStorage._();

  /// Test-only override for the singleton. Pass `null` to restore the real one.
  @visibleForTesting
  static set instanceForTest(SettingsStorage? storage) =>
      _instance = storage ?? SettingsStorage._();

  String? _cachedPath;

  Future<String> get _filePath async {
    if (_cachedPath != null) return _cachedPath!;
    final dir = await getApplicationDocumentsDirectory();
    _cachedPath = '${dir.path}/settings.json';
    return _cachedPath!;
  }

  Future<void> save(GameSettings settings) async {
    try {
      final path = await _filePath;
      await FileSafe.writeString(File(path), jsonEncode(settings.toJson()));
    } catch (e) {
      debugPrint('Error saving settings: $e');
    }
  }

  Future<GameSettings?> load() async {
    try {
      final path = await _filePath;
      final file = File(path);
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      return GameSettings.fromJson(jsonDecode(content) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Error loading settings: $e');
      return null;
    }
  }
}

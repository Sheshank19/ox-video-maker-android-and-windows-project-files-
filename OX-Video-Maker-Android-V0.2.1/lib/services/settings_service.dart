import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/insertion_mode.dart';

class SettingsService {
  static const _promoPathKey = 'remembered_promo_path';
  static const _modeKey = 'insertion_mode';
  static const _customTimeKey = 'custom_time';
  static const _usePromoKey = 'use_promo';
  static const _qualityKey = 'output_height';
  static const _settingsVersionKey = 'settings_version';

  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  Future<void> migrateDefaultsIfNeeded() async {
    final version = await _prefs.getInt(_settingsVersionKey) ?? 0;
    if (version < 2) {
      await _prefs.setInt(_modeKey, InsertionMode.afterFirstEpisode.index);
      await _prefs.setString(_customTimeKey, '00:00:00');
      await _prefs.setInt(_settingsVersionKey, 2);
    }
  }

  Future<String?> rememberedPromoPath() async {
    final path = await _prefs.getString(_promoPathKey);
    if (path == null || !File(path).existsSync()) return null;
    return path;
  }

  Future<String> storeRememberedPromo(String source) async {
    final dir = await getApplicationSupportDirectory();
    final promoDir = Directory(p.join(dir.path, 'remembered_promo'));
    await promoDir.create(recursive: true);
    final target = p.join(promoDir.path, p.basename(source));
    await File(source).copy(target);
    await _prefs.setString(_promoPathKey, target);
    return target;
  }

  Future<void> clearRememberedPromo() async => _prefs.remove(_promoPathKey);
  Future<void> saveMode(InsertionMode mode) async => _prefs.setInt(_modeKey, mode.index);

  Future<InsertionMode> loadMode() async {
    final index = await _prefs.getInt(_modeKey) ?? 0;
    if (index < 0 || index >= InsertionMode.values.length) {
      return InsertionMode.afterFirstEpisode;
    }
    return InsertionMode.values[index];
  }

  Future<void> saveCustomTime(String value) async => _prefs.setString(_customTimeKey, value);
  Future<String> loadCustomTime() async => await _prefs.getString(_customTimeKey) ?? '00:00:00';
  Future<void> saveUsePromo(bool value) async => _prefs.setBool(_usePromoKey, value);
  Future<bool> loadUsePromo() async => await _prefs.getBool(_usePromoKey) ?? true;
  Future<void> saveOutputHeight(int value) async => _prefs.setInt(_qualityKey, value);
  Future<int> loadOutputHeight() async {
    final value = await _prefs.getInt(_qualityKey) ?? 1080;
    return value == 720 ? 720 : 1080;
  }
}

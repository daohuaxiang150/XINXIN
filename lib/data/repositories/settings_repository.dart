import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/app_settings.dart';

class SettingsRepository {
  SettingsRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<AppSettings> load() async {
    final db = await _database.database;
    final rows = await db.query('settings');
    final values = <String, String>{
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
    final bgFileName = values['bg_file_name'];
    final rawRounds = int.tryParse(values['consolidation_rounds'] ?? '');
    final rawActiveDeck = int.tryParse(values['active_deck_id'] ?? '');
    return AppSettings(
      dailyGoal: int.tryParse(values['daily_goal'] ?? '') ?? 30,
      desiredRetention:
          double.tryParse(values['desired_retention'] ?? '') ?? 0.90,
      consolidationRounds: rawRounds == 2 ? 2 : 3,
      memoryMode: MemoryMode.fromKey(values['memory_mode']),
      activeDeckId: rawActiveDeck,
      autoPronounce: values['auto_pronounce'] != 'false',
      accent: values['accent'] ?? '美',
      haptics: values['haptics'] != 'false',
      renderQuality: RenderQuality.fromKey(values['render_quality']),
      themeMode: AppThemeMode.fromKey(values['theme_mode']),
      lightGradient: LightGradientPreset.fromKey(values['light_gradient_id']),
      backgroundType: BackgroundType.fromKey(values['bg_type']),
      backgroundFileName:
          (bgFileName == null || bgFileName.isEmpty) ? null : bgFileName,
      backgroundScrimOpacity:
          (double.tryParse(values['bg_scrim_opacity'] ?? '') ?? 0.34)
              .clamp(0.0, 0.85),
      backgroundBlurSigma:
          (double.tryParse(values['bg_blur_sigma'] ?? '') ?? 0.0)
              .clamp(0.0, 12.0),
      pauseVideoInPerformance: values['pause_video_in_perf'] != 'false',
    );
  }

  Future<void> save(AppSettings settings) async {
    final db = await _database.database;
    final batch = db.batch();
    final values = <String, String>{
      'daily_goal': '${settings.dailyGoal}',
      'desired_retention': '${settings.desiredRetention}',
      'consolidation_rounds': '${settings.consolidationRounds == 2 ? 2 : 3}',
      'memory_mode': settings.memoryMode.storageKey,
      'active_deck_id': settings.activeDeckId == null
          ? ''
          : '${settings.activeDeckId}',
      'auto_pronounce': '${settings.autoPronounce}',
      'accent': settings.accent,
      'haptics': '${settings.haptics}',
      'render_quality': settings.renderQuality.storageKey,
      'theme_mode': settings.themeMode.storageKey,
      'light_gradient_id': settings.lightGradient.storageKey,
      'bg_type': settings.backgroundType.storageKey,
      'bg_file_name': settings.backgroundFileName ?? '',
      'bg_scrim_opacity': '${settings.backgroundScrimOpacity}',
      'bg_blur_sigma': '${settings.backgroundBlurSigma}',
      'pause_video_in_perf': '${settings.pauseVideoInPerformance}',
    };
    for (final entry in values.entries) {
      batch.insert('settings', {
        'key': entry.key,
        'value': entry.value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/app_settings.dart';
import '../../data/repositories/settings_repository.dart';
import '../services/background_storage_service.dart';

export '../../data/models/app_settings.dart';

enum ReviewSessionMode { standard, difficult }

final selectedTabProvider = NotifierProvider<SelectedTabController, int>(
  SelectedTabController.new,
);

class SelectedTabController extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) {
    if (state == index) return;
    state = index;
  }
}

final reviewSessionModeProvider =
    NotifierProvider<ReviewSessionModeController, ReviewSessionMode>(
      ReviewSessionModeController.new,
    );

class ReviewSessionModeController extends Notifier<ReviewSessionMode> {
  @override
  ReviewSessionMode build() => ReviewSessionMode.standard;

  void enterDifficult() {
    state = ReviewSessionMode.difficult;
  }

  void exitDifficult() {
    state = ReviewSessionMode.standard;
  }

  void toggleDifficult() {
    state = state == ReviewSessionMode.difficult
        ? ReviewSessionMode.standard
        : ReviewSessionMode.difficult;
  }
}

final initialSettingsProvider = Provider<AppSettings>(
  (ref) => const AppSettings(),
);

final dataRevisionProvider = NotifierProvider<DataRevisionController, int>(
  DataRevisionController.new,
);

class DataRevisionController extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state += 1;
}

final appSettingsProvider =
    NotifierProvider<AppSettingsController, AppSettings>(
      AppSettingsController.new,
    );

final hasCustomBackgroundProvider = Provider<bool>((ref) {
  return ref.watch(
    appSettingsProvider.select((settings) => settings.hasCustomBackground),
  );
});

final backgroundFilePathProvider = FutureProvider<String?>((ref) async {
  final fileName = ref.watch(
    appSettingsProvider.select((settings) => settings.backgroundFileName),
  );
  final type = ref.watch(
    appSettingsProvider.select((settings) => settings.backgroundType),
  );
  if (type == BackgroundType.none || fileName == null || fileName.isEmpty) {
    return null;
  }
  final file = await BackgroundStorageService.instance.resolveFile(fileName);
  return file?.path;
});

class AppSettingsController extends Notifier<AppSettings> {
  final SettingsRepository _repository = SettingsRepository();

  @override
  AppSettings build() => ref.read(initialSettingsProvider);

  void _commit(AppSettings value) {
    state = value;
    unawaited(_persist(value));
  }

  Future<void> _persist(AppSettings value) async {
    try {
      await _repository.save(value);
    } catch (_) {
      // Ignore persistence errors in headless widget tests without sqflite.
    }
  }

  void setDailyGoal(int value) {
    _commit(state.copyWith(dailyGoal: value.clamp(1, 2000)));
  }

  void setDesiredRetention(double value) {
    _commit(state.copyWith(desiredRetention: value.clamp(0.80, 0.97)));
  }

  void setConsolidationRounds(int value) {
    _commit(state.copyWith(consolidationRounds: value == 2 ? 2 : 3));
  }

  void setMemoryMode(MemoryMode value) {
    _commit(state.copyWith(memoryMode: value));
  }

  void setActiveDeckId(int? deckId) {
    if (deckId == null) {
      _commit(state.copyWith(clearActiveDeckId: true));
    } else {
      _commit(state.copyWith(activeDeckId: deckId));
    }
  }

  void setAutoPronounce(bool value) {
    _commit(state.copyWith(autoPronounce: value));
  }

  void setAccent(String value) {
    _commit(state.copyWith(accent: value));
  }

  void setHaptics(bool value) {
    _commit(state.copyWith(haptics: value));
  }

  void setRenderQuality(RenderQuality value) {
    _commit(state.copyWith(renderQuality: value));
  }

  void setThemeMode(AppThemeMode value) {
    _commit(state.copyWith(themeMode: value));
  }

  void setLightGradient(LightGradientPreset value) {
    _commit(state.copyWith(lightGradient: value));
  }

  void setCustomBackground({
    required BackgroundType type,
    String? fileName,
  }) {
    if (type == BackgroundType.none || fileName == null || fileName.isEmpty) {
      _commit(
        state.copyWith(
          backgroundType: BackgroundType.none,
          clearBackgroundFile: true,
        ),
      );
      return;
    }
    _commit(
      state.copyWith(
        backgroundType: type,
        backgroundFileName: fileName,
      ),
    );
  }

  void setBackgroundScrimOpacity(double value) {
    _commit(state.copyWith(backgroundScrimOpacity: value.clamp(0.0, 0.85)));
  }

  void setBackgroundBlurSigma(double value) {
    _commit(state.copyWith(backgroundBlurSigma: value.clamp(0.0, 12.0)));
  }

  void setPauseVideoInPerformance(bool value) {
    _commit(state.copyWith(pauseVideoInPerformance: value));
  }

  void replace(AppSettings value) {
    state = value;
  }
}

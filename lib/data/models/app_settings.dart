import 'package:material_ui/material_ui.dart';

enum RenderQuality {
  quality('quality', '质量', '全屏液态玻璃折射 · 清澈水感 + 微色散与流光'),
  balanced('balanced', '均衡', '悬浮层轻毛玻璃 + 轻盈半透卡片 · 稳态 120Hz'),
  performance('performance', '性能', '零模糊零着色器 · 纯净实心卡片满帧省电');

  const RenderQuality(this.storageKey, this.label, this.summary);

  final String storageKey;
  final String label;
  final String summary;

  static RenderQuality fromKey(String? raw) {
    for (final value in RenderQuality.values) {
      if (value.storageKey == raw) return value;
    }
    return RenderQuality.balanced;
  }
}

enum AppThemeMode {
  dark('dark', '深色暗夜'),
  light('light', '浅色流光');

  const AppThemeMode(this.storageKey, this.label);

  final String storageKey;
  final String label;

  bool get isLight => this == AppThemeMode.light;

  static AppThemeMode fromKey(String? raw) {
    for (final value in AppThemeMode.values) {
      if (value.storageKey == raw) return value;
    }
    return AppThemeMode.dark;
  }
}

enum LightGradientPreset {
  mintDawn(
    storageKey: 'mint_dawn',
    label: '薄荷晨曦',
    baseColor: Color(0xFFF6FAF8),
    blobA: Color(0xFFC4F0E1),
    blobB: Color(0xFFCDE5FB),
    blobC: Color(0xFFE3F5EE),
    swatch: [Color(0xFFA6E5D0), Color(0xFFB5D8FA)],
  ),
  auroraMist(
    storageKey: 'aurora_mist',
    label: '极光云霞',
    baseColor: Color(0xFFF9F7FC),
    blobA: Color(0xFFDFD2FA),
    blobB: Color(0xFFFCDCD0),
    blobC: Color(0xFFEBDFF8),
    swatch: [Color(0xFFCBB6F7), Color(0xFFF7C3B0)],
  ),
  skySalt(
    storageKey: 'sky_salt',
    label: '晴空海盐',
    baseColor: Color(0xFFF5F9FC),
    blobA: Color(0xFFC8E3FA),
    blobB: Color(0xFFC9EFEA),
    blobC: Color(0xFFDFEEF9),
    swatch: [Color(0xFFA9D3F7), Color(0xFFA7E3DC)],
  ),
  warmPeach(
    storageKey: 'warm_peach',
    label: '暖雾蜜桃',
    baseColor: Color(0xFFFBF8F4),
    blobA: Color(0xFFFCE0C6),
    blobB: Color(0xFFFAD7E1),
    blobC: Color(0xFFFDF0E2),
    swatch: [Color(0xFFF6C69E), Color(0xFFF4B8C9)],
  );

  const LightGradientPreset({
    required this.storageKey,
    required this.label,
    required this.baseColor,
    required this.blobA,
    required this.blobB,
    required this.blobC,
    required this.swatch,
  });

  final String storageKey;
  final String label;
  final Color baseColor;
  final Color blobA;
  final Color blobB;
  final Color blobC;
  final List<Color> swatch;

  static LightGradientPreset fromKey(String? raw) {
    for (final value in LightGradientPreset.values) {
      if (value.storageKey == raw) return value;
    }
    return LightGradientPreset.mintDawn;
  }
}

enum BackgroundType {
  none('none', '默认渐变'),
  image('image', '自定义图片'),
  video('video', '循环视频');

  const BackgroundType(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static BackgroundType fromKey(String? raw) {
    for (final value in BackgroundType.values) {
      if (value.storageKey == raw) return value;
    }
    return BackgroundType.none;
  }
}

enum MemoryMode {
  enToZh('en_to_zh', '英中', '看英文回忆中文释义'),
  zhToEn('zh_to_en', '中英', '看中文释义回忆英文拼写'),
  listening('listening', '听音', '纯听发音回忆拼写与释义'),
  spelling('spelling', '拼写', '看释义输入拼写并逐字校验');

  const MemoryMode(this.storageKey, this.label, this.description);

  final String storageKey;
  final String label;
  final String description;

  static MemoryMode fromKey(String? raw) {
    for (final value in MemoryMode.values) {
      if (value.storageKey == raw) return value;
    }
    return MemoryMode.enToZh;
  }
}

class AppSettings {
  const AppSettings({
    this.dailyGoal = 30,
    this.desiredRetention = 0.90,
    this.consolidationRounds = 3,
    this.memoryMode = MemoryMode.enToZh,
    this.activeDeckId,
    this.autoPronounce = true,
    this.accent = '美',
    this.haptics = true,
    this.renderQuality = RenderQuality.balanced,
    this.themeMode = AppThemeMode.dark,
    this.lightGradient = LightGradientPreset.mintDawn,
    this.backgroundType = BackgroundType.none,
    this.backgroundFileName,
    this.backgroundScrimOpacity = 0.34,
    this.backgroundBlurSigma = 0.0,
    this.pauseVideoInPerformance = true,
  });

  final int dailyGoal;
  final double desiredRetention;
  final int consolidationRounds;
  final MemoryMode memoryMode;

  /// `null` means review all decks merged; otherwise scopes to a specific deck.
  final int? activeDeckId;
  final bool autoPronounce;
  final String accent;
  final bool haptics;
  final RenderQuality renderQuality;
  final AppThemeMode themeMode;
  final LightGradientPreset lightGradient;
  final BackgroundType backgroundType;
  final String? backgroundFileName;
  final double backgroundScrimOpacity;
  final double backgroundBlurSigma;
  final bool pauseVideoInPerformance;

  bool get hasCustomBackground =>
      backgroundType != BackgroundType.none &&
      backgroundFileName != null &&
      backgroundFileName!.isNotEmpty;

  AppSettings copyWith({
    int? dailyGoal,
    double? desiredRetention,
    int? consolidationRounds,
    MemoryMode? memoryMode,
    int? activeDeckId,
    bool clearActiveDeckId = false,
    bool? autoPronounce,
    String? accent,
    bool? haptics,
    RenderQuality? renderQuality,
    AppThemeMode? themeMode,
    LightGradientPreset? lightGradient,
    BackgroundType? backgroundType,
    String? backgroundFileName,
    bool clearBackgroundFile = false,
    double? backgroundScrimOpacity,
    double? backgroundBlurSigma,
    bool? pauseVideoInPerformance,
  }) {
    return AppSettings(
      dailyGoal: dailyGoal ?? this.dailyGoal,
      desiredRetention: desiredRetention ?? this.desiredRetention,
      consolidationRounds: consolidationRounds ?? this.consolidationRounds,
      memoryMode: memoryMode ?? this.memoryMode,
      activeDeckId: clearActiveDeckId
          ? null
          : (activeDeckId ?? this.activeDeckId),
      autoPronounce: autoPronounce ?? this.autoPronounce,
      accent: accent ?? this.accent,
      haptics: haptics ?? this.haptics,
      renderQuality: renderQuality ?? this.renderQuality,
      themeMode: themeMode ?? this.themeMode,
      lightGradient: lightGradient ?? this.lightGradient,
      backgroundType: backgroundType ?? this.backgroundType,
      backgroundFileName: clearBackgroundFile
          ? null
          : (backgroundFileName ?? this.backgroundFileName),
      backgroundScrimOpacity:
          backgroundScrimOpacity ?? this.backgroundScrimOpacity,
      backgroundBlurSigma: backgroundBlurSigma ?? this.backgroundBlurSigma,
      pauseVideoInPerformance:
          pauseVideoInPerformance ?? this.pauseVideoInPerformance,
    );
  }
}

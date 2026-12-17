import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/render/render_quality.dart';
import '../../core/services/background_storage_service.dart';
import '../../core/services/display_info_service.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_segmented_control.dart';
import '../../core/widgets/hairline.dart';
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/backup/backup_service.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/profile_stats_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/repositories/stats_repository.dart';
import '../library/enrich_flow.dart';
import '../review/memory_mode_sheet.dart';
import 'ai_settings_entry_card.dart';
import 'study_heatmap_card.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage>
    with AutomaticKeepAliveClientMixin<ProfilePage> {
  @override
  bool get wantKeepAlive => true;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1800),
      ),
    );
  }

  String _backupStamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}${two(time.month)}${two(time.day)}_'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}';
  }

  Future<void> _pickCustomBackground(BackgroundType type) async {
    HapticFeedback.selectionClick();
    final isVideo = type == BackgroundType.video;
    final picked = await FilePicker.pickFile(
      dialogTitle: isVideo ? '选择循环背景视频（MP4 / MOV / WEBM）' : '选择背景图片',
      type: isVideo ? FileType.video : FileType.image,
    );
    if (picked == null || !mounted) return;
    try {
      Uint8List? bytes;
      if (picked.path == null || picked.path!.isEmpty) {
        bytes = await picked.readAsBytes();
      }
      final savedName = await BackgroundStorageService.instance.saveBackground(
        sourcePath: picked.path,
        bytes: bytes,
        originalFileName: picked.name,
      );
      if (!mounted) return;
      ref
          .read(appSettingsProvider.notifier)
          .setCustomBackground(type: type, fileName: savedName);
      ref.invalidate(backgroundFilePathProvider);
      _showSnack(isVideo ? '已应用静音循环视频背景' : '已应用自定义图片背景');
    } catch (error) {
      _showSnack('设置背景失败：$error');
    }
  }

  Future<void> _resetBackground() async {
    HapticFeedback.selectionClick();
    await BackgroundStorageService.instance.clearAll();
    if (!mounted) return;
    ref
        .read(appSettingsProvider.notifier)
        .setCustomBackground(type: BackgroundType.none);
    ref.invalidate(backgroundFilePathProvider);
    _showSnack('已恢复默认渐变背景');
  }

  Future<void> _pickMemoryMode() async {
    HapticFeedback.selectionClick();
    final current = ref.read(appSettingsProvider).memoryMode;
    final picked = await showMemoryModeSheet(
      context: context,
      current: current,
    );
    if (picked == null || !mounted) return;
    ref.read(appSettingsProvider.notifier).setMemoryMode(picked);
  }

  Future<void> _exportBackup() async {
    try {
      final bytes = await const BackupService().exportJson();
      final uri = await FilePicker.saveFile(
        fileName: 'xinxin_backup_${_backupStamp(DateTime.now())}.json',
        bytes: bytes,
        mimeType: 'application/json',
        dialogTitle: '导出 XINXIN 全量备份',
      );
      if (uri != null) {
        _showSnack('备份已保存');
      }
    } catch (error) {
      _showSnack('导出失败：$error');
    }
  }

  Future<void> _restoreBackup() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: '选择 XINXIN JSON 备份',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _BackupBusyDialog(message: '正在恢复全部数据…'),
    );
    try {
      final result = await const BackupService().restore(bytes);
      final settings = await SettingsRepository().load();
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ref.read(appSettingsProvider.notifier).replace(settings);
      ref.read(dataRevisionProvider.notifier).bump();
      ref.invalidate(librarySnapshotProvider);
      ref.invalidate(statsSnapshotProvider);
      ref.invalidate(profileStatsProvider);
      _showSnack('恢复完成：${result.words} 个单词 / ${result.revlog} 条复习日志');
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _showSnack('恢复失败：$error');
    }
  }

  Future<void> _showDailyGoalPicker() async {
    final settings = ref.read(appSettingsProvider);
    final value = await showDialog<int>(
      context: context,
      builder: (_) => _DailyGoalInputDialog(current: settings.dailyGoal),
    );
    if (value == null || !mounted) return;
    ref.read(appSettingsProvider.notifier).setDailyGoal(value);
    await LibraryRepository().rebalanceForDailyGoal(
      value,
      deckId: settings.activeDeckId,
    );
    ref.invalidate(librarySnapshotProvider);
    ref.invalidate(statsSnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    _showSnack('每日学习量已调整为 $value 词');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = context.palette;
    final settings = ref.watch(appSettingsProvider);
    final quality = ref.watch(renderQualityProvider);
    final profileStats =
        ref.watch(profileStatsProvider).asData?.value ??
        ProfileStatsSnapshot.empty;

    return ColoredBox(
      color: Colors.transparent,
      child: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 124),
          children: [
            const _ProfileHeader(),
            const SizedBox(height: 16),
            _ProfileStatsHeroCard(stats: profileStats),
            const SizedBox(height: 14),
            StudyHeatmapCard(snapshot: profileStats),
            const SizedBox(height: 22),
            const _SectionLabel(title: '外观与主题'),
            const SizedBox(height: 8),
            _AppearanceSectionCard(
              settings: settings,
              quality: quality,
              onThemeChanged: (mode) {
                HapticFeedback.selectionClick();
                ref.read(appSettingsProvider.notifier).setThemeMode(mode);
              },
              onGradientChanged: (preset) {
                HapticFeedback.selectionClick();
                final notifier = ref.read(appSettingsProvider.notifier);
                if (!settings.themeMode.isLight) {
                  notifier.setThemeMode(AppThemeMode.light);
                }
                notifier.setLightGradient(preset);
              },
              onPickImage: () =>
                  unawaited(_pickCustomBackground(BackgroundType.image)),
              onPickVideo: () =>
                  unawaited(_pickCustomBackground(BackgroundType.video)),
              onResetBackground: () => unawaited(_resetBackground()),
              onScrimChanged: (value) {
                ref
                    .read(appSettingsProvider.notifier)
                    .setBackgroundScrimOpacity(value);
              },
              onBlurChanged: (value) {
                ref
                    .read(appSettingsProvider.notifier)
                    .setBackgroundBlurSigma(value);
              },
              onPauseVideoInPerfChanged: (value) {
                HapticFeedback.selectionClick();
                ref
                    .read(appSettingsProvider.notifier)
                    .setPauseVideoInPerformance(value);
              },
            ),
            const SizedBox(height: 22),
            const _SectionLabel(title: '渲染与液态玻璃画质'),
            const SizedBox(height: 8),
            _RenderQualityCard(
              quality: quality,
              onChanged: (next) {
                HapticFeedback.selectionClick();
                ref.read(renderQualityProvider.notifier).setQuality(next);
              },
            ),
            const SizedBox(height: 22),
            const _SectionLabel(title: '复习设置'),
            const SizedBox(height: 8),
            SquircleCard(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _SettingRow(
                    icon: LucideIcons.target,
                    title: '每日学习量',
                    subtitle: '复习量 + 新学量',
                    trailing: MomoPill(
                      label: '${settings.dailyGoal} 词',
                      color: p.primaryGlow,
                      background: p.primarySoft,
                      borderColor: p.primaryBorder,
                      fontSize: 11,
                      tabular: true,
                    ),
                    onTap: _showDailyGoalPicker,
                  ),
                  const Hairline(indent: 44),
                  _RetentionSetting(
                    value: settings.desiredRetention,
                    onChanged: (value) {
                      ref
                          .read(appSettingsProvider.notifier)
                          .setDesiredRetention(value);
                    },
                  ),
                  const Hairline(indent: 44),
                  _SettingRow(
                    icon: LucideIcons.repeat2,
                    title: '当日巩固轮数',
                    subtitle: '新词与遗忘词在当日连续强化次数',
                    trailing: _TwoWayPillSelector<int>(
                      value: settings.consolidationRounds == 2 ? 2 : 3,
                      options: const [(2, '2 轮'), (3, '3 轮')],
                      onChanged: (value) {
                        HapticFeedback.selectionClick();
                        ref
                            .read(appSettingsProvider.notifier)
                            .setConsolidationRounds(value);
                      },
                    ),
                  ),
                  const Hairline(indent: 44),
                  _SettingRow(
                    icon: memoryModeIcon(settings.memoryMode),
                    title: '默认记忆模式',
                    subtitle: settings.memoryMode.description,
                    trailing: MomoPill(
                      label: settings.memoryMode.label,
                      color: p.primaryGlow,
                      background: p.primarySoft,
                      borderColor: p.primaryBorder,
                      fontSize: 11,
                    ),
                    onTap: _pickMemoryMode,
                  ),
                  const Hairline(indent: 44),
                  _SettingRow(
                    icon: LucideIcons.volume2,
                    title: '自动发音',
                    subtitle: '显示答案时自动朗读单词',
                    trailing: _MomoSwitch(
                      value: settings.autoPronounce,
                      onChanged: (value) {
                        HapticFeedback.selectionClick();
                        ref
                            .read(appSettingsProvider.notifier)
                            .setAutoPronounce(value);
                      },
                    ),
                  ),
                  const Hairline(indent: 44),
                  _SettingRow(
                    icon: LucideIcons.headphones,
                    title: '发音偏好',
                    subtitle: '英/美本地真人双音轨优先，TTS 兜底',
                    trailing: _TwoWayPillSelector<String>(
                      value: settings.accent,
                      options: const [('美', '美音'), ('英', '英音')],
                      onChanged: (value) {
                        HapticFeedback.selectionClick();
                        ref.read(appSettingsProvider.notifier).setAccent(value);
                      },
                    ),
                  ),
                  const Hairline(indent: 44),
                  _SettingRow(
                    icon: LucideIcons.smartphone,
                    title: '触感震动',
                    subtitle: '按压与评分时的轻触反馈',
                    trailing: _MomoSwitch(
                      value: settings.haptics,
                      onChanged: (value) {
                        HapticFeedback.selectionClick();
                        ref
                            .read(appSettingsProvider.notifier)
                            .setHaptics(value);
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            const _SectionLabel(title: 'AI 助手'),
            const SizedBox(height: 8),
            const AiSettingsEntryCard(),
            const SizedBox(height: 22),
            const _SectionLabel(title: '词库与数据安全'),
            const SizedBox(height: 8),
            SquircleCard(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _SettingRow(
                    icon: LucideIcons.wandSparkles,
                    title: '离线词条智能补全',
                    subtitle: '导入 APKG / JSON / CSV 补全音标、词源、例句与双音频',
                    onTap: () => unawaited(runOfflineEnrichFlow(context, ref)),
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: p.textFaint,
                    ),
                  ),
                  const Hairline(indent: 44),
                  _SettingRow(
                    icon: LucideIcons.download,
                    title: '导出全量 JSON 备份',
                    subtitle: '词库 + 分类单元 + 学习进度 + 完整复习日志',
                    onTap: _exportBackup,
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: p.textFaint,
                    ),
                  ),
                  const Hairline(indent: 44),
                  _SettingRow(
                    icon: LucideIcons.upload,
                    title: '从备份文件恢复',
                    subtitle: '选择 JSON 备份并无损恢复全部数据',
                    onTap: _restoreBackup,
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: p.textFaint,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            const _SectionLabel(title: '显示信息'),
            const SizedBox(height: 8),
            const _DisplayInfoCard(),
            const SizedBox(height: 26),
            Center(
              child: Text(
                'XINXIN v1.4.1 · 纯离线学习\n数据仅保存在本机',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.6,
                  color: p.textFaint,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppearanceSectionCard extends StatelessWidget {
  const _AppearanceSectionCard({
    required this.settings,
    required this.quality,
    required this.onThemeChanged,
    required this.onGradientChanged,
    required this.onPickImage,
    required this.onPickVideo,
    required this.onResetBackground,
    required this.onScrimChanged,
    required this.onBlurChanged,
    required this.onPauseVideoInPerfChanged,
  });

  final AppSettings settings;
  final RenderQuality quality;
  final ValueChanged<AppThemeMode> onThemeChanged;
  final ValueChanged<LightGradientPreset> onGradientChanged;
  final VoidCallback onPickImage;
  final VoidCallback onPickVideo;
  final VoidCallback onResetBackground;
  final ValueChanged<double> onScrimChanged;
  final ValueChanged<double> onBlurChanged;
  final ValueChanged<bool> onPauseVideoInPerfChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasCustomBg = settings.hasCustomBackground;

    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.palette, size: 16.5, color: p.primaryGlow),
              const SizedBox(width: 7),
              Text(
                '主题外观',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                settings.themeMode.label,
                style: TextStyle(fontSize: 11.5, color: p.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 11),
          FluidSegmentedControl(
            labels: const ['深色暗夜', '浅色流光'],
            index: settings.themeMode.index,
            height: 38,
            outerRadius: 13,
            inset: 3,
            onChanged: (idx) => onThemeChanged(AppThemeMode.values[idx]),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                '浅色流光色板',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: p.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                settings.lightGradient.label,
                style: TextStyle(fontSize: 11, color: p.textFaint),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              for (var i = 0; i < LightGradientPreset.values.length; i++) ...[
                if (i != 0) const SizedBox(width: 8),
                Expanded(
                  child: _GradientPresetChip(
                    preset: LightGradientPreset.values[i],
                    selected:
                        settings.themeMode.isLight &&
                        settings.lightGradient == LightGradientPreset.values[i],
                    onTap: () =>
                        onGradientChanged(LightGradientPreset.values[i]),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          const Hairline(),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(LucideIcons.image, size: 16, color: p.primaryGlow),
              const SizedBox(width: 7),
              Text(
                '自定义背景',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              MomoPill(
                label: settings.backgroundType.label,
                color: hasCustomBg ? p.primaryGlow : p.textSecondary,
                background: hasCustomBg ? p.primarySoft : p.insetFill,
                borderColor: hasCustomBg ? p.primaryBorder : p.outline,
                fontSize: 10.5,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _BgActionButton(
                  icon: LucideIcons.imagePlus,
                  label: '选择图片',
                  active: settings.backgroundType == BackgroundType.image,
                  onTap: onPickImage,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _BgActionButton(
                  icon: LucideIcons.film,
                  label: '循环视频',
                  active: settings.backgroundType == BackgroundType.video,
                  onTap: onPickVideo,
                ),
              ),
              if (hasCustomBg) ...[
                const SizedBox(width: 8),
                _BgActionButton(
                  icon: LucideIcons.rotateCcw,
                  label: '恢复',
                  active: false,
                  onTap: onResetBackground,
                ),
              ],
            ],
          ),
          if (hasCustomBg) ...[
            const SizedBox(height: 12),
            _InlineSliderRow(
              label: '护眼遮罩浓度',
              valueLabel: '${(settings.backgroundScrimOpacity * 100).round()}%',
              value: settings.backgroundScrimOpacity.clamp(0.0, 0.85),
              min: 0.0,
              max: 0.85,
              onChanged: onScrimChanged,
            ),
            _InlineSliderRow(
              label: quality == RenderQuality.performance
                  ? '背景模糊（性能档关闭）'
                  : '背景高斯模糊',
              valueLabel: settings.backgroundBlurSigma.toStringAsFixed(1),
              value: settings.backgroundBlurSigma.clamp(0.0, 12.0),
              min: 0.0,
              max: 12.0,
              onChanged: quality == RenderQuality.performance
                  ? null
                  : onBlurChanged,
            ),
            if (settings.backgroundType == BackgroundType.video)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '性能档冻结视频首帧省电',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    _MomoSwitch(
                      value: settings.pauseVideoInPerformance,
                      onChanged: onPauseVideoInPerfChanged,
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _GradientPresetChip extends StatelessWidget {
  const _GradientPresetChip({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final LightGradientPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.94,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: ShapeDecoration(
          color: selected ? p.primarySoft : p.insetFill,
          shape: squircleShape(
            radius: 12,
            color: selected ? p.primaryBorder : p.outline,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: preset.swatch,
                ),
                border: Border.all(
                  color: selected ? p.primary : Colors.white.withValues(alpha: 0.6),
                  width: selected ? 1.8 : 1.0,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              preset.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? p.primaryGlow : p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BgActionButton extends StatelessWidget {
  const _BgActionButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.95,
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: active ? p.primarySoft : p.insetFill,
          shape: squircleShape(
            radius: 11,
            color: active ? p.primaryBorder : p.outline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? p.primaryGlow : p.textSecondary,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? p.primaryGlow : p.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineSliderRow extends StatelessWidget {
  const _InlineSliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: p.textSecondary),
              ),
            ),
            Text(
              valueLabel,
              style: MomoTypography.number(12, color: p.primaryGlow),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            activeTrackColor: p.primary,
            inactiveTrackColor: p.trackBg,
            thumbColor: p.primaryGlow,
            overlayColor: p.primarySoft,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
          ),
          child: Slider(
            value: value,
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _RenderQualityCard extends StatelessWidget {
  const _RenderQualityCard({required this.quality, required this.onChanged});

  final RenderQuality quality;
  final ValueChanged<RenderQuality> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.sparkles, size: 16, color: p.primaryGlow),
              const SizedBox(width: 7),
              Text(
                '液态玻璃与动效档位',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              MomoPill(
                label: quality.label,
                color: p.primaryGlow,
                background: p.primarySoft,
                borderColor: p.primaryBorder,
                fontSize: 10.5,
              ),
            ],
          ),
          const SizedBox(height: 10),
          FluidSegmentedControl(
            labels: const ['质量', '均衡', '性能'],
            index: quality.index,
            height: 36,
            outerRadius: 12,
            inset: 3,
            onChanged: (idx) => onChanged(RenderQuality.values[idx]),
          ),
          const SizedBox(height: 9),
          Text(
            quality.summary,
            style: TextStyle(
              fontSize: 11,
              height: 1.4,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileStatsHeroCard extends StatelessWidget {
  const _ProfileStatsHeroCard({required this.stats});

  final ProfileStatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final streakText = stats.currentStreak <= 0
        ? '尚未开始连学 · 今日待打卡'
        : (stats.studiedToday
              ? '已连学 ${stats.currentStreak} 天 · 今日已打卡'
              : '已连学 ${stats.currentStreak} 天 · 今日待打卡');
    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.primarySoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.primaryBorder, width: 1),
                ),
                child: Text(
                  'Lv.${stats.level}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.primaryGlow,
                    fontFeatures: MomoTypography.tabular,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      streakText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '累计 ${stats.totalStudyDays} 天 · 最长 ${stats.longestStreak} 天 · 投入 ${stats.formattedDuration}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: p.textSecondary,
                        fontFeatures: MomoTypography.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 4,
              child: Stack(
                children: [
                  Container(color: p.trackBg),
                  FractionallySizedBox(
                    widthFactor: stats.levelProgress.clamp(0.0, 1.0),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [p.primary, p.primaryGlow],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MiniStat(
                  label: '累计复习',
                  value: '${stats.totalReviews}',
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: '已掌握',
                  value: '${stats.masteredWords}',
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: '学习天数',
                  value: '${stats.totalStudyDays}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: MomoTypography.number(17, color: p.primaryGlow)),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 10.5, color: p.textSecondary)),
      ],
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [p.primaryGlow, p.primary],
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'X',
            style: TextStyle(
              fontSize: 19,
              height: 1,
              fontWeight: FontWeight.w700,
              color: p.onPrimary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'XINXIN',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 19,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'XINXIN WORDS · v1.4.1',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 8.5,
                  letterSpacing: 1.2,
                  color: p.textFaint,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Icon(icon, size: 17, color: p.textSecondary),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                    color: p.textPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.3,
                      color: p.textFaint,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
    if (onTap == null) return row;
    return FluidPressable(pressedScale: 0.985, onTap: onTap, child: row);
  }
}

class _RetentionSetting extends StatelessWidget {
  const _RetentionSetting({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 13, bottom: 4),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 30,
                child: Icon(
                  LucideIcons.gauge,
                  size: 17,
                  color: p.textSecondary,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'FSRS-7 目标保留率',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '越高越稳，复习越频繁',
                      style: TextStyle(fontSize: 10.5, color: p.textFaint),
                    ),
                  ],
                ),
              ),
              Text(
                '${(value * 100).round()}%',
                style: MomoTypography.number(14, color: p.primaryGlow),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: p.primary,
              inactiveTrackColor: p.trackBg,
              thumbColor: p.primaryGlow,
              overlayColor: p.primarySoft,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              value: value.clamp(0.80, 0.97),
              min: 0.80,
              max: 0.97,
              divisions: 17,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _TwoWayPillSelector<T> extends StatelessWidget {
  const _TwoWayPillSelector({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: p.insetFill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.outline, width: 0.6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (optionVal, label) in options)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(optionVal),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                decoration: BoxDecoration(
                  color: value == optionVal ? p.primarySoft : Colors.transparent,
                  borderRadius: BorderRadius.circular(7.5),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.1,
                    fontWeight: value == optionVal
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: value == optionVal ? p.primaryGlow : p.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MomoSwitch extends StatelessWidget {
  const _MomoSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GestureDetector(
      onTap: () => onChanged(!value),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        width: 44,
        height: 25,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? p.primary.withValues(alpha: 0.85) : p.trackBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 19,
            height: 19,
            decoration: BoxDecoration(
              color: value ? Colors.white : p.textFaint,
              shape: BoxShape.circle,
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DisplayInfoCard extends ConsumerWidget {
  const _DisplayInfoCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(displayInfoProvider);
    return info.when(
      loading: () => const _DisplayInfoShell(
        refreshLabel: '-- Hz',
        resolutionLabel: '读取中',
        dprLabel: 'DPR --',
        supportLabel: '正在读取 Display Mode',
      ),
      error: (error, stack) => const _DisplayInfoShell(
        refreshLabel: '-- Hz',
        resolutionLabel: '读取失败',
        dprLabel: 'DPR --',
        supportLabel: '请检查原生通道',
      ),
      data: (value) {
        final rates = value.supportedRefreshRates
            .map((rate) => '${rate.round()}')
            .join(' / ');
        return _DisplayInfoShell(
          refreshLabel: value.refreshLabel,
          resolutionLabel: value.resolutionLabel,
          dprLabel: value.dprLabel,
          supportLabel: rates.isEmpty ? '支持模式：--' : '支持模式：$rates Hz',
        );
      },
    );
  }
}

class _DisplayInfoShell extends StatelessWidget {
  const _DisplayInfoShell({
    required this.refreshLabel,
    required this.resolutionLabel,
    required this.dprLabel,
    required this.supportLabel,
  });

  final String refreshLabel;
  final String resolutionLabel;
  final String dprLabel;
  final String supportLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SquircleCard(
      borderColor: p.primaryBorder,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.monitorSmartphone,
                size: 17,
                color: p.primaryGlow,
              ),
              const SizedBox(width: 8),
              Text(
                '当前设备显示状态',
                style: TextStyle(fontSize: 11.5, color: p.textSecondary),
              ),
              const Spacer(),
              MomoPill(
                label: 'LIVE',
                color: p.primaryGlow,
                background: p.primarySoft,
                borderColor: p.primaryBorder,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                refreshLabel,
                style: MomoTypography.number(34, color: p.primaryGlow),
              ),
              const SizedBox(width: 7),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '实时刷新率',
                  style: TextStyle(fontSize: 10.5, color: p.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Hairline(),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                resolutionLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                  fontFeatures: MomoTypography.tabular,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                dprLabel,
                style: TextStyle(
                  fontSize: 10.5,
                  color: p.textSecondary,
                  fontFeatures: MomoTypography.tabular,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  supportLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 9.5,
                    color: p.textFaint,
                    fontFeatures: MomoTypography.tabular,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DailyGoalInputDialog extends StatefulWidget {
  const _DailyGoalInputDialog({required this.current});

  final int current;

  @override
  State<_DailyGoalInputDialog> createState() => _DailyGoalInputDialogState();
}

class _DailyGoalInputDialogState extends State<_DailyGoalInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.current}',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = int.tryParse(_controller.text.trim());
    if (value == null || value < 1 || value > 2000) {
      setState(() => _error = '请输入 1–2000 之间的整数');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      backgroundColor: p.sheet,
      title: Text(
        '每日学习量',
        style: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '输入每天计划学习的词数，保存后自动调整新词。',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            style: TextStyle(color: p.textPrimary, fontSize: 16),
            decoration: InputDecoration(
              suffixText: '词 / 天',
              errorText: _error,
              filled: true,
              fillColor: p.insetFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: p.outline),
              ),
            ),
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: p.textSecondary)),
        ),
        TextButton(
          onPressed: _save,
          child: Text('保存', style: TextStyle(color: p.primaryGlow)),
        ),
      ],
    );
  }
}

class _BackupBusyDialog extends StatelessWidget {
  const _BackupBusyDialog({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      backgroundColor: p.sheet,
      content: Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: p.primaryGlow,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: p.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

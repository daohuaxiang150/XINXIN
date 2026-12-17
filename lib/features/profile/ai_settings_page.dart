import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_config.dart';
import '../../core/ai/ai_error.dart';
import '../../core/providers/ai_providers.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/squircle_card.dart';

class AiSettingsPage extends ConsumerStatefulWidget {
  const AiSettingsPage({super.key});

  @override
  ConsumerState<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends ConsumerState<AiSettingsPage> {
  final TextEditingController _baseUrlController = TextEditingController();
  final TextEditingController _apiKeyController = TextEditingController();
  final TextEditingController _modelController = TextEditingController();
  String _providerId = 'custom';
  bool _obscureKey = true;
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  AiConnectionTestResult? _testResult;
  String? _formError;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final config = await ref.read(aiSettingsRepositoryProvider).load();
      if (!mounted) return;
      setState(() {
        _providerId = config.providerId;
        _baseUrlController.text = config.baseUrl;
        _apiKeyController.text = config.apiKey;
        _modelController.text = config.model;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  AiConfig get _currentConfig => AiConfig(
    providerId: _providerId,
    baseUrl: _baseUrlController.text.trim(),
    apiKey: _apiKeyController.text.trim(),
    model: _modelController.text.trim(),
  );

  void _applyPreset(AiProviderPreset preset) {
    HapticFeedback.selectionClick();
    setState(() {
      _providerId = preset.id;
      _testResult = null;
      _formError = null;
      if (preset.id != AiProviderPreset.custom.id) {
        _baseUrlController.text = preset.defaultBaseUrl;
        _modelController.text = preset.defaultModel;
      }
    });
  }

  bool _validate({required bool allowEmpty}) {
    final config = _currentConfig;
    final hasAny =
        config.baseUrl.isNotEmpty ||
        config.apiKey.isNotEmpty ||
        config.model.isNotEmpty;
    if (!hasAny && allowEmpty) {
      setState(() => _formError = null);
      return true;
    }
    if (config.baseUrl.isEmpty ||
        config.apiKey.isEmpty ||
        config.model.isEmpty) {
      setState(() => _formError = '请完整填写 Base URL、API Key 与 Model，或全部留空以保持纯离线');
      return false;
    }
    setState(() => _formError = null);
    return true;
  }

  Future<void> _save() async {
    if (_saving || !_validate(allowEmpty: true)) return;
    setState(() {
      _saving = true;
      _testResult = null;
    });
    try {
      await ref.read(aiSettingsRepositoryProvider).save(_currentConfig);
      ref.invalidate(aiConfigProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('AI 设置已保存'),
          duration: Duration(milliseconds: 1500),
        ),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = '保存失败：$error';
      });
    }
  }

  Future<void> _testConnection() async {
    if (_testing || !_validate(allowEmpty: false)) return;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final result = await ref.read(aiChatClientProvider).test(_currentConfig);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = result;
    });
  }

  void _clearTestState() {

    setState(() {
      _testResult = null;
      _formError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 4,
        title: Text(
          'AI 助手',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: p.primaryGlow,
                ),
              )
            : ListView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
                children: [
                  _IntroCard(configured: _currentConfig.isConfigured),
                  const SizedBox(height: 22),
                  const _SectionLabel(title: '服务商预设'),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in AiProviderPreset.all)
                        _PresetChip(
                          preset: preset,
                          selected: preset.id == _providerId,
                          onTap: () => _applyPreset(preset),
                        ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  const _SectionLabel(title: '连接配置'),
                  const SizedBox(height: 8),
                  SquircleCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _FieldLabel(label: 'Base URL', icon: LucideIcons.link2),
                        const SizedBox(height: 7),
                        TextField(
                          controller: _baseUrlController,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) => _clearTestState(),
                          style: TextStyle(
                            fontSize: 13,
                            color: p.textPrimary,
                          ),
                          decoration: _fieldDecoration(
                            context,
                            'https://api.example.com/v1',
                          ),
                        ),
                        const SizedBox(height: 16),
                        _FieldLabel(label: 'API Key', icon: LucideIcons.keyRound),
                        const SizedBox(height: 7),
                        TextField(
                          controller: _apiKeyController,
                          obscureText: _obscureKey,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) => _clearTestState(),
                          style: TextStyle(
                            fontSize: 13,
                            color: p.textPrimary,
                          ),
                          decoration: _fieldDecoration(
                            context,
                            'sk-...',
                          ).copyWith(
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscureKey = !_obscureKey,
                              ),
                              icon: Icon(
                                _obscureKey
                                    ? LucideIcons.eye
                                    : LucideIcons.eyeOff,
                                size: 18,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _FieldLabel(label: 'Model', icon: LucideIcons.bot),
                        const SizedBox(height: 7),
                        TextField(
                          controller: _modelController,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) => _clearTestState(),
                          style: TextStyle(
                            fontSize: 13,
                            color: p.textPrimary,
                          ),
                          decoration: _fieldDecoration(
                            context,
                            'deepseek-chat',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_formError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10, left: 4),
                      child: Text(
                        _formError!,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.4,
                          color: p.again,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  FluidPressable(
                    pressedScale: 0.97,
                    onTap: _testing ? null : _testConnection,
                    child: Container(
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.insetFill,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.outline, width: 0.6),
                      ),
                      child: _testing
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: p.primaryGlow,
                              ),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.refreshCw,
                                  size: 16,
                                  color: p.primaryGlow,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  '测试连接',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  if (_testResult != null)
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: _testResult!.ok
                            ? p.primarySoft
                            : p.again.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: _testResult!.ok
                              ? p.primaryBorder
                              : p.again.withValues(alpha: 0.30),
                          width: 0.6,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _testResult!.ok
                                ? LucideIcons.circleCheck
                                : LucideIcons.alertCircle,
                            size: 17,
                            color: _testResult!.ok ? p.primaryGlow : p.again,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _testResult!.ok
                                  ? '连接成功 · ${_testResult!.latencyMs} ms'
                                  : _testResult!.message,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: _testResult!.ok
                                    ? p.primaryGlow
                                    : p.again,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  FluidPressable(
                    pressedScale: 0.97,
                    onTap: _saving ? null : _save,
                    child: Container(
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.primary,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: _saving
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: p.onPrimary,
                              ),
                            )
                          : Text(
                              '保存',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: p.onPrimary,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          LucideIcons.shieldCheck,
                          size: 13,
                          color: p.textFaint,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'API Key 仅保存在本机私有数据库；全量 JSON 备份不会导出密钥。未配置时所有 AI 功能保持静默，App 以纯离线模式运行。',
                          style: TextStyle(
                            fontSize: 10,
                            height: 1.55,
                            color: p.textFaint,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  InputDecoration _fieldDecoration(BuildContext context, String hint) {
    final p = context.palette;
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 12.5, color: p.textFaint),
      filled: true,
      fillColor: p.insetFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.outline, width: 0.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.outline, width: 0.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.primary, width: 1),
      ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.configured});

  final bool configured;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SquircleCard(
      color: p.primary.withValues(alpha: 0.05),
      borderColor: p.primary.withValues(alpha: 0.22),
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: p.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              configured ? LucideIcons.sparkles : LucideIcons.bot,
              size: 19,
              color: p.primaryGlow,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  configured ? 'AI 已就绪' : 'AI 未配置',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  configured
                      ? 'AI 功能仅在您主动使用时联网，其余时刻保持纯离线。'
                      : '填写任意 OpenAI 兼容服务的连接信息后即可启用 AI 语境精读、AI 助记与批量补全。',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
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
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Icon(icon, size: 13, color: p.textFaint),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: p.textSecondary,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AiProviderPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.94,
      haptic: FluidHaptic.selection,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? p.primarySoft : p.insetFill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? p.primaryBorder : p.outline,
            width: 0.6,
          ),
        ),
        child: Text(
          preset.label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.primaryGlow : p.textSecondary,
          ),
        ),
      ),
    );
  }
}
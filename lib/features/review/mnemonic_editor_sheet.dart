import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../data/models/word.dart';

class MnemonicEditResult {
  const MnemonicEditResult({required this.tag, required this.content});

  final String tag;
  final String content;
}

/// Opens a Liquid Glass bottom sheet to create or edit a word's mnemonic note
/// and its type tag (`谐音 / 词根 / 联想 / 笔记` or custom).
Future<MnemonicEditResult?> showMnemonicEditorSheet({
  required BuildContext context,
  required Word word,
}) {
  return showFluidGlassSheet<MnemonicEditResult>(
    context: context,
    builder: (_) => _MnemonicEditorSheet(word: word),
  );
}

class _MnemonicEditorSheet extends StatefulWidget {
  const _MnemonicEditorSheet({required this.word});

  final Word word;

  @override
  State<_MnemonicEditorSheet> createState() => _MnemonicEditorSheetState();
}

class _MnemonicEditorSheetState extends State<_MnemonicEditorSheet> {
  static const List<String> _presetTags = ['谐音', '词根', '联想', '笔记'];

  late final TextEditingController _contentController;
  late final TextEditingController _customTagController;
  late String _selectedTag;
  bool _usingCustomTag = false;

  @override
  void initState() {
    super.initState();
    _contentController = TextEditingController(text: widget.word.mnemonic);
    final initialTag = widget.word.mnemonicTag.trim();
    if (initialTag.isEmpty) {
      _selectedTag = _presetTags.last;
      _customTagController = TextEditingController();
    } else if (_presetTags.contains(initialTag)) {
      _selectedTag = initialTag;
      _customTagController = TextEditingController();
    } else {
      _usingCustomTag = true;
      _selectedTag = initialTag;
      _customTagController = TextEditingController(text: initialTag);
    }
  }

  @override
  void dispose() {
    _contentController.dispose();
    _customTagController.dispose();
    super.dispose();
  }

  void _save() {
    final content = _contentController.text.trim();
    final tag = _usingCustomTag
        ? _customTagController.text.trim()
        : _selectedTag;
    Navigator.of(
      context,
    ).pop(MnemonicEditResult(tag: content.isEmpty ? '' : tag, content: content));
  }

  void _clearAndSave() {
    Navigator.of(context).pop(const MnemonicEditResult(tag: '', content: ''));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.84;
    const innerRadius = MomoRadius.sheetInner;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 12, 16, math.max(16, bottomPad + 4)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FluidSheetGrabber(),
              const SizedBox(height: 15),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.word.mnemonic.isEmpty ? '添加我的助记' : '编辑助记笔记',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                              letterSpacing: -0.25,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.word.spelling,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: p.primaryGlow,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.word.mnemonic.isNotEmpty)
                      FluidPressable(
                        pressedScale: 0.92,
                        haptic: FluidHaptic.selection,
                        minHitSize: 44,
                        onTap: _clearAndSave,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Text(
                            '清空',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: p.again,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '助记类型',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final tag in _presetTags)
                    _TagChip(
                      label: tag,
                      selected: !_usingCustomTag && _selectedTag == tag,
                      dpr: dpr,
                      onTap: () {
                        setState(() {
                          _usingCustomTag = false;
                          _selectedTag = tag;
                        });
                      },
                    ),
                  _TagChip(
                    label: '自定义',
                    icon: LucideIcons.plus,
                    selected: _usingCustomTag,
                    dpr: dpr,
                    onTap: () {
                      setState(() => _usingCustomTag = true);
                    },
                  ),
                ],
              ),
              if (_usingCustomTag) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _customTagController,
                  maxLength: 10,
                  textInputAction: TextInputAction.next,
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                  decoration: InputDecoration(
                    hintText: '输入自定义标签（如：口诀 / 场景）',
                    hintStyle: TextStyle(fontSize: 13, color: p.textFaint),
                    counterText: '',
                    filled: true,
                    fillColor: p.insetFill,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: p.outline, width: 1 / dpr),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: p.outline, width: 1 / dpr),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: p.primary, width: 1.2),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '助记内容',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _contentController,
                minLines: 3,
                maxLines: 6,
                textInputAction: TextInputAction.newline,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.5,
                  color: p.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: '写下词根拆解、谐音联想或个人记忆窍门…',
                  hintStyle: TextStyle(fontSize: 13.5, color: p.textFaint),
                  filled: true,
                  fillColor: p.insetFill,
                  contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(innerRadius),
                    borderSide: BorderSide(color: p.outline, width: 1 / dpr),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(innerRadius),
                    borderSide: BorderSide(color: p.outline, width: 1 / dpr),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(innerRadius),
                    borderSide: BorderSide(color: p.primary, width: 1.3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: FluidPressable(
                      pressedScale: 0.96,
                      haptic: FluidHaptic.selection,
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: p.insetFill,
                          shape: squircleShape(
                            radius: innerRadius,
                            color: p.outline,
                            width: 1 / dpr,
                          ),
                        ),
                        child: Text(
                          '取消',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 6,
                    child: FluidPressable(
                      pressedScale: 0.97,
                      haptic: FluidHaptic.light,
                      onTap: _save,
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: p.primary,
                          shape: squircleShape(radius: innerRadius),
                        ),
                        child: Text(
                          '保存助记',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: p.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({
    required this.label,
    this.icon,
    required this.selected,
    required this.dpr,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final double dpr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.93,
      haptic: FluidHaptic.selection,
      minHitSize: 38,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: ShapeDecoration(
          color: selected ? p.primarySoft : p.insetFill,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected ? p.primaryBorder : p.outline,
              width: (selected ? 1.15 : 0.9) / dpr,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 13,
                color: selected ? p.primaryGlow : p.textSecondary,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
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

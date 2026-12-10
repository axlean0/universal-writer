// 卡片版本对比弹窗。
//
// 依据《开发交接文档》5.5 与 P2 验收：
// - 左右两栏，同一套字段逐行对齐；
// - 内容不同的字段高亮；
// - 某版本缺失的字段显示「（无）」；
// - 只有一版时不允许对比（入口按钮置灰）。
import 'package:flutter/material.dart' hide Card;

import '../../models/card_model.dart';
import '../../theme/app_theme.dart';

class CardCompareDialog extends StatefulWidget {
  final Card card;

  const CardCompareDialog({super.key, required this.card});

  @override
  State<CardCompareDialog> createState() => _CardCompareDialogState();
}

class _CardCompareDialogState extends State<CardCompareDialog> {
  late String _leftTag;
  late String _rightTag;

  @override
  void initState() {
    super.initState();
    final versions = widget.card.versions;
    _leftTag = versions.first.tag;
    _rightTag = versions.length > 1 ? versions[1].tag : versions.first.tag;
  }

  /// 字段顺序：先按类型模板的顺序，其余字段按出现顺序追加。
  List<String> _fieldOrder(CardVersion left, CardVersion right) {
    final order = <String>[];
    for (final key in widget.card.kind.defaultFields) {
      if (left.fields.containsKey(key) || right.fields.containsKey(key)) {
        order.add(key);
      }
    }
    for (final key in [...left.fields.keys, ...right.fields.keys]) {
      if (!order.contains(key)) order.add(key);
    }
    return order;
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.card.versionByTag(_leftTag);
    final right = widget.card.versionByTag(_rightTag);
    final sameVersion = left == null || right == null || identical(left, right);
    final keys = (left != null && right != null) ? _fieldOrder(left, right) : <String>[];

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 标题
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('版本对比 · ${widget.card.title}',
                  style: const TextStyle(fontFamily: 'Manrope', fontSize: 20, fontWeight: FontWeight.w600)),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, size: 20),
                splashRadius: 16,
                color: AppColors.outline,
              ),
            ]),
          ),
          const SizedBox(height: 16),
          // 两个版本选择
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(children: [
              Expanded(child: _versionDropdown(_leftTag, (v) => setState(() => _leftTag = v))),
              const SizedBox(width: 12),
              const Text('对比', style: TextStyle(fontSize: 12, color: AppColors.outline)),
              const SizedBox(width: 12),
              Expanded(child: _versionDropdown(_rightTag, (v) => setState(() => _rightTag = v))),
            ]),
          ),
          const SizedBox(height: 16),
          // 对比表
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: sameVersion
                  ? _hint('两侧选了同一个版本，换一个版本再看看')
                  : Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.outlineVariant, width: 0.3),
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                      child: Column(children: [
                        _headerRow(_leftTag, _rightTag),
                        ...keys.map((key) {
                          final l = left.fields[key];
                          final r = right.fields[key];
                          final diff = (l ?? '') != (r ?? '');
                          return _valueRow(key, l, r, diff: diff);
                        }),
                        if (keys.isEmpty) _hint('两个版本都没有字段内容'),
                      ]),
                    ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _versionDropdown(String value, ValueChanged<String> onChanged) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          isDense: true,
          style: const TextStyle(fontSize: 14, color: AppColors.onSurface),
          items: widget.card.versions
              .map((v) => DropdownMenuItem(value: v.tag, child: Text(v.tag)))
              .toList(),
          onChanged: (v) => v == null ? null : onChanged(v),
        ),
      ),
    );
  }

  Widget _headerRow(String leftTag, String rightTag) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: AppColors.outlineVariant, width: 0.3)),
      ),
      child: Row(children: [
        const Expanded(flex: 2, child: Text('字段', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.outline))),
        Expanded(flex: 3, child: Text(leftTag, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.outline))),
        Expanded(flex: 3, child: Text(rightTag, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.outline))),
      ]),
    );
  }

  /// 一行字段。差异行加底色，缺失的一侧写「（无）」。
  Widget _valueRow(String key, String? left, String? right, {required bool diff}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: diff ? AppColors.secondaryContainer.withAlpha(60) : Colors.transparent,
        border: const Border(bottom: BorderSide(color: AppColors.outlineVariant, width: 0.2)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 2, child: Text(key, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurface))),
        Expanded(flex: 3, child: _cell(left, missing: left == null || left.isEmpty)),
        Expanded(flex: 3, child: _cell(right, missing: right == null || right.isEmpty)),
      ]),
    );
  }

  Widget _cell(String? value, {required bool missing}) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Text(
        missing ? '（无）' : value!,
        style: TextStyle(
          fontSize: 13,
          height: 1.5,
          color: missing ? AppColors.outline : AppColors.onSurfaceVariant,
          fontStyle: missing ? FontStyle.italic : FontStyle.normal,
        ),
      ),
    );
  }

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(text, style: const TextStyle(fontSize: 13, color: AppColors.outline)),
        ),
      );
}

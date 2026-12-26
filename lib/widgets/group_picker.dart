// 作品分组选择：可以直接输入新分组，也可以点已有分组。
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class GroupPicker extends StatefulWidget {
  final String initialValue;
  final List<String> existingGroups;
  final ValueChanged<String> onChanged;
  final String hint;

  const GroupPicker({
    super.key,
    required this.initialValue,
    required this.existingGroups,
    required this.onChanged,
    this.hint = '直接输入分组名，或点下面已有的',
  });

  @override
  State<GroupPicker> createState() => _GroupPickerState();
}

class _GroupPickerState extends State<GroupPicker> {
  late final TextEditingController _ctrl;

  /// 现有分组 + 固定的常用分组，去重
  List<String> get _options {
    final set = <String>{};
    for (final g in widget.existingGroups) {
      if (g.trim().isNotEmpty) set.add(g.trim());
    }
    for (final g in const ['未分类', '长篇', '短篇', '随笔']) {
      set.add(g);
    }
    final list = set.toList();
    // 「未分类」放最前
    list.sort((a, b) {
      if (a == '未分类') return -1;
      if (b == '未分类') return 1;
      return a.compareTo(b);
    });
    return list;
  }

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: _ctrl,
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(hintText: widget.hint),
        onChanged: widget.onChanged,
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final g in _options)
          ActionChip(
            label: Text(g, style: const TextStyle(fontSize: 12)),
            backgroundColor: _ctrl.text.trim() == g
                ? AppColors.primaryContainer.withAlpha(90)
                : null,
            onPressed: () {
              _ctrl.text = g;
              widget.onChanged(g);
            },
          ),
      ]),
    ]);
  }
}

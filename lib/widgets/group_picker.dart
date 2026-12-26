// 作品分组选择：只能选目前已经存在的分组，末尾可以「新建分组」。
import 'package:flutter/material.dart';


class GroupPicker extends StatefulWidget {
  final String initialValue;

  /// 目前已有的分组（来自书架上已有的作品）
  final List<String> existingGroups;
  final ValueChanged<String> onChanged;

  const GroupPicker({
    super.key,
    required this.initialValue,
    required this.existingGroups,
    required this.onChanged,
  });

  @override
  State<GroupPicker> createState() => _GroupPickerState();
}

class _GroupPickerState extends State<GroupPicker> {
  late String _selected;
  late final List<String> _groups;
  final TextEditingController _newCtrl = TextEditingController();
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialValue.trim().isEmpty ? '未分类' : widget.initialValue.trim();
    _selected = initial;

    // 只列目前已经存在的分组；当前作品所在的分组始终保留
    final set = <String>{
      for (final g in widget.existingGroups)
        if (g.trim().isNotEmpty) g.trim(),
      initial,
    };
    final list = set.toList();
    list.sort((a, b) {
      if (a == '未分类') return -1;
      if (b == '未分类') return 1;
      return a.compareTo(b);
    });
    _groups = list;
  }

  @override
  void dispose() {
    _newCtrl.dispose();
    super.dispose();
  }

  void _select(String g) {
    setState(() {
      _selected = g;
      // 点了别的分组就把新建分组输入框收起来（和再点一次新建分组一致）
      _creating = false;
      _newCtrl.clear();
    });
    widget.onChanged(g);
  }

  void _createGroup() {
    final name = _newCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() {
      if (!_groups.contains(name)) _groups.add(name);
      _selected = name;
      _creating = false;
      _newCtrl.clear();
    });
    widget.onChanged(name);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final g in _groups)
          ChoiceChip(
            label: Text(g, style: const TextStyle(fontSize: 12)),
            selected: g == _selected,
            onSelected: (_) => _select(g),
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 14),
          label: const Text('新建分组', style: TextStyle(fontSize: 12)),
          onPressed: () => setState(() => _creating = !_creating),
        ),
      ]),
      if (_creating) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _newCtrl,
              autofocus: true,
              maxLength: 15,
              style: const TextStyle(fontSize: 14),
              decoration: const InputDecoration(
                hintText: '新分组名称（≤15字符）',
                counterText: '',
                isDense: true,
              ),
              onSubmitted: (_) => _createGroup(),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _createGroup,
            child: const Text('确定'),
          ),
        ]),
      ],
    ]);
  }
}

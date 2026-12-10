// 卡片编辑弹窗（新建与编辑共用）。
//
// 依据《开发交接文档》5.5 / 5.6 与 P2：
// - 「一个标签 = 一个版本」，版本下拉 + 新建版本 + 设为当前 + 对比；
// - 每个版本的字段是自由键值对，新建时按卡片类型的模板预填；
// - 卡片 ID 稳定不变，版本切换只影响 currentTag。
import 'package:flutter/material.dart' hide Card;

import '../../data/document_store.dart';
import '../../models/card_model.dart';
import '../../theme/app_theme.dart';
import 'card_compare_dialog.dart';

class CardEditDialog extends StatefulWidget {
  /// null = 新建卡片。
  final Card? card;
  final ValueChanged<Card> onSave;

  const CardEditDialog({super.key, this.card, required this.onSave});

  @override
  State<CardEditDialog> createState() => _CardEditDialogState();
}

/// 一个字段行（自带输入控制器，切版本时才重建）。
class _FieldRow {
  final TextEditingController key;
  final TextEditingController value;

  _FieldRow(String k, String v)
      : key = TextEditingController(text: k),
        value = TextEditingController(text: v);

  void dispose() {
    key.dispose();
    value.dispose();
  }
}

class _CardEditDialogState extends State<CardEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _assocCtrl;

  CardType _kind = CardType.character;
  bool _starred = false;
  late List<CardVersion> _versions;
  /// 当前正在查看/编辑的版本。
  String _displayTag = '初版';

  /// 保存后作为卡片默认展示的版本（「设为当前」改它）。
  String _cardCurrentTag = '初版';
  List<_FieldRow> _rows = [];

  bool get _isNew => widget.card == null;

  CardVersion get _editingVersion {
    for (final v in _versions) {
      if (v.tag == _displayTag) return v;
    }
    return _versions.first;
  }

  @override
  void initState() {
    super.initState();
    final card = widget.card;
    _nameCtrl = TextEditingController(text: card?.title ?? '');
    _kind = card?.kind ?? CardType.character;
    _starred = card?.starred ?? false;

    if (card == null) {
      _versions = [
        CardVersion(
          tag: '初版',
          fields: {for (final k in _kind.defaultFields) k: ''},
        ),
      ];
      _displayTag = '初版';
      _cardCurrentTag = '初版';
      _assocCtrl = TextEditingController();
    } else {
      // 深拷贝，取消时不污染原卡片
      _versions = card.versions
          .map((v) => CardVersion(
                tag: v.tag,
                createdAt: v.createdAt,
                fields: Map<String, String>.from(v.fields),
              ))
          .toList();
      if (_versions.isEmpty) {
        _versions = [CardVersion(tag: '初版', fields: {'描述': ''})];
      }
      _displayTag = _versions.any((v) => v.tag == card.currentTag)
          ? card.currentTag
          : _versions.first.tag;
      _cardCurrentTag = _displayTag;
      final titles = DocumentStore.i.chapterTitles;
      _assocCtrl = TextEditingController(
        text: card.chapterRefs.map((id) => titles[id] ?? id).join('，'),
      );
    }
    _loadRows();
  }

  void _loadRows() {
    final old = _rows;
    final fields = _editingVersion.fields;
    _rows = fields.entries.map((e) => _FieldRow(e.key, e.value)).toList();
    if (_rows.isEmpty) _rows = [_FieldRow('描述', '')];
    // 旧控制器等这一帧渲染完再销毁，避免 TextField 还在用就被释放
    if (old.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final r in old) {
          r.dispose();
        }
      });
    }
  }

  /// 把界面上的字段写回当前编辑版本。
  void _syncRowsToVersion() {
    final fields = <String, String>{};
    for (final r in _rows) {
      final k = r.key.text.trim();
      if (k.isEmpty) continue;
      fields[k] = r.value.text;
    }
    _editingVersion.fields = fields;
  }

  void _switchVersion(String tag) {
    _syncRowsToVersion();
    setState(() {
      _displayTag = tag;
      _loadRows();
    });
  }

  void _addVersion() {
    _syncRowsToVersion();
    var i = _versions.length + 1;
    var tag = '版本$i';
    while (_versions.any((v) => v.tag == tag)) {
      tag = '版本${++i}';
    }
    setState(() {
      // 新版本从当前版本复制一份，方便在此基础上改
      _versions.add(CardVersion(
        tag: tag,
        fields: Map<String, String>.from(_editingVersion.fields),
      ));
      _displayTag = tag;
      _loadRows();
    });
  }

  void _setAsCurrent() {
    _syncRowsToVersion();
    setState(() => _cardCurrentTag = _displayTag);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已把「$_displayTag」设为当前版本'), duration: const Duration(seconds: 2)),
    );
  }

  void _openCompare() {
    _syncRowsToVersion();
    final draft = _buildCard();
    showDialog(
      context: context,
      builder: (_) => CardCompareDialog(card: draft),
    );
  }

  Card _buildCard() {
    return Card(
      id: widget.card?.id ?? '',
      title: _nameCtrl.text.trim(),
      kind: _kind,
      currentTag: _versions.any((v) => v.tag == _cardCurrentTag) ? _cardCurrentTag : _versions.first.tag,
      starred: _starred,
      volumeId: widget.card?.volumeId,
      versions: _versions
          .map((v) => CardVersion(
                tag: v.tag,
                createdAt: v.createdAt,
                fields: Map<String, String>.from(v.fields),
              ))
          .toList(),
      chapterRefs: DocumentStore.i.resolveChapterRefs(
        _assocCtrl.text.split(RegExp(r'[,，]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
      ),
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    _syncRowsToVersion();
    widget.onSave(_buildCard());
    Navigator.pop(context);
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    _nameCtrl.dispose();
    _assocCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canCompare = _versions.length > 1;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.xl)),
        child: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(_isNew ? '新建卡片' : '编辑卡片',
                    style: const TextStyle(fontFamily: 'Manrope', fontSize: 20, fontWeight: FontWeight.w600)),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, size: 20),
                  splashRadius: 16,
                  color: AppColors.outline,
                ),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _label('卡片类型'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: CardType.values.map((t) {
                      final sel = _kind == t;
                      return GestureDetector(
                        onTap: () => setState(() {
                          _kind = t;
                          // 换类型且字段还空着时，用新类型的模板补上
                          final v = _editingVersion;
                          if (v.fields.values.every((x) => x.isEmpty)) {
                            v.fields = {for (final k in t.defaultFields) k: ''};
                            _loadRows();
                          }
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: sel ? AppColors.primary : AppColors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Text(t.label,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                                  color: sel ? Colors.white : AppColors.onSurfaceVariant)),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  _label('名称'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _nameCtrl,
                    maxLength: 20,
                    decoration: const InputDecoration(hintText: '卡片名称（必填）', counterText: ''),
                    validator: (v) => (v == null || v.trim().isEmpty) ? '名称不能为空' : null,
                  ),
                  const SizedBox(height: 20),
                  _buildVersionBar(canCompare),
                  const SizedBox(height: 12),
                  _buildFields(),
                  const SizedBox(height: 20),
                  _label('关联章节'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _assocCtrl,
                    decoration: const InputDecoration(
                      hintText: '用逗号分隔，如：第一章,第三章',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    GestureDetector(
                      onTap: () => setState(() => _starred = !_starred),
                      child: Icon(_starred ? Icons.star : Icons.star_border,
                          size: 20, color: _starred ? AppColors.secondary : AppColors.outline),
                    ),
                    const SizedBox(width: 8),
                    const Text('收藏', style: TextStyle(fontSize: 14)),
                  ]),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                    textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  child: Text(_isNew ? '创建卡片' : '保存'),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _label(String text) => Text(text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant));

  /// 版本区：下拉 + 新建版本 + 设为当前 + 对比。
  Widget _buildVersionBar(bool canCompare) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _label('版本'),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _displayTag,
                isExpanded: true,
                isDense: true,
                style: const TextStyle(fontSize: 14, color: AppColors.onSurface),
                items: _versions
                    .map((v) => DropdownMenuItem(value: v.tag, child: Text(v.tag)))
                    .toList(),
                onChanged: (v) => v == null ? null : _switchVersion(v),
              ),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _miniBtn(Icons.add, '新建版本', _addVersion),
        _miniBtn(Icons.push_pin_outlined, '设为当前', _setAsCurrent),
        _miniBtn(
          Icons.compare_arrows,
          '对比',
          canCompare ? _openCompare : null,
        ),
        _miniBtn(Icons.delete_outline, '删除版本', _versions.length > 1 ? _deleteVersion : null),
      ]),
    ]);
  }

  void _deleteVersion() {
    setState(() {
      _versions.removeWhere((v) => v.tag == _displayTag);
      _displayTag = _versions.first.tag;
      if (!_versions.any((v) => v.tag == _cardCurrentTag)) {
        _cardCurrentTag = _displayTag;
      }
      _loadRows();
    });
  }

  Widget _miniBtn(IconData icon, String label, VoidCallback? onTap) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: enabled ? AppColors.onSurfaceVariant : AppColors.outlineVariant),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
                  color: enabled ? AppColors.onSurfaceVariant : AppColors.outlineVariant)),
        ]),
      ),
    );
  }

  /// 字段编辑区：自由键值对，可增删。
  Widget _buildFields() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        _label('字段（当前版本）'),
        InkWell(
          onTap: () => setState(() => _rows.add(_FieldRow('', ''))),
          borderRadius: BorderRadius.circular(4),
          child: const Padding(
            padding: EdgeInsets.all(4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.add, size: 16, color: AppColors.primary),
              SizedBox(width: 4),
              Text('添加字段', style: TextStyle(fontSize: 12, color: AppColors.primary)),
            ]),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      ..._rows.asMap().entries.map((e) {
        final i = e.key;
        final row = e.value;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 96,
              child: TextField(
                controller: row.key,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(
                  hintText: '字段名',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: row.value,
                maxLines: null,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: '内容',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
              ),
            ),
            IconButton(
              onPressed: _rows.length == 1
                  ? null
                  : () => setState(() {
                        _rows.removeAt(i).dispose();
                      }),
              icon: const Icon(Icons.close, size: 16),
              splashRadius: 16,
              color: AppColors.outline,
            ),
          ]),
        );
      }),
    ]);
  }
}

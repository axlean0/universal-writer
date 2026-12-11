// 把一本纯文本小说解析成「卷 → 章」结构。
//
// 现在的规则（可继续调）：
// - 识别「第X章 / 第X节 / 第X回 / 楔子 / 序章 / 尾声 / 后记 / 番外」作为章标题；
// - 识别「第X卷 / 卷X」作为卷标题，卷下的章归到该卷；
// - 没有卷标题时，所有章装进一个默认卷；
// - 一个标题都认不出来时，整篇当一章（标题用作品名）。
//
// 以后加 docx / epub 时，只要产出同样的 ParsedWork，上层不用改。
import '../models/editor_models.dart';

class ParsedWork {
  final List<Volume> volumes;

  const ParsedWork(this.volumes);

  int get chapterCount =>
      volumes.fold(0, (sum, v) => sum + v.chapters.length);
}

const _cnNum = '0-9一二三四五六七八九十百千零两';

final _chapterRe = RegExp(
  '^\\s*(第[$_cnNum]+[章节回][^\\n]{0,30}'
  '|楔子[^\\n]{0,20}|序章[^\\n]{0,20}|序言[^\\n]{0,20}|序[^\\n]{0,10}'
  '|前言[^\\n]{0,20}|自序[^\\n]{0,20}|引言[^\\n]{0,20}'
  '|尾声[^\\n]{0,20}|后记[^\\n]{0,20}|番外[^\\n]{0,20})\\s*\$',
);

final _volumeRe = RegExp(
  '^\\s*(第[$_cnNum]+卷[^\\n]{0,20}|卷[$_cnNum]+[^\\n]{0,20})\\s*\$',
);

/// 解析纯文本。[fallbackTitle] 用在「整篇当一章」的情况下。
ParsedWork parseTxtWork(String raw, String fallbackTitle, {bool forceSingleChapter = false}) {
  var text = raw;
  if (text.startsWith('\uFEFF')) text = text.substring(1); // 去 BOM
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  final lines = text.split('\n');
  final volumes = <Volume>[];
  var currentVolume = <Chapter>[];
  var currentTitle = '';
  var pendingVolumeTitle = '';
  var buffer = <String>[];

  // 正文开始之前的那段（作者/简介/状态之类的信息块）单独归到「前言」
  void flushChapter() {
    final body = buffer.join('\n').trim();
    if (currentTitle.isEmpty && body.isEmpty) return;
    var title = currentTitle;
    if (title.isEmpty) {
      title = currentVolume.isEmpty && volumes.isEmpty ? '前言' : fallbackTitle;
    }
    currentVolume.add(Chapter(
      id: '',
      title: title,
      body: body,
      order: currentVolume.length,
    ));
    buffer = <String>[];
    currentTitle = '';
  }

  void flushVolume(String title) {
    flushChapter();
    if (currentVolume.isEmpty) return;
    volumes.add(Volume(
      id: '',
      title: title.isEmpty ? '第${volumes.length + 1}卷' : title,
      order: volumes.length,
      chapters: currentVolume,
    ));
    currentVolume = <Chapter>[];
  }

  for (final line in lines) {
    final volumeMatch = _volumeRe.firstMatch(line);
    if (volumeMatch != null) {
      flushVolume(pendingVolumeTitle);
      pendingVolumeTitle = volumeMatch.group(1)!.trim();
      continue;
    }
    final chapterMatch = _chapterRe.firstMatch(line);
    if (chapterMatch != null) {
      flushChapter();
      currentTitle = chapterMatch.group(1)!.trim();
      continue;
    }
    buffer.add(line);
  }
  flushVolume(pendingVolumeTitle);

  // 整篇没有任何标题时，不要叫「前言」，用书名当唯一一章的标题
  if (volumes.length == 1 &&
      volumes.first.chapters.length == 1 &&
      volumes.first.chapters.first.title == '前言') {
    volumes.first.chapters[0].title = fallbackTitle;
  }

  if (forceSingleChapter) {
    // 用户选了「整篇作为一章」：丢掉自动识别的结果，全文归一章
    volumes
      ..clear()
      ..add(Volume(
        id: '',
        title: '第一卷',
        order: 0,
        chapters: [
          Chapter(id: '', title: fallbackTitle, body: text.trim(), order: 0),
        ],
      ));
  } else if (volumes.isEmpty) {
    // 一个标题都没认出来：整篇一章
    volumes.add(Volume(
      id: '',
      title: '第一卷',
      order: 0,
      chapters: [
        Chapter(id: '', title: fallbackTitle, body: text.trim(), order: 0),
      ],
    ));
  }

  return ParsedWork(volumes);
}

// 卷章结构相关规则的单元测试（缺陷 6.2：新建章要进当前所在的卷）。
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/models/editor_models.dart';
import 'package:universal_writer/widgets/editor/chapter_tree.dart';

EditorBook _book() => EditorBook(
      id: 'book_001',
      title: '测试',
      volumes: [
        Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
          Chapter(id: 'c1', title: '第一章', order: 0),
          Chapter(id: 'c2', title: '第二章', order: 1),
        ]),
        Volume(id: 'v2', title: '第二卷', order: 1, chapters: [
          Chapter(id: 'c3', title: '第三章', order: 0),
        ]),
      ],
    );

void main() {
  test('选中章在第一卷 → 新建章进第一卷', () {
    final target = pickChapterTargetVolume(_book(), activeChapterId: 'c2');
    expect(target?.id, 'v1');
    // 编号按目标卷的章数算
    expect(target!.chapters.length + 1, 3);
  });

  test('选中章在第二卷 → 新建章进第二卷（不是最后一卷的巧合）', () {
    final target = pickChapterTargetVolume(_book(), activeChapterId: 'c3');
    expect(target?.id, 'v2');
    expect(target!.chapters.length + 1, 2);
  });

  test('剧作模式选中卷 → 进该卷', () {
    final target = pickChapterTargetVolume(_book(), activeVolumeId: 'v1');
    expect(target?.id, 'v1');
  });

  test('没有选中时用第一个展开的卷', () {
    final target = pickChapterTargetVolume(_book(), expandedVolumeIds: {'v2'});
    expect(target?.id, 'v2');
  });

  test('什么都没选也没展开 → 第一卷', () {
    expect(pickChapterTargetVolume(_book())?.id, 'v1');
  });

  test('选中章优先于选中卷', () {
    final target = pickChapterTargetVolume(
      _book(),
      activeChapterId: 'c3', // 在 v2
      activeVolumeId: 'v1',
    );
    expect(target?.id, 'v2');
  });

  test('空作品没有目标卷（由界面先建默认卷）', () {
    final empty = EditorBook(id: 'book_002', title: '空', volumes: []);
    expect(pickChapterTargetVolume(empty), isNull);
  });

  test('回归：还没有章节的空卷也能被选为新建章的目标', () {
    // 场景：建了第一卷并写了 1、2 章，再建第二卷；此时选中第二卷（它没有章节），
    // 新建章必须进第二卷，不能因为「没有选中章」就退回第一卷。
    final book = _book();
    book.volumes.add(Volume(id: 'v3', title: '第三卷', order: 2, chapters: []));

    final target = pickChapterTargetVolume(
      book,
      currentVolumeId: 'v3',
      activeChapterId: 'c2', // 还停在第一卷第 2 章
      expandedVolumeIds: {'v1', 'v3'},
    );
    expect(target?.id, 'v3');
    expect(target!.chapters.length + 1, 1); // 编号从「第一章」开始
  });

  test('当前卷优先于选中章所在的卷', () {
    final target = pickChapterTargetVolume(
      _book(),
      currentVolumeId: 'v2',
      activeChapterId: 'c1', // 在 v1
    );
    expect(target?.id, 'v2');
  });
}

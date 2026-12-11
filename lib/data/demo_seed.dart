// 内置示例数据（demo）。
//
// 用途：
// 1. 首次启动时初始化一部示例作品，方便对照测试；
// 2. 骨架里找不到的作品，用它兜底，保证编辑器不会白屏。
//
// 这里的数据是「示例数据」，可以随时按新结构重建——不属于用户数据，
// 不要为它写迁移脚本。
import '../models/card_model.dart';
import '../models/editor_models.dart';
import 'io_adapter.dart';
import 'project_storage.dart';
import 'word_count.dart';

class DemoSeed {
  DemoSeed._();

  /// 首次启动时写入磁盘的示例作品 ID。
  static const demoBookId = 'book_001';

  /// 第一次启动：作品根目录都不存在时，建一部示例作品并立即落盘。
  static Future<void> seedIfFirstRun() async {
    final root = await ProjectStorage.booksRoot();
    if (await pathExists(root)) return; // 目录已存在 → 不是首次启动，不重建

    // 目录名就是作品名
    final dir = await ProjectStorage.uniqueDir(
      root,
      ProjectStorage.safeDirName('创作一号'),
    );
    final storage = ProjectStorage.forDirectory(dir);
    await storage.save(
      demoBook(id: demoBookId, title: '创作一号'),
      demoCards(),
    );
  }

  /// 示例作品骨架 + 正文 + 剧作。
  static EditorBook demoBook({required String id, required String title}) {
    final book = EditorBook(
      id: id,
      title: title,
      dramaOutline: '''
【剧作总纲】
世界观：魔法与科技共存的双月大陆，北境为严寒之地，南境为繁荣王国。
主线规划：第一卷(觉醒篇)→第二卷(旅途篇)→第三卷(决战篇)
核心冲突：主角vs黑暗君主，内心挣扎vs外在威胁
伏笔：戒指来历、兜帽人身份、霜语城的秘密
节奏设计：慢热→加速→高潮→收尾''',
      volumes: [
        Volume(
          id: 'v1',
          title: '第一卷',
          order: 0,
          dramaOutline: '【第一卷大纲】\n本卷目标：建立世界观，引入主角与核心冲突\n节奏：前3章铺垫，第4章转折\n关键事件：驿站相遇→启程→废墟试炼→抵达霜语城',
          chapters: [
            Chapter(
              id: 'c1',
              title: '第一章 相遇',
              order: 0,
              wordCount: 2450,
              dramaOutline: '【本章目标】引入主角与兜帽人，建立神秘氛围\n【情节安排】驿站场景→对话铺垫→埋下戒指伏笔\n【注意事项】兜帽人身份暂不揭示，采用侧面描写',
              body: '在北境的寒风中，她第一次见到了那个改变她命运的人。\n\n'
                  '远处的雪山在晨曦中泛着银白色的光芒，她的马在积雪中跋涉了三天，终于望见了前方那座孤零零的驿站。\n\n'
                  '推开厚重的木门，温暖的炉火气息扑面而来。驿站的角落里，一个戴着兜帽的身影正安静地翻阅着一本泛黄的书卷。\n\n'
                  '"请问，去往霜语城的路..."',
            ),
            Chapter(
              id: 'c2',
              title: '第二章 启程',
              order: 1,
              wordCount: 1800,
              dramaOutline: '【本章目标】展示世界观，营造旅途氛围\n【情节安排】古道风景→石碑文字→初次了解历史\n【注意事项】节奏偏慢，以描写为主',
              body: '黎明时分，他们收拾行装，踏上了通往霜语城的古道。\n\n'
                  '山间雾气弥漫，古老的松树被冰霜装点得如同水晶雕塑。沿途的石碑上刻满了早已失传的文字，记录着千年前那场改变世界的大战。',
            ),
            Chapter(
              id: 'c3',
              title: '第三章 考验',
              order: 2,
              wordCount: 3200,
              dramaOutline: '【本章目标】第一次冲突，展示主角成长\n【情节安排】进入废墟→试炼开始→克服恐惧→获得认可\n【伏笔】废墟石板上出现兜帽人家族徽记',
              body: '古道的尽头，一座废墟横亘在前。\n\n'
                  '"这是远古守卫的试炼之地，只有通过考验的人才能继续前行。"兜帽人终于开口，声音低沉而悠远。\n\n'
                  '她握紧了腰间的那把祖传的短刀，深吸一口气，迈入了废墟的阴影之中。',
            ),
          ],
        ),
        Volume(
          id: 'v2',
          title: '第二卷',
          order: 1,
          dramaOutline: '【第二卷大纲】\n本卷目标：深化世界观，揭示暗流\n节奏：前期紧凑，中期解谜\n关键事件：霜语城暗流→揭示阴谋→盟友集结',
          chapters: [
            Chapter(
              id: 'c4',
              title: '第四章 暗流',
              order: 0,
              wordCount: 1500,
              dramaOutline: '【本章目标】揭示城市暗面，引入反派势力\n【情节安排】抵达霜语城→暗巷传闻→发现不对劲→初步调查\n【伏笔】高层为何视而不见？引出更深层阴谋',
              body: '霜语城并不像传说中那样宁静祥和。\n\n'
                  '城中的暗巷里流传着关于黑暗势力的窃窃私语——一种古老的邪恶正在苏醒，而城内的高层却对此视而不见。',
            ),
          ],
        ),
      ],
    );

    // 字数按全项目统一口径重算，示例数据不写假字数
    for (final v in book.volumes) {
      for (final c in v.chapters) {
        c.wordCount = countWords(c.body);
      }
    }
    return book;
  }

  /// 骨架里找不到的作品：一部干净的空白作品，不塞示例正文。
  static EditorBook emptyBook({required String id, required String title}) {
    return EditorBook(
      id: id,
      title: title,
      volumes: [
        Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
          Chapter(id: 'c1', title: '第一章', order: 0),
        ]),
      ],
    );
  }

  /// 示例卡片库（关联用章节 ID，不用章节名）。
  static List<Card> demoCards() {
    Card make({
      required String id,
      required String title,
      required CardType kind,
      required String description,
      List<String> tags = const [],
      bool starred = false,
      List<String> chapterRefs = const [],
    }) {
      final tagList = tags.isEmpty ? <String>['初版'] : tags;
      return Card(
        id: id,
        title: title,
        kind: kind,
        currentTag: tagList.first,
        starred: starred,
        versions: tagList
            .map((t) => CardVersion(tag: t, fields: {'描述': description}))
            .toList(),
        chapterRefs: chapterRefs,
      );
    }

    return [
      make(
        id: 'card_001',
        title: '林风',
        kind: CardType.character,
        description: '出身青云镇的平凡少年，身怀上古血脉',
        tags: ['主角', '剑修'],
        starred: true,
        chapterRefs: ['c1', 'c3'],
      ),
      make(
        id: 'card_002',
        title: '苍云大陆',
        kind: CardType.worldSetting,
        description: '故事核心世界，分为九州四海',
        tags: ['核心世界', '地理'],
      ),
      make(
        id: 'card_003',
        title: '九幽冥石',
        kind: CardType.item,
        description: '通往九幽之地的钥匙，蕴含灵魂力量',
        tags: ['神器', '关键道具'],
      ),
      make(
        id: 'card_004',
        title: '青云镇之变',
        kind: CardType.event,
        description: '神秘黑衣人夜袭青云镇',
        tags: ['转折点', '第一卷'],
        chapterRefs: ['c2'],
      ),
      make(
        id: 'card_005',
        title: '北境驿站',
        kind: CardType.location,
        description: '北境古道上的孤零零驿站',
        tags: ['关键地点'],
        chapterRefs: ['c1'],
      ),
      make(
        id: 'card_006',
        title: '霜语城密会',
        kind: CardType.faction,
        description: '霜语城暗中的反抗势力',
        tags: ['地下组织'],
        chapterRefs: ['c4'],
      ),
    ];
  }
}

import 'package:dabeidushu/app/tablet.dart';
import 'package:dabeidushu/data/tags.dart';
import 'package:dabeidushu/features/tablet/tablet_prefs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('什么时候用平板布局', () {
    setUp(() => debugTabletLayout = null);
    tearDown(() => debugTabletLayout = false);

    test('看窗口的短边：手机竖屏、横屏都不算；平板横竖屏都算', () {
      expect(isTabletSize(const Size(393, 851)), isFalse, reason: '小米 12 竖屏');
      expect(isTabletSize(const Size(851, 393)), isFalse, reason: '小米 12 横屏');
      expect(isTabletSize(const Size(1280, 800)), isTrue);
      expect(isTabletSize(const Size(800, 1280)), isTrue);
      expect(isTabletSize(const Size(599, 900)), isFalse, reason: '平板分屏窄的一半');
    });
  });

  test('网格每排几个：手机上保持三个；平板上按宽度多放，卡片不放大', () {
    expect(gridColumns(361, tile: 150), 3);
    expect(gridColumns(1000, tile: 150), 6);
    expect(gridColumns(200, tile: 150), 3, reason: '至少三个');
  });

  group('侧栏设置', () {
    test('默认：展开，三组都显示，AI 对话框在两栏中间', () {
      const p = TabletPrefs();
      expect(p.sidebarOpen, isTrue);
      expect(p.aiDock, AiDockSide.middle);
      expect(p.shown(SidebarGroup.pages), [
        SidebarItem.library,
        SidebarItem.shelf,
        SidebarItem.papers,
        SidebarItem.notes,
      ]);
      expect(p.shown(SidebarGroup.states), hasLength(4));
      expect(p.shown(SidebarGroup.tags), [
        SidebarItem.bookTags,
        SidebarItem.noteTags,
      ]);
    });

    test('组里挪位置只动这一组；隐藏的项目还在设置里列着', () {
      final p = const TabletPrefs()
          .move(SidebarGroup.pages, 3, 0)
          .toggle(SidebarItem.library);
      expect(p.shown(SidebarGroup.pages), [
        SidebarItem.notes,
        SidebarItem.shelf,
        SidebarItem.papers,
      ]);
      expect(p.inGroup(SidebarGroup.pages).first, SidebarItem.notes);
      expect(p.inGroup(SidebarGroup.pages), contains(SidebarItem.library));
      expect(
        p.shown(SidebarGroup.states),
        const TabletPrefs().shown(SidebarGroup.states),
      );
      // 再点一次又显示出来
      expect(
        p.toggle(SidebarItem.library).shown(SidebarGroup.pages),
        contains(SidebarItem.library),
      );
    });

    test('以前版本存的顺序（有书单、统计，没有文献）：我的文献插在我的书架后面', () {
      final p = TabletPrefs.fromJson({
        'order': [
          'library',
          'shelf',
          'booklists',
          'notes',
          'stats',
          'all',
          'reading',
          'unread',
          'done',
          'bookTags',
          'noteTags',
        ],
        'hidden': ['stats'],
      });
      expect(p.shown(SidebarGroup.pages), [
        SidebarItem.library,
        SidebarItem.shelf,
        SidebarItem.papers,
        SidebarItem.notes,
      ]);
      expect(p.hidden, isEmpty);
    });

    test('存了再读回来一样', () {
      final p = const TabletPrefs(
        sidebarOpen: false,
        aiDock: AiDockSide.right,
      ).move(SidebarGroup.tags, 1, 0).toggle(SidebarItem.unread);
      final back = TabletPrefs.fromJson(p.toJson());
      expect(back.sidebarOpen, isFalse);
      expect(back.aiDock, AiDockSide.right);
      expect(back.order, p.order);
      expect(back.hidden, {SidebarItem.unread});
    });

    test('读不懂的、少了的项目：不认识的丢掉，少了的插在默认顺序里它前一项后面', () {
      final p = TabletPrefs.fromJson({
        // stats、booklists 是以前版本的项目（已经去掉了）
        'order': [
          'stats',
          'notes',
          'nonsense',
          'shelf',
          'booklists',
          'noteTags',
          42,
        ],
        'hidden': ['library', 'nope'],
        'aiDock': 'top',
        'sidebarOpen': 'yes',
      });
      expect(p.inGroup(SidebarGroup.pages), [
        SidebarItem.library,
        SidebarItem.notes,
        SidebarItem.shelf,
        SidebarItem.papers,
      ]);
      // 书籍标签在默认顺序里排第一，没存时放回最前
      expect(p.inGroup(SidebarGroup.tags), [
        SidebarItem.bookTags,
        SidebarItem.noteTags,
      ]);
      expect(p.order, hasLength(SidebarItem.values.length));
      expect(p.hidden, {SidebarItem.library});
      expect(p.aiDock, AiDockSide.middle);
      expect(p.sidebarOpen, isTrue);
    });
  });

  group('标签改名', () {
    test('留在原来的位置，主标签改名后还是主标签', () {
      expect(renameTagIn(['科幻', '小说'], '科幻', '硬科幻'), ['硬科幻', '小说']);
    });

    test('改成已有的名字：两个合成一个，留前面那个位置', () {
      expect(renameTagIn(['科幻', '小说', '文学'], '文学', '科幻'), ['科幻', '小说']);
    });

    test('删除；没有这个标签时返回 null（不用改）', () {
      expect(renameTagIn(['科幻', '小说'], '科幻', null), ['小说']);
      expect(renameTagIn(['小说'], '科幻', '硬科幻'), isNull);
    });
  });
}

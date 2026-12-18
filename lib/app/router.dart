import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/ai/ai_config.dart';
import '../features/ai/ai_entries.dart';
import '../features/bookshelf/booklists_page.dart';
import '../features/bookshelf/bookshelf_page.dart';
import '../features/bookshelf/hidden_booklist_page.dart';
import '../features/bookshelf/import/import_controller.dart';
import '../features/library/library_page.dart';
import '../features/notes/note_detail.dart';
import '../features/notes/notes_page.dart';
import '../features/reader/reader_page.dart';
import '../features/reader/reader_route.dart';
import '../features/settings/data_storage/data_storage_page.dart';
import '../features/settings/faq_page.dart';
import '../features/settings/settings_pages.dart';
import '../features/stats/stats_page.dart';
import '../features/sync/cloud_sync_page.dart';
import '../features/tablet/reader_cover.dart' show BeneathReader;
import '../features/tablet/side_panel.dart' show sidePanelOpenProvider;
import 'selection_bar.dart';
import 'strings.dart';
import 'tablet.dart';
import 'theme.dart';

abstract final class AppRoutes {
  static const library = '/library';
  static const bookshelf = '/';
  static const notes = '/notes';
  static const me = '/me';

  static const settings = '/settings';
  static const booklists = '/booklists';
  static const stats = '/stats';

  /// 我的 → 数据与存储
  static const dataStorage = '/data';
  static const sync = '/sync';

  /// 我的 → 常见问题
  static const faq = '/faq';

  /// 我的 → 书单 → 隐藏书单（进去要密码）
  static const hiddenBooklist = '/hidden';
  static String booklist(String id) => '/booklist/${Uri.encodeComponent(id)}';

  /// 一条笔记的详情
  static String note(String noteId) => '/note/${Uri.encodeComponent(noteId)}';

  /// 阅读页；[noteId] 不为 null 时打开后跳到这条笔记的位置（从全部笔记跳过来）
  static String reader(String bookId, {String? noteId}) =>
      '/reader/${Uri.encodeComponent(bookId)}'
      '${noteId == null ? '' : '?note=${Uri.encodeQueryComponent(noteId)}'}';
}

/// 不是 App 内页面的地址（打开文件时系统交来的 content://、file:// 等）
bool isExternalLocation(Uri uri) => uri.hasScheme || uri.host.isNotEmpty;

/// 最外层的导航（App 级的弹窗用它的 context）
final rootNavigatorKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.bookshelf,
    // 从微信等"用其他应用打开"时，系统可能把文件地址（content://…）当作路由交过来；
    // 文件由 ImportChannel 导入，这里留在当前页面，不显示"找不到页面"
    onEnter: (context, current, next, router) =>
        isExternalLocation(next.uri) ? const Block.stop() : const Allow(),
    routes: [
      // 底部四个页面：书库、书架、笔记、我的（各自保留滚动位置）；左右滑动也能切换。
      // 打开 App 先到书架（书库在最左边，往右滑或点一下就到）
      StatefulShellRoute(
        builder: (context, state, shell) =>
            BeneathReader(child: AppShell(shell: shell)),
        navigatorContainerBuilder: (context, shell, children) =>
            SwipeBranches(shell: shell, children: children),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.library,
                builder: (context, state) => const LibraryPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.bookshelf,
                builder: (context, state) => const BookshelfPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.notes,
                builder: (context, state) => const AllNotesPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.me,
                builder: (context, state) => const MePage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.settings,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const BeneathReader(child: SettingsPage()),
      ),
      GoRoute(
        path: AppRoutes.booklists,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            const BeneathReader(child: BooklistsPage()),
      ),
      GoRoute(
        path: AppRoutes.hiddenBooklist,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            const BeneathReader(child: HiddenBooklistPage()),
      ),
      GoRoute(
        path: '/booklist/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            BeneathReader(child: BooklistPage(id: state.pathParameters['id']!)),
      ),
      GoRoute(
        path: AppRoutes.stats,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const BeneathReader(child: StatsPage()),
      ),
      GoRoute(
        path: AppRoutes.sync,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            const BeneathReader(child: CloudSyncPage()),
      ),
      GoRoute(
        path: AppRoutes.faq,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const BeneathReader(child: FaqPage()),
      ),
      GoRoute(
        path: AppRoutes.dataStorage,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            const BeneathReader(child: DataStoragePage()),
      ),
      GoRoute(
        path: '/note/:noteId',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => BeneathReader(
          child: NoteDetailPage(noteId: state.pathParameters['noteId']!),
        ),
      ),
      GoRoute(
        path: '/reader/:bookId',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => readerRoutePage(
          state.pageKey,
          ReaderPage(
            bookId: state.pathParameters['bookId']!,
            noteId: state.uri.queryParameters['note'],
          ),
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// 底部导航：书库 · 书架 · 笔记 · 我的。上面一道极细线，没有色块和阴影。
/// 书架、笔记多选时藏起来，那个位置换成多选的操作栏。
/// 平板上没有底部导航：换页面用左边的侧栏（见 TabletFrame）。
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final hidden = ref.watch(shellNavHiddenProvider);
    final importing = ref.watch(importControllerProvider.select((s) => s.busy));
    final showAi = ref.watch(aiSettingsProvider.select((s) => s.showFab));
    final tablet = isTabletLayout(context);
    // 平板上笔记详情从右边盖上来时也让开
    final panel = ref.watch(sidePanelOpenProvider);
    return Scaffold(
      // AI 书房助手：书库、书架、笔记三页共用一个，放在外层，左右切页时它不跟着动；可以拖到别处。
      // "我的"页不放；多选时（底部换成操作栏）、导入进度浮在底部时、平板上开着右边的面板时让开；
      // 在设置里关掉时也不放（"我的"页里有入口）
      body: Stack(
        children: [
          Positioned.fill(child: shell),
          if (showAi &&
              shell.currentIndex < 3 &&
              !hidden &&
              !importing &&
              // 面板在笔记页里
              !(panel && shell.currentIndex == 2))
            const Positioned.fill(child: AiFabLayer()),
        ],
      ),
      bottomNavigationBar: hidden || tablet
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: p.hairline, width: hairlineWidth),
                ),
              ),
              child: NavigationBar(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: (i) =>
                    shell.goBranch(i, initialLocation: i == shell.currentIndex),
                destinations: [
                  NavigationDestination(
                    icon: const Icon(Icons.local_library_outlined),
                    selectedIcon: const Icon(Icons.local_library),
                    label: S.tabLibrary,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.auto_stories_outlined),
                    selectedIcon: const Icon(Icons.auto_stories),
                    label: S.tabShelf,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.edit_note_outlined),
                    selectedIcon: const Icon(Icons.edit_note),
                    label: S.tabNotes,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.person_outline_rounded),
                    selectedIcon: const Icon(Icons.person_rounded),
                    label: S.tabMe,
                  ),
                ],
              ),
            ),
    );
  }
}

/// 底部几个页面左右滑动切换：滑到哪一页，底部导航跟着选中；点底部导航直接换页，不滑动。
/// 每一页都保留着（滚动位置、展开折叠都在）。书架、笔记多选时不能滑（底部换成了多选的操作栏）。
/// 平板上也不能滑：页面在侧栏里换，左右滑动留给页面自己（书单的横向列表等）。
class SwipeBranches extends ConsumerStatefulWidget {
  const SwipeBranches({super.key, required this.shell, required this.children});

  final StatefulNavigationShell shell;
  final List<Widget> children;

  @override
  ConsumerState<SwipeBranches> createState() => _SwipeBranchesState();
}

class _SwipeBranchesState extends ConsumerState<SwipeBranches> {
  late final _pages = PageController(initialPage: widget.shell.currentIndex);

  @override
  void didUpdateWidget(SwipeBranches old) {
    super.didUpdateWidget(old);
    final i = widget.shell.currentIndex;
    // 点底部导航：直接换到那一页，不滑过去（只有用手滑才有滑动）
    if (_pages.hasClients && (_pages.page ?? i.toDouble()).round() != i) {
      _pages.jumpToPage(i);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(shellNavHiddenProvider) || isTabletLayout(context);
    return PageView(
      controller: _pages,
      physics: locked
          ? const NeverScrollableScrollPhysics()
          : const PageScrollPhysics(),
      onPageChanged: (i) {
        if (i != widget.shell.currentIndex) widget.shell.goBranch(i);
      },
      children: [for (final c in widget.children) _KeepAlive(child: c)],
    );
  }
}

/// 滑走的页面不销毁
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

// 界面文案：简体中文（源头）。英文在 strings_en.dart，繁体由 tools/gen_strings.py 生成。
// 代码里照旧写 S.xxx（lib/app/strings.dart，生成的门面）。加新文案后运行 python3 tools/gen_strings.py。
// ignore_for_file: lines_longer_than_80_chars
import 'strings.dart';

class StringsZhHans {
  const StringsZhHans();
  String get appName => '大备读书';

  // 书架
  String get bookshelfTitle => '书架';
  String get bookshelfEmptyTitle => '书架还是空的';
  String get bookshelfEmptyHint => '导入手机里的 TXT 或 EPUB，打开就能读';
  String get importBooks => '导入书籍';
  String get shelfSearch => '搜索';
  String get shelfSearchHint => '搜索书名或作者';
  String get shelfSearchEmpty => '没有找到相关的书';
  String get shelfGridView => '网格视图';
  String get shelfListView => '列表视图';
  String get shelfNotImported => '本机未导入';
  String get shelfUnread => '未读';
  String shelfProgress(int percent) => '已读 $percent%';
  String get shelfMissingTap =>
      '这本书的文件不在这台手机上（来自其他设备或备份）。导入同一个文件后会自动匹配，进度和笔记都会恢复。';
  String get bookDelete => '删除';
  String bookDeleteTitle(String title) => '从书架删除《$title》？';
  String bookDeleteFile(String size) => '同时删除已导入的书籍文件（释放 $size）';
  String get bookDeleteHint => '手机里原来的那份文件不受影响。';
  String bookDeleted(String title) => '已删除《$title》';
  String get cancel => '取消';
  String get bookshelfLoadFailed => '书架加载失败';

  // 导入
  String get importing => '正在导入';
  String get importUnsupportedPlatform => '当前平台暂不支持导入';
  String importDoneOne(String title) => '已导入《$title》';
  String importAlreadyOnShelf(String title) => '《$title》已在书架';
  String importRestored(String title) => '《$title》已恢复到书架，阅读进度和笔记都还在';
  String importDoneMany(int added, int existing, int failed) =>
      '导入完成：新增 $added 本'
      '${existing > 0 ? '，$existing 本已在书架' : ''}'
      '${failed > 0 ? '，$failed 本失败' : ''}';
  String get importHintDeleteOriginal => '书已复制到 App 内，手机里原来的文件可以删除以节省空间';
  String get importErrorEmpty => '文件是空的';
  String get importErrorFormat => '暂不支持这种格式（支持 TXT、EPUB、MOBI、AZW3、PDF）';
  // PDF 简化版
  String get pdfErrorPassword => '这个 PDF 设了打开密码，暂时打不开';
  String get pdfErrorBroken => 'PDF 文件损坏或无法识别';
  String pdfPageOf(int n, int total) => '第 $n / $total 页';
  String get importErrorMobi => 'MOBI / AZW3 文件损坏或无法识别';
  String get importErrorDrm => '这本书有版权保护（DRM），打不开。只能导入没有 DRM 的文件';
  String get importErrorKfx => '暂不支持 KFX 格式。可以用电脑上的 Calibre 转成 EPUB 再导入';
  String get importErrorTooLarge => '文件超过 1 GB，暂不支持';
  String get importErrorNoSpace => '手机存储空间不够，清理一些空间后再导入';
  String get startupStorageError => '读不到手机存储，请重启手机后再打开';
  String get importErrorEpub => 'EPUB 文件损坏或无法识别';
  String get importErrorCopy => '复制文件失败，请检查手机存储空间';
  String get importErrorGeneric => '导入失败';
  String get importErrorArchiveFormat => '暂不支持 RAR、7z 等压缩包。请解压后导入，或者改打包成 zip';
  String get importErrorArchiveBroken => '压缩包损坏或无法识别';
  String get importErrorArchiveEmpty =>
      '压缩包里没有能导入的书（支持 TXT、EPUB、MOBI、AZW3、PDF）';
  String get importErrorArchivePassword => '有密码，暂不支持带密码的压缩包';
  String importArchiveItem(String archive, String book) => '$archive › $book';

  // 阅读页
  String get readerStyleUnified => '统一排版';
  String get readerStyleBook => '使用书籍自带样式';
  String readerBattery(int level, bool charging) =>
      charging ? '充电 $level%' : '电量 $level%';
  String get readerSettings => '设置';
  String get setFontSize => '字号';
  String get setLineHeight => '行距';
  String get setParagraphSpacing => '段距';
  String get setMargin => '页边距';
  String get setIndent => '首行缩进';
  String get setJustify => '两端对齐';
  String get setTheme => '主题';
  String get themeWhite => '白色';
  String get themeYellow => '护眼黄';
  String get themeGreen => '护眼绿';
  String get themeNight => '夜间';
  String get themeBlack => '纯黑';
  String get setFollowSystem => '跟随系统深色模式';
  String get setDarkTheme => '夜晚阅读主题';
  String get setColorMode => '颜色模式';
  List<String> get colorModeNames => const ['白天', '夜晚', '跟随系统'];
  String get setTurnMode => '翻页方式';
  String get turnSlide => '平移';
  String get turnCover => '覆盖';
  String get turnCurl => '仿真';
  String get turnScroll => '上下滚动';
  String get setVolumeKeys => '音量键翻页';
  String get setVolumeKeysHint => '音量下键下一页，音量上键上一页';
  String get setKeepScreenOn => '阅读时屏幕常亮';
  String get setImmersive => '沉浸式全屏';
  String get setImmersiveHint => '阅读时隐藏状态栏和导航栏（呼出菜单时也不显示）';
  String get setClockBattery => '页面底部显示时间和电量';
  String get setEpubStyle => 'EPUB 排版方式';
  String get setFontWeight => '字重';
  List<String> get fontWeightNames => const ['细', '标准', '粗'];
  String get setUiWeight => '界面字重';
  String get setLetterSpacing => '字间距';
  List<String> get letterSpacingNames => const ['紧凑', '标准', '舒展', '宽松'];
  // 笔记
  String get noteEntry => '随笔记';
  // 选文字
  String get selectHint => '点一下选一句，再点一下取消；上下拖动选整段';
  String get selectHintVertical => '点一下选一句，再点一下取消；左右拖动选整段';
  String selectCount(int n) => '已选 $n 字 · 点已选的句子可取消';
  String get markLine => '直线';
  String get markWave => '波浪线';
  String get markHighlight => '高亮';
  String get selectExcerpt => '摘录';
  String get selectAd => '广告';
  String get selectTranslate => '翻译';
  String get translateNone => '手机上没找到翻译应用，已复制，可以粘贴到翻译软件里';
  String get translateChooser => '用哪个应用翻译';
  String get selectPrevPage => '上一页';
  String get selectNextPage => '下一页';
  String get marksCleared => '已清除划线';
  String get excerptSaved => '已摘录到笔记（摘录类别）';
  String markAdDone(int n) =>
      n == 1 ? '已标为广告，这本书里同样的文字都隐藏了' : '已把 $n 处文字标为广告，这本书里同样的文字都隐藏了';
  String copiedTrimmed(int n) => '已复制前 $n 字（一次最多复制 $n 字）';
  String get setSelectMode => '选文字的方式';
  String get selectModeTap => '右下角点按';
  String get selectModeLongPress => '长按点选';
  String get selectModeDrag => '长按拖选';
  String get setSelectModeTapHint => '点页面右下角的小笔，再点选或拖动选文字';
  String get setSelectModeLongPressHint => '长按文字选中一句，接着可以点选、拖动';
  String get setSelectModeDragHint => '长按文字后拖动选择，松手弹出菜单；拖两端的圆点可以调整';
  String get popMark => '划线';
  String get popThought => '写想法';
  String get popMore => '更多';
  String get popBack => '返回';
  String get popSay => '说一句';
  String get popAsk => '问AI';
  String get popDeleteMark => '删除划线';
  List<String> get markColorNames => const ['红', '蓝', '绿', '黄', '浅绿', '粉'];
  String get excerptShare => '分享卡片';
  String get popHandleStart => '选区起点';
  String get popHandleEnd => '选区终点';
  String get noteStop => '停止';
  String get notePreparing => '正在准备录音…';
  String get noteSaving => '正在保存…';
  String get noteRecordingAuto => '正在录音，点停止即保存（最长 5 分钟）';
  String get noteRecordTooShort => '录音太短，没有保存';
  String get noteVoiceSaved => '已保存语音笔记';
  String get noteRecordLimitSaved => '已录满 5 分钟，自动保存';
  String get noteAudioMissingShort => '录音不在本机';
  String get cardMyNote => '我的随笔';
  String get cardBrand => '大备读书';
  String shareCardExcerptAt(String date) => '摘录于 $date';
  String shareCardMarkedAt(String date) => '划线于 $date';
  String shareCardWrittenAt(String date) => '写于 $date';
  String get shareCardReader => '读书人';
  String get shareCardBrand => '大备读书';
  String get readerNotes => '笔记';
  String get noteVoice => '语音笔记';
  String get noteText => '文字笔记';
  String get setNoteBall => '显示随笔记图标';
  String get setNoteBallHint => '在页面右下角，跟着页面一起翻；点一下框选文字记笔记';
  String get noteTextHint => '写下你的想法';
  String get noteTextExtraHint => '补充文字（可选）';
  String get noteSave => '保存';
  String get noteCancel => '取消';
  String get noteDelete => '删除';
  String get noteDeleteConfirm => '删除这条笔记？';
  String get noteDeleted => '已删除笔记';
  String get noteSaved => '笔记已保存';
  // 双链笔记
  String get noteLinks => '关联笔记';
  String get linkPickTitle => '选择要关联的笔记';
  String get linkPickHint => '关联以后，两条笔记的详情里都能看到对方';
  String linkPickDone(int n) => n == 0 ? '确定' : '确定（$n）';
  String get linkPickSearch => '搜原文、想法、书名';
  String get linkPickEmpty => '还没有别的笔记';
  String get linkPickThisBook => '这本书';
  String get linkPickOtherBooks => '其他书';
  String get linkRemove => '去掉这条关联';
  String get linkNone => '还没有关联的笔记';
  String linkOutgoing(int n) => '链接到（$n）';
  String linkIncoming(int n) => '被引用（$n）';
  String noteCardLinks(int n) => '关联 $n 条';
  String get linkAdd => '关联笔记';
  String get linkUnlinkTitle => '取消关联？';
  String get linkUnlink => '取消关联';
  String linkDeleteWarn(int n) => '它和下面 $n 条笔记有关联，删除后这些关联会一起取消：';
  String linkDeleteMore(int n) => '还有 $n 条';
  String get noteAddTags => '标签';
  String get noteAddColor => '颜色';
  String get noteAddLinks => '关联笔记';
  String get filterLinkedOnly => '只看有关联的';
  String get notesNoLinked => '还没有关联的笔记。打开一条笔记，在"关联笔记"里可以关联别的笔记。';
  String get noteSaveFailed => '没保存上，请再试一次';
  String get markSaveFailed => '划线没保存上，请再试一次';
  String get noteSaveRetry => '再试一次';
  String get noteDiscardTitle => '放弃这条笔记？';
  String get noteDiscard => '放弃';
  String get noteKeepEditing => '继续编辑';
  String get noteRecordStart => '点一下开始录音';
  String get noteRecording => '录音中，再点一下结束';
  String get noteRecordAgain => '重录';
  String get noteRecordLimit => '最长 5 分钟';
  String get noteRecordReachedLimit => '已到 5 分钟，自动停止';
  String get noteRecordFailed => '录音失败，请重试';
  String get noteAudioMissing => '找不到录音文件（只保存在录音的那台手机上）';
  String get noteMicTitle => '需要麦克风权限';
  String get noteMicExplain => '语音笔记需要用麦克风录音。录音只保存在这台手机上，不会上传。';
  String get noteMicContinue => '继续';
  String get noteMicDenied => '没有麦克风权限，无法录音。可以在系统设置 → 应用 → 大备读书 → 权限里打开。';
  String get noteToVoice => '转成语音';
  String get noteToVoiceAgain => '重新合成语音';
  String get noteToVoiceBusy => '正在合成…';
  String get noteToVoiceDone => '已转成语音（系统朗读引擎合成）';
  String get noteToVoiceFailed => '合成失败：请检查系统设置里的"文字转语音"是否可用';
  String get noteSynthesized => '合成语音';
  String get noteJump => '跳到原文';
  String get notesOfBook => '本书笔记';
  String get notesAll => '全部笔记';
  String get notesSearch => '搜索笔记内容或原文';
  String get notesEmptyBook => '这本书还没有笔记。\n点页面最底部的"随笔记"，框选文字就能记笔记。';
  String get notesEmptyAll => '还没有笔记。\n阅读时点页面最底部的"随笔记"，框选文字就能记笔记。';
  String get notesNoMatch => '没有找到相关笔记';
  String get notesBookMissing => '这本书已经删除';
  String noteVoiceLength(String t) => '语音 $t';

  // 听书
  String get listen => '听书';
  String get listenFromHere => '从这里朗读';
  String get longPressMarkAd => '标为广告';
  String get copy => '复制';
  String get copied => '已复制';
  String get listenPrev => '上一句';
  String get listenNext => '下一句';
  String get listenPlay => '继续';
  String get listenPause => '暂停';
  String get listenExit => '退出听书';
  String get listenBack => '回到朗读处';
  String get listenRate => '语速';
  String get listenVoice => '声音';
  String get listenVoiceDefault => '系统默认';
  String listenVoiceN(int n) => '声音 $n';
  String get listenVoiceOnline => '（联网）';
  String get listenOpenPanel => '听书面板';
  String get listenEngine => '引擎';
  String get listenSleep => '定时';
  String get sleepOff => '不定时';
  String get sleepChapter => '本章';
  String sleepMinutes(int m) => '$m 分钟';
  String sleepLeft(String t) => '$t 后停止';
  String get sleepAtChapterEnd => '读完本章停止';
  String get listenPaused => '已暂停';
  String get listenPlaying => '正在朗读';
  String get listenFinished => '全书读完了';
  String get listenFailed => '朗读引擎出错，已暂停。可以在系统"文字转语音"设置里换一个引擎再试。';
  String get noChineseTitle => '没有可用的中文语音';
  String get noChineseBody => '手机的朗读引擎里没有中文语音。按下面的步骤打开或下载中文语音后，再点"听书"：';
  String get noChineseSteps =>
      '小米 / 红米：设置 → 更多设置 → 无障碍 → 文字转语音（TTS）输出，首选引擎选"系统语音引擎"，下载中文语音包\n'
      '华为 / 荣耀：设置 → 辅助功能 → 无障碍 → 文字转语音输出，选择系统自带的语音引擎\n'
      'OPPO / 一加 / realme：设置 → 其他设置 → 无障碍 → 文字转语音，选择系统自带的引擎\n'
      'vivo / iQOO：设置 → 快捷与辅助 → 无障碍 → 文字转语音输出，选择系统自带的语音引擎\n'
      '其他手机：在系统设置里搜索"文字转语音"，选一个支持中文的引擎并下载中文语音';
  String get noChineseHint => '不同系统版本位置可能略有不同，找不到时在设置里搜索"文字转语音"。';
  String get noChineseStepsIos =>
      '打开 设置 → 辅助功能 → 朗读内容 → 声音 → 中文，选一个声音（比如"婷婷"）并下载，下载好后回来再点"听书"。';
  String get noChineseHintIos => '找不到时在设置里搜索"朗读内容"。';
  String get openTtsSettings => '打开语音设置';
  String get backgroundTitle => '锁屏后继续听书';
  String get backgroundBody =>
      '为了锁屏、切到其他应用后还能接着读，请把大备读书设成允许后台运行：\n\n'
      '小米 / 红米：应用设置里打开"自启动"，"省电策略"选"无限制"\n'
      '华为 / 荣耀：应用启动管理里改为"手动管理"，打开"允许后台活动"\n'
      'OPPO / vivo 等：耗电管理里打开"允许后台运行"\n\n'
      '只需要设置一次。';
  String get backgroundGo => '去设置';
  String get backgroundLater => '知道了';

  // 净化
  String get hiddenTitle => '这里隐藏了广告';
  String get setPurify => '广告净化';
  String get setPurifyHint => '自动识别并隐藏广告文字，原文件不会改动';
  String get setPurifyMarker => '隐藏的地方';
  String get purifyMarkerShow => '显示"广"字标记';
  String get purifyMarkerHide => '完全隐藏';
  String get purifyRulesAdvanced => '净化规则（高级）';
  String get hiddenHint => '下面是被隐藏的原文。如果不是广告，可以恢复显示，以后这本书里同样的文字不再隐藏。';
  String get hiddenRestore => '这不是广告，恢复显示';
  String get hiddenRestored => '已恢复显示';
  String get footnoteTitle => '注释';
  String get footnoteMissing => '这条注释在书里找不到内容';
  String get chapterEndDone => '本章已读完';
  String get chapterEndSeal => '大备';
  String chapterEndStats(String percent, String time, int notes) =>
      '本书已读完 $percent，用时 $time，有 $notes 张笔记卡片';
  String get close => '关闭';
  String get purifyAllowed => '恢复显示的（不当作广告）';
  String get builtinAdFeature => '广告特征识别';
  String get builtinAdFeatureHint =>
      '自动认出不在上面规则里的广告，如"××店欢迎您""加微信××领取""客服电话 138…"';
  String get purifyUndo => '撤销';
  String get purifyOn => '已开启净化';
  String get purifyOff => '已关闭净化，显示原文';
  String get purifyToggle => '净化开关';
  String get purifyRules => '净化规则';
  String get purifyEnabled => '净化广告文字';
  String get purifyEnabledHint => '关掉后显示原文；原文件从不修改';
  String get purifyBuiltin => '内置规则';
  String get purifyAuto => '自动识别（本书）';
  String get purifyAutoHint => '在很多章节里重复出现的行（生成目录时识别，只有 TXT 会自动识别）';
  String get purifyAutoEmpty => '没有识别到重复行';
  String get purifyUser => '我添加的';
  String get purifyUserEmpty => '还没有。阅读时选中文字（或长按一段话）点"标为广告"，就会加到这里。';
  String get purifyScopeLabelAll => '所有书';
  String get purifyScopeLabelBook => '本书';
  String purifyScopeLabelOf(String? title) =>
      title == null ? '某一本书（已删除）' : '只用于《$title》';
  String get purifyDelete => '删除';
  String get builtinUrlLine => '网址广告（整行）';
  String get builtinUrlLineHint => '带网址的短广告行，如"天才一秒记住本站地址：××.net"';
  String get builtinPromoLine => '引流文字（整行）';
  String get builtinPromoLineHint => '如"加入书友QQ群""关注公众号【××】""本书由××整理""求月票"';
  String get builtinInline => '段落中的网址广告';
  String get builtinInlineHint => '长段落里夹着的"（最新章节请访问 www.××.com）"，只删这一截';
  String get readerChapterBroken => '这一章无法显示（文件缺失或损坏）';
  String get readerBack => '返回';
  String get layoutThisBookOnly => '仅应用到当前书籍';
  String get layoutAllBooksShort => '应用到所有书籍';
  String get layoutAllBooks => '这里的排版对全部书籍生效；在书里单独调过排版的书，以书里的为准。';
  String get readerEncodingShort => '编码';
  String get readerBlockBroken => '（这一段显示不出来，已跳过）';
  String readerSectionBroken(String e) => '这一部分读取或排版出错，已跳过，可以继续往后翻。\n\n（$e）';
  String get readerFixedLayout => '这本书是固定版式（漫画、绘本等），暂不支持，显示可能不完整';
  String get readerToc => '目录';
  String readerTocBuilding(int percent, int found) =>
      '目录生成中… $percent%（已找到 $found 章）';
  String get pdfThumbs => '缩略图';
  String get tocShowTo => '显示到';
  String get tocAllLevels => '全部';
  String tocLevel(int n) => '$n 级';
  String get tocExpand => '展开';
  String get tocCollapse => '折叠';
  String get tocReadingAt => '当前读到';
  String tocPageOf(int n) => '第 $n 页';
  String get tocAddBookmark => '添加书签';
  String get tocRemoveBookmark => '移除书签';
  String get tocDeleteBookmark => '删除书签';
  String get tocEdit => '编辑目录';
  String get tocEditHint => '点标题改名；左右箭头调层级；眼睛图标隐藏或显示这一项';
  String get tocEditRestore => '恢复原始';
  String get tocEditSave => '保存';
  String get tocEditRename => '改名';
  String get tocEditLevelUp => '上一级';
  String get tocEditLevelDown => '下一级';
  String get tocEditHide => '隐藏';
  String get tocEditShow => '显示';
  String get tocEditSaved => '目录已保存';
  String get tocToTop => '顶部';
  String get tocToCurrent => '当前';
  String get tocToBottom => '底部';
  String get bookmarkAdded => '已添加书签';
  String get bookmarkRemoved => '已移除书签';
  String get readerTocFailed => '目录生成失败，可以先按进度条阅读';
  String get readerPrevChapter => '上一章';
  String get readerNextChapter => '下一章';
  String get readerEncoding => '文字编码';
  String get readerEncodingHint => '出现乱码时切换编码';
  String readerEncodingChanged(String label) => '已切换为$label';
  String get readerSwitchingEncoding => '正在切换编码…';
  String get readerFirstPage => '已经是第一页';
  String get readerLastPage => '已经是最后一页';
  String get readerIndexBuilding => '目录还在生成，请稍候';
  String get readerFileMissing => '找不到书籍文件，请重新导入';
  String readerOpenFailed(String e) => '打开失败：$e';
  String get readerBookMissing => '找不到这本书';

  // TXT 目录
  String get txtPreamble => '开头';
  String txtSection(int n) => '第 $n 节';

  // 多端同步（网盘）
  String get cloudTitle => '多端同步';
  String get cloudOff => '未开启';
  String get cloudOn => '已开启';
  String get cloudErrorShort => '同步出错';
  String get cloudIntro => '用你自己的网盘在多台手机之间同步书架、阅读进度和笔记。数据直接存进你的网盘，不经过大备读书的服务器。';
  String get cloudKindWebdav => 'WebDAV';
  String get cloudKindS3 => 'S3 兼容存储';
  String get cloudWebdavHint => '坚果云、Nextcloud、群晖 / 威联通等 NAS';
  String get cloudS3Hint => 'AWS S3、Cloudflare R2、阿里云 OSS、腾讯云 COS、MinIO';
  String get cloudUrl => '服务器地址';
  String get cloudUrlHint => '例如 https://dav.jianguoyun.com/dav/';
  String get cloudUser => '用户名';
  String get cloudPassword => '密码';
  String get cloudPasswordHint => '坚果云要填"应用密码"，不是登录密码';
  String get cloudEndpoint => '服务地址（Endpoint）';
  String get cloudEndpointHint => '例如 https://oss-cn-hangzhou.aliyuncs.com';
  String get cloudRegion => '区域（Region）';
  String get cloudRegionHint => '例如 cn-hangzhou；R2 填 auto；不填按 us-east-1';
  String get cloudBucket => '存储桶（Bucket）';
  String get cloudAccessKey => 'Access Key ID';
  String get cloudSecretKey => 'Secret Access Key';
  String get cloudPathStyle => '使用路径风格地址';
  String get cloudPathStyleHint => 'MinIO 和用 IP 地址的自建存储一般要打开；阿里云、腾讯云、AWS 关着';
  String get cloudTrustCert => '信任这台服务器的自签名证书';
  String get cloudTrustCertHint => '只给家里的 NAS 用；公网上的服务不要打开';
  String get cloudPlainHttp => '这是 http 地址：密码和数据不加密，只建议在家里的局域网用';
  String get cloudConnect => '连接并开始同步';
  String get cloudConnecting => '正在连接…';
  String get cloudSave => '保存';
  String get cloudConnected => '已连接，开始同步';
  String get cloudHelpWebdavTitle => '坚果云、NAS 怎么设置';
  List<String> get cloudHelpWebdav => const [
    '坚果云：在网页版登录，点右上角账户名 → 账户信息 → 安全选项 → 第三方应用管理 → 添加应用，生成一个应用密码',
    '服务器地址填 https://dav.jianguoyun.com/dav/，用户名填坚果云账号，密码填刚才生成的应用密码',
    'NAS：在 NAS 上打开 WebDAV 服务（群晖是"WebDAV Server"套件），地址填 NAS 的 https 地址和端口',
  ];
  String get cloudHelpS3Title => '对象存储怎么设置';
  List<String> get cloudHelpS3 => const [
    '先在服务商的控制台建一个存储桶（私有读写）',
    '新建一个只能访问这个存储桶的密钥（子账号或 API 令牌），不要用主账号的密钥',
    '服务地址、区域在服务商的文档里查；Cloudflare R2 的服务地址是 https://<账户 ID>.r2.cloudflarestorage.com，区域填 auto',
  ];
  String get cloudFolderNote => '同步数据放在网盘的"大备读书"文件夹里，请不要手动改里面的文件。';
  String get cloudSyncNow => '立即同步';
  String get cloudSyncing => '正在同步…';
  String get cloudNeverSynced => '还没有同步过';
  String cloudLastSync(String when) => '上次同步：$when';
  String cloudFileUp(int done, int total, String title) =>
      '正在上传书籍文件 ${done + 1}/$total：$title';
  String cloudFileDown(int done, int total, String title) =>
      '正在下载书籍文件 ${done + 1}/$total：$title';
  String get cloudSyncFiles => '同步书籍文件';
  String get cloudSyncFilesHint =>
      '只在 Wi-Fi 下传。书多时会占用不少网盘空间；关着时只同步书名、进度和笔记，另一台手机上显示"本机未导入"';
  String get cloudWaitingWifi => '有书籍文件要传，连上 Wi-Fi 后再传';
  String get cloudWhat =>
      '同步的内容：书架（书名、作者、分组、标签）、阅读进度、笔记和划线、书单、净化规则、读完的纸质书。语音笔记的录音只留在录音的那台手机上。';
  String get cloudDevices => '网盘里的设备';
  String get cloudThisDevice => '这台手机';
  String cloudOtherDevice(String platform) =>
      platform.isEmpty ? '另一台设备' : '另一台 $platform 设备';
  String get cloudDevicesNone => '还没有设备同步过';
  String get cloudEdit => '修改设置';
  String get cloudStop => '停止同步';
  String get cloudStopTitle => '停止同步？';
  String get cloudStopBody =>
      '这台手机不再同步。手机上的书、进度和笔记都保留；网盘里的同步数据也保留，以后重新连接可以接着用。';
  String get cloudStopped => '已停止同步';
  String cloudClockOff(int minutes) =>
      '手机时间和服务器差了约 $minutes 分钟。同步按修改时间决定谁覆盖谁，请在系统设置里打开"自动设置时间"';
  String get cloudErrNetwork => '连不上：检查网络和服务器地址';
  String get cloudErrAuth => '用户名或密码（密钥）不对；坚果云要用应用密码';
  String get cloudErrForbidden => '没有权限：检查这个账号（密钥）能不能读写';
  String get cloudErrNotFound => '找不到：检查服务器地址或存储桶名';
  String get cloudErrQuota => '网盘空间满了';
  String get cloudErrBusy => '请求太频繁，被网盘限制了，过一会儿再同步';
  String get cloudErrCertificate => '证书不受信任：自签名证书的 NAS 请打开"信任这台服务器的自签名证书"';
  String get cloudErrClock => '手机时间不准，请在系统设置里打开"自动设置时间"';
  String get cloudErrRegion => '区域（Region）填得不对';
  String get cloudErrServer => '服务器出错了，稍后再试';
  String get cloudErrTooNew => '网盘里的同步数据来自更新版本的大备读书，请先更新 App';
  String get cloudErrBadConfig => '请填完整；地址要以 https:// 或 http:// 开头';
  String cloudErrWithDetail(String message, String detail) =>
      '$message（$detail）';

  // 相对时间（上次同步）
  String get justNow => '刚刚';
  String minutesAgo(int m) => '$m 分钟前';
  String todayAt(String hm) => '今天 $hm';
  String dateAt(int month, int day, String hm) => '$month月$day日 $hm';

  // 其他设备的进度
  String remoteProgress(String where) => '其他设备读到了$where，要跳过去吗？';
  String remoteProgressWhere(String? chapter, int percent) =>
      chapter == null ? ' $percent%' : '「$chapter」（$percent%）';
  String get remoteProgressJump => '跳转';

  // 笔记：录音在另一台手机上
  String get noteAudioElsewhere => '录音保存在录音的那台手机上';

  // 导航、我的、快捷设置、字体
  String get tabShelf => '书架';
  String get tabNotes => '笔记';
  String get tabMe => '我的';
  String get tabLibrary => '书库';
  String get libraryTitle => '书库';
  String get librarySubtitle => '公版书库';
  String get libraryFeatured => '精排推荐';
  String get libraryAll => '全部书目';
  String get libraryMore => '更多好书正在精排，陆续上架';
  String get librarySearch => '搜索书名、作者、分类';
  String libraryResults(int n) => '找到 $n 本';
  String get libraryNoMatch => '没有找到符合的书';
  String get libraryFilterLang => '语言';
  List<String> get libraryLangNames => const ['中文', '英文'];
  String get libraryFilterStatus => '状态';
  String get libraryStatusAvailable => '可以读';
  String get libraryFilterTag => '分类';
  String get libraryFilterReset => '清除筛选';
  String get libraryEdition => '这一版';
  String get libraryAdd => '加入书架';
  String get libraryRead => '去阅读';
  String get libraryOnShelf => '在书架';
  String get librarySoon => '即将上架';
  String libraryAdded(String title) => '《$title》已加入书架';
  String get libraryAddFailed => '没能加入书架，请再试一次';
  String get libraryDownload => '下载';
  String libraryDownloadSize(String size) => '下载（$size）';
  String libraryDownloading(int percent) => '下载中 $percent%';
  String get libraryDownloadFailed => '下载失败，请检查网络后再试';
  String get libraryChecksumFailed => '下载的文件和书库里的对不上，请再试一次';
  String get libraryRefreshFailed => '书目没有刷新，请检查网络';
  String get setFont => '字体';
  String get setBackground => '背景';
  String get setSpacing => '间距';
  List<String> get spacingNames => const ['紧凑', '标准', '宽松'];
  String get setTurnShort => '翻页';
  String get turnScrollShort => '滚动';
  String get glanceToday => '今日阅读';
  String get glanceMinutes => '分钟';
  String glanceGoal(int m) => '目标 $m 分钟';
  String get glanceGoalDone => '今天的目标完成了';
  String get glanceGoalTitle => '每天读多久';
  String get glanceStreak => '连续阅读';
  String get glanceDays => '天';
  String glanceLongest(int n) => '最长 $n 天';
  String get setPagesShort => '页面';
  String get pagesOne => '单页';
  String get pagesTwo => '双页';
  String get setTwoPages => '横屏时两页并排';
  String get setTwoPagesHint => '平板横着拿时左右各一页，像翻开的纸书；上下滚动时还是一页';
  String get moreSettings => '更多设置';
  String get readingSettings => '阅读设置';
  String get settingsReading => '阅读';
  String get settingsFonts => '字体';
  String get settingsPurify => '净化';
  String get settingsListen => '听书';
  String get settingsAbout => '关于';
  String get epubUnifiedShort => '统一';
  String get epubBookShort => '书籍自带';
  String get purifyMarkerShowShort => '留"广"字';
  String get aboutVersion => '版本';
  String get aboutLicenses => '开源许可';
  String get aboutWebsite => '官方网站';
  String get aboutFaq => '常见问题';
  String get aboutQq => 'QQ 群反馈';
  String get aboutXhs => '小红书反馈';
  String get aboutQqJoin => '打开 QQ 加群';
  String get aboutQqCopy => '复制群号';
  String aboutQqCopied(String n) => '群号 $n 已复制';
  String get aboutOpenFailed => '打不开链接，请检查手机里有没有浏览器';
  List<String> get faqQuestions => const [
    '书会上传到网上吗？',
    '能导入哪些格式？',
    '电脑上的书怎么传到手机？',
    '换手机、重装后书和笔记还在吗？',
    '打开 TXT 是乱码怎么办？',
    '正文里的广告是怎么去掉的？删错了怎么办？',
    '字体下载不了怎么办？',
    '听书没有声音？',
    'AI 问答怎么用？要钱吗？',
    '发现问题怎么反馈？',
  ];
  List<String> get faqAnswers => const [
    '不会。导入时书被复制到 App 自己的文件夹里，只在这台手机上；原来那份文件可以删掉。只有你打开了多端同步里的"同步书籍文件"时，书才会存进你自己的网盘。',
    'TXT、EPUB、MOBI、AZW3、PDF。几本书打成的 zip 压缩包也能直接选，里面的书会一本一本导入。有版权保护（DRM）的书和 KFX 格式打不开；RAR、7z 压缩包请先解压，或者改打包成 zip。',
    '书架右上角 → 导入书籍 → Wi-Fi 传书：电脑和手机连同一个 Wi-Fi，电脑浏览器打开页面上显示的地址，把书拖进去就行。',
    '覆盖安装新版本不会丢数据，不要先卸载。换手机前在"我的 → 数据与存储"里备份，把备份文件拷到新手机上再恢复；也可以用"多端同步"在几台手机之间同步。',
    'App 会自动识别 GBK、Big5、UTF-8 等编码，极少数文件会认错。遇到乱码请告诉我们（不用发书，说一下来源和现象就好）。',
    '"净化"会把夹在正文里的网址、推广语藏起来，留一个灰色的"广"字。点它能看原文，也能标"这不是广告"。不想要时在阅读设置里关掉净化。',
    '字体文件比较大，请在网络好的时候下载；下载会依次换几个地址重试。也可以在字体页"添加字体"，用你自己手机里的字体文件。',
    '听书用的是手机系统的朗读引擎。请在手机设置里搜"文字转语音"，看看有没有装好语音引擎、有没有下载中文语音包；装好后回到听书面板选这个引擎。',
    '在"设置 → AI 助手"里填你自己的 AI 服务（DeepSeek、通义千问、Kimi 等）的 API Key。费用由服务商按用量收取，大备读书不收费，也不经手你的问题。',
    '欢迎在"我的"页面加 QQ 群或在小红书上找到我们，也可以在 GitHub 上提 Issue。请不要发送受版权保护的书籍文件。',
  ];

  /// 常见问题里 iOS 上换掉的两条回答（换手机、听书没声音），问题不变
  String get faqDataIos =>
      '用同一个开发者签名覆盖安装新版本不会丢数据，不要先删掉 App。换手机前在"我的 → 数据与存储"里备份，'
      '在分享面板里选"存储到文件"或发到电脑，到新手机上再恢复；也可以用"多端同步"在几台设备之间同步。';
  String get faqTtsIos =>
      '听书用的是 iPhone 自带的朗读声音。请在 设置 → 辅助功能 → 朗读内容 → 声音 里看看有没有下载中文声音；'
      '声音太小时，在听书时按音量键调大。';

  // ---------------- 版本和检查更新 ----------------
  String aboutVersionValue(String v) => '测试版 v$v';
  String updateTitle(String v) => '发现新版本 v$v';
  String updateSize(String size) => '安装包约 $size';
  String get updateKeepData => '直接安装就会覆盖旧版，书、笔记和阅读进度都会保留。请不要先卸载旧版。';
  String get updateSkip => '跳过这个版本';
  String get updateLater => '以后再说';
  String get updateDownload => '去下载';
  String get updateCheck => '检查更新';
  String get updateChecking => '正在检查…';
  String get updateLatest => '已经是最新版本';
  String get updateFailed => '检查更新没成功，请稍后再试';
  String get updateAuto => '自动检查更新';
  String get updateAutoHint => '打开 App 时读取官网上的版本号，不发送任何个人信息';
  String get updateNew => '有新版本';
  String get updateOpenFailed => '打不开浏览器，下载地址已复制';

  // ---------------- 数据与存储 ----------------
  String get meDataStorage => '数据与存储';
  String get dataWhere => '这些都存在这台手机上 App 自己的文件夹里，不上传';
  String get dataBooks => '书籍文件';
  String dataBooksCount(int n) => '$n 本';
  String get dataDatabase => '笔记、进度和设置';
  String get dataVoice => '语音笔记的录音';
  String dataVoiceCount(int n) => '$n 条';
  String get dataImages => '封面和图片';
  String get dataFonts => '下载的字体';
  String get dataTotal => '合计';
  String get dataExportNotes => '导出全部笔记';
  String get dataExportNotesSub => 'Obsidian 能打开的文件夹，存到"下载/大备读书"';
  String get dataExportNotesSubIos => 'Obsidian 能打开的文件夹，用分享面板存到"文件"或发到电脑';
  String get dataNoNotes => '还没有笔记';
  String get dataBackup => '备份全部数据';
  String get dataBackupSub => '笔记、划线、进度、书单、设置和录音，存到"下载/大备读书"；不含书的文件';
  String get dataBackupSubIos => '笔记、划线、进度、书单、设置和录音，用分享面板存到"文件"；不含书的文件';
  String get dataRestore => '从备份恢复';
  String get dataRestoreSub => '选一个备份文件，换回备份时的数据';
  String get dataNoSpace => '手机存储空间不够，清理一些空间后再试';
  String get backupWorking => '正在备份…';
  String get backupFailed => '备份没成功，请再试一次';
  String get backupDoneTitle => '已备份';
  String backupDoneBody(String name) =>
      '保存在"下载/大备读书/$name"。\n\n建议再发到电脑或网盘存一份：换手机、手机丢了也能找回。';
  String get backupSend => '发送到…';
  String get backupFilePrefix => '大备读书备份';
  String backupReadme(
    String date,
    int books,
    int notes,
    int voices,
    String folder,
  ) =>
      '''大备读书备份
备份时间：$date
内容：$books 本书的阅读进度、书单和设置，$notes 条笔记（其中 $voices 条有录音）。书的文件本身不在备份里。

1. 恢复：在大备读书里打开 我的 → 数据与存储 → 从备份恢复，选这个文件。

2. 不用大备读书也能看笔记："$folder"文件夹里每条笔记是一个 .md 文件（Markdown 纯文本），
   用任何文本编辑器都能打开；用 Obsidian 打开这个文件夹，笔记之间的关联也在。

3. data/dabeidushu.sqlite 是 SQLite 数据库（公开的通用格式），可以用免费的 DB Browser for SQLite 等工具打开，
   笔记在 notes 表里，书在 books 表里。语音笔记的录音在 data/notes/ 文件夹里，文件名是笔记的编号。
''';
  String get restoreReading => '正在读取备份…';
  String get restoreWorking => '正在恢复…';
  String restoreConfirmTitle(String date) => '恢复 $date 的备份？';
  String restoreConfirmBody(int books, int notes) =>
      '书架、笔记、阅读进度、书单和设置会换成备份里的（$books 本书、$notes 条笔记），备份之后新加的笔记和划线会没有。\n\n书的文件不在备份里：这台手机上没有的书，重新导入同一个文件就会接上进度和笔记。';
  String get restoreAction => '恢复';
  String get restoreDone => '已恢复备份';
  String get restoreFailed => '恢复没成功，请再试一次';
  String get restoreNotBackup => '这不是大备读书的备份文件';
  String get restoreTooNew => '这个备份来自更新版本的大备读书，请先升级 App';
  String get restoreCorrupt => '备份文件损坏了（可能没下载完），换一个试试';
  String get restoreUnsupported => '这台手机暂时不能从备份恢复';
  String get fontSystemFull => '系统字体';
  String get fontSystemMeta => '手机自带的字体，不用下载';
  String get fontsTitle => '正文字体';
  String get fontsIntro =>
      '下载后所有书都能用。都是可以免费使用的字体（开源许可、公有领域或作者声明免费商用）；字体文件只存在这台手机上。';
  String fontDownloadTitle(String name) => '下载「$name」？';
  String fontDownloadBody(String size, String style) =>
      '$style。大小约 $size，下载后所有书都能用。';
  String get fontDownload => '下载';
  String fontDownloadSize(String size) => '下载 $size';
  String get fontUse => '使用';
  String get fontInUse => '使用中';
  String get fontDelete => '删除字体';
  String fontLicenseOf(String license) => switch (license) {
    'PD' => '公有领域',
    'Free' => '作者声明免费商用',
    'mine' => '自己添加',
    _ => '$license 开源',
  };
  List<String> get fontGroupNames => const [
    '全部',
    '宋体',
    '楷体',
    '黑体',
    '其他',
    '英文',
    '我的',
  ];
  String get latinFontsIntro =>
      '书里的英文字母和数字用这里选的字体，汉字照样用正文字体，两边分开选。都是 OFL 开源字体，带斜体和粗体。';
  String get latinFollow => '跟随正文字体';
  String get latinFollowShort => '跟随正文';
  String get latinFollowMeta => '英文用正文字体自带的字母';
  String get setLatin => '英文';
  String get setLatinFont => '英文字体';
  String get setLatinSize => '英文字号';
  String latinSizeValue(int percent) => '$percent%';
  String get fontAdd => '添加字体';
  String get fontAddHint => '可以添加手机里的 TTF、OTF 字体文件。请只添加你有权使用的字体。';
  String get fontAddUnsupported => '这台设备暂时不能添加字体';
  String fontAdded(String name) => '已添加并使用「$name」';
  String get fontAddNotFont => '这个文件不是能用的字体（只支持 TTF、OTF）';
  String get fontAddTooLarge => '字体文件太大了（最大 80 MB）';
  String get fontMore => '更多字体';
  String shelfCount(int n) => '$n 本';

  // 书架 2
  List<String> get shelfViewNames => const ['网格', '列表'];
  String shelfSwitchView(String name) => '切换视图（现在是$name）';
  String get shelfFilter => '筛选';
  String get filterGroupBy => '分类方式';
  String get filterOnly => '只看';
  String get filterAll => '全部';
  List<String> get groupByNames => const [
    '不分类',
    '资源类型',
    '标签',
    '作者',
    '状态',
    '字数',
    '书单',
  ];
  String get filterSort => '排序';
  List<String> get sortNames => const ['加入时间', '最近阅读', '进度', '书名', '字数'];

  /// 每种排序的两个方向（第 i 种排序是第 2i、2i+1 项）：从大到小、从小到大
  List<String> get sortDirNames => const [
    '新的在前',
    '旧的在前',
    '最近的在前',
    '最早的在前',
    '从高到低',
    '从低到高',
    '倒序',
    '顺序',
    '从多到少',
    '从少到多',
  ];
  String selectedCount(int n) => '已选 $n 本';
  String get selectAll => '全选';
  String get addToBooklist => '加入书单';
  String get editTags => '标签';
  String get deleteSelected => '删除';
  String get exitSelection => '退出多选';
  String deleteManyTitle(int n) => '从书架删除这 $n 本书？';
  String get deleteManyFile => '同时删除已导入的书籍文件';
  String deletedMany(int n) => '已删除 $n 本书';
  String get tagsTitle => '标签';
  String get tagsHintSingle => '点选标签，第一个是主标签（书脊视图按它分类）';
  String tagsHintMany(int n) => '给这 $n 本书加上标签（已有的保留）';
  String get tagsCustomHint => '自定义标签';
  String get tagsAdd => '添加';
  String get tagsPrimary => '主';
  String get tagsSaved => '标签已更新';
  String get booklistNew => '新建书单';
  String get booklistName => '书单名字';
  String booklistAdded(String name, int n) => '已把 $n 本书加入「$name」';
  String get booklistNone => '还没有书单，先新建一个';
  String get suggestTagsTitle => '使用书自带的分类标签？';
  String get suggestTagsUse => '使用';
  String get suggestTagsSkip => '不用';
  String pdfKindTitle(int n) =>
      n == 1 ? '这份 PDF 是书籍还是文献？' : '这 $n 份 PDF 是书籍还是文献？';
  String get pdfKindHint => '文献可以填文献信息、导出引用，问 AI 时默认不防剧透。以后可在书的详情里改。';
  String get resourceKind => '资源类型';
  String resourceKindSet(String kind) => '已设为$kind';
  String get confirm => '确定';
  String get done => '完成';

  // 笔记 2
  String notesCount(int n) => '$n条笔记';
  String get notesViewGrid => '网格';
  String get notesViewList => '列表';
  String notesSwitchView(String name) => '切换视图（现在是$name）';
  String notesSelected(int n) => '已选 $n 条';
  String get notesSelectGroup => '全选本组';
  String get notesUnselectGroup => '取消本组';
  String get notesSelectBook => '全选本书';
  String get notesUnselectBook => '取消本书';
  String notesGoneBooks(int n) => '已删除的书 · $n 本';
  String notesGoneBooksHint(int n) => '书已从书架删除，$n 条笔记还在';
  String get notesBookRemoved => '已从书架删除';
  String notesBookTotal(int n) => '共 $n 条笔记';
  String notesKindThought(int n) => '想法 $n';
  String notesKindMark(int n) => '划线 $n';
  String notesKindExcerpt(int n) => '摘录 $n';
  String notesBookReading(int percent) => '在读 $percent%';
  String get notesBookFinished => '已读完';
  String get notesBookUnread => '未读';
  String notesBookTime(String t) => '读了 $t';
  String notesDeleteMany(int n) => '删除这 $n 条笔记？';
  String notesDeleted(int n) => '已删除 $n 条笔记';
  List<String> get noteGroupNames => const ['按书', '按类别', '按颜色', '不分组'];
  String get notesNoTag => '未分类';
  String get notesNoColor => '无颜色';
  String get noteDetail => '笔记';
  String get noteTags => '类别';
  String get noteTagNew => '自定义';
  String get noteColor => '颜色';
  String get noteColorNone => '无';
  String get noteEdit => '编辑';
  String get cardTitle => '生成卡片';
  String cardMore(int n) => '一张卡片最多放 $n 条，只放了前 $n 条';
  String get cardSaveToGallery => '存到相册';
  String get cardStyleTemplate => '样式';
  String get cardStylePalette => '配色';
  String get cardStyleFont => '字体';
  List<String> get cardTemplateNames => const [
    '经典',
    '双色',
    '纸页',
    '浮雕',
    '信笺',
    'AI 定制',
  ];
  String get cardPaletteNote => '笔记颜色';
  List<String> get cardPaletteNames => const [
    '米杏枫绿',
    '勃艮第红',
    '稻草烟蓝',
    '香槟森绿',
    '奶油雾蓝',
    '月白墨黑',
    '燕麦可可',
    '雾粉莓紫',
  ];
  String get cardFontDefault => '默认';
  String get cardPhoto => '我的图片';
  String get cardPhotoRemove => '不用图片';
  String cardFontNotReady(String name) => '「$name」还没下载，下载后就能用在卡片上';
  String get cardFontGo => '去下载';
  String get cardShare => '分享';
  String get cardSaved => '已存到相册（图片/大备读书）';
  String get cardSavedPhotos => '已存到相册';
  String get cardSaveFailed => '没能存进相册，请再试一次';
  String get cardPhotosDenied => '没有权限存进相册：请在"设置 → 大备读书 → 照片"里允许添加照片';
  String get shareUnsupported => '这台手机的系统版本太低，暂时不能保存（需要安卓 10 及以上）';
  String get mdExport => '导出';
  String get exportTitle => '导出笔记';
  String get exportHint => '导出成 Obsidian 能打开的文件夹（压缩包），笔记之间的关联会保留。可以多选几本书。';
  String exportPicked(int books, int notes) => '已选 $books 本书 · $notes 条笔记';
  String exportGo(int books, int notes) => books == 0 ? '导出' : '导出（$notes 条）';
  String get exportAllBooks => '全选所有书';
  String exportManyBooks(int n) => '$n本书';
  String exportSaved(String name, int n) => '已导出 $n 条笔记，保存到"下载/大备读书/$name"';
  String exportBrokenTitle(int n) => '有 $n 条关联的笔记不在这次导出里';
  String get exportBrokenHint =>
      '导出的文件里，这些关联会显示成没连上的链接。以后把它们也导出、解压到同一个文件夹，会自动连上。';
  String get exportAnyway => '仍然导出';
  String get mdExportBook => '导出本书笔记';
  String get mdExportGroup => '导出这一组笔记';
  String get mdNote => '笔记';
  String get mdManyBooks => '多本书';
  String mdSaved(String name) => '已保存到"下载/大备读书/$name"';
  String get mdShare => '分享笔记';

  // 我的 2、设置、书单、阅读统计
  String get settingsTitle => '设置';
  String get catVisual => '视觉';
  String get catVisualSummary => '语言、界面字体、夜间、沉浸式、时间电量';
  String get setLanguage => '语言';
  String get setLanguageSystem => '跟随系统';
  String get setLanguageHint => '界面上的文字；书的正文不翻译';
  String get catLayout => '排版';
  String get catLayoutSummary => '字号、正文字体、行距、段距、页边距、缩进、对齐、字重（全部书籍）';
  String get catControl => '操作';
  String get catControlSummary => '翻页方式、选文字的方式、音量键、屏幕常亮、随笔记图标';
  String get catPurify => '净化';
  String get catPurifySummary => '净化开关、隐藏方式、净化规则';
  String get appFont => '界面字体';
  String get meBooklists => '书单';
  String meBooklistCount(int n) => '$n 个';
  String get meStats => '阅读统计';
  String meStatsToday(String t) => '今天 $t';
  String get booklistsEmpty => '还没有书单。\n可以在书架上长按书，选"加入书单"，也可以在这里新建。';
  String get booklistRename => '改名';
  String get booklistDelete => '删除书单';
  String booklistDeleteTitle(String name) => '删除书单「$name」？';
  String get booklistDeleteBody => '只删除书单，书还在书架上。';
  String get booklistAddBooks => '加书';
  String get booklistRemove => '移出书单';
  String get booklistEmpty => '书单里还没有书，点右上角加书。';
  String get booklistViewSpine => '换成书脊';
  String get booklistViewCover => '换成封面';
  String get booklistManage => '管理';
  String get booklistEmptyShort => '还没有书，点"管理"加书';
  String get booklistAllIn => '书架上的书都在这个书单里了';

  // 隐藏书单
  String get hiddenList => '隐藏书单';
  String get hiddenSummaryLocked => '需要密码';
  String get hiddenSummaryNew => '设好密码后，放进来的书不在书架和笔记里显示';
  String get hiddenSetTitle => '设置隐藏书单的密码';
  String get hiddenNewTitle => '设置新密码';
  String get hiddenSetHint =>
      '密码只存在这台手机上，换手机要重新设置。忘了密码时，可以用手机的面容、指纹或锁屏密码验证身份后重设。';
  String get hiddenSetHintNoAuth =>
      '密码只存在这台手机上，换手机要重新设置。这台手机没有设锁屏密码，忘了密码就没法重设，请记牢。';
  String get hiddenPassword => '密码';
  String get hiddenPasswordAgain => '再输一次';
  String get hiddenPasswordMismatch => '两次输的不一样';
  String get hiddenWrong => '密码不对';
  String get hiddenUnlock => '打开';
  String get hiddenLockedHint => '输入密码打开隐藏书单';
  String get hiddenForgot => '忘记密码';
  String get hiddenForgotReason => '验证身份后重设隐藏书单的密码';
  String get hiddenNoDeviceAuth => '这台手机没有设锁屏密码（或者系统不支持），没法验证身份。设好锁屏密码后再来重设。';
  String get hiddenBioReason => '打开隐藏书单';
  String get hiddenUseBio => '用面容 / 指纹解锁';
  String get hiddenBioNone => '这台手机没有录入面容或指纹';
  String get hiddenChangePassword => '修改密码';
  String get hiddenPasswordChanged => '密码改好了';
  String get hiddenTabBooks => '书';
  String get hiddenTabNotes => '笔记';
  String get hiddenEmpty => '隐藏书单里还没有书。\n点右上角从书架上加书，或者在书架上长按书，选"加入书单"。';
  String get hiddenNotesEmpty => '隐藏的书里还没有笔记';
  String hiddenAdded(int n) => '已把 $n 本书放进隐藏书单，书架上不再显示';
  String get hiddenRemove => '移出隐藏书单（放回书架）';
  String get hiddenExportNotes => '导出这些笔记';
  String get hiddenNote => '隐藏书单里的书';

  // 竖排、阅读方向
  String get setWriting => '版式';
  String get writingHorizontal => '横排';
  String get writingVertical => '竖排';
  String get setDirection => '阅读方向';
  String get directionLtr => '左→右';
  String get directionRtl => '右←左';
  String get directionLtrFull => '从左往右（下一页在右边）';
  String get directionRtlFull => '从右往左（下一页在左边）';
  String get verticalNoScroll => '竖排时不能上下滚动，按平移翻页';
  String get pdfDirectionSideways => '阅读方向只对左右翻页、左右连续有效';
  String get pdfSelectScanned => '这一页没有文字层（扫描的图片），可以用框选摘录';
  String get statsTodayLabel => '今天';
  // 时长（阅读统计、我的）
  String get timeUnderMinute => '不到 1 分钟';
  String timeMinutes(int m) => '$m 分钟';
  String timeHours(String h) => '$h 小时';
  String timeHoursMinutes(int h, int m) => '$h 小时 $m 分钟';
  String get statsWeek => '近 7 天';
  String statsListen(String t) => '其中听书 $t';
  String statsListenShort(String t) => '听书 $t';
  String get statsCharsEstimated => '字（估算）';
  String get statsBookGone => '已删除的书';

  // 书架、笔记、统计
  String shelfTotal(int n) => '$n本书';
  String get shelfFilterEmpty => '这一类里还没有书';
  List<String> get readingScopeNames => const ['本次', '今日', '本周'];
  List<String> get readingScopeTitles => const ['本次在读', '今日在读', '本周在读'];
  List<String> get readingScopeEmpty => const [
    '这次打开后读过的书\n会放在这里',
    '今天读过的书\n会放在这里',
    '这周读过的书\n会放在这里',
  ];
  String get mottoDefault => '我的书架我做主，不是算法。';
  String get mottoTitle => '书架语录';
  String get mottoEdit => '修改书架语录';
  String get mottoReset => '恢复默认';
  String get selectNone => '全不选';
  String get bookRename => '重命名';
  String get bookRenameTitle => '书名';
  String get bookRenameAuthor => '作者';
  String get bookInfo => '详情';
  String get bookInfoFormat => '格式';
  String get bookInfoChars => '字数';
  String bookInfoCharsValue(int n) => '约 ${formatWan(n)} 字';
  String get bookInfoAdded => '导入时间';
  String get bookInfoOpened => '上次打开';
  String get bookInfoNever => '还没打开过';
  String get bookInfoProgress => '进度';
  String get bookInfoDone => '读完';
  String get shelfMore => '更多';
  String get shelfMoreOneOnly => '只选一本书时可以看';
  String get bookExport => '导出';
  String get bookShare => '分享';
  String bookExported(int n, int skipped) =>
      '已导出 $n 本书${skipped > 0 ? '（$skipped 本在这台手机上没有文件，已跳过）' : ''}';
  String get bookExportFailed => '没能导出，换一个文件夹再试试';
  String get bookShareFailed => '没能分享，请稍后再试';
  String get bookSharePacking => '正在打包……';
  String bookShareZipName(int n) => '大备读书-$n本书';
  String get bookFilesNone => '选中的书在这台手机上没有文件（纸质书或来自其他设备），不能导出、分享';
  String bookFilesSkipped(int n) => '$n 本书在这台手机上没有文件，已跳过';
  // 我的形象
  String get profileTitle => '我的形象';
  String get profileNoName => '给自己起个昵称';
  String get profileNoSignature => '写一句个性签名';
  String get profileAvatar => '头像';
  String get profileAvatarPreset => '预设头像';
  String get profilePickPhoto => '从相册选择';
  String get profilePhotoHint => '最后一个是从相册选一张图片';
  String get profilePhotoUnsupported => '这台设备暂时不能选图片';
  String get profilePhotoFailed => '没能读取这张图片，换一张试试';
  String get profileNickname => '昵称';
  String get profileSignature => '个性签名';
  String get mottoShowAvatar => '显示我的头像';
  String get mottoBackground => '背景';
  String get mottoBgGirl => '油画女孩';
  String get mottoBgBoardwalk => '栈道漫步';
  String get mottoBgWindmill => '水边风车';
  String get mottoBgCottage => '涂鸦木屋';
  String get mottoBgPhoto => '我的图片';
  String get mottoPickPhoto => '选几张图片做背景';
  String get mottoShowText => '显示我的语录';
  String get mottoPhotoClearHint => '不显示语录时，图片原样铺满这一块';
  String get mottoPhotoHint => '照片淡淡地铺在底下，不影响看字；可以选几张，轮流换';
  String get mottoPhotoAdd => '添加照片';
  String get mottoPhotoRemove => '去掉这张';
  String mottoPhotosFull(int n) => '最多放 $n 张';
  String get mottoInterval => '换一张';
  String mottoIntervalName(int seconds) =>
      seconds < 60 ? '$seconds 秒' : '${seconds ~/ 60} 分钟';
  String get mottoOpacity => '照片透明度';
  String get paperAdd => '录入纸质书';
  String get paperEdit => '纸质书';
  String get paperTitle => '书名';
  String get paperAuthor => '作者';
  String get paperAuthorHint => '可以以后再补';
  String get paperHint => '录入的纸质书算作已读完，单独放在"读完的书"下面的"纸质书"一排里（不算进"已在大备读完"和总览）';
  String get paperSave => '保存';
  String get paperDelete => '删除';
  String get paperAdded => '已录入';
  String paperRow(int n) => n == 0 ? '纸质书' : '纸质书 $n 本';
  String get paperEmpty => '读完的纸质书也可以记在这里，点"录入纸质书"填上书名就行。';
  String get readStateTitle => '阅读状态';
  String get readStateReading => '在读';
  String get readStateUnread => '未读';
  String get readStateDone => '读完';
  String get readStateHint => '不选时按阅读进度算（没打开过是未读，读到最后是读完）；再点一下选中的就取消';

  String get statsOverview => '总览';
  String get statsPace => '节奏';
  String get statsEachBook => '每本书';
  String get statsFinishedTitle => '我的藏书';
  String get statsShelfLead => '书架上共有';
  String get statsShelfUnit => '本书';
  String get statsHabits => '阅读习惯';
  String get reportTitle => '年度阅读报告';
  List<String> get reportStyleNames => const ['深色书墙', '月历书架'];
  String reportYear(int y) => '$y 年';
  String get reportSave => '存到相册';
  String get reportShare => '分享';
  String get reportSaved => '已存到相册（图片/大备读书）';
  String reportFileName(int y) => '大备读书-$y年度阅读报告';
  String get reportKicker => '大备读书　·　年度阅读报告';
  String get reportWallTitle => '读过的世界';
  String get reportCalendarTitle => '阅读书单';
  String get reportTime => '阅读时长';
  String get reportFinished => '读完';
  String get reportDays => '阅读天数';
  String get reportChars => '阅读字数';
  String get reportHours => '小时';
  String get reportMinutes => '分钟';
  String get reportBooksUnit => '本';
  String get reportDaysUnit => '天';
  String get reportCharsUnit => '字';
  String get reportNoFinished => '这一年还没有读完的书。\n读完一本，它就会出现在这面墙上。';
  String reportMore(int n) => '还有\n$n 本';
  String get reportLastFinished => '这一年最后读完的书';
  String reportFinishedIn(int m) => '$m 月读完';
  String reportFavorite(String period) => '最常在$period读书';
  String reportStreak(int n) => '最长连读 $n 天';
  String reportBestMonth(int m) => '$m 月读得最多';
  String get reportPersonaLabel => '阅读性格';
  List<String> get reportPersonas => const [
    '夜深人静的守灯人',
    '清晨开卷的早读者',
    '午后闲读的散步者',
    '灯下夜读的归人',
  ];
  String get reportPersonaNone => '还在等第一页';
  String get reportSignature => '书中自有天地';
  String reportFontHint(String size) => '下载思源宋体（约 $size），报告按纸书的字排版；不下载用系统字体';
  String reportFontLoading(int pct) => '正在下载思源宋体 $pct%';
  String get reportFontFailed => '字体没下载成功，先用系统字体';
  String get reportFontRetry => '重试';
  List<String> get periodNames => const ['凌晨', '上午', '下午', '晚间'];
  String get habitMost => '读得最多';
  String habitLine(String period) => '你最常在$period读书。';
  String get habitEmpty => '还没有阅读记录。读一会儿书，这里就会画出你常在什么时候读。';
  String get statsActivity => '活动';
  String get statsPrevYear => '上一年';
  String get statsNextYear => '下一年';
  String statsYearTotal(int year, String t) => '$year 年共 $t';
  String statsDayTotal(int m, int d, String t) => '$m 月 $d 日 · $t';
  String statsMonth(int m) => '$m月';
  String get statsLess => '少';
  String get statsMore => '更多';
  String get statsTime => '阅读时长';
  String get statsChars => '阅读字数';
  String statsAbout(String n) => '约 $n 字';
  String get statsBooks => '读过';
  String statsBookCount(int n) => '$n 本';
  String statsFinishedCount(int n) => '读完 $n 本';
  String get statsDays => '读书天数';
  String statsDayCount(int n) => '$n 天';
  String statsSince(String d) => '$d 起';
  String get statsPerWeek => '平均每周读完';
  String get statsPerMonth => '平均每月读完';
  String statsBooksRate(double v) => v == 0
      ? '0 本'
      : v < 0.05
      ? '不到 0.1 本'
      : '${v < 10 ? v.toStringAsFixed(1) : v.toStringAsFixed(0)} 本';
  String get statsSpeed => '阅读速度';
  String get statsSpeedUnknown => '多读一会儿再看';
  String statsSpeedValue(String n) => '每小时约 $n 字';
  String statsBookChars(String n) => '全书约 $n 字';
  String statsReadChars(String n) => '读了约 $n 字';
  String get statsFinishedLead => '已在大备读完';
  String get statsFinishedUnit => '本书';
  List<String> get finishedViewNames => const ['书脊', '书堆', '书墙', '卡片'];
  String finishedStackHeight(String h) => '叠起来约 $h 高';
  String finishedHeightCm(int cm) => '$cm 厘米';
  String finishedHeightM(String m) => '$m 米';
  String finishedMonth(int m) => '$m 月';
  String get statsFinishedEmpty => '还没有读完的书。\n读完一本，它就会立在这里。';
  String get catShelf => '书架';
  String get catShelfSummary => '在读区显示哪些书、样式，封面每排的高度，没有封面时的样式';
  String get setReadingScope => '在读区显示';
  String get setReadingScopeHint => '书架第一排右边，读完的书不显示';
  String get setGridRow => '封面视图每排高度';
  String get setGridRowHint => '等于列表视图的两排或一排，切换视图时每排的细线不动';
  List<String> get gridRowNames => const ['列表两排', '列表一排'];

  // 阅读背景图、自动阅读、在读区卡片
  String get themeRice => '宣纸';
  String get themeIvory => '象牙';
  String get themeAged => '旧纸';
  String get themeWatercolor => '水彩纸';
  String get themeMoon => '月白';
  String get themeInkwash => '水墨';
  String get themeLinen => '亚麻';
  String get themePea => '豆青';
  String get themeMist => '雾蓝';
  String get themeGraphite => '石墨';
  String get themeEbony => '乌木';
  String get themeWalnut => '胡桃';
  String get themeDusk => '暮紫';
  String get themeTeal => '青黛';
  String get themeMidnight => '夜空';
  String get autoRead => '自动阅读';
  String get autoReadOpenPanel => '自动阅读：调速度、暂停、退出';
  String get autoReadMode => '方式';
  String get autoReadScroll => '上下滚动';
  String get autoReadPage => '左右翻页';
  String get autoReadSpeed => '速度';
  String autoReadLinesPerMin(int n) => '每分钟 $n 行';
  String autoReadSecondsPerPage(int n) => '每页 $n 秒';
  String get autoReadRunning => '自动阅读中';
  String get autoReadPaused => '自动阅读已暂停';
  String get autoReadPause => '暂停';
  String get autoReadResume => '继续';
  String get autoReadExit => '退出自动阅读';
  String get autoReadEnd => '已经读到最后，自动阅读停了';
  String get setReadingStyle => '在读区样式';
  List<String> get readingStyleNames => const ['书脊', '卡片堆叠'];
  String get setReadingStyleHint => '卡片堆叠：左右滑动切换最近在读的书，卡片上有封面、作者、进度和笔记数';

  // 内置封面
  List<String> get coverStyleNames => const ['孔雀蓝', '中国红', '松石绿', '青莲紫'];

  /// 内置封面上方的一行小字
  String get coverLibraryLabel => '大备读书';
  String get coverChange => '封面';
  String get coverChangeHint => '选一种内置封面，或者用相册里的图片；随时可以换回来';
  String get coverDefault => '默认';
  String get coverOriginal => '原封面';
  String get coverFromPhoto => '相册图片';
  String get coverRandom => '随机';
  String get setCoverStyle => '书没有封面时';
  String get setCoverStyleHint =>
      '随机：每本书随机一种（同一本书一直是同一种）。单独给某本书换封面：书架上长按这本书 → 封面';
  String get coverSampleTitle => '山中岁月';
  String get coverSampleAuthor => '作者';

  // PDF 阅读、编辑工具、笔记图片、文献信息
  String pdfPageN(int n) => '第 $n 页';
  String get pdfNoToc => '这个 PDF 没有目录，点一页跳过去';
  String get pdfFixWidth => '固定宽度';
  String get pdfFixWidthAgain => '按现在的宽度固定';
  String get pdfFixWidthReset => '恢复默认';
  String get pdfFixWidthDone => '已固定：以后缩小到这个宽度为止，仍然可以再放大';
  String get pdfFixWidthNeedZoom => '先放大到左右正好铺满正文，再点固定';
  String get pdfFixWidthResetDone => '已恢复：可以缩小到整页';
  String get pdfExcerpt => '摘录';
  String get pdfExcerptSaved => '已存为摘录笔记';
  String get pdfTools => '编辑工具';
  String get pdfToolSelect => '框选摘录';
  String get pdfToolLasso => '套索摘录';
  String get pdfToolPen => '涂鸦笔';
  String get pdfToolEraser => '橡皮';
  String get pdfToolDone => '完成';
  String get pdfToolsFold => '收起';
  String get pdfSelectHint => '拖出一个框，框住要摘录的内容';
  String get pdfLassoHint => '按住画一圈，圈住要摘录的内容';
  String get pdfToolsPlace => '工具位置';
  String get pdfToolsVertical => '竖向';
  String get pdfToolsHorizontal => '横向';
  String get pdfAskNoText => '这一块没有文字层（扫描页），只能按页码来问';
  String get pdfPageColor => '页面颜色';
  String get pdfPageTinted => '跟随背景';
  String get pdfPageOriginal => '原样';
  String get pdfFlowPaged => '左右翻页';
  String get pdfFlowScroll => '上下连续';
  String get pdfFlowHorizontal => '左右连续';
  String get pdfToolsExpanded => '展开';
  String get pdfToolsFolded => '折叠';
  String get pdfToolOpacity => '工具透明度';
  String get pdfAutoSpeed => '自动阅读速度';
  String get pdfNotesPage => '本页';
  String get pdfNotesAll => '全部';
  String get pdfNotesPageEmpty => '这一页还没有笔记';
  String get pdfNotesExpand => '展开笔记栏';
  String get pdfNotesResize => '拖动调整笔记栏宽度，点一下折叠或展开';
  String get pdfNotesSide => '笔记栏';
  String get pdfNotesPosition => '笔记栏位置';
  String get pdfNotesShow => '显示';
  String get pdfNotesHide => '收起';
  String get pdfNotesPageOrAll => '列出本页还是全部笔记';
  String get pdfNotesViewCards => '卡片';
  String get pdfNotesViewBoard => '白板';
  String get pdfNotesViewOutline => '大纲';
  String get pdfNotesView => '笔记栏显示方式';
  String get boardPen => '钢笔';
  String get boardEraser => '橡皮';
  String get boardInkBlack => '黑色墨水';
  String get boardInkBlue => '蓝色墨水';
  String get boardInkRed => '红色墨水';
  String get boardThin => '细';
  String get boardMedium => '中';
  String get boardThick => '粗';
  String get boardUndo => '撤销';
  String get boardRedo => '重做';
  String get boardClear => '清空白板';
  String get boardClearConfirm => '清空白板上的全部笔迹？写在这张笔记里的文字会留着。';
  String get boardClearOk => '清空';
  String get boardHint => '用笔或手指在这里写；两根手指上下滑动';
  String get boardFingerScroll => '手指只滑动（用手写笔时打开）';
  String get outlineBefore => '目录之前';
  String outlinePages(int from, int to) => '第 $from–$to 页';
  String get outlineEmpty => '这本书还没有笔记';
  String outlineCount(int n) => '$n 张';
  String get pdfNotesRight => '在右边';
  String get pdfNotesLeft => '在左边';
  String get noteImageMissing => '摘录图片还没生成，打开这本书后会自动补上';
  String get noteImagePreview => '查看原文图片';
  String get noteTranscript => '原文誊写';
  String get noteExtractText => '提取文字';
  String get noteNoTextLayer => '这一页没有文字层（扫描件），可以用 AI 誊写';
  String get noteAiTranscribe => 'AI 誊写';
  String get noteTranscriptMore => '展开';
  String get noteTranscriptLess => '收起';
  String get noteTranscriptHint => '把图片里的文字记在这里，方便搜索和导出';
  String get noteTranscriptReplace => '替换已有的誊写？';
  String get noteTranscriptReplaceOk => '替换';
  String get transcribeNoAi => '先在设置里配置 AI（需要能看图的模型）';
  String transcribeFailed(String error) => '誊写失败：$error';
  String get transcribeUploadTitle => '把这张图片发给 AI？';
  String transcribeUploadBody(String provider) =>
      'AI 誊写会把摘录的图片发给你配置的 $provider，由它识别文字。只在你点按钮时发送，同意一次以后不再询问。';
  String get aiChatConsentTitle => '把内容发给 AI？';
  String aiChatConsentBook(String provider) =>
      '问这本书时，会把书名、作者、目录和这本书的正文片段（最多约两万字），连同你的问题和最近几轮对话，发给你配置的 $provider，由它回答。只在你提问时发送；它怎样保存和使用这些内容，以它自己的隐私政策为准。同意一次以后，向它提问不再询问。';
  String aiChatConsentShelf(String provider) =>
      '书房助手会把书架上的书名、作者、标签、阅读进度和时长、书单，以及你的笔记（可以在 设置 → AI 助手 里关掉"问答时附带笔记全文"），连同你的问题和最近几轮对话，发给你配置的 $provider，由它回答。只在你提问时发送；它怎样保存和使用这些内容，以它自己的隐私政策为准。同意一次以后，向它提问不再询问。';
  String get aiChatConsentOk => '同意并且发送';
  String get citeTitle => '文献信息';
  String get citeAdd => '添加文献信息';
  String get citeEdit => '文献信息';
  String get citeIntro =>
      '论文、报告这类书可以记下文献信息：导出到 Obsidian 时写进笔记的属性，附上引用键，方便和 Zotero 等文献库对上。';
  String get citePaste => '粘贴 BibTeX / RIS';
  String get citePasteTitle => '粘贴 BibTeX 或 RIS';
  String get citePasteHint => '@article{...} 或 TY  - JOUR ...';
  String get citePasteOk => '识别';
  String get citePasteBad => '没认出来，请确认是 BibTeX 或 RIS 格式';
  String get citeFilled => '已填入';
  String get citeFromPdf => '从 PDF 读取';
  String get citePdfEmpty => 'PDF 里没有找到文献信息';
  String get citePdfFilled => '已从 PDF 填入空着的项';
  String get citeSaved => '已保存';
  String get citeFieldTitle => '标题';
  String get citeFieldAuthors => '作者';
  String get citeFieldAuthorsHint => '一行一位，或用分号隔开';
  String get citeFieldYear => '年份';
  String get citeFieldPages => '页码';
  String get citeFieldJournal => '期刊 / 会议';
  String get citeFieldVolume => '卷';
  String get citeFieldIssue => '期';
  String get citeFieldPublisher => '出版者';
  String get citeFieldUrl => '网址';
  String citeCitekeyAuto(String key) => '留空就用 $key';

  // ---------------- 导入方式 ----------------
  String get importFromDevice => '从本机导入';
  String get importFromDeviceHint => '用系统文件选择器选书，可以多选；也可以选 zip 压缩包';
  String get importWifi => 'Wi-Fi 传书';
  String get importWifiHint => '电脑浏览器打开一个地址，把书拖进去';
  String get importScanFolder => '扫描文件夹';
  String get importScanFolderHint => '选一个文件夹，列出里面所有的书，勾选导入';
  String get importSmartScan => '智能扫描';
  String get importSmartScanHint => '扫描整个手机存储，按格式分好类';
  String get wifiStarting => '正在开启…';
  String get wifiNoNetwork => '手机没有连上 Wi-Fi。连上 Wi-Fi（或打开手机热点让电脑连上）后再试';
  String get wifiRetry => '重试';
  String get wifiStep1 => '电脑和手机连同一个 Wi-Fi';
  String get wifiStep2 => '在电脑浏览器里打开下面的地址';
  String get wifiStep3 => '把书拖进网页，传完自动导入书架';
  String get wifiCopy => '复制地址';
  String get wifiCopied => '地址已复制';
  String get wifiVisited => '电脑已经打开了传书网页';
  String get wifiOthers => '打不开时，也可以试试这些地址：';
  String get wifiHelpTitle => '电脑打不开这个地址？';
  List<String> get wifiHelp => const [
    '地址要完整输入，包括开头的 http:// 和最后的 :端口号；不要用搜索框搜索。',
    '电脑和手机要连在同一个路由器上。电脑连的是"访客网络"、手机连的是另一个 Wi-Fi，或者电脑插网线接在另一台路由器上，都打不开。',
    '有的路由器开了"AP 隔离""无线隔离"（公司、酒店、商场的 Wi-Fi 和很多路由器的访客网络默认开着），同一网络里的设备互相访问不了。'
        '用手机热点能打开、用同一个 Wi-Fi 打不开，就是这个原因：可以在路由器的管理页面里关掉，或者打开手机热点，让电脑连上手机热点，再回到这一页（地址会变）。',
    '手机开着 VPN、加速器或代理时，先关掉再试。',
  ];
  String get wifiHelpXiaomi =>
      '小米、红米手机：在 手机管家 → 流量管理 → 联网控制 里，确认大备读书的 WLAN 是允许的。';
  String get wifiHelpIos =>
      'iPhone：第一次开 Wi-Fi 传书时，系统会问能不能"查找并连接到本地网络上的设备"，要点允许；'
      '点了不允许的话，到 设置 → 隐私与安全性 → 本地网络 里打开大备读书。';
  String get wifiKeepOpen => '传书时请停在这一页，屏幕会保持常亮。离开这一页或 10 分钟没有传书会自动关闭';
  String get wifiStopped => '已经 10 分钟没有传书，Wi-Fi 传书已关闭';
  String get wifiRestart => '重新开启';
  String get wifiReceived => '已收到';
  String get wifiNone => '还没有收到书';
  String get wifiFormats => '支持 TXT、EPUB、PDF、MOBI、AZW3，单个文件最大 1 GB';
  String get scanTitle => '扫描结果';
  String get scanSmartTitle => '智能扫描';
  String get scanScanning => '正在扫描…';
  String scanScanned(int n) => '找到 $n 个文件';
  String get scanEmpty => '没有找到可以导入的书';
  String get scanFailed => '扫描失败';
  String get scanOnShelf => '已在书架';
  String get scanHideOnShelf => '隐藏已在书架的';
  String get scanSelectAll => '全选';
  String scanImport(int n) => n == 0 ? '导入' : '导入 $n 本';
  String get scanSortName => '按名称';
  String get scanSortSize => '按大小';
  String get scanSortTime => '按时间';
  List<String> get scanGroupNames => const [
    'EPUB',
    'TXT',
    'PDF',
    'MOBI / AZW3',
  ];
  String get scanSourceWechat => '微信';
  String get scanSourceQq => 'QQ';
  String get scanSourceDownload => '下载';
  String scanLimited(int n) => '文件太多，只列出了前 $n 个';
  String get scanSmallTxt => '小于 20 KB 的 TXT 默认不勾（多半是说明、日志）';
  String get storageTitle => '允许读取手机存储';
  String get storageBody =>
      '扫描需要"所有文件访问权限"，才能看到下载、微信、QQ 等文件夹里的书。\n\n'
      '大备读书只找书（TXT、EPUB、PDF、MOBI、AZW3），只看文件名和大小，不读也不上传别的文件。'
      '这个权限随时可以在系统设置里关掉。';
  String get storageGo => '去开启';
  String get storageDenied => '没有开启权限，可以改用系统的文件夹选择器选一个文件夹';
  String get storagePickInstead => '用系统选择器选文件夹';
  String get folderPickTitle => '选择要扫描的文件夹';
  String get folderScanHere => '扫描这个文件夹';
  String get folderEmpty => '没有子文件夹';
  String get folderRoot => '手机存储';

  // ---------------- AI 助手 ----------------
  String get aiTitle => 'AI 助手';
  String get aiAskBook => '问这本书';
  String get aiShelfTitle => 'AI 书房助手';
  String get aiShelfEntryHint => '整理书架、分类标签，分析笔记和阅读记录';
  String get aiSettingsHint => '接入自己的大模型 API';
  String get aiNotSet => '还没有设置 AI';
  String get aiNotSetHint =>
      '填上你自己申请的大模型 API Key 就能用。支持 DeepSeek、通义千问、Kimi、智谱、Claude 等';
  String get aiGoSettings => '去设置';
  String get aiInputHint => '问点什么…';
  String get aiRemoveQuote => '不带这段引用';
  String get aiSend => '发送';
  String get aiStop => '停止';
  String get aiRetry => '重试';
  String get aiClear => '清空记录';
  String get aiClearConfirm => '清空这里的聊天记录？';
  String get aiCopied => '已复制';
  String get aiPreparing => '正在整理已读内容…';
  String get aiThinking => '思考中…';
  String get aiSwitchChat => '切换对话';
  String get aiNewChat => '新对话';
  String get aiChatsShelf => '大备读书';
  String get aiChatsBooks => '书';
  String get aiOpenBookToAsk => '打开这本书接着问';
  String aiChatTime(DateTime t) =>
      '${t.month}月${t.day}日 ${t.hour}:${t.minute.toString().padLeft(2, '0')}';
  String get aiStopped => '（已停止）';
  String get aiBookEmpty => '问问情节、人物，或者让它梳理一下大纲。只根据你读过的部分回答，不剧透';
  String get aiShelfEmpty => '可以问问书架怎么整理、标签怎么分、公版书库里有哪些书，或者让它分析你的笔记和阅读习惯';
  List<String> get aiBookQuick => const [
    '前情提要',
    '梳理目前的大纲',
    '主要人物和关系',
    '这一章讲了什么',
    '有哪些伏笔',
  ];
  List<String> get aiShelfQuick => const [
    '帮我整理书架分类和标签',
    '分析我的阅读偏好',
    '总结我最近的笔记',
    '书架里下一本读什么',
    '看看我的阅读习惯',
  ];
  List<String> get aiBookQuickPrompts => const [
    '用几段话概括一下到目前为止的主要情节，帮我回忆前情。',
    '按章节梳理一下到目前为止的故事大纲。',
    '列出到目前为止出场的主要人物，说明他们的身份和彼此的关系。',
    '概括一下当前这一章的内容。',
    '到目前为止有哪些值得注意的伏笔或悬念？（不要剧透后面的答案）',
  ];
  List<String> get aiShelfQuickPrompts => const [
    '看看我的书架，帮我设计一套更清楚的分类和标签，具体说明哪些书该打什么标签。',
    '根据我书架上的书、读完的书和阅读时长，分析一下我的阅读偏好。',
    '总结一下我最近的笔记，归纳出几个主题，有哪些值得回顾的想法。',
    '从我书架上还没读、或者读了一半的书里，推荐下一本该读什么，说明理由。',
    '根据阅读记录，看看我最近的阅读习惯（时长、节奏、在读的书），给点建议。',
  ];
  String get aiSetTitle => 'AI 助手';
  String get aiProvider => '服务商';
  String get aiBaseUrl => '接口地址';
  String get aiModel => '模型';
  String get aiKey => 'API Key';
  String get aiKeyHint => '粘贴你的 API Key';
  String get aiKeySaved => '已保存在本机';
  String get aiTest => '测试连接';
  String get aiTesting => '正在测试…';
  String aiTestOk(String reply) => '连接成功：$reply';
  String get aiSave => '保存';
  String get aiSaved => '已保存';
  String get aiIncludeNotes => '问答时附带笔记全文';
  String get aiIncludeNotesHint => '关掉后，书房助手只知道每本书有几条笔记，看不到内容';
  String get aiSpoilerGuard => '问这本书时防剧透';
  String get aiSpoilerGuardCost =>
      '注意：不防剧透时每次提问都会带上大量正文（最多约两万字），书很长时也只发当前页附近的一部分。问得多时很容易用掉很多 AI 额度，长篇小说建议保持防剧透。';
  String get aiSpoilerGuardHint =>
      '选中的资源类型只发读到的地方之前的内容，AI 也不说后面的情节；没选中的发全文（太长时只发一部分），适合论文。';
  String get aiShowFab => '显示 AI 助手按钮';
  String get aiShowFabHint => '浮在书库、书架、笔记页上，按住可以拖到别处；关掉后从"我的"页进入';
  String get aiFormat => '接口格式';
  List<String> get aiFormatNames => const ['兼容 OpenAI', 'Anthropic'];
  String get aiGuideTitle => '语言模型怎么设置';
  String get aiGuideExample => '以 DeepSeek 为例';
  List<String> get aiGuideSteps => const [
    '用浏览器打开 platform.deepseek.com，注册并登录（手机号即可）。',
    '在"充值"里充一点钱（几块钱能问很久），然后打开"API keys"，点"创建 API key"，复制生成的 sk- 开头的一串字。',
    '回到这里，点"添加模型"，服务商选"DeepSeek"（接口地址和模型会自动填好），把 Key 粘贴到"API Key"里。',
    '点"测试连接"，看到"连接成功"后点"保存"。之后在阅读页的菜单里、书库 / 书架 / 笔记页的 Ai 小按钮（关掉按钮时在"我的"页）就能提问了。',
    '可以再添加别的服务商或模型，都会列在"语言模型"里：点一下设为默认，聊天窗口顶上也能直接换。',
  ];
  String get aiGuideOthers =>
      '其他服务商（通义千问、豆包、Kimi、智谱、腾讯混元、硅基流动、OpenRouter、OpenAI、Gemini、Claude）流程类似：'
      '在它们的开放平台注册、申请 API Key，添加模型时选对应的服务商、粘贴 Key 即可，接口地址会自动填好。'
      '不在列表里的服务选"其他"，按页面上的说明填它的接口地址。';
  String get aiPrivacyTitle => '开启 AI 后会发生什么';
  String aiPrivacy(String host) =>
      '· 只在你提问、点"测试连接"或"获取模型列表"时联网，把内容发给你设置的服务商（${host.isEmpty ? '你填写的接口地址' : host}），不会在后台上传。\n'
      '· 阅读中提问：发送这本书的书名、作者、你已读部分的目录和正文片段（最多约两万字），不发送还没读到的部分。\n'
      '· 书房助手：发送书架上的书名、作者、标签、阅读状态和进度、书单、阅读时长，以及笔记（可在上面关掉全文）。\n'
      '· 你的问题和聊天记录会发给服务商；服务商如何保存和使用这些内容，以它的隐私政策为准。\n'
      '· API Key 和聊天记录只保存在这台手机上，不进备份、不跟着账号同步。\n'
      '· 费用由服务商按用量向你收取，与大备读书无关。';
  String get aiNeedUrl => '先填接口地址和模型';
  String get aiManageModels => '管理模型…';
  String get aiSwitchModel => '换模型';
  String get aiMyModels => '语言模型';
  String get aiAddModel => '添加模型';
  String get aiEditModel => '编辑模型';
  String get aiNoModels => '还没有添加模型。按下面的教程申请一个 API Key，几分钟就能设置好。';
  String get aiDefault => '默认';
  String get aiEdit => '编辑';
  String get aiDelete => '删除';
  String aiDeleteConfirm(String name) => '删除"$name"？它的 API Key 也会从手机上删掉。';
  String get aiResetUsage => '用量清零';
  String get aiNoUsage => '还没用过 · 点一下设为默认';
  String aiUsage(
    int requests,
    String total,
    String input,
    String output,
    bool estimated,
  ) =>
      '提问 $requests 次 · ${estimated ? '约 ' : ''}$total tokens（输入 $input，输出 $output）';
  String get aiModelIncomplete => '还没填好，点右边"编辑"补上';
  String aiUrlAuto(String url) => '接口地址：$url（已自动填好）';
  String get aiUrlChange => '修改';
  String get aiCustomUrlHint =>
      '接口地址在服务商的开发文档里，一般叫 base_url 或"API 地址"，形如 https://api.xxx.com/v1'
      '（不要带最后的 /chat/completions）。大多数服务商兼容 OpenAI 格式；只支持 https。';
  String aiKeyWhere(String site) => '在 $site 注册登录后创建 API Key。';
  String get aiModelManual => '点上面的常用模型，或手动输入';
  String get aiModelHint => '不知道选哪个就用第一个。想用服务商的其他模型，点"获取模型列表"从服务商那里取最新的清单。';
  String get aiFetchModels => '获取模型列表';
  String get aiFetchingModels => '正在获取…';
  String aiFetchedModels(int n) => '服务商提供 $n 个模型，点这里选';
  String get aiFetchedNone => '服务商没有返回模型，请手动填写模型名';
  String get aiFetchNeedKey => '先填好 API Key 再获取';

  // AI 画图（笔记卡片的「AI 定制」）
  String get aiImageModels => '视觉模型';
  String get aiImageModelsHint => '笔记卡片的「AI 定制」用它把你的照片画成插画，文字和"大备读书"由 App 排上去。';
  String get aiNoImageModels => '还没有添加视觉模型。按下面的教程申请一个 API Key，几分钟就能设置好。';
  String get aiAddImageModel => '添加视觉模型';
  String get aiEditImageModel => '编辑视觉模型';
  String aiImageUsage(int n) => '已画 $n 张';
  String get aiImageModelHint =>
      '模型名以服务商控制台里开通的为准，不知道选哪个就用第一个。画图按张收费，保存后在笔记卡片里点"生成"试一张。';
  String get aiImageGuideTitle => '视觉模型怎么设置';
  String get aiImageGuideArk => '火山方舟（豆包 Seedream）';
  List<String> get aiImageGuideArkSteps => const [
    '用浏览器打开 console.volcengine.com/ark，注册并登录火山引擎（手机号即可），按提示完成实名认证。',
    '在左边的"开通管理"里找到 Doubao-Seedream 图片生成模型（比如 Seedream 5.0 Pro），点"开通服务"。新用户一般有免费额度，用完后按张计费。注意：控制台标着"即将下线""已下线"的模型不要选。',
    '在左边的"API Key 管理"里点"创建 API Key"，复制生成的 Key。',
    '回到这里点"添加视觉模型"，选"火山方舟 · 豆包 Seedream"，粘贴 Key。模型选你开通的那一个；列表里没有的，照控制台上的"Model ID"（形如 doubao-seedream-5-0-pro-260628）填进去，保存。',
  ];
  String get aiImageGuideBailian => '阿里百炼（千问图像编辑）';
  List<String> get aiImageGuideBailianSteps => const [
    '用浏览器打开 bailian.console.aliyun.com，用阿里云账号登录，按提示开通百炼并完成实名认证。',
    '在"模型广场"里找到"千问图像编辑"（Qwen-Image-Edit），确认可以使用。新用户一般有免费额度。',
    '点右上角的头像，进"API Key"页面创建一个 Key，复制下来。',
    '回到这里点"添加视觉模型"，选"阿里百炼 · 千问图像编辑"，粘贴 Key，保存。',
  ];
  String get aiImageGuideCost =>
      '价格以服务商页面为准，费用由服务商直接向你收取，大备读书不经手。两家都设置了时，点一下设为默认。';
  String aiImagePrivacy(String host) =>
      '· 只在你点"生成"时联网：把你选的照片和风格提示词发给 ${host.isEmpty ? '你设置的服务商' : host}，'
      '画好后下载回手机。笔记的文字、书名不会发送。\n'
      '· 照片和画好的图保存在这台手机上，换一张时旧的会删掉。\n'
      '· 服务商如何保存和使用上传的照片，以它的隐私政策为准。';
  String get cardAiPhoto => '照片';
  String get cardAiPickPhoto => '选照片';
  String get cardAiStyle => '风格';
  List<String> get cardAiPresetNames => const ['油画', '水彩', '水墨', '手绘动画'];
  String get cardAiPrompt => '提示词';
  String get cardAiEditPrompt => '改提示词';
  String get cardAiPromptReset => '恢复默认';
  String get cardAiGenerate => '生成';
  String get cardAiGenerating => '正在画，约一分钟…';
  String get cardAiNeedPhoto => '先选一张照片';
  String get cardAiNeedArt => '现在是示例效果：先选一张照片，点"生成"';
  String get cardAiExample => '示例效果';
  String get cardAiNoModel => '还没有视觉模型，先去设置一个';
  String get cardAiGoSettings => '去设置';
  String get cardAiUploadTitle => '把照片发给 AI 画图？';
  String cardAiUploadBody(String who) =>
      '照片和风格提示词会发给 $who，画好后下载回手机。按张收费，费用由服务商收取。笔记文字不会发送。';
  String get cardAiUploadOk => '发送并生成';
  String cardAiFailed(String reason) => '没画成：$reason';
  String get cardAiDone => '画好了';
  String get aiModelSearch => '搜索模型';

  // ---------------- 平板布局 ----------------
  String get sideLibrary => '公版书库';
  String get sideShelf => '我的书架';
  String get sidePapers => '我的文献';
  String get shelfNoPapers => '还没有文献。导入 PDF 时选"文献"，或在书的详情里把资源类型改成文献';
  String get shelfNoBooks => '书架上只有文献，在"我的文献"里';
  String get sideNotes => '我的笔记';
  String get sideStates => '书籍状态';
  String get sideAll => '全部';
  String get sideReading => '在读';
  String get sideUnread => '未读';
  String get sideDone => '已读完';
  String get sideTags => '标签';
  String get sideBookTags => '书籍标签';
  String get sideNoteTags => '笔记标签';
  String get sideNoTags => '还没有用过的标签';
  String get sideCollapse => '收起侧栏';
  String get sideExpand => '展开侧栏';
  String get sideTagHint => '长按标签可以重命名、删除';
  String get tagRename => '重命名';
  String get tagDelete => '删除标签';
  String get tagRenameTitle => '重命名标签';
  String get tagRenameHint => '改成已有的标签名时，两个标签合成一个';
  String tagDeleteTitle(String tag) => '删除标签「$tag」？';
  String tagDeleteBooks(int n) => '会从 $n 本书上去掉这个标签，书不会删除。';
  String get tagDeleteNotes => '会从所有用到它的笔记上去掉这个类别，笔记不会删除。';
  String tagUpdatedBooks(int n) => '已更新 $n 本书';
  String tagUpdatedNotes(int n) => '已更新 $n 条笔记';
  String get tagPresetLocked => '预设的四个笔记类别不能改名或删除';
  String get catTablet => '平板布局';
  String get catTabletSummary => '左侧栏显示哪些项、AI 对话框的位置';
  String get setSidebarOpen => '展开左侧栏';
  String get setSidebarOpenHint => '收起时只留一窄条图标。点侧栏顶上的按钮也能收起、展开';
  String get setSidebarItems => '侧栏显示的内容';
  String get setSidebarItemsHint => '勾选要显示的项目，按住右边的把手拖动调整先后';
  String get sideGroupPages => '页面';
  String get setAiDock => 'AI 对话框';
  List<String> get aiDockNames => const ['两栏中间', '右侧'];
  String get setAiDockHint => '平板上 AI 对话框不从底部弹出，停在侧栏和页面之间，或者页面的右边';
  String get aiCloseDock => '关闭对话框';
}

/// 字数写成"32 万""8,600"（一万以上按万）；英文写成"320K""1.2M"
String formatWan(int n) {
  if (S.language == AppLanguage.en) {
    if (n >= 1000000) {
      final m = n / 1000000;
      return '${m >= 100 ? m.toStringAsFixed(0) : m.toStringAsFixed(1)}M';
    }
    if (n >= 10000) return '${(n / 1000).round()}K';
    return n.toString();
  }
  if (n >= 10000) {
    final w = n / 10000;
    final unit = S.language == AppLanguage.zhHant ? '萬' : '万';
    return '${w >= 100 ? w.toStringAsFixed(0) : w.toStringAsFixed(1)} $unit';
  }
  return n.toString();
}

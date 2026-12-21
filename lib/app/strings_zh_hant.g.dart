// 繁体中文：由 tools/gen_strings.py 用 OpenCC 从 strings_zh_hans.dart 转换生成，不要手改。
// ignore_for_file: lines_longer_than_80_chars
import 'strings_zh_hans.dart';

class StringsZhHant extends StringsZhHans {
  const StringsZhHant();

  @override
  String get appName => '大備讀書';

  @override
  String get bookshelfTitle => '書架';

  @override
  String get bookshelfEmptyTitle => '書架還是空的';

  @override
  String get bookshelfEmptyHint => '匯入手機裡的 TXT 或 EPUB，開啟就能讀';

  @override
  String get importBooks => '匯入書籍';

  @override
  String get shelfSearch => '搜尋';

  @override
  String get shelfSearchHint => '搜尋書名或作者';

  @override
  String get shelfSearchEmpty => '沒有找到相關的書';

  @override
  String get shelfGridView => '網格檢視';

  @override
  String get shelfListView => '列表檢視';

  @override
  String get shelfNotImported => '本機未匯入';

  @override
  String get shelfUnread => '未讀';

  @override
  String shelfProgress(int percent) => '已讀 $percent%';

  @override
  String get shelfMissingTap =>
      '這本書的檔案不在這臺手機上（來自其他裝置或備份）。匯入同一個檔案後會自動匹配，進度和筆記都會恢復。';

  @override
  String get bookDelete => '刪除';

  @override
  String bookDeleteTitle(String title) => '從書架刪除《$title》？';

  @override
  String bookDeleteFile(String size) => '同時刪除已匯入的書籍檔案（釋放 $size）';

  @override
  String get bookDeleteHint => '手機裡原來的那份檔案不受影響。';

  @override
  String bookDeleted(String title) => '已刪除《$title》';

  @override
  String get bookshelfLoadFailed => '書架載入失敗';

  @override
  String get importing => '正在匯入';

  @override
  String get importUnsupportedPlatform => '當前平臺暫不支援匯入';

  @override
  String importDoneOne(String title) => '已匯入《$title》';

  @override
  String importAlreadyOnShelf(String title) => '《$title》已在書架';

  @override
  String importRestored(String title) => '《$title》已恢復到書架，閱讀進度和筆記都還在';

  @override
  String importDoneMany(int added, int existing, int failed) =>
      '匯入完成：新增 $added 本'
      '${existing > 0 ? '，$existing 本已在書架' : ''}'
      '${failed > 0 ? '，$failed 本失敗' : ''}';

  @override
  String get importHintDeleteOriginal => '書已複製到 App 內，手機裡原來的檔案可以刪除以節省空間';

  @override
  String get importErrorEmpty => '檔案是空的';

  @override
  String get importErrorFormat => '暫不支援這種格式（支援 TXT、EPUB、MOBI、AZW3、PDF）';

  @override
  String get pdfErrorPassword => '這個 PDF 設了開啟密碼，暫時打不開';

  @override
  String get pdfErrorBroken => 'PDF 檔案損壞或無法識別';

  @override
  String pdfPageOf(int n, int total) => '第 $n / $total 頁';

  @override
  String get importErrorMobi => 'MOBI / AZW3 檔案損壞或無法識別';

  @override
  String get importErrorDrm => '這本書有版權保護（DRM），打不開。只能匯入沒有 DRM 的檔案';

  @override
  String get importErrorKfx => '暫不支援 KFX 格式。可以用電腦上的 Calibre 轉成 EPUB 再匯入';

  @override
  String get importErrorTooLarge => '檔案超過 1 GB，暫不支援';

  @override
  String get importErrorNoSpace => '手機儲存空間不夠，清理一些空間後再匯入';

  @override
  String get startupStorageError => '讀不到手機儲存，請重啟手機後再開啟';

  @override
  String get importErrorEpub => 'EPUB 檔案損壞或無法識別';

  @override
  String get importErrorCopy => '複製檔案失敗，請檢查手機儲存空間';

  @override
  String get importErrorGeneric => '匯入失敗';

  @override
  String get importErrorArchiveFormat => '暫不支援 RAR、7z 等壓縮包。請解壓後匯入，或者改打包成 zip';

  @override
  String get importErrorArchiveBroken => '壓縮包損壞或無法識別';

  @override
  String get importErrorArchiveEmpty =>
      '壓縮包裡沒有能匯入的書（支援 TXT、EPUB、MOBI、AZW3、PDF）';

  @override
  String get importErrorArchivePassword => '有密碼，暫不支援帶密碼的壓縮包';

  @override
  String get readerStyleUnified => '統一排版';

  @override
  String get readerStyleBook => '使用書籍自帶樣式';

  @override
  String readerBattery(int level, bool charging) =>
      charging ? '充電 $level%' : '電量 $level%';

  @override
  String get readerSettings => '設定';

  @override
  String get setFontSize => '字號';

  @override
  String get setMargin => '頁邊距';

  @override
  String get setIndent => '首行縮排';

  @override
  String get setJustify => '兩端對齊';

  @override
  String get setTheme => '主題';

  @override
  String get themeYellow => '護眼黃';

  @override
  String get themeGreen => '護眼綠';

  @override
  String get themeNight => '夜間';

  @override
  String get themeBlack => '純黑';

  @override
  String get setFollowSystem => '跟隨系統深色模式';

  @override
  String get setDarkTheme => '夜晚閱讀主題';

  @override
  String get setColorMode => '顏色模式';

  @override
  List<String> get colorModeNames => const ['白天', '夜晚', '跟隨系統'];

  @override
  String get setTurnMode => '翻頁方式';

  @override
  String get turnCover => '覆蓋';

  @override
  String get turnCurl => '模擬';

  @override
  String get turnScroll => '上下滾動';

  @override
  String get setVolumeKeys => '音量鍵翻頁';

  @override
  String get setVolumeKeysHint => '音量下鍵下一頁，音量上鍵上一頁';

  @override
  String get setKeepScreenOn => '閱讀時螢幕常亮';

  @override
  String get setImmersiveHint => '閱讀時隱藏狀態列和導航欄（撥出選單時也不顯示）';

  @override
  String get setClockBattery => '頁面底部顯示時間和電量';

  @override
  List<String> get fontWeightNames => const ['細', '標準', '粗'];

  @override
  String get setUiWeight => '介面字重';

  @override
  String get setLetterSpacing => '字間距';

  @override
  List<String> get letterSpacingNames => const ['緊湊', '標準', '舒展', '寬鬆'];

  @override
  String get noteEntry => '隨筆記';

  @override
  String get selectHint => '點一下選一句，再點一下取消；上下拖動選整段';

  @override
  String get selectHintVertical => '點一下選一句，再點一下取消；左右拖動選整段';

  @override
  String selectCount(int n) => '已選 $n 字 · 點已選的句子可取消';

  @override
  String get markLine => '直線';

  @override
  String get markWave => '波浪線';

  @override
  String get selectExcerpt => '摘錄';

  @override
  String get selectAd => '廣告';

  @override
  String get selectTranslate => '翻譯';

  @override
  String get translateNone => '手機上沒找到翻譯應用，已複製，可以貼上到翻譯軟體裡';

  @override
  String get translateChooser => '用哪個應用翻譯';

  @override
  String get selectPrevPage => '上一頁';

  @override
  String get selectNextPage => '下一頁';

  @override
  String get marksCleared => '已清除劃線';

  @override
  String get excerptSaved => '已摘錄到筆記（摘錄類別）';

  @override
  String markAdDone(int n) =>
      n == 1 ? '已標為廣告，這本書裡同樣的文字都隱藏了' : '已把 $n 處文字標為廣告，這本書裡同樣的文字都隱藏了';

  @override
  String copiedTrimmed(int n) => '已複製前 $n 字（一次最多複製 $n 字）';

  @override
  String get setSelectMode => '選文字的方式';

  @override
  String get selectModeTap => '右下角點按';

  @override
  String get selectModeLongPress => '長按點選';

  @override
  String get selectModeDrag => '長按拖選';

  @override
  String get setSelectModeTapHint => '點頁面右下角的小筆，再點選或拖動選文字';

  @override
  String get setSelectModeLongPressHint => '長按文字選中一句，接著可以點選、拖動';

  @override
  String get setSelectModeDragHint => '長按文字後拖動選擇，鬆手彈出選單；拖兩端的圓點可以調整';

  @override
  String get popMark => '劃線';

  @override
  String get popThought => '寫想法';

  @override
  String get popSay => '說一句';

  @override
  String get popAsk => '問AI';

  @override
  String get popDeleteMark => '刪除劃線';

  @override
  List<String> get markColorNames => const ['紅', '藍', '綠', '黃', '淺綠', '粉'];

  @override
  String get popHandleStart => '選區起點';

  @override
  String get popHandleEnd => '選區終點';

  @override
  String get notePreparing => '正在準備錄音…';

  @override
  String get noteSaving => '正在儲存…';

  @override
  String get noteRecordingAuto => '正在錄音，點停止即儲存（最長 5 分鐘）';

  @override
  String get noteRecordTooShort => '錄音太短，沒有儲存';

  @override
  String get noteVoiceSaved => '已儲存語音筆記';

  @override
  String get noteRecordLimitSaved => '已錄滿 5 分鐘，自動儲存';

  @override
  String get noteAudioMissingShort => '錄音不在本機';

  @override
  String get cardMyNote => '我的隨筆';

  @override
  String get cardBrand => '大備讀書';

  @override
  String shareCardExcerptAt(String date) => '摘錄於 $date';

  @override
  String shareCardMarkedAt(String date) => '劃線於 $date';

  @override
  String shareCardWrittenAt(String date) => '寫於 $date';

  @override
  String get shareCardReader => '讀書人';

  @override
  String get shareCardBrand => '大備讀書';

  @override
  String get readerNotes => '筆記';

  @override
  String get noteVoice => '語音筆記';

  @override
  String get noteText => '文字筆記';

  @override
  String get setNoteBall => '顯示隨筆記圖示';

  @override
  String get setNoteBallHint => '在頁面右下角，跟著頁面一起翻；點一下框選文字記筆記';

  @override
  String get noteTextHint => '寫下你的想法';

  @override
  String get noteTextExtraHint => '補充文字（可選）';

  @override
  String get noteSave => '儲存';

  @override
  String get noteDelete => '刪除';

  @override
  String get noteDeleteConfirm => '刪除這條筆記？';

  @override
  String get noteDeleted => '已刪除筆記';

  @override
  String get noteSaved => '筆記已儲存';

  @override
  String get noteLinks => '關聯筆記';

  @override
  String get linkPickTitle => '選擇要關聯的筆記';

  @override
  String get linkPickHint => '關聯以後，兩條筆記的詳情裡都能看到對方';

  @override
  String linkPickDone(int n) => n == 0 ? '確定' : '確定（$n）';

  @override
  String get linkPickSearch => '搜原文、想法、書名';

  @override
  String get linkPickEmpty => '還沒有別的筆記';

  @override
  String get linkPickThisBook => '這本書';

  @override
  String get linkPickOtherBooks => '其他書';

  @override
  String get linkRemove => '去掉這條關聯';

  @override
  String get linkNone => '還沒有關聯的筆記';

  @override
  String linkOutgoing(int n) => '連結到（$n）';

  @override
  String noteCardLinks(int n) => '關聯 $n 條';

  @override
  String get linkAdd => '關聯筆記';

  @override
  String get linkUnlinkTitle => '取消關聯？';

  @override
  String get linkUnlink => '取消關聯';

  @override
  String linkDeleteWarn(int n) => '它和下面 $n 條筆記有關聯，刪除後這些關聯會一起取消：';

  @override
  String linkDeleteMore(int n) => '還有 $n 條';

  @override
  String get noteAddTags => '標籤';

  @override
  String get noteAddColor => '顏色';

  @override
  String get noteAddLinks => '關聯筆記';

  @override
  String get filterLinkedOnly => '只看有關聯的';

  @override
  String get notesNoLinked => '還沒有關聯的筆記。開啟一條筆記，在"關聯筆記"裡可以關聯別的筆記。';

  @override
  String get noteSaveFailed => '沒儲存上，請再試一次';

  @override
  String get markSaveFailed => '劃線沒儲存上，請再試一次';

  @override
  String get noteSaveRetry => '再試一次';

  @override
  String get noteDiscardTitle => '放棄這條筆記？';

  @override
  String get noteDiscard => '放棄';

  @override
  String get noteKeepEditing => '繼續編輯';

  @override
  String get noteRecordStart => '點一下開始錄音';

  @override
  String get noteRecording => '錄音中，再點一下結束';

  @override
  String get noteRecordAgain => '重錄';

  @override
  String get noteRecordLimit => '最長 5 分鐘';

  @override
  String get noteRecordReachedLimit => '已到 5 分鐘，自動停止';

  @override
  String get noteRecordFailed => '錄音失敗，請重試';

  @override
  String get noteAudioMissing => '找不到錄音檔案（只儲存在錄音的那臺手機上）';

  @override
  String get noteMicTitle => '需要麥克風許可權';

  @override
  String get noteMicExplain => '語音筆記需要用麥克風錄音。錄音只儲存在這臺手機上，不會上傳。';

  @override
  String get noteMicContinue => '繼續';

  @override
  String get noteMicDenied => '沒有麥克風許可權，無法錄音。可以在系統設定 → 應用 → 大備讀書 → 許可權裡開啟。';

  @override
  String get noteToVoice => '轉成語音';

  @override
  String get noteToVoiceAgain => '重新合成語音';

  @override
  String get noteToVoiceDone => '已轉成語音（系統朗讀引擎合成）';

  @override
  String get noteToVoiceFailed => '合成失敗：請檢查系統設定裡的"文字轉語音"是否可用';

  @override
  String get noteSynthesized => '合成語音';

  @override
  String get notesOfBook => '本書筆記';

  @override
  String get notesAll => '全部筆記';

  @override
  String get notesSearch => '搜尋筆記內容或原文';

  @override
  String get notesEmptyBook => '這本書還沒有筆記。\n點頁面最底部的"隨筆記"，框選文字就能記筆記。';

  @override
  String get notesEmptyAll => '還沒有筆記。\n閱讀時點頁面最底部的"隨筆記"，框選文字就能記筆記。';

  @override
  String get notesNoMatch => '沒有找到相關筆記';

  @override
  String get notesBookMissing => '這本書已經刪除';

  @override
  String noteVoiceLength(String t) => '語音 $t';

  @override
  String get listen => '聽書';

  @override
  String get listenFromHere => '從這裡朗讀';

  @override
  String get longPressMarkAd => '標為廣告';

  @override
  String get copy => '複製';

  @override
  String get copied => '已複製';

  @override
  String get listenPlay => '繼續';

  @override
  String get listenPause => '暫停';

  @override
  String get listenExit => '退出聽書';

  @override
  String get listenBack => '回到朗讀處';

  @override
  String get listenRate => '語速';

  @override
  String get listenVoice => '聲音';

  @override
  String get listenVoiceDefault => '系統預設';

  @override
  String listenVoiceN(int n) => '聲音 $n';

  @override
  String get listenVoiceOnline => '（聯網）';

  @override
  String get listenOpenPanel => '聽書面板';

  @override
  String get listenSleep => '定時';

  @override
  String get sleepOff => '不定時';

  @override
  String sleepMinutes(int m) => '$m 分鐘';

  @override
  String sleepLeft(String t) => '$t 後停止';

  @override
  String get sleepAtChapterEnd => '讀完本章停止';

  @override
  String get listenPaused => '已暫停';

  @override
  String get listenPlaying => '正在朗讀';

  @override
  String get listenFinished => '全書讀完了';

  @override
  String get listenFailed => '朗讀引擎出錯，已暫停。可以在系統"文字轉語音"設定裡換一個引擎再試。';

  @override
  String get noChineseTitle => '沒有可用的中文語音';

  @override
  String get noChineseBody => '手機的朗讀引擎裡沒有中文語音。按下面的步驟開啟或下載中文語音後，再點"聽書"：';

  @override
  String get noChineseSteps =>
      '小米 / 紅米：設定 → 更多設定 → 無障礙 → 文字轉語音（TTS）輸出，首選引擎選"系統語音引擎"，下載中文語音包\n'
      '華為 / 榮耀：設定 → 輔助功能 → 無障礙 → 文字轉語音輸出，選擇系統自帶的語音引擎\n'
      'OPPO / 一加 / realme：設定 → 其他設定 → 無障礙 → 文字轉語音，選擇系統自帶的引擎\n'
      'vivo / iQOO：設定 → 快捷與輔助 → 無障礙 → 文字轉語音輸出，選擇系統自帶的語音引擎\n'
      '其他手機：在系統設定裡搜尋"文字轉語音"，選一個支援中文的引擎並下載中文語音';

  @override
  String get noChineseHint => '不同系統版本位置可能略有不同，找不到時在設定裡搜尋"文字轉語音"。';

  @override
  String get noChineseStepsIos =>
      '開啟 設定 → 輔助功能 → 朗讀內容 → 聲音 → 中文，選一個聲音（比如"婷婷"）並下載，下載好後回來再點"聽書"。';

  @override
  String get noChineseHintIos => '找不到時在設定裡搜尋"朗讀內容"。';

  @override
  String get openTtsSettings => '開啟語音設定';

  @override
  String get backgroundTitle => '鎖屏後繼續聽書';

  @override
  String get backgroundBody =>
      '為了鎖屏、切到其他應用後還能接著讀，請把大備讀書設成允許後臺執行：\n\n'
      '小米 / 紅米：應用設定裡開啟"自啟動"，"省電策略"選"無限制"\n'
      '華為 / 榮耀：應用啟動管理裡改為"手動管理"，開啟"允許後臺活動"\n'
      'OPPO / vivo 等：耗電管理裡開啟"允許後臺執行"\n\n'
      '只需要設定一次。';

  @override
  String get backgroundGo => '去設定';

  @override
  String get hiddenTitle => '這裡隱藏了廣告';

  @override
  String get setPurify => '廣告淨化';

  @override
  String get setPurifyHint => '自動識別並隱藏廣告文字，原檔案不會改動';

  @override
  String get setPurifyMarker => '隱藏的地方';

  @override
  String get purifyMarkerShow => '顯示"廣"字標記';

  @override
  String get purifyMarkerHide => '完全隱藏';

  @override
  String get purifyRulesAdvanced => '淨化規則（高階）';

  @override
  String get hiddenHint => '下面是被隱藏的原文。如果不是廣告，可以恢復顯示，以後這本書裡同樣的文字不再隱藏。';

  @override
  String get hiddenRestore => '這不是廣告，恢復顯示';

  @override
  String get hiddenRestored => '已恢復顯示';

  @override
  String get footnoteTitle => '註釋';

  @override
  String get footnoteMissing => '這條註釋在書裡找不到內容';

  @override
  String get chapterEndDone => '本章已讀完';

  @override
  String get chapterEndSeal => '大備';

  @override
  String chapterEndStats(String percent, String time, int notes) =>
      '本書已讀完 $percent，用時 $time，有 $notes 張筆記卡片';

  @override
  String get close => '關閉';

  @override
  String get purifyAllowed => '恢復顯示的（不當作廣告）';

  @override
  String get builtinAdFeature => '廣告特徵識別';

  @override
  String get builtinAdFeatureHint =>
      '自動認出不在上面規則裡的廣告，如"××店歡迎您""加微信××領取""客服電話 138…"';

  @override
  String get purifyUndo => '撤銷';

  @override
  String get purifyOn => '已開啟淨化';

  @override
  String get purifyOff => '已關閉淨化，顯示原文';

  @override
  String get purifyToggle => '淨化開關';

  @override
  String get purifyRules => '淨化規則';

  @override
  String get purifyEnabled => '淨化廣告文字';

  @override
  String get purifyEnabledHint => '關掉後顯示原文；原檔案從不修改';

  @override
  String get purifyBuiltin => '內建規則';

  @override
  String get purifyAuto => '自動識別（本書）';

  @override
  String get purifyAutoHint => '在很多章節裡重複出現的行（生成目錄時識別，只有 TXT 會自動識別）';

  @override
  String get purifyAutoEmpty => '沒有識別到重複行';

  @override
  String get purifyUser => '我新增的';

  @override
  String get purifyUserEmpty => '還沒有。閱讀時選中文字（或長按一段話）點"標為廣告"，就會加到這裡。';

  @override
  String get purifyScopeLabelAll => '所有書';

  @override
  String get purifyScopeLabelBook => '本書';

  @override
  String purifyScopeLabelOf(String? title) =>
      title == null ? '某一本書（已刪除）' : '只用於《$title》';

  @override
  String get purifyDelete => '刪除';

  @override
  String get builtinUrlLine => '網址廣告（整行）';

  @override
  String get builtinUrlLineHint => '帶網址的短廣告行，如"天才一秒記住本站地址：××.net"';

  @override
  String get builtinPromoLineHint => '如"加入書友QQ群""關注公眾號【××】""本書由××整理""求月票"';

  @override
  String get builtinInline => '段落中的網址廣告';

  @override
  String get builtinInlineHint => '長段落裡夾著的"（最新章節請訪問 www.××.com）"，只刪這一截';

  @override
  String get readerChapterBroken => '這一章無法顯示（檔案缺失或損壞）';

  @override
  String get layoutThisBookOnly => '僅應用到當前書籍';

  @override
  String get layoutAllBooksShort => '應用到所有書籍';

  @override
  String get layoutAllBooks => '這裡的排版對全部書籍生效；在書裡單獨調過排版的書，以書裡的為準。';

  @override
  String get readerEncodingShort => '編碼';

  @override
  String get readerBlockBroken => '（這一段顯示不出來，已跳過）';

  @override
  String readerSectionBroken(String e) => '這一部分讀取或排版出錯，已跳過，可以繼續往後翻。\n\n（$e）';

  @override
  String get readerFixedLayout => '這本書是固定版式（漫畫、繪本等），暫不支援，顯示可能不完整';

  @override
  String get readerToc => '目錄';

  @override
  String readerTocBuilding(int percent, int found) =>
      '目錄生成中… $percent%（已找到 $found 章）';

  @override
  String get pdfThumbs => '縮圖';

  @override
  String get tocShowTo => '顯示到';

  @override
  String tocLevel(int n) => '$n 級';

  @override
  String get tocExpand => '展開';

  @override
  String get tocCollapse => '摺疊';

  @override
  String get tocReadingAt => '當前讀到';

  @override
  String tocPageOf(int n) => '第 $n 頁';

  @override
  String get tocAddBookmark => '新增書籤';

  @override
  String get tocRemoveBookmark => '移除書籤';

  @override
  String get tocDeleteBookmark => '刪除書籤';

  @override
  String get tocEdit => '編輯目錄';

  @override
  String get tocEditHint => '點標題改名；左右箭頭調層級；眼睛圖示隱藏或顯示這一項';

  @override
  String get tocEditRestore => '恢復原始';

  @override
  String get tocEditSave => '儲存';

  @override
  String get tocEditLevelUp => '上一級';

  @override
  String get tocEditLevelDown => '下一級';

  @override
  String get tocEditHide => '隱藏';

  @override
  String get tocEditShow => '顯示';

  @override
  String get tocEditSaved => '目錄已儲存';

  @override
  String get tocToTop => '頂部';

  @override
  String get tocToCurrent => '當前';

  @override
  String get bookmarkAdded => '已新增書籤';

  @override
  String get bookmarkRemoved => '已移除書籤';

  @override
  String get readerTocFailed => '目錄生成失敗，可以先按進度條閱讀';

  @override
  String get readerEncoding => '文字編碼';

  @override
  String get readerEncodingHint => '出現亂碼時切換編碼';

  @override
  String readerEncodingChanged(String label) => '已切換為$label';

  @override
  String get readerSwitchingEncoding => '正在切換編碼…';

  @override
  String get readerFirstPage => '已經是第一頁';

  @override
  String get readerLastPage => '已經是最後一頁';

  @override
  String get readerIndexBuilding => '目錄還在生成，請稍候';

  @override
  String get readerFileMissing => '找不到書籍檔案，請重新匯入';

  @override
  String readerOpenFailed(String e) => '開啟失敗：$e';

  @override
  String get readerBookMissing => '找不到這本書';

  @override
  String get txtPreamble => '開頭';

  @override
  String txtSection(int n) => '第 $n 節';

  @override
  String get cloudOff => '未開啟';

  @override
  String get cloudOn => '已開啟';

  @override
  String get cloudErrorShort => '同步出錯';

  @override
  String get cloudIntro => '用你自己的網盤在多臺手機之間同步書架、閱讀進度和筆記。資料直接存進你的網盤，不經過大備讀書的伺服器。';

  @override
  String get cloudKindS3 => 'S3 相容儲存';

  @override
  String get cloudWebdavHint => '堅果雲、Nextcloud、群暉 / 威聯通等 NAS';

  @override
  String get cloudS3Hint => 'AWS S3、Cloudflare R2、阿里雲 OSS、騰訊雲 COS、MinIO';

  @override
  String get cloudUrl => '伺服器地址';

  @override
  String get cloudUser => '使用者名稱';

  @override
  String get cloudPassword => '密碼';

  @override
  String get cloudPasswordHint => '堅果雲要填"應用密碼"，不是登入密碼';

  @override
  String get cloudEndpoint => '服務地址（Endpoint）';

  @override
  String get cloudRegion => '區域（Region）';

  @override
  String get cloudBucket => '儲存桶（Bucket）';

  @override
  String get cloudPathStyle => '使用路徑風格地址';

  @override
  String get cloudPathStyleHint => 'MinIO 和用 IP 地址的自建儲存一般要開啟；阿里雲、騰訊雲、AWS 關著';

  @override
  String get cloudTrustCert => '信任這臺伺服器的自簽名證書';

  @override
  String get cloudTrustCertHint => '只給家裡的 NAS 用；公網上的服務不要開啟';

  @override
  String get cloudPlainHttp => '這是 http 地址：密碼和資料不加密，只建議在家裡的區域網用';

  @override
  String get cloudConnect => '連線並開始同步';

  @override
  String get cloudConnecting => '正在連線…';

  @override
  String get cloudSave => '儲存';

  @override
  String get cloudConnected => '已連線，開始同步';

  @override
  String get cloudHelpWebdavTitle => '堅果雲、NAS 怎麼設定';

  @override
  List<String> get cloudHelpWebdav => const [
    '堅果雲：在網頁版登入，點右上角賬戶名 → 賬戶資訊 → 安全選項 → 第三方應用管理 → 新增應用，生成一個應用密碼',
    '伺服器地址填 https://dav.jianguoyun.com/dav/，使用者名稱填堅果雲賬號，密碼填剛才生成的應用密碼',
    'NAS：在 NAS 上開啟 WebDAV 服務（群暉是"WebDAV Server"套件），地址填 NAS 的 https 地址和埠',
  ];

  @override
  String get cloudHelpS3Title => '物件儲存怎麼設定';

  @override
  List<String> get cloudHelpS3 => const [
    '先在服務商的控制檯建一個儲存桶（私有讀寫）',
    '新建一個只能訪問這個儲存桶的金鑰（子賬號或 API 令牌），不要用主賬號的金鑰',
    '服務地址、區域在服務商的文件裡查；Cloudflare R2 的服務地址是 https://<賬戶 ID>.r2.cloudflarestorage.com，區域填 auto',
  ];

  @override
  String get cloudFolderNote => '同步資料放在網盤的"大備讀書"資料夾裡，請不要手動改裡面的檔案。';

  @override
  String get cloudNeverSynced => '還沒有同步過';

  @override
  String cloudFileUp(int done, int total, String title) =>
      '正在上傳書籍檔案 ${done + 1}/$total：$title';

  @override
  String cloudFileDown(int done, int total, String title) =>
      '正在下載書籍檔案 ${done + 1}/$total：$title';

  @override
  String get cloudSyncFiles => '同步書籍檔案';

  @override
  String get cloudSyncFilesHint =>
      '只在 Wi-Fi 下傳。書多時會佔用不少網盤空間；關著時只同步書名、進度和筆記，另一臺手機上顯示"本機未匯入"';

  @override
  String get cloudWaitingWifi => '有書籍檔案要傳，連上 Wi-Fi 後再傳';

  @override
  String get cloudWhat =>
      '同步的內容：書架（書名、作者、分組、標籤）、閱讀進度、筆記和劃線、書單、淨化規則、讀完的紙質書。語音筆記的錄音只留在錄音的那臺手機上。';

  @override
  String get cloudDevices => '網盤裡的裝置';

  @override
  String get cloudThisDevice => '這臺手機';

  @override
  String cloudOtherDevice(String platform) =>
      platform.isEmpty ? '另一臺裝置' : '另一臺 $platform 裝置';

  @override
  String get cloudDevicesNone => '還沒有裝置同步過';

  @override
  String get cloudEdit => '修改設定';

  @override
  String get cloudStopBody =>
      '這臺手機不再同步。手機上的書、進度和筆記都保留；網盤裡的同步資料也保留，以後重新連線可以接著用。';

  @override
  String cloudClockOff(int minutes) =>
      '手機時間和伺服器差了約 $minutes 分鐘。同步按修改時間決定誰覆蓋誰，請在系統設定裡開啟"自動設定時間"';

  @override
  String get cloudErrNetwork => '連不上：檢查網路和伺服器地址';

  @override
  String get cloudErrAuth => '使用者名稱或密碼（金鑰）不對；堅果雲要用應用密碼';

  @override
  String get cloudErrForbidden => '沒有許可權：檢查這個賬號（金鑰）能不能讀寫';

  @override
  String get cloudErrNotFound => '找不到：檢查伺服器地址或儲存桶名';

  @override
  String get cloudErrQuota => '網盤空間滿了';

  @override
  String get cloudErrBusy => '請求太頻繁，被網盤限制了，過一會兒再同步';

  @override
  String get cloudErrCertificate => '證書不受信任：自簽名證書的 NAS 請開啟"信任這臺伺服器的自簽名證書"';

  @override
  String get cloudErrClock => '手機時間不準，請在系統設定裡開啟"自動設定時間"';

  @override
  String get cloudErrRegion => '區域（Region）填得不對';

  @override
  String get cloudErrServer => '伺服器出錯了，稍後再試';

  @override
  String get cloudErrTooNew => '網盤裡的同步資料來自更新版本的大備讀書，請先更新 App';

  @override
  String get cloudErrBadConfig => '請填完整；地址要以 https:// 或 http:// 開頭';

  @override
  String get justNow => '剛剛';

  @override
  String minutesAgo(int m) => '$m 分鐘前';

  @override
  String remoteProgress(String where) => '其他裝置讀到了$where，要跳過去嗎？';

  @override
  String get remoteProgressJump => '跳轉';

  @override
  String get noteAudioElsewhere => '錄音儲存在錄音的那臺手機上';

  @override
  String get tabShelf => '書架';

  @override
  String get tabNotes => '筆記';

  @override
  String get tabLibrary => '書庫';

  @override
  String get libraryTitle => '書庫';

  @override
  String get librarySubtitle => '公版書庫';

  @override
  String get libraryFeatured => '精排推薦';

  @override
  String get libraryAll => '全部書目';

  @override
  String get libraryMore => '更多好書正在精排，陸續上架';

  @override
  String get librarySearch => '搜尋書名、作者、分類';

  @override
  String get libraryNoMatch => '沒有找到符合的書';

  @override
  String get libraryFilterLang => '語言';

  @override
  String get libraryFilterStatus => '狀態';

  @override
  String get libraryStatusAvailable => '可以讀';

  @override
  String get libraryFilterTag => '分類';

  @override
  String get libraryFilterReset => '清除篩選';

  @override
  String get libraryEdition => '這一版';

  @override
  String get libraryAdd => '加入書架';

  @override
  String get libraryRead => '去閱讀';

  @override
  String get libraryOnShelf => '在書架';

  @override
  String get librarySoon => '即將上架';

  @override
  String libraryAdded(String title) => '《$title》已加入書架';

  @override
  String get libraryAddFailed => '沒能加入書架，請再試一次';

  @override
  String get libraryDownload => '下載';

  @override
  String libraryDownloadSize(String size) => '下載（$size）';

  @override
  String libraryDownloading(int percent) => '下載中 $percent%';

  @override
  String get libraryDownloadFailed => '下載失敗，請檢查網路後再試';

  @override
  String get libraryChecksumFailed => '下載的檔案和書庫裡的對不上，請再試一次';

  @override
  String get libraryRefreshFailed => '書目沒有重新整理，請檢查網路';

  @override
  String get setFont => '字型';

  @override
  String get setSpacing => '間距';

  @override
  List<String> get spacingNames => const ['緊湊', '標準', '寬鬆'];

  @override
  String get setTurnShort => '翻頁';

  @override
  String get turnScrollShort => '滾動';

  @override
  String get glanceToday => '今日閱讀';

  @override
  String get glanceMinutes => '分鐘';

  @override
  String glanceGoal(int m) => '目標 $m 分鐘';

  @override
  String get glanceGoalDone => '今天的目標完成了';

  @override
  String get glanceGoalTitle => '每天讀多久';

  @override
  String get glanceStreak => '連續閱讀';

  @override
  String glanceLongest(int n) => '最長 $n 天';

  @override
  String get setPagesShort => '頁面';

  @override
  String get pagesOne => '單頁';

  @override
  String get pagesTwo => '雙頁';

  @override
  String get setTwoPages => '橫屏時兩頁並排';

  @override
  String get setTwoPagesHint => '平板橫著拿時左右各一頁，像翻開的紙書；上下滾動時還是一頁';

  @override
  String get moreSettings => '更多設定';

  @override
  String get readingSettings => '閱讀設定';

  @override
  String get settingsReading => '閱讀';

  @override
  String get settingsFonts => '字型';

  @override
  String get settingsPurify => '淨化';

  @override
  String get settingsListen => '聽書';

  @override
  String get settingsAbout => '關於';

  @override
  String get epubUnifiedShort => '統一';

  @override
  String get epubBookShort => '書籍自帶';

  @override
  String get purifyMarkerShowShort => '留"廣"字';

  @override
  String get aboutLicenses => '開源許可';

  @override
  String get aboutWebsite => '官方網站';

  @override
  String get aboutFaq => '常見問題';

  @override
  String get aboutQq => 'QQ 群反饋';

  @override
  String get aboutXhs => '小紅書反饋';

  @override
  String get aboutQqJoin => '開啟 QQ 加群';

  @override
  String get aboutQqCopy => '複製群號';

  @override
  String aboutQqCopied(String n) => '群號 $n 已複製';

  @override
  String get aboutOpenFailed => '打不開連結，請檢查手機裡有沒有瀏覽器';

  @override
  List<String> get faqQuestions => const [
    '書會上傳到網上嗎？',
    '能匯入哪些格式？',
    '電腦上的書怎麼傳到手機？',
    '換手機、重灌後書和筆記還在嗎？',
    '開啟 TXT 是亂碼怎麼辦？',
    '正文裡的廣告是怎麼去掉的？刪錯了怎麼辦？',
    '字型下載不了怎麼辦？',
    '聽書沒有聲音？',
    'AI 問答怎麼用？要錢嗎？',
    '發現問題怎麼反饋？',
  ];

  @override
  List<String> get faqAnswers => const [
    '不會。匯入時書被複制到 App 自己的資料夾裡，只在這臺手機上；原來那份檔案可以刪掉。只有你開啟了多端同步裡的"同步書籍檔案"時，書才會存進你自己的網盤。',
    'TXT、EPUB、MOBI、AZW3、PDF。幾本書打成的 zip 壓縮包也能直接選，裡面的書會一本一本匯入。有版權保護（DRM）的書和 KFX 格式打不開；RAR、7z 壓縮包請先解壓，或者改打包成 zip。',
    '書架右上角 → 匯入書籍 → Wi-Fi 傳書：電腦和手機連同一個 Wi-Fi，電腦瀏覽器開啟頁面上顯示的地址，把書拖進去就行。',
    '覆蓋安裝新版本不會丟資料，不要先解除安裝。換手機前在"我的 → 資料與儲存"裡備份，把備份檔案拷到新手機上再恢復；也可以用"多端同步"在幾臺手機之間同步。',
    'App 會自動識別 GBK、Big5、UTF-8 等編碼，極少數檔案會認錯。遇到亂碼請告訴我們（不用發書，說一下來源和現象就好）。',
    '"淨化"會把夾在正文裡的網址、推廣語藏起來，留一個灰色的"廣"字。點它能看原文，也能標"這不是廣告"。不想要時在閱讀設定裡關掉淨化。',
    '字型檔案比較大，請在網路好的時候下載；下載會依次換幾個地址重試。也可以在字型頁"新增字型"，用你自己手機裡的字型檔案。',
    '聽書用的是手機系統的朗讀引擎。請在手機設定裡搜"文字轉語音"，看看有沒有裝好語音引擎、有沒有下載中文語音包；裝好後回到聽書面板選這個引擎。',
    '在"設定 → AI 助手"裡填你自己的 AI 服務（DeepSeek、通義千問、Kimi 等）的 API Key。費用由服務商按用量收取，大備讀書不收費，也不經手你的問題。',
    '歡迎在"我的"頁面加 QQ 群或在小紅書上找到我們，也可以在 GitHub 上提 Issue。請不要傳送受版權保護的書籍檔案。',
  ];

  @override
  String get faqDataIos =>
      '用同一個開發者簽名覆蓋安裝新版本不會丟資料，不要先刪掉 App。換手機前在"我的 → 資料與儲存"裡備份，'
      '在分享面板裡選"儲存到檔案"或發到電腦，到新手機上再恢復；也可以用"多端同步"在幾臺裝置之間同步。';

  @override
  String get faqTtsIos =>
      '聽書用的是 iPhone 自帶的朗讀聲音。請在 設定 → 輔助功能 → 朗讀內容 → 聲音 裡看看有沒有下載中文聲音；'
      '聲音太小時，在聽書時按音量鍵調大。';

  @override
  String aboutVersionValue(String v) => '測試版 v$v';

  @override
  String updateTitle(String v) => '發現新版本 v$v';

  @override
  String updateSize(String size) => '安裝包約 $size';

  @override
  String get updateKeepData => '直接安裝就會覆蓋舊版，書、筆記和閱讀進度都會保留。請不要先解除安裝舊版。';

  @override
  String get updateSkip => '跳過這個版本';

  @override
  String get updateLater => '以後再說';

  @override
  String get updateDownload => '去下載';

  @override
  String get updateCheck => '檢查更新';

  @override
  String get updateChecking => '正在檢查…';

  @override
  String get updateLatest => '已經是最新版本';

  @override
  String get updateFailed => '檢查更新沒成功，請稍後再試';

  @override
  String get updateAuto => '自動檢查更新';

  @override
  String get updateAutoHint => '開啟 App 時讀取官網上的版本號，不傳送任何個人資訊';

  @override
  String get updateOpenFailed => '打不開瀏覽器，下載地址已複製';

  @override
  String get meDataStorage => '資料與儲存';

  @override
  String get dataWhere => '這些都存在這臺手機上 App 自己的資料夾裡，不上傳';

  @override
  String get dataBooks => '書籍檔案';

  @override
  String get dataDatabase => '筆記、進度和設定';

  @override
  String get dataVoice => '語音筆記的錄音';

  @override
  String dataVoiceCount(int n) => '$n 條';

  @override
  String get dataImages => '封面和圖片';

  @override
  String get dataFonts => '下載的字型';

  @override
  String get dataTotal => '合計';

  @override
  String get dataExportNotes => '匯出全部筆記';

  @override
  String get dataExportNotesSub => 'Obsidian 能開啟的資料夾，存到"下載/大備讀書"';

  @override
  String get dataExportNotesSubIos => 'Obsidian 能開啟的資料夾，用分享面板存到"檔案"或發到電腦';

  @override
  String get dataNoNotes => '還沒有筆記';

  @override
  String get dataBackup => '備份全部資料';

  @override
  String get dataBackupSub => '筆記、劃線、進度、書單、設定和錄音，存到"下載/大備讀書"；不含書的檔案';

  @override
  String get dataBackupSubIos => '筆記、劃線、進度、書單、設定和錄音，用分享面板存到"檔案"；不含書的檔案';

  @override
  String get dataRestore => '從備份恢復';

  @override
  String get dataRestoreSub => '選一個備份檔案，換回備份時的資料';

  @override
  String get dataNoSpace => '手機儲存空間不夠，清理一些空間後再試';

  @override
  String get backupWorking => '正在備份…';

  @override
  String get backupFailed => '備份沒成功，請再試一次';

  @override
  String get backupDoneTitle => '已備份';

  @override
  String backupDoneBody(String name) =>
      '儲存在"下載/大備讀書/$name"。\n\n建議再發到電腦或網盤存一份：換手機、手機丟了也能找回。';

  @override
  String get backupSend => '傳送到…';

  @override
  String get backupFilePrefix => '大備讀書備份';

  @override
  String backupReadme(
    String date,
    int books,
    int notes,
    int voices,
    String folder,
  ) =>
      '''大備讀書備份
備份時間：$date
內容：$books 本書的閱讀進度、書單和設定，$notes 條筆記（其中 $voices 條有錄音）。書的檔案本身不在備份裡。

1. 恢復：在大備讀書裡開啟 我的 → 資料與儲存 → 從備份恢復，選這個檔案。

2. 不用大備讀書也能看筆記："$folder"資料夾裡每條筆記是一個 .md 檔案（Markdown 純文字），
   用任何文字編輯器都能開啟；用 Obsidian 開啟這個資料夾，筆記之間的關聯也在。

3. data/dabeidushu.sqlite 是 SQLite 資料庫（公開的通用格式），可以用免費的 DB Browser for SQLite 等工具開啟，
   筆記在 notes 表裡，書在 books 表裡。語音筆記的錄音在 data/notes/ 資料夾裡，檔名是筆記的編號。
''';

  @override
  String get restoreReading => '正在讀取備份…';

  @override
  String get restoreWorking => '正在恢復…';

  @override
  String restoreConfirmTitle(String date) => '恢復 $date 的備份？';

  @override
  String restoreConfirmBody(int books, int notes) =>
      '書架、筆記、閱讀進度、書單和設定會換成備份裡的（$books 本書、$notes 條筆記），備份之後新加的筆記和劃線會沒有。\n\n書的檔案不在備份裡：這臺手機上沒有的書，重新匯入同一個檔案就會接上進度和筆記。';

  @override
  String get restoreAction => '恢復';

  @override
  String get restoreDone => '已恢復備份';

  @override
  String get restoreFailed => '恢復沒成功，請再試一次';

  @override
  String get restoreNotBackup => '這不是大備讀書的備份檔案';

  @override
  String get restoreTooNew => '這個備份來自更新版本的大備讀書，請先升級 App';

  @override
  String get restoreCorrupt => '備份檔案損壞了（可能沒下載完），換一個試試';

  @override
  String get restoreUnsupported => '這臺手機暫時不能從備份恢復';

  @override
  String get fontSystemFull => '系統字型';

  @override
  String get fontSystemMeta => '手機自帶的字型，不用下載';

  @override
  String get fontsTitle => '正文字型';

  @override
  String get fontsIntro =>
      '下載後所有書都能用。都是可以免費使用的字型（開源許可、公有領域或作者宣告免費商用）；字型檔案只存在這臺手機上。';

  @override
  String fontDownloadTitle(String name) => '下載「$name」？';

  @override
  String fontDownloadBody(String size, String style) =>
      '$style。大小約 $size，下載後所有書都能用。';

  @override
  String get fontDownload => '下載';

  @override
  String fontDownloadSize(String size) => '下載 $size';

  @override
  String get fontDelete => '刪除字型';

  @override
  String fontLicenseOf(String license) => switch (license) {
    'PD' => '公有領域',
    'Free' => '作者宣告免費商用',
    'mine' => '自己新增',
    _ => '$license 開源',
  };

  @override
  List<String> get fontGroupNames => const [
    '全部',
    '宋體',
    '楷體',
    '黑體',
    '其他',
    '英文',
    '我的',
  ];

  @override
  String get latinFontsIntro =>
      '書裡的英文字母和數字用這裡選的字型，漢字照樣用正文字型，兩邊分開選。都是 OFL 開源字型，帶斜體和粗體。';

  @override
  String get latinFollow => '跟隨正文字型';

  @override
  String get latinFollowShort => '跟隨正文';

  @override
  String get latinFollowMeta => '英文用正文字型自帶的字母';

  @override
  String get setLatinFont => '英文字型';

  @override
  String get setLatinSize => '英文字號';

  @override
  String get fontAdd => '新增字型';

  @override
  String get fontAddHint => '可以新增手機裡的 TTF、OTF 字型檔案。請只新增你有權使用的字型。';

  @override
  String get fontAddUnsupported => '這臺裝置暫時不能新增字型';

  @override
  String fontAdded(String name) => '已新增並使用「$name」';

  @override
  String get fontAddNotFont => '這個檔案不是能用的字型（只支援 TTF、OTF）';

  @override
  String get fontAddTooLarge => '字型檔案太大了（最大 80 MB）';

  @override
  String get fontMore => '更多字型';

  @override
  List<String> get shelfViewNames => const ['網格', '列表'];

  @override
  String shelfSwitchView(String name) => '切換檢視（現在是$name）';

  @override
  String get shelfFilter => '篩選';

  @override
  String get filterGroupBy => '分類方式';

  @override
  List<String> get groupByNames => const [
    '不分類',
    '資源型別',
    '標籤',
    '作者',
    '狀態',
    '字數',
    '書單',
  ];

  @override
  List<String> get sortNames => const ['加入時間', '最近閱讀', '進度', '書名', '字數'];

  @override
  List<String> get sortDirNames => const [
    '新的在前',
    '舊的在前',
    '最近的在前',
    '最早的在前',
    '從高到低',
    '從低到高',
    '倒序',
    '順序',
    '從多到少',
    '從少到多',
  ];

  @override
  String selectedCount(int n) => '已選 $n 本';

  @override
  String get selectAll => '全選';

  @override
  String get addToBooklist => '加入書單';

  @override
  String get editTags => '標籤';

  @override
  String get deleteSelected => '刪除';

  @override
  String get exitSelection => '退出多選';

  @override
  String deleteManyTitle(int n) => '從書架刪除這 $n 本書？';

  @override
  String get deleteManyFile => '同時刪除已匯入的書籍檔案';

  @override
  String deletedMany(int n) => '已刪除 $n 本書';

  @override
  String get tagsTitle => '標籤';

  @override
  String get tagsHintSingle => '點選標籤，第一個是主標籤（書脊檢視按它分類）';

  @override
  String tagsHintMany(int n) => '給這 $n 本書加上標籤（已有的保留）';

  @override
  String get tagsCustomHint => '自定義標籤';

  @override
  String get tagsAdd => '新增';

  @override
  String get tagsSaved => '標籤已更新';

  @override
  String get booklistNew => '新建書單';

  @override
  String get booklistName => '書單名字';

  @override
  String booklistAdded(String name, int n) => '已把 $n 本書加入「$name」';

  @override
  String get booklistNone => '還沒有書單，先新建一個';

  @override
  String get suggestTagsTitle => '使用書自帶的分類標籤？';

  @override
  String pdfKindTitle(int n) =>
      n == 1 ? '這份 PDF 是書籍還是文獻？' : '這 $n 份 PDF 是書籍還是文獻？';

  @override
  String get pdfKindHint => '文獻可以填文獻資訊、匯出引用，問 AI 時預設不防劇透。以後可在書的詳情裡改。';

  @override
  String get resourceKind => '資源型別';

  @override
  String resourceKindSet(String kind) => '已設為$kind';

  @override
  String get confirm => '確定';

  @override
  String notesCount(int n) => '$n條筆記';

  @override
  String get notesViewGrid => '網格';

  @override
  String notesSwitchView(String name) => '切換檢視（現在是$name）';

  @override
  String notesSelected(int n) => '已選 $n 條';

  @override
  String get notesSelectGroup => '全選本組';

  @override
  String get notesUnselectGroup => '取消本組';

  @override
  String get notesSelectBook => '全選本書';

  @override
  String get notesUnselectBook => '取消本書';

  @override
  String notesGoneBooks(int n) => '已刪除的書 · $n 本';

  @override
  String notesGoneBooksHint(int n) => '書已從書架刪除，$n 條筆記還在';

  @override
  String get notesBookRemoved => '已從書架刪除';

  @override
  String notesBookTotal(int n) => '共 $n 條筆記';

  @override
  String notesKindMark(int n) => '劃線 $n';

  @override
  String notesKindExcerpt(int n) => '摘錄 $n';

  @override
  String notesBookReading(int percent) => '在讀 $percent%';

  @override
  String get notesBookFinished => '已讀完';

  @override
  String get notesBookUnread => '未讀';

  @override
  String notesBookTime(String t) => '讀了 $t';

  @override
  String notesDeleteMany(int n) => '刪除這 $n 條筆記？';

  @override
  String notesDeleted(int n) => '已刪除 $n 條筆記';

  @override
  List<String> get noteGroupNames => const ['按書', '按類別', '按顏色', '不分組'];

  @override
  String get notesNoTag => '未分類';

  @override
  String get notesNoColor => '無顏色';

  @override
  String get noteDetail => '筆記';

  @override
  String get noteTags => '類別';

  @override
  String get noteTagNew => '自定義';

  @override
  String get noteColor => '顏色';

  @override
  String get noteColorNone => '無';

  @override
  String get noteEdit => '編輯';

  @override
  String cardMore(int n) => '一張卡片最多放 $n 條，只放了前 $n 條';

  @override
  String get cardSaveToGallery => '存到相簿';

  @override
  String get cardStyleTemplate => '樣式';

  @override
  String get cardStyleFont => '字型';

  @override
  List<String> get cardTemplateNames => const [
    '經典',
    '雙色',
    '紙頁',
    '浮雕',
    '信箋',
    'AI 定製',
  ];

  @override
  String get cardPaletteNote => '筆記顏色';

  @override
  List<String> get cardPaletteNames => const [
    '米杏楓綠',
    '勃艮第紅',
    '稻草煙藍',
    '香檳森綠',
    '奶油霧藍',
    '月白墨黑',
    '燕麥可可',
    '霧粉莓紫',
  ];

  @override
  String get cardFontDefault => '預設';

  @override
  String get cardPhoto => '我的圖片';

  @override
  String get cardPhotoRemove => '不用圖片';

  @override
  String cardFontNotReady(String name) => '「$name」還沒下載，下載後就能用在卡片上';

  @override
  String get cardFontGo => '去下載';

  @override
  String get cardSaved => '已存到相簿（圖片/大備讀書）';

  @override
  String get cardSavedPhotos => '已存到相簿';

  @override
  String get cardSaveFailed => '沒能存進相簿，請再試一次';

  @override
  String get cardPhotosDenied => '沒有許可權存進相簿：請在"設定 → 大備讀書 → 照片"裡允許新增照片';

  @override
  String get shareUnsupported => '這臺手機的系統版本太低，暫時不能儲存（需要安卓 10 及以上）';

  @override
  String get mdExport => '匯出';

  @override
  String get exportTitle => '匯出筆記';

  @override
  String get exportHint => '匯出成 Obsidian 能開啟的資料夾（壓縮包），筆記之間的關聯會保留。可以多選幾本書。';

  @override
  String exportPicked(int books, int notes) => '已選 $books 本書 · $notes 條筆記';

  @override
  String exportGo(int books, int notes) => books == 0 ? '匯出' : '匯出（$notes 條）';

  @override
  String get exportAllBooks => '全選所有書';

  @override
  String exportManyBooks(int n) => '$n本書';

  @override
  String exportSaved(String name, int n) => '已匯出 $n 條筆記，儲存到"下載/大備讀書/$name"';

  @override
  String exportBrokenTitle(int n) => '有 $n 條關聯的筆記不在這次匯出裡';

  @override
  String get exportBrokenHint =>
      '匯出的檔案裡，這些關聯會顯示成沒連上的連結。以後把它們也匯出、解壓到同一個資料夾，會自動連上。';

  @override
  String get exportAnyway => '仍然匯出';

  @override
  String get mdExportBook => '匯出本書筆記';

  @override
  String get mdExportGroup => '匯出這一組筆記';

  @override
  String get mdNote => '筆記';

  @override
  String get mdManyBooks => '多本書';

  @override
  String mdSaved(String name) => '已儲存到"下載/大備讀書/$name"';

  @override
  String get mdShare => '分享筆記';

  @override
  String get settingsTitle => '設定';

  @override
  String get catVisual => '視覺';

  @override
  String get catVisualSummary => '語言、介面字型、夜間、沉浸式、時間電量';

  @override
  String get setLanguage => '語言';

  @override
  String get setLanguageSystem => '跟隨系統';

  @override
  String get setLanguageHint => '介面上的文字；書的正文不翻譯';

  @override
  String get catLayoutSummary => '字號、正文字型、行距、段距、頁邊距、縮排、對齊、字重（全部書籍）';

  @override
  String get catControlSummary => '翻頁方式、選文字的方式、音量鍵、螢幕常亮、隨筆記圖示';

  @override
  String get catPurify => '淨化';

  @override
  String get catPurifySummary => '淨化開關、隱藏方式、淨化規則';

  @override
  String get appFont => '介面字型';

  @override
  String get meBooklists => '書單';

  @override
  String meBooklistCount(int n) => '$n 個';

  @override
  String get meStats => '閱讀統計';

  @override
  String get booklistsEmpty => '還沒有書單。\n可以在書架上長按書，選"加入書單"，也可以在這裡新建。';

  @override
  String get booklistDelete => '刪除書單';

  @override
  String booklistDeleteTitle(String name) => '刪除書單「$name」？';

  @override
  String get booklistDeleteBody => '只刪除書單，書還在書架上。';

  @override
  String get booklistAddBooks => '加書';

  @override
  String get booklistRemove => '移出書單';

  @override
  String get booklistEmpty => '書單裡還沒有書，點右上角加書。';

  @override
  String get booklistViewSpine => '換成書脊';

  @override
  String get booklistViewCover => '換成封面';

  @override
  String get booklistEmptyShort => '還沒有書，點"管理"加書';

  @override
  String get booklistAllIn => '書架上的書都在這個書單裡了';

  @override
  String get hiddenList => '隱藏書單';

  @override
  String get hiddenSummaryLocked => '需要密碼';

  @override
  String get hiddenSummaryNew => '設好密碼後，放進來的書不在書架和筆記裡顯示';

  @override
  String get hiddenSetTitle => '設定隱藏書單的密碼';

  @override
  String get hiddenNewTitle => '設定新密碼';

  @override
  String get hiddenSetHint =>
      '密碼只存在這臺手機上，換手機要重新設定。忘了密碼時，可以用手機的面容、指紋或鎖屏密碼驗證身份後重設。';

  @override
  String get hiddenSetHintNoAuth =>
      '密碼只存在這臺手機上，換手機要重新設定。這臺手機沒有設鎖屏密碼，忘了密碼就沒法重設，請記牢。';

  @override
  String get hiddenPassword => '密碼';

  @override
  String get hiddenPasswordAgain => '再輸一次';

  @override
  String get hiddenPasswordMismatch => '兩次輸的不一樣';

  @override
  String get hiddenWrong => '密碼不對';

  @override
  String get hiddenUnlock => '開啟';

  @override
  String get hiddenLockedHint => '輸入密碼開啟隱藏書單';

  @override
  String get hiddenForgot => '忘記密碼';

  @override
  String get hiddenForgotReason => '驗證身份後重設隱藏書單的密碼';

  @override
  String get hiddenNoDeviceAuth => '這臺手機沒有設鎖屏密碼（或者系統不支援），沒法驗證身份。設好鎖屏密碼後再來重設。';

  @override
  String get hiddenBioReason => '開啟隱藏書單';

  @override
  String get hiddenUseBio => '用面容 / 指紋解鎖';

  @override
  String get hiddenBioNone => '這臺手機沒有錄入面容或指紋';

  @override
  String get hiddenChangePassword => '修改密碼';

  @override
  String get hiddenPasswordChanged => '密碼改好了';

  @override
  String get hiddenTabBooks => '書';

  @override
  String get hiddenTabNotes => '筆記';

  @override
  String get hiddenEmpty => '隱藏書單裡還沒有書。\n點右上角從書架上加書，或者在書架上長按書，選"加入書單"。';

  @override
  String get hiddenNotesEmpty => '隱藏的書裡還沒有筆記';

  @override
  String hiddenAdded(int n) => '已把 $n 本書放進隱藏書單，書架上不再顯示';

  @override
  String get hiddenRemove => '移出隱藏書單（放回書架）';

  @override
  String get hiddenExportNotes => '匯出這些筆記';

  @override
  String get hiddenNote => '隱藏書單裡的書';

  @override
  String get writingHorizontal => '橫排';

  @override
  String get writingVertical => '豎排';

  @override
  String get setDirection => '閱讀方向';

  @override
  String get directionLtrFull => '從左往右（下一頁在右邊）';

  @override
  String get directionRtlFull => '從右往左（下一頁在左邊）';

  @override
  String get verticalNoScroll => '豎排時不能上下滾動，按平移翻頁';

  @override
  String get pdfDirectionSideways => '閱讀方向只對左右翻頁、左右連續有效';

  @override
  String get pdfSelectScanned => '這一頁沒有文字層（掃描的圖片），可以用框選摘錄';

  @override
  String get timeUnderMinute => '不到 1 分鐘';

  @override
  String timeMinutes(int m) => '$m 分鐘';

  @override
  String timeHours(String h) => '$h 小時';

  @override
  String timeHoursMinutes(int h, int m) => '$h 小時 $m 分鐘';

  @override
  String statsListen(String t) => '其中聽書 $t';

  @override
  String statsListenShort(String t) => '聽書 $t';

  @override
  String get statsBookGone => '已刪除的書';

  @override
  String shelfTotal(int n) => '$n本書';

  @override
  String get shelfFilterEmpty => '這一類裡還沒有書';

  @override
  List<String> get readingScopeNames => const ['本次', '今日', '本週'];

  @override
  List<String> get readingScopeTitles => const ['本次在讀', '今日在讀', '本週在讀'];

  @override
  List<String> get readingScopeEmpty => const [
    '這次開啟後讀過的書\n會放在這裡',
    '今天讀過的書\n會放在這裡',
    '這周讀過的書\n會放在這裡',
  ];

  @override
  String get mottoDefault => '我的書架我做主，不是演算法。';

  @override
  String get mottoTitle => '書架語錄';

  @override
  String get mottoEdit => '修改書架語錄';

  @override
  String get mottoReset => '恢復預設';

  @override
  String get selectNone => '全不選';

  @override
  String get bookRename => '重新命名';

  @override
  String get bookRenameTitle => '書名';

  @override
  String get bookInfo => '詳情';

  @override
  String get bookInfoChars => '字數';

  @override
  String bookInfoCharsValue(int n) => '約 ${formatWan(n)} 字';

  @override
  String get bookInfoAdded => '匯入時間';

  @override
  String get bookInfoOpened => '上次開啟';

  @override
  String get bookInfoNever => '還沒開啟過';

  @override
  String get bookInfoProgress => '進度';

  @override
  String get bookInfoDone => '讀完';

  @override
  String get shelfMoreOneOnly => '只選一本書時可以看';

  @override
  String get bookExport => '匯出';

  @override
  String bookExported(int n, int skipped) =>
      '已匯出 $n 本書${skipped > 0 ? '（$skipped 本在這臺手機上沒有檔案，已跳過）' : ''}';

  @override
  String get bookExportFailed => '沒能匯出，換一個資料夾再試試';

  @override
  String get bookShareFailed => '沒能分享，請稍後再試';

  @override
  String bookShareZipName(int n) => '大備讀書-$n本書';

  @override
  String get bookFilesNone => '選中的書在這臺手機上沒有檔案（紙質書或來自其他裝置），不能匯出、分享';

  @override
  String bookFilesSkipped(int n) => '$n 本書在這臺手機上沒有檔案，已跳過';

  @override
  String get profileNoName => '給自己起個暱稱';

  @override
  String get profileNoSignature => '寫一句個性簽名';

  @override
  String get profileAvatar => '頭像';

  @override
  String get profileAvatarPreset => '預設頭像';

  @override
  String get profilePickPhoto => '從相簿選擇';

  @override
  String get profilePhotoHint => '最後一個是從相簿選一張圖片';

  @override
  String get profilePhotoUnsupported => '這臺裝置暫時不能選圖片';

  @override
  String get profilePhotoFailed => '沒能讀取這張圖片，換一張試試';

  @override
  String get profileNickname => '暱稱';

  @override
  String get profileSignature => '個性簽名';

  @override
  String get mottoShowAvatar => '顯示我的頭像';

  @override
  String get mottoBgGirl => '油畫女孩';

  @override
  String get mottoBgBoardwalk => '棧道漫步';

  @override
  String get mottoBgWindmill => '水邊風車';

  @override
  String get mottoBgCottage => '塗鴉木屋';

  @override
  String get mottoBgPhoto => '我的圖片';

  @override
  String get mottoPickPhoto => '選幾張圖片做背景';

  @override
  String get mottoShowText => '顯示我的語錄';

  @override
  String get mottoPhotoClearHint => '不顯示語錄時，圖片原樣鋪滿這一塊';

  @override
  String get mottoPhotoHint => '照片淡淡地鋪在底下，不影響看字；可以選幾張，輪流換';

  @override
  String get mottoPhotoAdd => '新增照片';

  @override
  String get mottoPhotoRemove => '去掉這張';

  @override
  String mottoPhotosFull(int n) => '最多放 $n 張';

  @override
  String get mottoInterval => '換一張';

  @override
  String mottoIntervalName(int seconds) =>
      seconds < 60 ? '$seconds 秒' : '${seconds ~/ 60} 分鐘';

  @override
  String get paperAdd => '錄入紙質書';

  @override
  String get paperEdit => '紙質書';

  @override
  String get paperTitle => '書名';

  @override
  String get paperAuthorHint => '可以以後再補';

  @override
  String get paperHint => '錄入的紙質書算作已讀完，單獨放在"讀完的書"下面的"紙質書"一排裡（不算進"已在大備讀完"和總覽）';

  @override
  String get paperSave => '儲存';

  @override
  String get paperDelete => '刪除';

  @override
  String get paperAdded => '已錄入';

  @override
  String paperRow(int n) => n == 0 ? '紙質書' : '紙質書 $n 本';

  @override
  String get paperEmpty => '讀完的紙質書也可以記在這裡，點"錄入紙質書"填上書名就行。';

  @override
  String get readStateTitle => '閱讀狀態';

  @override
  String get readStateReading => '在讀';

  @override
  String get readStateUnread => '未讀';

  @override
  String get readStateDone => '讀完';

  @override
  String get readStateHint => '不選時按閱讀進度算（沒開啟過是未讀，讀到最後是讀完）；再點一下選中的就取消';

  @override
  String get statsOverview => '總覽';

  @override
  String get statsPace => '節奏';

  @override
  String get statsEachBook => '每本書';

  @override
  String get statsFinishedTitle => '我的藏書';

  @override
  String get statsShelfLead => '書架上共有';

  @override
  String get statsShelfUnit => '本書';

  @override
  String get statsHabits => '閱讀習慣';

  @override
  String get reportTitle => '年度閱讀報告';

  @override
  List<String> get reportStyleNames => const ['深色書牆', '月曆書架'];

  @override
  String get reportSave => '存到相簿';

  @override
  String get reportSaved => '已存到相簿（圖片/大備讀書）';

  @override
  String reportFileName(int y) => '大備讀書-$y年度閱讀報告';

  @override
  String get reportKicker => '大備讀書　·　年度閱讀報告';

  @override
  String get reportWallTitle => '讀過的世界';

  @override
  String get reportCalendarTitle => '閱讀書單';

  @override
  String get reportTime => '閱讀時長';

  @override
  String get reportFinished => '讀完';

  @override
  String get reportDays => '閱讀天數';

  @override
  String get reportChars => '閱讀字數';

  @override
  String get reportHours => '小時';

  @override
  String get reportMinutes => '分鐘';

  @override
  String get reportNoFinished => '這一年還沒有讀完的書。\n讀完一本，它就會出現在這面牆上。';

  @override
  String reportMore(int n) => '還有\n$n 本';

  @override
  String get reportLastFinished => '這一年最後讀完的書';

  @override
  String reportFinishedIn(int m) => '$m 月讀完';

  @override
  String reportFavorite(String period) => '最常在$period讀書';

  @override
  String reportStreak(int n) => '最長連讀 $n 天';

  @override
  String reportBestMonth(int m) => '$m 月讀得最多';

  @override
  String get reportPersonaLabel => '閱讀性格';

  @override
  List<String> get reportPersonas => const [
    '夜深人靜的守燈人',
    '清晨開卷的早讀者',
    '午後閒讀的散步者',
    '燈下夜讀的歸人',
  ];

  @override
  String get reportPersonaNone => '還在等第一頁';

  @override
  String get reportSignature => '書中自有天地';

  @override
  String reportFontHint(String size) => '下載思源宋體（約 $size），報告按紙書的字排版；不下載用系統字型';

  @override
  String reportFontLoading(int pct) => '正在下載思源宋體 $pct%';

  @override
  String get reportFontFailed => '字型沒下載成功，先用系統字型';

  @override
  String get reportFontRetry => '重試';

  @override
  List<String> get periodNames => const ['凌晨', '上午', '下午', '晚間'];

  @override
  String get habitMost => '讀得最多';

  @override
  String habitLine(String period) => '你最常在$period讀書。';

  @override
  String get habitEmpty => '還沒有閱讀記錄。讀一會兒書，這裡就會畫出你常在什麼時候讀。';

  @override
  String get statsActivity => '活動';

  @override
  String get statsTime => '閱讀時長';

  @override
  String get statsChars => '閱讀字數';

  @override
  String statsAbout(String n) => '約 $n 字';

  @override
  String get statsBooks => '讀過';

  @override
  String statsFinishedCount(int n) => '讀完 $n 本';

  @override
  String get statsDays => '讀書天數';

  @override
  String get statsPerWeek => '平均每週讀完';

  @override
  String get statsPerMonth => '平均每月讀完';

  @override
  String get statsSpeed => '閱讀速度';

  @override
  String get statsSpeedUnknown => '多讀一會兒再看';

  @override
  String statsSpeedValue(String n) => '每小時約 $n 字';

  @override
  String statsBookChars(String n) => '全書約 $n 字';

  @override
  String statsReadChars(String n) => '讀了約 $n 字';

  @override
  String get statsFinishedLead => '已在大備讀完';

  @override
  String get statsFinishedUnit => '本書';

  @override
  List<String> get finishedViewNames => const ['書脊', '書堆', '書牆', '卡片'];

  @override
  String finishedStackHeight(String h) => '疊起來約 $h 高';

  @override
  String finishedHeightCm(int cm) => '$cm 釐米';

  @override
  String get statsFinishedEmpty => '還沒有讀完的書。\n讀完一本，它就會立在這裡。';

  @override
  String get catShelf => '書架';

  @override
  String get catShelfSummary => '在讀區顯示哪些書、樣式，封面每排的高度，沒有封面時的樣式';

  @override
  String get setReadingScope => '在讀區顯示';

  @override
  String get setReadingScopeHint => '書架第一排右邊，讀完的書不顯示';

  @override
  String get setGridRow => '封面檢視每排高度';

  @override
  String get setGridRowHint => '等於列表檢視的兩排或一排，切換檢視時每排的細線不動';

  @override
  List<String> get gridRowNames => const ['列表兩排', '列表一排'];

  @override
  String get themeRice => '宣紙';

  @override
  String get themeAged => '舊紙';

  @override
  String get themeWatercolor => '水彩紙';

  @override
  String get themeLinen => '亞麻';

  @override
  String get themeMist => '霧藍';

  @override
  String get themeEbony => '烏木';

  @override
  String get autoRead => '自動閱讀';

  @override
  String get autoReadOpenPanel => '自動閱讀：調速度、暫停、退出';

  @override
  String get autoReadScroll => '上下滾動';

  @override
  String get autoReadPage => '左右翻頁';

  @override
  String autoReadLinesPerMin(int n) => '每分鐘 $n 行';

  @override
  String autoReadSecondsPerPage(int n) => '每頁 $n 秒';

  @override
  String get autoReadRunning => '自動閱讀中';

  @override
  String get autoReadPaused => '自動閱讀已暫停';

  @override
  String get autoReadPause => '暫停';

  @override
  String get autoReadResume => '繼續';

  @override
  String get autoReadExit => '退出自動閱讀';

  @override
  String get autoReadEnd => '已經讀到最後，自動閱讀停了';

  @override
  String get setReadingStyle => '在讀區樣式';

  @override
  List<String> get readingStyleNames => const ['書脊', '卡片堆疊'];

  @override
  String get setReadingStyleHint => '卡片堆疊：左右滑動切換最近在讀的書，卡片上有封面、作者、進度和筆記數';

  @override
  List<String> get coverStyleNames => const ['孔雀藍', '中國紅', '松石綠', '青蓮紫'];

  @override
  String get coverLibraryLabel => '大備讀書';

  @override
  String get coverChangeHint => '選一種內建封面，或者用相簿裡的圖片；隨時可以換回來';

  @override
  String get coverDefault => '預設';

  @override
  String get coverFromPhoto => '相簿圖片';

  @override
  String get coverRandom => '隨機';

  @override
  String get setCoverStyle => '書沒有封面時';

  @override
  String get setCoverStyleHint =>
      '隨機：每本書隨機一種（同一本書一直是同一種）。單獨給某本書換封面：書架上長按這本書 → 封面';

  @override
  String get coverSampleTitle => '山中歲月';

  @override
  String pdfPageN(int n) => '第 $n 頁';

  @override
  String get pdfNoToc => '這個 PDF 沒有目錄，點一頁跳過去';

  @override
  String get pdfFixWidth => '固定寬度';

  @override
  String get pdfFixWidthAgain => '按現在的寬度固定';

  @override
  String get pdfFixWidthReset => '恢復預設';

  @override
  String get pdfFixWidthDone => '已固定：以後縮小到這個寬度為止，仍然可以再放大';

  @override
  String get pdfFixWidthNeedZoom => '先放大到左右正好鋪滿正文，再點固定';

  @override
  String get pdfFixWidthResetDone => '已恢復：可以縮小到整頁';

  @override
  String get pdfExcerpt => '摘錄';

  @override
  String get pdfExcerptSaved => '已存為摘錄筆記';

  @override
  String get pdfTools => '編輯工具';

  @override
  String get pdfToolSelect => '框選摘錄';

  @override
  String get pdfToolLasso => '套索摘錄';

  @override
  String get pdfToolPen => '塗鴉筆';

  @override
  String get pdfSelectHint => '拖出一個框，框住要摘錄的內容';

  @override
  String get pdfLassoHint => '按住畫一圈，圈住要摘錄的內容';

  @override
  String get pdfToolsVertical => '豎向';

  @override
  String get pdfToolsHorizontal => '橫向';

  @override
  String get pdfAskNoText => '這一塊沒有文字層（掃描頁），只能按頁碼來問';

  @override
  String get pdfPageColor => '頁面顏色';

  @override
  String get pdfPageTinted => '跟隨背景';

  @override
  String get pdfPageOriginal => '原樣';

  @override
  String get pdfFlowPaged => '左右翻頁';

  @override
  String get pdfFlowScroll => '上下連續';

  @override
  String get pdfFlowHorizontal => '左右連續';

  @override
  String get pdfToolsExpanded => '展開';

  @override
  String get pdfToolsFolded => '摺疊';

  @override
  String get pdfAutoSpeed => '自動閱讀速度';

  @override
  String get pdfNotesPage => '本頁';

  @override
  String get pdfNotesPageEmpty => '這一頁還沒有筆記';

  @override
  String get pdfNotesExpand => '展開筆記欄';

  @override
  String get pdfNotesResize => '拖動調整筆記欄寬度，點一下摺疊或展開';

  @override
  String get pdfNotesSide => '筆記欄';

  @override
  String get pdfNotesPosition => '筆記欄位置';

  @override
  String get pdfNotesShow => '顯示';

  @override
  String get pdfNotesPageOrAll => '列出本頁還是全部筆記';

  @override
  String get pdfNotesViewOutline => '大綱';

  @override
  String get pdfNotesView => '筆記欄顯示方式';

  @override
  String get boardPen => '鋼筆';

  @override
  String get boardInkBlue => '藍色墨水';

  @override
  String get boardInkRed => '紅色墨水';

  @override
  String get boardThin => '細';

  @override
  String get boardUndo => '撤銷';

  @override
  String get boardClearConfirm => '清空白板上的全部筆跡？寫在這張筆記裡的文字會留著。';

  @override
  String get boardHint => '用筆或手指在這裡寫；兩根手指上下滑動';

  @override
  String get boardFingerScroll => '手指只滑動（用手寫筆時開啟）';

  @override
  String get outlineBefore => '目錄之前';

  @override
  String outlinePages(int from, int to) => '第 $from–$to 頁';

  @override
  String get outlineEmpty => '這本書還沒有筆記';

  @override
  String outlineCount(int n) => '$n 張';

  @override
  String get pdfNotesRight => '在右邊';

  @override
  String get pdfNotesLeft => '在左邊';

  @override
  String get noteImageMissing => '摘錄圖片還沒生成，開啟這本書後會自動補上';

  @override
  String get noteImagePreview => '檢視原文圖片';

  @override
  String get noteTranscript => '原文謄寫';

  @override
  String get noteNoTextLayer => '這一頁沒有文字層（掃描件），可以用 AI 謄寫';

  @override
  String get noteAiTranscribe => 'AI 謄寫';

  @override
  String get noteTranscriptMore => '展開';

  @override
  String get noteTranscriptHint => '把圖片裡的文字記在這裡，方便搜尋和匯出';

  @override
  String get noteTranscriptReplace => '替換已有的謄寫？';

  @override
  String get noteTranscriptReplaceOk => '替換';

  @override
  String get transcribeNoAi => '先在設定裡配置 AI（需要能看圖的模型）';

  @override
  String transcribeFailed(String error) => '謄寫失敗：$error';

  @override
  String get transcribeUploadTitle => '把這張圖片發給 AI？';

  @override
  String transcribeUploadBody(String provider) =>
      'AI 謄寫會把摘錄的圖片發給你配置的 $provider，由它識別文字。只在你點按鈕時傳送，同意一次以後不再詢問。';

  @override
  String get aiChatConsentTitle => '把內容發給 AI？';

  @override
  String aiChatConsentBook(String provider) =>
      '問這本書時，會把書名、作者、目錄和這本書的正文片段（最多約兩萬字），連同你的問題和最近幾輪對話，發給你配置的 $provider，由它回答。只在你提問時傳送；它怎樣儲存和使用這些內容，以它自己的隱私政策為準。同意一次以後，向它提問不再詢問。';

  @override
  String aiChatConsentShelf(String provider) =>
      '書房助手會把書架上的書名、作者、標籤、閱讀進度和時長、書單，以及你的筆記（可以在 設定 → AI 助手 裡關掉"問答時附帶筆記全文"），連同你的問題和最近幾輪對話，發給你配置的 $provider，由它回答。只在你提問時傳送；它怎樣儲存和使用這些內容，以它自己的隱私政策為準。同意一次以後，向它提問不再詢問。';

  @override
  String get aiChatConsentOk => '同意並且傳送';

  @override
  String get citeTitle => '文獻資訊';

  @override
  String get citeAdd => '新增文獻資訊';

  @override
  String get citeEdit => '文獻資訊';

  @override
  String get citeIntro =>
      '論文、報告這類書可以記下文獻資訊：匯出到 Obsidian 時寫進筆記的屬性，附上引用鍵，方便和 Zotero 等文獻庫對上。';

  @override
  String get citePaste => '貼上 BibTeX / RIS';

  @override
  String get citePasteTitle => '貼上 BibTeX 或 RIS';

  @override
  String get citePasteOk => '識別';

  @override
  String get citePasteBad => '沒認出來，請確認是 BibTeX 或 RIS 格式';

  @override
  String get citeFromPdf => '從 PDF 讀取';

  @override
  String get citePdfEmpty => 'PDF 裡沒有找到文獻資訊';

  @override
  String get citePdfFilled => '已從 PDF 填入空著的項';

  @override
  String get citeSaved => '已儲存';

  @override
  String get citeFieldTitle => '標題';

  @override
  String get citeFieldAuthorsHint => '一行一位，或用分號隔開';

  @override
  String get citeFieldPages => '頁碼';

  @override
  String get citeFieldJournal => '期刊 / 會議';

  @override
  String get citeFieldUrl => '網址';

  @override
  String get importFromDevice => '從本機匯入';

  @override
  String get importFromDeviceHint => '用系統檔案選擇器選書，可以多選；也可以選 zip 壓縮包';

  @override
  String get importWifi => 'Wi-Fi 傳書';

  @override
  String get importWifiHint => '電腦瀏覽器開啟一個地址，把書拖進去';

  @override
  String get importScanFolder => '掃描資料夾';

  @override
  String get importScanFolderHint => '選一個資料夾，列出裡面所有的書，勾選匯入';

  @override
  String get importSmartScan => '智慧掃描';

  @override
  String get importSmartScanHint => '掃描整個手機儲存，按格式分好類';

  @override
  String get wifiStarting => '正在開啟…';

  @override
  String get wifiNoNetwork => '手機沒有連上 Wi-Fi。連上 Wi-Fi（或開啟手機熱點讓電腦連上）後再試';

  @override
  String get wifiRetry => '重試';

  @override
  String get wifiStep1 => '電腦和手機連同一個 Wi-Fi';

  @override
  String get wifiStep2 => '在電腦瀏覽器裡開啟下面的地址';

  @override
  String get wifiStep3 => '把書拖進網頁，傳完自動匯入書架';

  @override
  String get wifiCopy => '複製地址';

  @override
  String get wifiCopied => '地址已複製';

  @override
  String get wifiVisited => '電腦已經開啟了傳書網頁';

  @override
  String get wifiOthers => '打不開時，也可以試試這些地址：';

  @override
  String get wifiHelpTitle => '電腦打不開這個地址？';

  @override
  List<String> get wifiHelp => const [
    '地址要完整輸入，包括開頭的 http:// 和最後的 :埠號；不要用搜尋框搜尋。',
    '電腦和手機要連在同一個路由器上。電腦連的是"訪客網路"、手機連的是另一個 Wi-Fi，或者電腦插網線接在另一臺路由器上，都打不開。',
    '有的路由器開了"AP 隔離""無線隔離"（公司、酒店、商場的 Wi-Fi 和很多路由器的訪客網路預設開著），同一網路裡的裝置互相訪問不了。'
        '用手機熱點能開啟、用同一個 Wi-Fi 打不開，就是這個原因：可以在路由器的管理頁面裡關掉，或者開啟手機熱點，讓電腦連上手機熱點，再回到這一頁（地址會變）。',
    '手機開著 VPN、加速器或代理時，先關掉再試。',
  ];

  @override
  String get wifiHelpXiaomi =>
      '小米、紅米手機：在 手機管家 → 流量管理 → 聯網控制 裡，確認大備讀書的 WLAN 是允許的。';

  @override
  String get wifiHelpIos =>
      'iPhone：第一次開 Wi-Fi 傳書時，系統會問能不能"查詢並連線到本地網路上的裝置"，要點允許；'
      '點了不允許的話，到 設定 → 隱私與安全性 → 本地網路 裡開啟大備讀書。';

  @override
  String get wifiKeepOpen => '傳書時請停在這一頁，螢幕會保持常亮。離開這一頁或 10 分鐘沒有傳書會自動關閉';

  @override
  String get wifiStopped => '已經 10 分鐘沒有傳書，Wi-Fi 傳書已關閉';

  @override
  String get wifiRestart => '重新開啟';

  @override
  String get wifiNone => '還沒有收到書';

  @override
  String get wifiFormats => '支援 TXT、EPUB、PDF、MOBI、AZW3，單個檔案最大 1 GB';

  @override
  String get scanTitle => '掃描結果';

  @override
  String get scanSmartTitle => '智慧掃描';

  @override
  String get scanScanning => '正在掃描…';

  @override
  String scanScanned(int n) => '找到 $n 個檔案';

  @override
  String get scanEmpty => '沒有找到可以匯入的書';

  @override
  String get scanFailed => '掃描失敗';

  @override
  String get scanOnShelf => '已在書架';

  @override
  String get scanHideOnShelf => '隱藏已在書架的';

  @override
  String get scanSelectAll => '全選';

  @override
  String scanImport(int n) => n == 0 ? '匯入' : '匯入 $n 本';

  @override
  String get scanSortName => '按名稱';

  @override
  String get scanSortTime => '按時間';

  @override
  String get scanSourceDownload => '下載';

  @override
  String scanLimited(int n) => '檔案太多，只列出了前 $n 個';

  @override
  String get scanSmallTxt => '小於 20 KB 的 TXT 預設不勾（多半是說明、日誌）';

  @override
  String get storageTitle => '允許讀取手機儲存';

  @override
  String get storageBody =>
      '掃描需要"所有檔案訪問許可權"，才能看到下載、微信、QQ 等資料夾裡的書。\n\n'
      '大備讀書只找書（TXT、EPUB、PDF、MOBI、AZW3），只看檔名和大小，不讀也不上傳別的檔案。'
      '這個許可權隨時可以在系統設定裡關掉。';

  @override
  String get storageGo => '去開啟';

  @override
  String get storageDenied => '沒有開啟許可權，可以改用系統的資料夾選擇器選一個資料夾';

  @override
  String get storagePickInstead => '用系統選擇器選資料夾';

  @override
  String get folderPickTitle => '選擇要掃描的資料夾';

  @override
  String get folderScanHere => '掃描這個資料夾';

  @override
  String get folderEmpty => '沒有子資料夾';

  @override
  String get folderRoot => '手機儲存';

  @override
  String get aiAskBook => '問這本書';

  @override
  String get aiShelfTitle => 'AI 書房助手';

  @override
  String get aiShelfEntryHint => '整理書架、分類標籤，分析筆記和閱讀記錄';

  @override
  String get aiNotSet => '還沒有設定 AI';

  @override
  String get aiNotSetHint =>
      '填上你自己申請的大模型 API Key 就能用。支援 DeepSeek、通義千問、Kimi、智譜、Claude 等';

  @override
  String get aiGoSettings => '去設定';

  @override
  String get aiInputHint => '問點什麼…';

  @override
  String get aiRemoveQuote => '不帶這段引用';

  @override
  String get aiSend => '傳送';

  @override
  String get aiRetry => '重試';

  @override
  String get aiClear => '清空記錄';

  @override
  String get aiClearConfirm => '清空這裡的聊天記錄？';

  @override
  String get aiCopied => '已複製';

  @override
  String get aiPreparing => '正在整理已讀內容…';

  @override
  String get aiSwitchChat => '切換對話';

  @override
  String get aiNewChat => '新對話';

  @override
  String get aiChatsShelf => '大備讀書';

  @override
  String get aiChatsBooks => '書';

  @override
  String get aiOpenBookToAsk => '開啟這本書接著問';

  @override
  String get aiBookEmpty => '問問情節、人物，或者讓它梳理一下大綱。只根據你讀過的部分回答，不劇透';

  @override
  String get aiShelfEmpty => '可以問問書架怎麼整理、標籤怎麼分、公版書庫裡有哪些書，或者讓它分析你的筆記和閱讀習慣';

  @override
  List<String> get aiBookQuick => const [
    '前情提要',
    '梳理目前的大綱',
    '主要人物和關係',
    '這一章講了什麼',
    '有哪些伏筆',
  ];

  @override
  List<String> get aiShelfQuick => const [
    '幫我整理書架分類和標籤',
    '分析我的閱讀偏好',
    '總結我最近的筆記',
    '書架裡下一本讀什麼',
    '看看我的閱讀習慣',
  ];

  @override
  List<String> get aiBookQuickPrompts => const [
    '用幾段話概括一下到目前為止的主要情節，幫我回憶前情。',
    '按章節梳理一下到目前為止的故事大綱。',
    '列出到目前為止出場的主要人物，說明他們的身份和彼此的關係。',
    '概括一下當前這一章的內容。',
    '到目前為止有哪些值得注意的伏筆或懸念？（不要劇透後面的答案）',
  ];

  @override
  List<String> get aiShelfQuickPrompts => const [
    '看看我的書架，幫我設計一套更清楚的分類和標籤，具體說明哪些書該打什麼標籤。',
    '根據我書架上的書、讀完的書和閱讀時長，分析一下我的閱讀偏好。',
    '總結一下我最近的筆記，歸納出幾個主題，有哪些值得回顧的想法。',
    '從我書架上還沒讀、或者讀了一半的書裡，推薦下一本該讀什麼，說明理由。',
    '根據閱讀記錄，看看我最近的閱讀習慣（時長、節奏、在讀的書），給點建議。',
  ];

  @override
  String get aiProvider => '服務商';

  @override
  String get aiBaseUrl => '介面地址';

  @override
  String get aiKeyHint => '貼上你的 API Key';

  @override
  String get aiKeySaved => '已儲存在本機';

  @override
  String get aiTest => '測試連線';

  @override
  String get aiTesting => '正在測試…';

  @override
  String aiTestOk(String reply) => '連線成功：$reply';

  @override
  String get aiSave => '儲存';

  @override
  String get aiSaved => '已儲存';

  @override
  String get aiIncludeNotes => '問答時附帶筆記全文';

  @override
  String get aiIncludeNotesHint => '關掉後，書房助手只知道每本書有幾條筆記，看不到內容';

  @override
  String get aiSpoilerGuard => '問這本書時防劇透';

  @override
  String get aiSpoilerGuardCost =>
      '注意：不防劇透時每次提問都會帶上大量正文（最多約兩萬字），書很長時也只發當前頁附近的一部分。問得多時很容易用掉很多 AI 額度，長篇小說建議保持防劇透。';

  @override
  String get aiSpoilerGuardHint =>
      '選中的資源型別只發讀到的地方之前的內容，AI 也不說後面的情節；沒選中的發全文（太長時只發一部分），適合論文。';

  @override
  String get aiShowFab => '顯示 AI 助手按鈕';

  @override
  String get aiShowFabHint => '浮在書庫、書架、筆記頁上，按住可以拖到別處；關掉後從"我的"頁進入';

  @override
  String get aiFormat => '介面格式';

  @override
  List<String> get aiFormatNames => const ['相容 OpenAI', 'Anthropic'];

  @override
  String get aiGuideTitle => '語言模型怎麼設定';

  @override
  String get aiGuideExample => '以 DeepSeek 為例';

  @override
  List<String> get aiGuideSteps => const [
    '用瀏覽器開啟 platform.deepseek.com，註冊並登入（手機號即可）。',
    '在"充值"裡充一點錢（幾塊錢能問很久），然後開啟"API keys"，點"建立 API key"，複製生成的 sk- 開頭的一串字。',
    '回到這裡，點"新增模型"，服務商選"DeepSeek"（介面地址和模型會自動填好），把 Key 貼上到"API Key"裡。',
    '點"測試連線"，看到"連線成功"後點"儲存"。之後在閱讀頁的選單裡、書庫 / 書架 / 筆記頁的 Ai 小按鈕（關掉按鈕時在"我的"頁）就能提問了。',
    '可以再新增別的服務商或模型，都會列在"語言模型"裡：點一下設為預設，聊天視窗頂上也能直接換。',
  ];

  @override
  String get aiGuideOthers =>
      '其他服務商（通義千問、豆包、Kimi、智譜、騰訊混元、矽基流動、OpenRouter、OpenAI、Gemini、Claude）流程類似：'
      '在它們的開放平臺註冊、申請 API Key，新增模型時選對應的服務商、貼上 Key 即可，介面地址會自動填好。'
      '不在列表裡的服務選"其他"，按頁面上的說明填它的介面地址。';

  @override
  String get aiPrivacyTitle => '開啟 AI 後會發生什麼';

  @override
  String aiPrivacy(String host) =>
      '· 只在你提問、點"測試連線"或"獲取模型列表"時聯網，把內容發給你設定的服務商（${host.isEmpty ? '你填寫的介面地址' : host}），不會在後臺上傳。\n'
      '· 閱讀中提問：傳送這本書的書名、作者、你已讀部分的目錄和正文片段（最多約兩萬字），不傳送還沒讀到的部分。\n'
      '· 書房助手：傳送書架上的書名、作者、標籤、閱讀狀態和進度、書單、閱讀時長，以及筆記（可在上面關掉全文）。\n'
      '· 你的問題和聊天記錄會發給服務商；服務商如何儲存和使用這些內容，以它的隱私政策為準。\n'
      '· API Key 和聊天記錄只儲存在這臺手機上，不進備份、不跟著賬號同步。\n'
      '· 費用由服務商按用量向你收取，與大備讀書無關。';

  @override
  String get aiNeedUrl => '先填介面地址和模型';

  @override
  String get aiSwitchModel => '換模型';

  @override
  String get aiMyModels => '語言模型';

  @override
  String get aiAddModel => '新增模型';

  @override
  String get aiEditModel => '編輯模型';

  @override
  String get aiNoModels => '還沒有新增模型。按下面的教程申請一個 API Key，幾分鐘就能設定好。';

  @override
  String get aiDefault => '預設';

  @override
  String get aiEdit => '編輯';

  @override
  String get aiDelete => '刪除';

  @override
  String aiDeleteConfirm(String name) => '刪除"$name"？它的 API Key 也會從手機上刪掉。';

  @override
  String get aiNoUsage => '還沒用過 · 點一下設為預設';

  @override
  String aiUsage(
    int requests,
    String total,
    String input,
    String output,
    bool estimated,
  ) =>
      '提問 $requests 次 · ${estimated ? '約 ' : ''}$total tokens（輸入 $input，輸出 $output）';

  @override
  String get aiModelIncomplete => '還沒填好，點右邊"編輯"補上';

  @override
  String aiUrlAuto(String url) => '介面地址：$url（已自動填好）';

  @override
  String get aiCustomUrlHint =>
      '介面地址在服務商的開發文件裡，一般叫 base_url 或"API 地址"，形如 https://api.xxx.com/v1'
      '（不要帶最後的 /chat/completions）。大多數服務商相容 OpenAI 格式；只支援 https。';

  @override
  String aiKeyWhere(String site) => '在 $site 註冊登入後建立 API Key。';

  @override
  String get aiModelManual => '點上面的常用模型，或手動輸入';

  @override
  String get aiModelHint => '不知道選哪個就用第一個。想用服務商的其他模型，點"獲取模型列表"從服務商那裡取最新的清單。';

  @override
  String get aiFetchModels => '獲取模型列表';

  @override
  String get aiFetchingModels => '正在獲取…';

  @override
  String aiFetchedModels(int n) => '服務商提供 $n 個模型，點這裡選';

  @override
  String get aiFetchedNone => '服務商沒有返回模型，請手動填寫模型名';

  @override
  String get aiFetchNeedKey => '先填好 API Key 再獲取';

  @override
  String get aiImageModels => '視覺模型';

  @override
  String get aiImageModelsHint => '筆記卡片的「AI 定製」用它把你的照片畫成插畫，文字和"大備讀書"由 App 排上去。';

  @override
  String get aiNoImageModels => '還沒有新增視覺模型。按下面的教程申請一個 API Key，幾分鐘就能設定好。';

  @override
  String get aiAddImageModel => '新增視覺模型';

  @override
  String get aiEditImageModel => '編輯視覺模型';

  @override
  String aiImageUsage(int n) => '已畫 $n 張';

  @override
  String get aiImageModelHint =>
      '模型名以服務商控制檯裡開通的為準，不知道選哪個就用第一個。畫圖按張收費，儲存後在筆記卡片裡點"生成"試一張。';

  @override
  String get aiImageGuideTitle => '視覺模型怎麼設定';

  @override
  List<String> get aiImageGuideArkSteps => const [
    '用瀏覽器開啟 console.volcengine.com/ark，註冊並登入火山引擎（手機號即可），按提示完成實名認證。',
    '在左邊的"開通管理"裡找到 Doubao-Seedream 圖片生成模型（比如 Seedream 5.0 Pro），點"開通服務"。新使用者一般有免費額度，用完後按張計費。注意：控制檯標著"即將下線""已下線"的模型不要選。',
    '在左邊的"API Key 管理"裡點"建立 API Key"，複製生成的 Key。',
    '回到這裡點"新增視覺模型"，選"火山方舟 · 豆包 Seedream"，貼上 Key。模型選你開通的那一個；列表裡沒有的，照控制檯上的"Model ID"（形如 doubao-seedream-5-0-pro-260628）填進去，儲存。',
  ];

  @override
  String get aiImageGuideBailian => '阿里百鍊（千問影象編輯）';

  @override
  List<String> get aiImageGuideBailianSteps => const [
    '用瀏覽器開啟 bailian.console.aliyun.com，用阿里雲賬號登入，按提示開通百鍊並完成實名認證。',
    '在"模型廣場"裡找到"千問影象編輯"（Qwen-Image-Edit），確認可以使用。新使用者一般有免費額度。',
    '點右上角的頭像，進"API Key"頁面建立一個 Key，複製下來。',
    '回到這裡點"新增視覺模型"，選"阿里百鍊 · 千問影象編輯"，貼上 Key，儲存。',
  ];

  @override
  String get aiImageGuideCost =>
      '價格以服務商頁面為準，費用由服務商直接向你收取，大備讀書不經手。兩家都設定了時，點一下設為預設。';

  @override
  String aiImagePrivacy(String host) =>
      '· 只在你點"生成"時聯網：把你選的照片和風格提示詞發給 ${host.isEmpty ? '你設定的服務商' : host}，'
      '畫好後下載回手機。筆記的文字、書名不會傳送。\n'
      '· 照片和畫好的圖儲存在這臺手機上，換一張時舊的會刪掉。\n'
      '· 服務商如何儲存和使用上傳的照片，以它的隱私政策為準。';

  @override
  String get cardAiPickPhoto => '選照片';

  @override
  String get cardAiStyle => '風格';

  @override
  List<String> get cardAiPresetNames => const ['油畫', '水彩', '水墨', '手繪動畫'];

  @override
  String get cardAiPrompt => '提示詞';

  @override
  String get cardAiEditPrompt => '改提示詞';

  @override
  String get cardAiPromptReset => '恢復預設';

  @override
  String get cardAiGenerating => '正在畫，約一分鐘…';

  @override
  String get cardAiNeedPhoto => '先選一張照片';

  @override
  String get cardAiNeedArt => '現在是示例效果：先選一張照片，點"生成"';

  @override
  String get cardAiNoModel => '還沒有視覺模型，先去設定一個';

  @override
  String get cardAiGoSettings => '去設定';

  @override
  String get cardAiUploadTitle => '把照片發給 AI 畫圖？';

  @override
  String cardAiUploadBody(String who) =>
      '照片和風格提示詞會發給 $who，畫好後下載回手機。按張收費，費用由服務商收取。筆記文字不會傳送。';

  @override
  String get cardAiUploadOk => '傳送並生成';

  @override
  String cardAiFailed(String reason) => '沒畫成：$reason';

  @override
  String get cardAiDone => '畫好了';

  @override
  String get aiModelSearch => '搜尋模型';

  @override
  String get sideLibrary => '公版書庫';

  @override
  String get sideShelf => '我的書架';

  @override
  String get sidePapers => '我的文獻';

  @override
  String get shelfNoPapers => '還沒有文獻。匯入 PDF 時選"文獻"，或在書的詳情裡把資源型別改成文獻';

  @override
  String get shelfNoBooks => '書架上只有文獻，在"我的文獻"裡';

  @override
  String get sideNotes => '我的筆記';

  @override
  String get sideStates => '書籍狀態';

  @override
  String get sideReading => '在讀';

  @override
  String get sideUnread => '未讀';

  @override
  String get sideDone => '已讀完';

  @override
  String get sideTags => '標籤';

  @override
  String get sideBookTags => '書籍標籤';

  @override
  String get sideNoteTags => '筆記標籤';

  @override
  String get sideNoTags => '還沒有用過的標籤';

  @override
  String get sideCollapse => '收起側欄';

  @override
  String get sideExpand => '展開側欄';

  @override
  String get sideTagHint => '長按標籤可以重新命名、刪除';

  @override
  String get tagRename => '重新命名';

  @override
  String get tagDelete => '刪除標籤';

  @override
  String get tagRenameTitle => '重新命名標籤';

  @override
  String get tagRenameHint => '改成已有的標籤名時，兩個標籤合成一個';

  @override
  String tagDeleteTitle(String tag) => '刪除標籤「$tag」？';

  @override
  String tagDeleteBooks(int n) => '會從 $n 本書上去掉這個標籤，書不會刪除。';

  @override
  String get tagDeleteNotes => '會從所有用到它的筆記上去掉這個類別，筆記不會刪除。';

  @override
  String tagUpdatedBooks(int n) => '已更新 $n 本書';

  @override
  String tagUpdatedNotes(int n) => '已更新 $n 條筆記';

  @override
  String get tagPresetLocked => '預設的四個筆記類別不能改名或刪除';

  @override
  String get catTablet => '平板佈局';

  @override
  String get catTabletSummary => '左側欄顯示哪些項、AI 對話方塊的位置';

  @override
  String get setSidebarOpen => '展開左側欄';

  @override
  String get setSidebarOpenHint => '收起時只留一窄條圖示。點側欄頂上的按鈕也能收起、展開';

  @override
  String get setSidebarItems => '側欄顯示的內容';

  @override
  String get setSidebarItemsHint => '勾選要顯示的專案，按住右邊的把手拖動調整先後';

  @override
  String get sideGroupPages => '頁面';

  @override
  String get setAiDock => 'AI 對話方塊';

  @override
  List<String> get aiDockNames => const ['兩欄中間', '右側'];

  @override
  String get setAiDockHint => '平板上 AI 對話方塊不從底部彈出，停在側欄和頁面之間，或者頁面的右邊';

  @override
  String get aiCloseDock => '關閉對話方塊';
}

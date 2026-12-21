// 界面文案：英文。没写的项显示简体中文。加新文案时同时在这里加英文。
// ignore_for_file: lines_longer_than_80_chars
import 'strings_zh_hans.dart';

class StringsEn extends StringsZhHans {
  const StringsEn();

  @override
  String get appName => 'Dabei Reader';

  @override
  String get bookshelfTitle => 'Library';

  @override
  String get bookshelfEmptyTitle => 'Your library is empty';

  @override
  String get bookshelfEmptyHint =>
      'Import TXT or EPUB files from your phone and start reading';

  @override
  String get importBooks => 'Import books';

  @override
  String get shelfSearch => 'Search';

  @override
  String get shelfSearchHint => 'Search by title or author';

  @override
  String get shelfSearchEmpty => 'No matching books';

  @override
  String get shelfGridView => 'Grid view';

  @override
  String get shelfListView => 'List view';

  @override
  String get shelfNotImported => 'Not on this phone';

  @override
  String get shelfUnread => 'Unread';

  @override
  String shelfProgress(int percent) => '$percent% read';

  @override
  String get shelfMissingTap =>
      'This book’s file is not on this phone (it came from another device or a backup). Import the same file and it will be matched automatically, with progress and notes restored.';

  @override
  String get bookDelete => 'Delete';

  @override
  String bookDeleteTitle(String title) => 'Remove “$title” from the library?';

  @override
  String bookDeleteFile(String size) =>
      'Also delete the imported file (frees $size)';

  @override
  String get bookDeleteHint =>
      'The original file on your phone is not affected.';

  @override
  String bookDeleted(String title) => 'Deleted “$title”';

  @override
  String get cancel => 'Cancel';

  @override
  String get bookshelfLoadFailed => 'Could not load the library';

  @override
  String get importing => 'Importing';

  @override
  String get importUnsupportedPlatform =>
      'Importing is not supported on this platform yet';

  @override
  String importDoneOne(String title) => 'Imported “$title”';

  @override
  String importAlreadyOnShelf(String title) =>
      '“$title” is already in the library';

  @override
  String importRestored(String title) =>
      '“$title” is back in the library, with its progress and notes';

  @override
  String importDoneMany(int added, int existing, int failed) =>
      'Import finished: $added added'
      '${existing > 0 ? ', $existing already in the library' : ''}'
      '${failed > 0 ? ', $failed failed' : ''}';

  @override
  String get importHintDeleteOriginal =>
      'The book has been copied into the app; you can delete the original file to save space';

  @override
  String get importErrorEmpty => 'The file is empty';

  @override
  String get importErrorFormat =>
      'This format is not supported yet (TXT, EPUB, MOBI, AZW3 and PDF are supported)';
  @override
  String get pdfErrorPassword =>
      'This PDF is password-protected and cannot be opened yet';
  @override
  String get pdfErrorBroken => 'The PDF file is damaged or unrecognized';
  @override
  String pdfPageOf(int n, int total) => 'Page $n of $total';

  @override
  String get importErrorEpub => 'The EPUB file is damaged or unrecognized';
  @override
  String get importErrorMobi =>
      'The MOBI / AZW3 file is damaged or unrecognized';
  @override
  String get importErrorDrm =>
      'This book is DRM-protected and cannot be opened. Only DRM-free files can be imported';
  @override
  String get importErrorKfx =>
      'KFX is not supported yet. Convert it to EPUB with Calibre on a computer, then import it';
  @override
  String get importErrorTooLarge =>
      'Files larger than 1 GB are not supported yet';
  @override
  String get importErrorNoSpace =>
      'Not enough storage on the phone. Free up some space and try again';
  @override
  String get startupStorageError =>
      'Cannot access the phone storage. Please restart the phone and try again';

  @override
  String get importErrorCopy =>
      'Could not copy the file. Please check your storage space';

  @override
  String get importErrorGeneric => 'Import failed';

  @override
  String get importErrorArchiveFormat =>
      'RAR, 7z and similar archives aren’t supported yet. Extract the books first, or pack them as a zip';

  @override
  String get importErrorArchiveBroken =>
      'The archive is damaged or unrecognized';

  @override
  String get importErrorArchiveEmpty =>
      'No importable books in the archive (TXT, EPUB, MOBI, AZW3 and PDF are supported)';

  @override
  String get importErrorArchivePassword =>
      'is password-protected; protected archives aren’t supported';

  @override
  String importArchiveItem(String archive, String book) => '$archive › $book';

  @override
  String get readerStyleUnified => 'Unified layout';

  @override
  String get readerStyleBook => 'Use the book’s own style';

  @override
  String readerBattery(int level, bool charging) =>
      charging ? 'Charging $level%' : 'Battery $level%';

  @override
  String get readerSettings => 'Settings';

  @override
  String get setFontSize => 'Font size';

  @override
  String get setLineHeight => 'Line spacing';

  @override
  String get setParagraphSpacing => 'Paragraph spacing';

  @override
  String get setMargin => 'Margins';

  @override
  String get setIndent => 'First-line indent';

  @override
  String get setJustify => 'Justify text';

  @override
  String get setTheme => 'Theme';

  @override
  String get themeWhite => 'White';

  @override
  String get themeYellow => 'Sepia';

  @override
  String get themeGreen => 'Green';

  @override
  String get themeNight => 'Night';

  @override
  String get themeBlack => 'Black';

  @override
  String get setFollowSystem => 'Follow system dark mode';

  @override
  String get setDarkTheme => 'Night reading theme';

  @override
  String get setColorMode => 'Color mode';

  @override
  List<String> get colorModeNames => const ['Day', 'Night', 'System'];

  @override
  String get setTurnMode => 'Page turning';

  @override
  String get turnSlide => 'Slide';

  @override
  String get turnCover => 'Cover';
  @override
  String get turnCurl => 'Curl';

  @override
  String get turnScroll => 'Vertical scroll';

  @override
  String get setVolumeKeys => 'Turn pages with volume keys';

  @override
  String get setVolumeKeysHint =>
      'Volume down for next page, volume up for previous page';

  @override
  String get setKeepScreenOn => 'Keep screen on while reading';

  @override
  String get setImmersive => 'Immersive full screen';

  @override
  String get setImmersiveHint =>
      'Hide the status and navigation bars while reading (also when the menu is open)';

  @override
  String get setClockBattery => 'Show time and battery at the bottom';

  @override
  String get setEpubStyle => 'EPUB layout';

  @override
  String get setFontWeight => 'Font weight';

  @override
  List<String> get fontWeightNames => const ['Light', 'Standard', 'Bold'];

  @override
  String get setUiWeight => 'Interface font weight';

  @override
  String get setLetterSpacing => 'Letter spacing';

  @override
  List<String> get letterSpacingNames => const [
    'Tight',
    'Normal',
    'Airy',
    'Loose',
  ];

  @override
  String get noteEntry => 'Quick note';

  @override
  String get selectHint =>
      'Tap to select a sentence, tap again to deselect; drag up or down to select paragraphs';

  @override
  String get selectHintVertical =>
      'Tap to select a sentence, tap again to deselect; drag sideways to select paragraphs';

  @override
  String selectCount(int n) =>
      '$n characters selected · tap a selected sentence to deselect';

  @override
  String get markLine => 'Underline';

  @override
  String get markWave => 'Wavy line';

  @override
  String get markHighlight => 'Highlight';

  @override
  String get selectExcerpt => 'Excerpt';

  @override
  String get selectAd => 'Ad';

  @override
  String get selectTranslate => 'Translate';

  @override
  String get translateNone =>
      'No translation app found on this phone. The text has been copied so you can paste it into one';

  @override
  String get translateChooser => 'Translate with';

  @override
  String get selectPrevPage => 'Previous page';

  @override
  String get selectNextPage => 'Next page';

  @override
  String get marksCleared => 'Marks cleared';

  @override
  String get excerptSaved => 'Saved to notes (Excerpt)';

  @override
  String markAdDone(int n) => n == 1
      ? 'Marked as ad; the same text is hidden throughout this book'
      : 'Marked $n passages as ads; the same text is hidden throughout this book';

  @override
  String copiedTrimmed(int n) =>
      'Copied the first $n characters (up to $n at a time)';

  @override
  String get setSelectMode => 'How to select text';

  @override
  String get selectModeTap => 'Tap the pen icon';

  @override
  String get selectModeLongPress => 'Long press, tap';

  @override
  String get selectModeDrag => 'Long press, drag';

  @override
  String get setSelectModeTapHint =>
      'Tap the small pen at the bottom right, then tap or drag to select text';

  @override
  String get setSelectModeLongPressHint =>
      'Long press text to select a sentence, then tap or drag to adjust';

  @override
  String get setSelectModeDragHint =>
      'Long press and drag to select; a menu pops up when you let go. Drag the dots at either end to adjust';

  @override
  String get popMark => 'Underline';

  @override
  String get popThought => 'Note';

  @override
  String get popMore => 'More';

  @override
  String get popBack => 'Back';

  @override
  String get popSay => 'Voice';
  @override
  String get popAsk => 'Ask AI';
  @override
  String get popDeleteMark => 'Delete mark';
  @override
  List<String> get markColorNames => const [
    'Red',
    'Blue',
    'Green',
    'Yellow',
    'Mint',
    'Pink',
  ];
  @override
  String get excerptShare => 'Share card';

  @override
  String get popHandleStart => 'Selection start';

  @override
  String get popHandleEnd => 'Selection end';

  @override
  String get noteStop => 'Stop';

  @override
  String get notePreparing => 'Getting ready to record…';

  @override
  String get noteSaving => 'Saving…';

  @override
  String get noteRecordingAuto =>
      'Recording. Tap Stop to save (up to 5 minutes)';

  @override
  String get noteRecordTooShort =>
      'The recording was too short and was not saved';

  @override
  String get noteVoiceSaved => 'Voice note saved';

  @override
  String get noteRecordLimitSaved => 'Reached 5 minutes, saved automatically';

  @override
  String get noteAudioMissingShort => 'Recording not on this phone';

  @override
  String get cardMyNote => 'My note';

  @override
  String get cardBrand => 'Dabei Reader';

  @override
  String shareCardExcerptAt(String date) => 'Excerpted on $date';

  @override
  String shareCardMarkedAt(String date) => 'Underlined on $date';

  @override
  String shareCardWrittenAt(String date) => 'Written on $date';

  @override
  String get shareCardReader => 'Reader';

  @override
  String get shareCardBrand => 'Dabei Reader';

  @override
  String get readerNotes => 'Notes';

  @override
  String get noteVoice => 'Voice note';

  @override
  String get noteText => 'Text note';

  @override
  String get setNoteBall => 'Show the quick note icon';

  @override
  String get setNoteBallHint =>
      'At the bottom right of the page, turning with it; tap it to select text for a note';

  @override
  String get noteTextHint => 'Write down your thoughts';

  @override
  String get noteTextExtraHint => 'Add some text (optional)';

  @override
  String get noteSave => 'Save';

  @override
  String get noteCancel => 'Cancel';

  @override
  String get noteDelete => 'Delete';

  @override
  String get noteDeleteConfirm => 'Delete this note?';

  @override
  String get noteDeleted => 'Note deleted';

  @override
  String get noteSaved => 'Note saved';

  @override
  String get noteLinks => 'Linked notes';

  @override
  String get linkPickTitle => 'Choose notes to link';

  @override
  String get linkPickHint =>
      'Once linked, each note shows the other in its details';

  @override
  String linkPickDone(int n) => n == 0 ? 'Done' : 'Done ($n)';

  @override
  String get linkPickSearch => 'Search quotes, thoughts, titles';

  @override
  String get linkPickEmpty => 'No other notes yet';

  @override
  String get linkPickThisBook => 'This book';

  @override
  String get linkPickOtherBooks => 'Other books';

  @override
  String get linkRemove => 'Remove this link';

  @override
  String get linkNone => 'No linked notes yet';

  @override
  String linkOutgoing(int n) => 'Links to ($n)';

  @override
  String linkIncoming(int n) => 'Linked from ($n)';
  @override
  String noteCardLinks(int n) => n == 1 ? '1 linked note' : '$n linked notes';

  @override
  String get linkAdd => 'Link notes';

  @override
  String get linkUnlinkTitle => 'Remove the link?';

  @override
  String get linkUnlink => 'Unlink';

  @override
  String linkDeleteWarn(int n) => n == 1
      ? 'It is linked to the note below; the link will be removed too:'
      : 'It is linked to the $n notes below; these links will be removed too:';

  @override
  String linkDeleteMore(int n) => 'and $n more';

  @override
  String get noteAddTags => 'Tags';

  @override
  String get noteAddColor => 'Color';

  @override
  String get noteAddLinks => 'Link notes';

  @override
  String get filterLinkedOnly => 'Linked only';

  @override
  String get notesNoLinked =>
      'No linked notes yet. Open a note and use “Linked notes” to link it to others.';

  @override
  String get noteSaveFailed => 'Could not save. Please try again';
  @override
  String get markSaveFailed => 'The mark was not saved. Please try again';
  @override
  String get noteSaveRetry => 'Try again';
  @override
  String get noteDiscardTitle => 'Discard this note?';

  @override
  String get noteDiscard => 'Discard';

  @override
  String get noteKeepEditing => 'Keep editing';

  @override
  String get noteRecordStart => 'Tap to start recording';

  @override
  String get noteRecording => 'Recording, tap again to stop';

  @override
  String get noteRecordAgain => 'Record again';

  @override
  String get noteRecordLimit => 'Up to 5 minutes';

  @override
  String get noteRecordReachedLimit =>
      'Reached 5 minutes, stopped automatically';

  @override
  String get noteRecordFailed => 'Recording failed, please try again';

  @override
  String get noteAudioMissing =>
      'Recording not found (it is kept only on the phone that recorded it)';

  @override
  String get noteMicTitle => 'Microphone permission needed';

  @override
  String get noteMicExplain =>
      'Voice notes use the microphone. Recordings stay on this phone and are never uploaded.';

  @override
  String get noteMicContinue => 'Continue';

  @override
  String get noteMicDenied =>
      'No microphone permission, so recording is not possible. You can turn it on in Settings → Apps → Dabei Reader → Permissions.';

  @override
  String get noteToVoice => 'Convert to speech';

  @override
  String get noteToVoiceAgain => 'Convert again';

  @override
  String get noteToVoiceBusy => 'Converting…';

  @override
  String get noteToVoiceDone => 'Converted to speech (system text-to-speech)';

  @override
  String get noteToVoiceFailed =>
      'Conversion failed. Please check that text-to-speech works in system settings';

  @override
  String get noteSynthesized => 'Synthesized speech';

  @override
  String get noteJump => 'Go to text';

  @override
  String get notesOfBook => 'Notes in this book';

  @override
  String get notesAll => 'All notes';

  @override
  String get notesSearch => 'Search notes or quotes';

  @override
  String get notesEmptyBook =>
      'No notes in this book yet.\nTap “Quick note” at the bottom of the page and select text to take a note.';

  @override
  String get notesEmptyAll =>
      'No notes yet.\nWhile reading, tap “Quick note” at the bottom of the page and select text to take a note.';

  @override
  String get notesNoMatch => 'No matching notes';

  @override
  String get notesBookMissing => 'This book was deleted';

  @override
  String noteVoiceLength(String t) => 'Voice $t';

  @override
  String get listen => 'Listen';

  @override
  String get listenFromHere => 'Read aloud from here';

  @override
  String get longPressMarkAd => 'Mark as ad';

  @override
  String get copy => 'Copy';

  @override
  String get copied => 'Copied';

  @override
  String get listenPrev => 'Previous sentence';

  @override
  String get listenNext => 'Next sentence';

  @override
  String get listenPlay => 'Resume';

  @override
  String get listenPause => 'Pause';

  @override
  String get listenExit => 'Stop listening';

  @override
  String get listenBack => 'Back to where it’s reading';

  @override
  String get listenRate => 'Speed';

  @override
  String get listenVoice => 'Voice';

  @override
  String get listenVoiceDefault => 'System default';

  @override
  String listenVoiceN(int n) => 'Voice $n';

  @override
  String get listenVoiceOnline => ' (online)';

  @override
  String get listenOpenPanel => 'Listening panel';

  @override
  String get listenEngine => 'Engine';

  @override
  String get listenSleep => 'Timer';

  @override
  String get sleepOff => 'No timer';

  @override
  String get sleepChapter => 'This chapter';

  @override
  String sleepMinutes(int m) => '$m min';

  @override
  String sleepLeft(String t) => 'Stops in $t';

  @override
  String get sleepAtChapterEnd => 'Stops at the end of this chapter';

  @override
  String get listenPaused => 'Paused';

  @override
  String get listenPlaying => 'Reading aloud';

  @override
  String get listenFinished => 'Reached the end of the book';

  @override
  String get listenFailed =>
      'The speech engine hit an error and paused. You can switch to another engine in the system text-to-speech settings and try again.';

  @override
  String get noChineseTitle => 'No Chinese voice available';

  @override
  String get noChineseBody =>
      'The phone’s speech engine has no Chinese voice. Turn on or download a Chinese voice using the steps below, then tap “Listen” again:';

  @override
  String get noChineseSteps =>
      'Xiaomi / Redmi: Settings → Additional settings → Accessibility → Text-to-speech output; choose the system speech engine and download the Chinese voice pack\n'
      'Huawei / Honor: Settings → Accessibility features → Accessibility → Text-to-speech output; choose the built-in engine\n'
      'OPPO / OnePlus / realme: Settings → Additional settings → Accessibility → Text-to-speech; choose the built-in engine\n'
      'vivo / iQOO: Settings → Shortcuts & accessibility → Accessibility → Text-to-speech output; choose the built-in engine\n'
      'Other phones: search system settings for “text-to-speech”, choose an engine that supports Chinese and download the Chinese voice';

  @override
  String get noChineseHint =>
      'Locations vary between system versions. If you can’t find it, search settings for “text-to-speech”.';

  @override
  String get openTtsSettings => 'Open speech settings';

  @override
  String get backgroundTitle => 'Keep listening with the screen off';

  @override
  String get backgroundBody =>
      'To keep reading aloud after the screen locks or you switch apps, allow Dabei Reader to run in the background:\n\n'
      'Xiaomi / Redmi: in app settings turn on “Autostart” and set “Battery saver” to “No restrictions”\n'
      'Huawei / Honor: in app launch, switch to “Manage manually” and allow background activity\n'
      'OPPO / vivo and others: in battery settings allow background running\n\n'
      'You only need to do this once.';

  @override
  String get backgroundGo => 'Open settings';

  @override
  String get backgroundLater => 'Got it';

  @override
  String get hiddenTitle => 'An ad was hidden here';

  @override
  String get setPurify => 'Ad cleanup';

  @override
  String get setPurifyHint =>
      'Find and hide ad text automatically; the original file is never changed';

  @override
  String get setPurifyMarker => 'Hidden spots';

  @override
  String get purifyMarkerShow => 'Show an “Ad” marker';

  @override
  String get purifyMarkerHide => 'Hide completely';

  @override
  String get purifyRulesAdvanced => 'Cleanup rules (advanced)';

  @override
  String get hiddenHint =>
      'Below is the hidden text. If it isn’t an ad, you can show it again; the same text in this book won’t be hidden any more.';

  @override
  String get hiddenRestore => 'Not an ad, show it';

  @override
  String get hiddenRestored => 'Shown again';
  @override
  String get footnoteTitle => 'Note';
  @override
  String get footnoteMissing => 'This note has no text in the book';
  @override
  String get chapterEndDone => 'End of chapter';
  @override
  String get chapterEndSeal => '大备';
  @override
  String chapterEndStats(String percent, String time, int notes) =>
      '$percent of the book read · $time · ${notes == 1 ? '1 note' : '$notes notes'}';

  @override
  String get close => 'Close';

  @override
  String get purifyAllowed => 'Shown again (not treated as ads)';

  @override
  String get builtinAdFeature => 'Ad pattern detection';

  @override
  String get builtinAdFeatureHint =>
      'Catches ads not covered by the rules above, such as shop greetings, “add us on WeChat to claim…” or hotline numbers';

  @override
  String get purifyUndo => 'Undo';

  @override
  String get purifyOn => 'Ad cleanup on';

  @override
  String get purifyOff => 'Ad cleanup off, showing the original text';

  @override
  String get purifyToggle => 'Ad cleanup';

  @override
  String get purifyRules => 'Cleanup rules';

  @override
  String get purifyEnabled => 'Hide ad text';

  @override
  String get purifyEnabledHint =>
      'When off, the original text is shown; the file itself is never modified';

  @override
  String get purifyBuiltin => 'Built-in rules';

  @override
  String get purifyAuto => 'Detected (this book)';

  @override
  String get purifyAutoHint =>
      'Lines repeated across many chapters (found while building the contents; TXT only)';

  @override
  String get purifyAutoEmpty => 'No repeated lines found';

  @override
  String get purifyUser => 'Added by me';

  @override
  String get purifyUserEmpty =>
      'Nothing yet. While reading, select text (or long press a passage) and tap “Mark as ad” to add it here.';

  @override
  String get purifyScopeLabelAll => 'All books';

  @override
  String get purifyScopeLabelBook => 'This book';

  @override
  String purifyScopeLabelOf(String? title) =>
      title == null ? 'A book (deleted)' : 'Only for “$title”';

  @override
  String get purifyDelete => 'Delete';

  @override
  String get builtinUrlLine => 'Website ad lines';

  @override
  String get builtinUrlLineHint =>
      'Short ad lines with a web address, such as “remember our site: ××.net”';

  @override
  String get builtinPromoLine => 'Promotion lines';

  @override
  String get builtinPromoLineHint =>
      'Such as “join the readers’ QQ group”, “follow our account”, “compiled by ××”, “vote for this book”';

  @override
  String get builtinInline => 'Web ads inside paragraphs';

  @override
  String get builtinInlineHint =>
      'Bits like “(read the latest chapter at www.××.com)” inside long paragraphs; only that part is removed';

  @override
  String get readerChapterBroken =>
      'This chapter can’t be shown (file missing or damaged)';

  @override
  String get readerBack => 'Back';

  @override
  String get layoutThisBookOnly => 'This book only';

  @override
  String get layoutAllBooksShort => 'All books';

  @override
  String get layoutAllBooks =>
      'Layout here applies to all books; books with their own layout keep it.';

  @override
  String get readerEncodingShort => 'Encoding';

  @override
  String get readerBlockBroken =>
      '(This passage couldn’t be shown and was skipped)';

  @override
  String readerSectionBroken(String e) =>
      'This part couldn’t be read or laid out and was skipped; you can keep turning pages.\n\n($e)';

  @override
  String get readerFixedLayout =>
      'This book uses a fixed layout (comics, picture books…), which isn’t supported yet; it may not display fully';

  @override
  String get readerToc => 'Contents';

  @override
  String readerTocBuilding(int percent, int found) =>
      'Building contents… $percent% ($found chapters found)';

  @override
  String get pdfThumbs => 'Pages';

  @override
  String get tocShowTo => 'Show';
  @override
  String get tocAllLevels => 'All';
  @override
  String tocLevel(int n) => 'Level $n';
  @override
  String get tocExpand => 'Expand';
  @override
  String get tocCollapse => 'Collapse';
  @override
  String get tocReadingAt => 'Reading';
  @override
  String tocPageOf(int n) => 'p. $n';
  @override
  String get tocAddBookmark => 'Add bookmark';
  @override
  String get tocRemoveBookmark => 'Remove bookmark';
  @override
  String get tocDeleteBookmark => 'Delete bookmark';
  @override
  String get tocEdit => 'Edit contents';
  @override
  String get tocEditHint =>
      'Tap a title to rename; arrows change the level; the eye hides or shows an entry';
  @override
  String get tocEditRestore => 'Restore';
  @override
  String get tocEditSave => 'Save';
  @override
  String get tocEditRename => 'Rename';
  @override
  String get tocEditLevelUp => 'Up a level';
  @override
  String get tocEditLevelDown => 'Down a level';
  @override
  String get tocEditHide => 'Hide';
  @override
  String get tocEditShow => 'Show';
  @override
  String get tocEditSaved => 'Contents saved';
  @override
  String get tocToTop => 'Top';
  @override
  String get tocToCurrent => 'Current';
  @override
  String get tocToBottom => 'Bottom';
  @override
  String get bookmarkAdded => 'Bookmark added';
  @override
  String get bookmarkRemoved => 'Bookmark removed';
  @override
  String get readerTocFailed =>
      'Couldn’t build the contents; you can use the progress bar for now';

  @override
  String get readerPrevChapter => 'Previous chapter';

  @override
  String get readerNextChapter => 'Next chapter';

  @override
  String get readerEncoding => 'Text encoding';

  @override
  String get readerEncodingHint => 'Switch encoding if the text looks garbled';

  @override
  String readerEncodingChanged(String label) => 'Switched to $label';

  @override
  String get readerSwitchingEncoding => 'Switching encoding…';

  @override
  String get readerFirstPage => 'This is the first page';

  @override
  String get readerLastPage => 'This is the last page';

  @override
  String get readerIndexBuilding =>
      'Contents are still being built, please wait';

  @override
  String get readerFileMissing => 'Book file not found, please import it again';

  @override
  String readerOpenFailed(String e) => 'Could not open: $e';

  @override
  String get readerBookMissing => 'Book not found';

  @override
  String get txtPreamble => 'Opening';

  @override
  String txtSection(int n) => 'Section $n';

  @override
  String get cloudTitle => 'Sync';
  @override
  String get cloudOff => 'Off';
  @override
  String get cloudOn => 'On';
  @override
  String get cloudErrorShort => 'Sync error';
  @override
  String get cloudIntro =>
      'Sync your shelf, reading progress and notes between phones through your own cloud storage. Data goes straight to your storage, never through a Dabei server.';
  @override
  String get cloudKindWebdav => 'WebDAV';
  @override
  String get cloudKindS3 => 'S3-compatible';
  @override
  String get cloudWebdavHint => 'Nutstore, Nextcloud, Synology / QNAP NAS';
  @override
  String get cloudS3Hint =>
      'AWS S3, Cloudflare R2, Alibaba OSS, Tencent COS, MinIO';
  @override
  String get cloudUrl => 'Server address';
  @override
  String get cloudUrlHint => 'e.g. https://dav.jianguoyun.com/dav/';
  @override
  String get cloudUser => 'Username';
  @override
  String get cloudPassword => 'Password';
  @override
  String get cloudPasswordHint =>
      'Nutstore needs an app password, not your login password';
  @override
  String get cloudEndpoint => 'Endpoint';
  @override
  String get cloudEndpointHint => 'e.g. https://s3.us-east-1.amazonaws.com';
  @override
  String get cloudRegion => 'Region';
  @override
  String get cloudRegionHint =>
      'e.g. us-east-1; auto for R2; empty means us-east-1';
  @override
  String get cloudBucket => 'Bucket';
  @override
  String get cloudAccessKey => 'Access Key ID';
  @override
  String get cloudSecretKey => 'Secret Access Key';
  @override
  String get cloudPathStyle => 'Path-style addressing';
  @override
  String get cloudPathStyleHint =>
      'Usually on for MinIO and self-hosted storage on an IP address; off for AWS, Alibaba and Tencent';
  @override
  String get cloudTrustCert => 'Trust this server’s self-signed certificate';
  @override
  String get cloudTrustCertHint =>
      'Only for a NAS at home; never for public services';
  @override
  String get cloudPlainHttp =>
      'This is an http address: password and data are not encrypted. Use it only on your home network';
  @override
  String get cloudConnect => 'Connect and sync';
  @override
  String get cloudConnecting => 'Connecting…';
  @override
  String get cloudSave => 'Save';
  @override
  String get cloudConnected => 'Connected, syncing';
  @override
  String get cloudHelpWebdavTitle => 'Setting up Nutstore or a NAS';
  @override
  List<String> get cloudHelpWebdav => const [
    'Nutstore: sign in on the web, open Account info → Security → Third-party apps → Add app, and create an app password',
    'Address: https://dav.jianguoyun.com/dav/; username: your Nutstore account; password: the app password',
    'NAS: turn on the WebDAV service (Synology: the “WebDAV Server” package) and use the NAS’s https address and port',
  ];
  @override
  String get cloudHelpS3Title => 'Setting up object storage';
  @override
  List<String> get cloudHelpS3 => const [
    'Create a private bucket in your provider’s console',
    'Create a key that can only access this bucket (a sub-account or API token), not your root key',
    'Look up the endpoint and region in the provider’s docs; for Cloudflare R2 the endpoint is https://<account id>.r2.cloudflarestorage.com and the region is auto',
  ];
  @override
  String get cloudFolderNote =>
      'Sync data lives in the “大备读书” folder of your storage. Please don’t edit the files in it.';
  @override
  String get cloudSyncNow => 'Sync now';
  @override
  String get cloudSyncing => 'Syncing…';
  @override
  String get cloudNeverSynced => 'Not synced yet';
  @override
  String cloudLastSync(String when) => 'Last sync: $when';
  @override
  String cloudFileUp(int done, int total, String title) =>
      'Uploading book files ${done + 1}/$total: $title';
  @override
  String cloudFileDown(int done, int total, String title) =>
      'Downloading book files ${done + 1}/$total: $title';
  @override
  String get cloudSyncFiles => 'Sync book files';
  @override
  String get cloudSyncFilesHint =>
      'Wi-Fi only. Many books take a lot of space; when off, only titles, progress and notes sync and other phones show “Not on this phone”';
  @override
  String get cloudWaitingWifi =>
      'Book files are waiting; they’ll transfer on Wi-Fi';
  @override
  String get cloudWhat =>
      'What syncs: the shelf (titles, authors, groups, tags), reading progress, notes and highlights, booklists, cleanup rules and finished paper books. Voice recordings stay on the phone that recorded them.';
  @override
  String get cloudDevices => 'Devices in your storage';
  @override
  String get cloudThisDevice => 'This phone';
  @override
  String cloudOtherDevice(String platform) =>
      platform.isEmpty ? 'Another device' : 'Another $platform device';
  @override
  String get cloudDevicesNone => 'No device has synced yet';
  @override
  String get cloudEdit => 'Change settings';
  @override
  String get cloudStop => 'Stop syncing';
  @override
  String get cloudStopTitle => 'Stop syncing?';
  @override
  String get cloudStopBody =>
      'This phone stops syncing. Books, progress and notes on it stay, and so does the data in your storage, so you can pick up again later.';
  @override
  String get cloudStopped => 'Sync stopped';
  @override
  String cloudClockOff(int minutes) =>
      'This phone’s clock is about $minutes min off from the server. Sync uses edit times to decide which change wins; please turn on automatic time in system settings';
  @override
  String get cloudErrNetwork =>
      'Can’t connect: check the network and server address';
  @override
  String get cloudErrAuth =>
      'Wrong username or password (key); Nutstore needs an app password';
  @override
  String get cloudErrForbidden =>
      'Permission denied: check this account (key) can read and write';
  @override
  String get cloudErrNotFound => 'Not found: check the address or bucket name';
  @override
  String get cloudErrQuota => 'Storage is full';
  @override
  String get cloudErrBusy =>
      'Too many requests; the service is throttling. Try again later';
  @override
  String get cloudErrCertificate =>
      'Untrusted certificate: for a NAS with a self-signed one, turn on “Trust this server’s self-signed certificate”';
  @override
  String get cloudErrClock =>
      'The phone’s clock is off; turn on automatic time in system settings';
  @override
  String get cloudErrRegion => 'Wrong region';
  @override
  String get cloudErrServer => 'Server error, try again later';
  @override
  String get cloudErrTooNew =>
      'The sync data comes from a newer version of Dabei. Please update the app first';
  @override
  String get cloudErrBadConfig =>
      'Please fill in everything; the address must start with https:// or http://';
  @override
  String cloudErrWithDetail(String message, String detail) =>
      '$message ($detail)';

  @override
  String get justNow => 'Just now';

  @override
  String minutesAgo(int m) => m == 1 ? '1 minute ago' : '$m minutes ago';

  @override
  String todayAt(String hm) => 'Today $hm';

  @override
  String dateAt(int month, int day, String hm) =>
      '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][month - 1]} $day $hm';

  @override
  String remoteProgress(String where) =>
      'Another device has read to$where. Jump there?';

  @override
  String remoteProgressWhere(String? chapter, int percent) =>
      chapter == null ? ' $percent%' : ' “$chapter” ($percent%)';

  @override
  String get remoteProgressJump => 'Jump';

  @override
  String get noteAudioElsewhere =>
      'The recording is on the phone that recorded it';

  @override
  String get tabShelf => 'Library';

  @override
  String get tabNotes => 'Notes';

  @override
  String get tabMe => 'Me';
  @override
  String get tabLibrary => 'Classics';
  @override
  String get libraryTitle => 'Classics';
  @override
  String get librarySubtitle => 'Public domain';
  @override
  String get libraryFeatured => 'Featured';
  @override
  String get libraryAll => 'All books';
  @override
  String get libraryMore => 'More books are being typeset';
  @override
  String get librarySearch => 'Search title, author, category';
  @override
  String libraryResults(int n) => n == 1 ? '1 book' : '$n books';
  @override
  String get libraryNoMatch => 'No matching books';
  @override
  String get libraryFilterLang => 'Language';
  @override
  List<String> get libraryLangNames => const ['Chinese', 'English'];
  @override
  String get libraryFilterStatus => 'Status';
  @override
  String get libraryStatusAvailable => 'Ready to read';
  @override
  String get libraryFilterTag => 'Category';
  @override
  String get libraryFilterReset => 'Clear';
  @override
  String get libraryEdition => 'This edition';
  @override
  String get libraryAdd => 'Add to shelf';
  @override
  String get libraryRead => 'Read';
  @override
  String get libraryOnShelf => 'On shelf';
  @override
  String get librarySoon => 'Coming soon';
  @override
  String libraryAdded(String title) => '“$title” added to your shelf';
  @override
  String get libraryAddFailed => 'Couldn’t add it. Please try again.';
  @override
  String get libraryDownload => 'Download';
  @override
  String libraryDownloadSize(String size) => 'Download ($size)';
  @override
  String libraryDownloading(int percent) => 'Downloading $percent%';
  @override
  String get libraryDownloadFailed =>
      'Download failed. Check your connection and try again.';
  @override
  String get libraryChecksumFailed =>
      'The downloaded file doesn’t match the library. Please try again.';
  @override
  String get libraryRefreshFailed =>
      'Couldn’t refresh the list. Check your connection.';

  @override
  String get setFont => 'Font';

  @override
  String get setBackground => 'Background';

  @override
  String get setSpacing => 'Spacing';

  @override
  List<String> get spacingNames => const ['Compact', 'Standard', 'Relaxed'];

  @override
  String get setTurnShort => 'Turning';

  @override
  String get turnScrollShort => 'Scroll';

  @override
  String get glanceToday => 'Today';

  @override
  String get glanceMinutes => 'min';

  @override
  String glanceGoal(int m) => 'Goal $m min';

  @override
  String get glanceGoalDone => 'Goal reached today';

  @override
  String get glanceGoalTitle => 'Daily reading goal';

  @override
  String get glanceStreak => 'Streak';

  @override
  String get glanceDays => 'days';

  @override
  String glanceLongest(int n) => 'Best $n';

  @override
  String get setPagesShort => 'Pages';

  @override
  String get pagesOne => 'Single';

  @override
  String get pagesTwo => 'Two';

  @override
  String get setTwoPages => 'Two pages in landscape';

  @override
  String get setTwoPagesHint =>
      'On a tablet held sideways, show two pages side by side like an open book; scrolling mode always shows one';

  @override
  String get moreSettings => 'More settings';

  @override
  String get readingSettings => 'Reading settings';

  @override
  String get settingsReading => 'READING';

  @override
  String get settingsFonts => 'FONTS';

  @override
  String get settingsPurify => 'CLEANUP';

  @override
  String get settingsListen => 'LISTENING';

  @override
  String get settingsAbout => 'ABOUT';

  @override
  String get epubUnifiedShort => 'Unified';

  @override
  String get epubBookShort => 'Book’s own';

  @override
  String get purifyMarkerShowShort => 'Show “Ad”';

  @override
  String get aboutVersion => 'Version';
  @override
  String get aboutLicenses => 'Open-source licenses';

  @override
  String get aboutWebsite => 'Website';

  @override
  String get aboutFaq => 'FAQ';

  @override
  String get aboutQq => 'QQ group';

  @override
  String get aboutXhs => 'Xiaohongshu';

  @override
  String get aboutQqJoin => 'Join in QQ';

  @override
  String get aboutQqCopy => 'Copy group number';

  @override
  String aboutQqCopied(String n) => 'Group number $n copied';

  @override
  String get aboutOpenFailed =>
      'Couldn’t open the link. Is there a browser on this phone?';

  @override
  List<String> get faqQuestions => const [
    'Are my books uploaded anywhere?',
    'Which formats can I import?',
    'How do I move books from my computer to the phone?',
    'Will my books and notes survive a new phone or a reinstall?',
    'A TXT file shows garbled text. What can I do?',
    'How are ads in the text removed? What if something was removed by mistake?',
    'A font won’t download.',
    'Read-aloud makes no sound.',
    'How does AI Q&A work? Does it cost money?',
    'How do I report a problem?',
  ];

  @override
  List<String> get faqAnswers => const [
    'No. Importing copies the book into the app’s own folder on this phone; you can delete the original. Books go to your own cloud drive only if you turn on “Sync book files” in Sync.',
    'TXT, EPUB, MOBI, AZW3 and PDF. You can also pick a zip of several books and each one will be imported. DRM-protected books and KFX can’t be opened; extract RAR or 7z archives first, or pack them as a zip.',
    'Bookshelf → Import books → Wi-Fi transfer: with the computer on the same Wi-Fi, open the address shown on the phone in a browser and drop the books in.',
    'Installing a new version over the old one keeps everything; don’t uninstall first. Before changing phones, make a backup in Me → Data & storage and restore it on the new phone, or use Sync between phones.',
    'Encodings such as GBK, Big5 and UTF-8 are detected automatically, but a rare file may be misread. Please tell us about it (no need to send the book; where it came from and what you see is enough).',
    'Ad cleanup hides URLs and promotions mixed into the text and leaves a small grey mark. Tap it to see the original or mark it as not an ad. You can turn ad cleanup off in the reading settings.',
    'Font files are large, so download them on a good connection; several mirrors are tried in turn. You can also use “Add font” on the font page with a font file you already have.',
    'Read-aloud uses the phone’s text-to-speech engine. Search for “text-to-speech” in the phone’s settings, make sure an engine and a voice for your language are installed, then pick that engine in the read-aloud panel.',
    'Enter an API key for your own AI service (DeepSeek, Qwen, Kimi and so on) in Settings → AI assistant. The service charges you for what you use; 大备读书 charges nothing and never sees your questions.',
    'Join the QQ group or find us on Xiaohongshu from the Me page, or open an issue on GitHub. Please never send copyrighted book files.',
  ];

  // ---------------- Version and updates ----------------
  @override
  String aboutVersionValue(String v) => 'Beta v$v';
  @override
  String updateTitle(String v) => 'New version v$v';
  @override
  String updateSize(String size) => 'Download size: about $size';
  @override
  String get updateKeepData =>
      'Install it over the current version: your books, notes and reading progress are kept. Please don’t uninstall first.';
  @override
  String get updateSkip => 'Skip this version';
  @override
  String get updateLater => 'Later';
  @override
  String get updateDownload => 'Download';
  @override
  String get updateCheck => 'Check for updates';
  @override
  String get updateChecking => 'Checking…';
  @override
  String get updateLatest => 'You’re up to date';
  @override
  String get updateFailed =>
      'Couldn’t check for updates. Please try again later';
  @override
  String get updateAuto => 'Check for updates automatically';
  @override
  String get updateAutoHint =>
      'Reads the latest version number from the official site when the app opens; nothing about you is sent';
  @override
  String get updateNew => 'Update available';
  @override
  String get updateOpenFailed =>
      'Couldn’t open the browser. The download link has been copied';

  // ---------------- Data & storage ----------------
  @override
  String get meDataStorage => 'Data & storage';
  @override
  String get dataWhere =>
      'All of this stays in the app’s own folder on this phone and is never uploaded';
  @override
  String get dataBooks => 'Book files';
  @override
  String dataBooksCount(int n) => n == 1 ? '1 book' : '$n books';
  @override
  String get dataDatabase => 'Notes, progress & settings';
  @override
  String get dataVoice => 'Voice note recordings';
  @override
  String dataVoiceCount(int n) => '$n';
  @override
  String get dataImages => 'Covers & images';
  @override
  String get dataFonts => 'Downloaded fonts';
  @override
  String get dataTotal => 'Total';
  @override
  String get dataExportNotes => 'Export all notes';
  @override
  String get dataExportNotesSub =>
      'A folder Obsidian can open, saved to “Download/Dabei Reader”';
  @override
  String get dataNoNotes => 'No notes yet';
  @override
  String get dataBackup => 'Back up all data';
  @override
  String get dataBackupSub =>
      'Notes, highlights, progress, booklists, settings and recordings, saved to “Download/Dabei Reader”; book files not included';
  @override
  String get dataRestore => 'Restore from backup';
  @override
  String get dataRestoreSub => 'Pick a backup file to bring that data back';
  @override
  String get dataNoSpace =>
      'Not enough storage on this phone. Free up some space and try again';
  @override
  String get backupWorking => 'Backing up…';
  @override
  String get backupFailed => 'Backup failed. Please try again';
  @override
  String get backupDoneTitle => 'Backed up';
  @override
  String backupDoneBody(String name) =>
      'Saved to “Download/Dabei Reader/$name”.\n\nKeep another copy on your computer or cloud drive, so you can get it back if you change or lose your phone.';
  @override
  String get backupSend => 'Send to…';
  @override
  String get backupFilePrefix => 'Dabei Reader backup';
  @override
  String backupReadme(
    String date,
    int books,
    int notes,
    int voices,
    String folder,
  ) =>
      '''Dabei Reader backup
Created: $date
Contents: reading progress, booklists and settings for $books books; $notes notes ($voices with recordings). The book files themselves are not included.

1. To restore: in Dabei Reader open Me → Data & storage → Restore from backup and pick this file.

2. Reading your notes without the app: every note in the “$folder” folder is a .md file (plain-text Markdown)
   that any text editor can open. Open the folder in Obsidian to keep the links between notes.

3. data/dabeidushu.sqlite is an SQLite database (an open, widely used format). Free tools such as DB Browser for SQLite can open it;
   notes are in the notes table, books in the books table. Voice recordings are in data/notes/, named by note ID.
''';
  @override
  String get restoreReading => 'Reading backup…';
  @override
  String get restoreWorking => 'Restoring…';
  @override
  String restoreConfirmTitle(String date) => 'Restore the backup from $date?';
  @override
  String restoreConfirmBody(int books, int notes) =>
      'Your shelf, notes, reading progress, booklists and settings will be replaced by the backup ($books books, $notes notes). Notes and highlights added after the backup will be gone.\n\nBook files are not in the backup: for books not on this phone, import the same file again and its progress and notes will reconnect.';
  @override
  String get restoreAction => 'Restore';
  @override
  String get restoreDone => 'Backup restored';
  @override
  String get restoreFailed => 'Restore failed. Please try again';
  @override
  String get restoreNotBackup => 'This is not a Dabei Reader backup file';
  @override
  String get restoreTooNew =>
      'This backup comes from a newer version of Dabei Reader. Please update the app first';
  @override
  String get restoreCorrupt =>
      'The backup file is damaged (maybe not fully downloaded). Try another one';
  @override
  String get restoreUnsupported =>
      'Restoring from a backup isn’t available on this phone yet';

  @override
  String get fontSystemFull => 'System font';

  @override
  String get fontSystemMeta => 'The phone’s built-in font, no download needed';

  @override
  String get fontsTitle => 'Body font';

  @override
  String get fontsIntro =>
      'Once downloaded, all books can use them. All are free to use (open-source licenses, public domain, or declared free by their authors); the font files stay on this phone.';

  @override
  String fontDownloadTitle(String name) => 'Download “$name”?';

  @override
  String fontDownloadBody(String size, String style) =>
      '$style. About $size; once downloaded, all books can use it.';

  @override
  String get fontDownload => 'Download';

  @override
  String fontDownloadSize(String size) => 'Download $size';

  @override
  String get fontUse => 'Use';

  @override
  String get fontInUse => 'In use';

  @override
  String get fontDelete => 'Delete font';

  @override
  String fontLicenseOf(String license) => switch (license) {
    'PD' => 'Public domain',
    'Free' => 'Free per author',
    'mine' => 'Added by you',
    _ => '$license open source',
  };

  @override
  String get fontAdd => 'Add font';

  @override
  String get fontAddHint =>
      'Add a TTF or OTF font file from this phone. Only add fonts you have the right to use.';

  @override
  String get fontAddUnsupported =>
      'Adding fonts isn’t supported on this device yet';

  @override
  String fontAdded(String name) => 'Added and now using “$name”';

  @override
  String get fontAddNotFont =>
      'This file isn’t a usable font (TTF and OTF only)';

  @override
  String get fontAddTooLarge => 'The font file is too large (80 MB max)';
  @override
  List<String> get fontGroupNames => const [
    'All',
    'Serif',
    'Kai',
    'Sans',
    'Other',
    'English',
    'Mine',
  ];

  @override
  String get latinFontsIntro =>
      'Latin letters and digits in books use the font chosen here, while Chinese characters keep the body font; the two are chosen separately. All are OFL open-source fonts with italic and bold.';

  @override
  String get latinFollow => 'Same as body font';

  @override
  String get latinFollowShort => 'Same as body';

  @override
  String get latinFollowMeta => 'Latin letters come from the body font';

  @override
  String get setLatin => 'English';

  @override
  String get setLatinFont => 'English font';

  @override
  String get setLatinSize => 'English size';

  @override
  String latinSizeValue(int percent) => '$percent%';
  @override
  String get fontMore => 'More fonts';

  @override
  String shelfCount(int n) => n == 1 ? '1 book' : '$n books';

  @override
  List<String> get shelfViewNames => const ['Grid', 'List'];

  @override
  String shelfSwitchView(String name) => 'Switch view (now $name)';

  @override
  String get shelfFilter => 'Filter';

  @override
  String get filterGroupBy => 'Group by';

  @override
  String get filterOnly => 'Show only';

  @override
  String get filterAll => 'All';

  @override
  List<String> get groupByNames => const [
    'None',
    'Type',
    'Tag',
    'Author',
    'Status',
    'Length',
    'Booklist',
  ];

  @override
  String get filterSort => 'Sort';

  @override
  List<String> get sortNames => const [
    'Date added',
    'Last read',
    'Progress',
    'Title',
    'Length',
  ];

  @override
  List<String> get sortDirNames => const [
    'Newest first',
    'Oldest first',
    'Most recent first',
    'Least recent first',
    'High to low',
    'Low to high',
    'Z → A',
    'A → Z',
    'Longest first',
    'Shortest first',
  ];

  @override
  String selectedCount(int n) => '$n selected';

  @override
  String get selectAll => 'Select all';

  @override
  String get addToBooklist => 'Add to booklist';

  @override
  String get editTags => 'Tags';

  @override
  String get deleteSelected => 'Delete';

  @override
  String get exitSelection => 'Exit selection';

  @override
  String deleteManyTitle(int n) => n == 1
      ? 'Remove this book from the library?'
      : 'Remove these $n books from the library?';

  @override
  String get deleteManyFile => 'Also delete the imported files';

  @override
  String deletedMany(int n) => n == 1 ? 'Deleted 1 book' : 'Deleted $n books';

  @override
  String get tagsTitle => 'Tags';

  @override
  String get tagsHintSingle =>
      'Tap to choose tags; the first one is the main tag (used for grouping)';

  @override
  String tagsHintMany(int n) =>
      'Add tags to these $n books (existing tags are kept)';

  @override
  String get tagsCustomHint => 'Custom tag';

  @override
  String get tagsAdd => 'Add';

  @override
  String get tagsPrimary => 'Main';

  @override
  String get tagsSaved => 'Tags updated';

  @override
  String get booklistNew => 'New booklist';

  @override
  String get booklistName => 'Booklist name';

  @override
  String booklistAdded(String name, int n) =>
      n == 1 ? 'Added 1 book to “$name”' : 'Added $n books to “$name”';

  @override
  String get booklistNone => 'No booklists yet; create one first';

  @override
  String get suggestTagsTitle => 'Use the book’s own categories as tags?';

  @override
  String get suggestTagsUse => 'Use';

  @override
  String get suggestTagsSkip => 'Skip';

  @override
  String pdfKindTitle(int n) => n == 1
      ? 'Is this PDF a book or a paper?'
      : 'Are these $n PDFs books or papers?';

  @override
  String get pdfKindHint =>
      'Papers get citation info and export, and AI answers aren’t spoiler-limited by default. You can change this later in the book’s details.';

  @override
  String get resourceKind => 'Type';

  @override
  String resourceKindSet(String kind) => 'Set to $kind';

  @override
  String get confirm => 'OK';

  @override
  String get done => 'Done';

  @override
  String notesCount(int n) => n == 1 ? '1 note' : '$n notes';

  @override
  String get notesViewGrid => 'Grid';

  @override
  String get notesViewList => 'List';

  @override
  String notesSwitchView(String name) => 'Switch view (now $name)';

  @override
  String notesSelected(int n) => '$n selected';

  @override
  String get notesSelectGroup => 'Select group';

  @override
  String get notesUnselectGroup => 'Deselect group';

  @override
  String get notesSelectBook => 'Select book';

  @override
  String get notesUnselectBook => 'Deselect book';

  @override
  String notesGoneBooks(int n) =>
      n == 1 ? 'Deleted book · 1' : 'Deleted books · $n';
  @override
  String notesGoneBooksHint(int n) => n == 1
      ? 'Removed from the shelf; its note is kept'
      : 'Removed from the shelf; all $n notes are kept';
  @override
  String get notesBookRemoved => 'Removed from the shelf';
  @override
  String notesBookTotal(int n) => n == 1 ? '1 note' : '$n notes';

  @override
  String notesKindThought(int n) => n == 1 ? '1 thought' : '$n thoughts';

  @override
  String notesKindMark(int n) => n == 1 ? '1 underline' : '$n underlines';

  @override
  String notesKindExcerpt(int n) => n == 1 ? '1 excerpt' : '$n excerpts';

  @override
  String notesBookReading(int percent) => 'Reading · $percent%';

  @override
  String get notesBookFinished => 'Finished';

  @override
  String get notesBookUnread => 'Not started';

  @override
  String notesBookTime(String t) => 'Read for $t';

  @override
  String notesDeleteMany(int n) =>
      n == 1 ? 'Delete this note?' : 'Delete these $n notes?';

  @override
  String notesDeleted(int n) => n == 1 ? 'Deleted 1 note' : 'Deleted $n notes';

  @override
  List<String> get noteGroupNames => const [
    'By book',
    'By category',
    'By color',
    'No grouping',
  ];

  @override
  String get notesNoTag => 'Uncategorized';

  @override
  String get notesNoColor => 'No color';

  @override
  String get noteDetail => 'Note';

  @override
  String get noteTags => 'CATEGORY';

  @override
  String get noteTagNew => 'Custom';

  @override
  String get noteColor => 'COLOR';

  @override
  String get noteColorNone => 'None';

  @override
  String get noteEdit => 'Edit';

  @override
  String get cardTitle => 'Make a card';

  @override
  String cardMore(int n) =>
      'A card holds up to $n notes; only the first $n are included';

  @override
  String get cardSaveToGallery => 'Save to gallery';

  @override
  String get cardStyleTemplate => 'Style';

  @override
  String get cardStylePalette => 'Colors';

  @override
  String get cardStyleFont => 'Font';

  @override
  List<String> get cardTemplateNames => const [
    'Classic',
    'Duo',
    'Paper',
    'Emboss',
    'Letter',
    'AI art',
  ];

  @override
  String get cardPaletteNote => 'Note color';

  @override
  List<String> get cardPaletteNames => const [
    'Maple',
    'Burgundy',
    'Straw',
    'Forest',
    'Mist',
    'Ink',
    'Cocoa',
    'Berry',
  ];

  @override
  String get cardFontDefault => 'Default';

  @override
  String get cardPhoto => 'My photo';

  @override
  String get cardPhotoRemove => 'No photo';

  @override
  String cardFontNotReady(String name) =>
      '“$name” isn’t downloaded yet. Download it to use it on cards';

  @override
  String get cardFontGo => 'Download';

  @override
  String get cardShare => 'Share';

  @override
  String get cardSaved => 'Saved to gallery (Pictures/Dabei Reader)';

  @override
  String get cardSavedPhotos => 'Saved to Photos';

  @override
  String get noChineseStepsIos =>
      'Open Settings → Accessibility → Spoken Content → Voices → Chinese, pick a voice (such as Tingting) and download it, then come back and tap Listen.';

  @override
  String get noChineseHintIos =>
      'If you can’t find it, search for “Spoken Content” in Settings.';

  @override
  String get wifiHelpXiaomi =>
      'Xiaomi and Redmi phones: in Security → Data usage → Network access, make sure Wi-Fi is allowed for Dabei Reader.';

  @override
  String get wifiHelpIos =>
      'iPhone: the first time you open Wi-Fi transfer, the system asks whether the app may find and connect to devices on your local network; tap Allow. If you tapped Don’t Allow, turn 大备读书 on in Settings → Privacy & Security → Local Network.';

  @override
  String get dataExportNotesSubIos =>
      'A folder Obsidian can open, saved to Files or sent to your computer from the share sheet';

  @override
  String get dataBackupSubIos =>
      'Notes, highlights, progress, booklists, settings and recordings, saved to Files from the share sheet; book files not included';

  @override
  String get faqDataIos =>
      'Installing a new version over the old one (with the same developer signature) keeps everything; don’t delete the app first. Before changing phones, make a backup in Me → Data & storage, choose Save to Files or send it to your computer in the share sheet, and restore it on the new phone, or use Sync between devices.';

  @override
  String get faqTtsIos =>
      'Read-aloud uses the iPhone’s built-in voices. Check that a voice for your language is downloaded in Settings → Accessibility → Spoken Content → Voices. If it’s too quiet, press the volume buttons while it’s reading.';

  @override
  String get cardSaveFailed => 'Couldn’t save to Photos. Please try again';

  @override
  String get cardPhotosDenied =>
      'No permission to save to Photos. Allow adding photos in Settings → 大备读书 → Photos';

  @override
  String get shareUnsupported =>
      'This phone’s system is too old to save files (Android 10 or later needed)';

  @override
  String get mdExport => 'Export';

  @override
  String get exportTitle => 'Export notes';

  @override
  String get exportHint =>
      'Export as a folder Obsidian can open (a zip file); links between notes are kept. You can pick several books.';

  @override
  String exportPicked(int books, int notes) =>
      '${books == 1 ? '1 book' : '$books books'} · ${notes == 1 ? '1 note' : '$notes notes'} selected';

  @override
  String exportGo(int books, int notes) =>
      books == 0 ? 'Export' : 'Export ($notes)';

  @override
  String get exportAllBooks => 'Select all books';

  @override
  String exportManyBooks(int n) => '$n books';

  @override
  String exportSaved(String name, int n) => n == 1
      ? 'Exported 1 note to “Download/Dabei Reader/$name”'
      : 'Exported $n notes to “Download/Dabei Reader/$name”';

  @override
  String exportBrokenTitle(int n) => n == 1
      ? '1 linked note isn’t in this export'
      : '$n linked notes aren’t in this export';

  @override
  String get exportBrokenHint =>
      'In the exported files these links will show as unresolved. Export those notes later into the same folder and they will connect automatically.';

  @override
  String get exportAnyway => 'Export anyway';

  @override
  String get mdExportBook => 'Export this book’s notes';

  @override
  String get mdExportGroup => 'Export this group';

  @override
  String get mdNote => 'Notes';

  @override
  String get mdManyBooks => 'Several books';

  @override
  String mdSaved(String name) => 'Saved to “Download/Dabei Reader/$name”';

  @override
  String get mdShare => 'Share notes';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get catVisual => 'Appearance';

  @override
  String get catVisualSummary =>
      'Language, interface font, night mode, immersive, time and battery';

  @override
  String get setLanguage => 'Language';
  @override
  String get setLanguageSystem => 'System';

  @override
  String get setLanguageHint =>
      'Interface text only; book content is not translated';

  @override
  String get catLayout => 'Layout';

  @override
  String get catLayoutSummary =>
      'Font size, body font, spacing, margins, indent, alignment, weight (all books)';

  @override
  String get catControl => 'Controls';

  @override
  String get catControlSummary =>
      'Page turning, text selection, volume keys, screen on, note icon';

  @override
  String get catPurify => 'Cleanup';

  @override
  String get catPurifySummary => 'Ad cleanup, hidden spots, cleanup rules';

  @override
  String get appFont => 'Interface font';

  @override
  String get meBooklists => 'Booklists';

  @override
  String meBooklistCount(int n) => '$n';

  @override
  String get meStats => 'Reading stats';

  @override
  String meStatsToday(String t) => 'Today $t';

  @override
  String get booklistsEmpty =>
      'No booklists yet.\nLong press books in the library and choose “Add to booklist”, or create one here.';

  @override
  String get booklistRename => 'Rename';

  @override
  String get booklistDelete => 'Delete booklist';

  @override
  String booklistDeleteTitle(String name) => 'Delete the booklist “$name”?';

  @override
  String get booklistDeleteBody =>
      'Only the booklist is deleted; the books stay in the library.';

  @override
  String get booklistAddBooks => 'Add books';

  @override
  String get booklistRemove => 'Remove from booklist';

  @override
  String get booklistEmpty =>
      'No books in this booklist yet. Tap the top right to add some.';

  @override
  String get booklistAllIn =>
      'All books in the library are already in this booklist';

  @override
  String get statsTodayLabel => 'Today';

  @override
  String get statsWeek => 'Last 7 days';

  @override
  String statsListen(String t) => 'Including $t listening';

  @override
  String statsListenShort(String t) => 'Listened $t';

  @override
  String get statsCharsEstimated => 'chars (est.)';

  @override
  String get statsBookGone => 'Deleted book';

  @override
  String shelfTotal(int n) => n == 1 ? '1 book' : '$n books';

  @override
  String get shelfFilterEmpty => 'No books in this group yet';

  @override
  List<String> get readingScopeNames => const ['Session', 'Today', 'Week'];

  @override
  List<String> get readingScopeTitles => const [
    'Reading now',
    'Read today',
    'Read this week',
  ];

  @override
  List<String> get readingScopeEmpty => const [
    'Books you read since\nopening the app go here',
    'Books you read today\ngo here',
    'Books you read this week\ngo here',
  ];

  @override
  String get mottoDefault => 'My shelf, my choice — not an algorithm’s.';

  @override
  String get mottoTitle => 'Shelf motto';

  @override
  String get mottoEdit => 'Edit shelf motto';

  @override
  String get mottoReset => 'Reset';

  @override
  String get selectNone => 'Select none';

  @override
  String get bookRename => 'Rename';

  @override
  String get bookRenameTitle => 'Title';

  @override
  String get bookRenameAuthor => 'Author';

  @override
  String get bookInfo => 'Details';

  @override
  String get bookInfoFormat => 'Format';

  @override
  String get bookInfoChars => 'Length';

  @override
  String bookInfoCharsValue(int n) => 'About ${formatWan(n)} characters';

  @override
  String get bookInfoAdded => 'Imported';

  @override
  String get bookInfoOpened => 'Last opened';

  @override
  String get bookInfoNever => 'Not opened yet';

  @override
  String get bookInfoProgress => 'Progress';

  @override
  String get bookInfoDone => 'Finished';

  @override
  String get shelfMore => 'More';

  @override
  String get shelfMoreOneOnly => 'Select a single book to see details';

  @override
  String get bookExport => 'Export';

  @override
  String get bookShare => 'Share';

  @override
  String bookExported(int n, int skipped) =>
      '${n == 1 ? 'Exported 1 book' : 'Exported $n books'}'
      '${skipped > 0 ? ' ($skipped without a file on this phone were skipped)' : ''}';

  @override
  String get bookExportFailed => 'Could not export. Try a different folder.';

  @override
  String get bookShareFailed => 'Could not share. Please try again later.';

  @override
  String get bookSharePacking => 'Packing…';

  @override
  String bookShareZipName(int n) => 'Dabei-$n-books';

  @override
  String get bookFilesNone =>
      'The selected books have no file on this phone (paper books or books from another device), so they can’t be exported or shared.';

  @override
  String bookFilesSkipped(int n) =>
      '$n ${n == 1 ? 'book has' : 'books have'} no file on this phone and ${n == 1 ? 'was' : 'were'} skipped';

  @override
  String get profileTitle => 'My profile';

  @override
  String get profileNoName => 'Choose a nickname';

  @override
  String get profileNoSignature => 'Write a short bio';

  @override
  String get profileAvatar => 'AVATAR';

  @override
  String get profileAvatarPreset => 'Preset avatar';

  @override
  String get profilePickPhoto => 'Choose from photos';

  @override
  String get profilePhotoHint =>
      'The last one picks a picture from your photos';

  @override
  String get profilePhotoUnsupported => 'This device can’t pick pictures yet';

  @override
  String get profilePhotoFailed =>
      'Couldn’t read that picture, try another one';

  @override
  String get profileNickname => 'NICKNAME';

  @override
  String get profileSignature => 'BIO';

  @override
  String get mottoShowAvatar => 'Show my avatar';

  @override
  String get statsOverview => 'Overview';

  @override
  String get statsPace => 'Pace';

  @override
  String get statsEachBook => 'Each book';

  @override
  String get statsFinishedTitle => 'My library';

  @override
  String get statsShelfLead => 'On your shelf:';

  @override
  String get statsShelfUnit => 'books';

  @override
  String get statsHabits => 'Reading habits';

  @override
  String get reportTitle => 'Year in reading';

  @override
  List<String> get reportStyleNames => const ['Dark wall', 'Calendar shelf'];

  @override
  String reportYear(int y) => '$y';

  @override
  String get reportSave => 'Save to Photos';

  @override
  String get reportShare => 'Share';

  @override
  String get reportSaved => 'Saved to Photos (Pictures/大备读书)';

  @override
  String reportFileName(int y) => 'Dabei-$y-year-in-reading';

  @override
  String get reportKicker => 'DABEI READING  ·  YEAR IN READING';

  @override
  String get reportWallTitle => 'Worlds I read';

  @override
  String get reportCalendarTitle => 'Reading list';

  @override
  String get reportTime => 'Reading time';

  @override
  String get reportFinished => 'Finished';

  @override
  String get reportDays => 'Days read';

  @override
  String get reportChars => 'Characters';

  @override
  String get reportHours => 'h';

  @override
  String get reportMinutes => 'min';

  @override
  String get reportBooksUnit => 'books';

  @override
  String get reportDaysUnit => 'days';

  @override
  String get reportCharsUnit => '';

  @override
  String get reportNoFinished =>
      'No finished books this year yet.\nFinish one and it will appear on this wall.';

  @override
  String reportMore(int n) => '+$n\nmore';

  @override
  String get reportLastFinished => 'LAST BOOK OF THE YEAR';

  @override
  String reportFinishedIn(int m) => 'Finished in ${_monthNames[m - 1]}';

  @override
  String reportFavorite(String period) =>
      'Read most often in the ${period.toLowerCase()}';

  @override
  String reportStreak(int n) => 'Longest streak: $n days';

  @override
  String reportBestMonth(int m) => 'Most reading in ${_monthNames[m - 1]}';

  @override
  String get reportPersonaLabel => 'Reader type';

  @override
  List<String> get reportPersonas => const [
    'Keeper of the midnight lamp',
    'Early-morning reader',
    'Afternoon wanderer',
    'Evening lamplight reader',
  ];

  @override
  String get reportPersonaNone => 'Waiting for the first page';

  @override
  String get reportSignature => 'A world in every book';

  @override
  String reportFontHint(String size) =>
      'Download Source Han Serif (about $size) to set the report like a printed book; otherwise the system font is used';

  @override
  String reportFontLoading(int pct) => 'Downloading Source Han Serif $pct%';

  @override
  String get reportFontFailed =>
      'The font did not download; using the system font for now';

  @override
  String get reportFontRetry => 'Retry';

  @override
  List<String> get periodNames => const [
    'Late night',
    'Morning',
    'Afternoon',
    'Evening',
  ];

  @override
  String get habitMost => 'most often';

  @override
  String habitLine(String period) =>
      'You read most often in the ${period.toLowerCase()}.';

  @override
  String get habitEmpty =>
      'No reading yet. Read for a while and this will show when you usually read.';

  @override
  String get statsActivity => 'Activity';

  @override
  String get statsPrevYear => 'Previous year';

  @override
  String get statsNextYear => 'Next year';

  @override
  String statsYearTotal(int year, String t) => '$t in $year';

  @override
  String statsDayTotal(int m, int d, String t) =>
      '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1]} $d · $t';

  @override
  String statsMonth(int m) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][m - 1];

  @override
  String get statsLess => 'Less';

  @override
  String get statsMore => 'More';

  @override
  String get statsTime => 'Time';

  @override
  String get statsChars => 'Characters';

  @override
  String statsAbout(String n) => 'About $n characters';

  @override
  String get statsBooks => 'Books';

  @override
  String statsBookCount(int n) => '$n';

  @override
  String statsFinishedCount(int n) => '$n finished';

  @override
  String get statsDays => 'Days';

  @override
  String statsDayCount(int n) => n == 1 ? '1 day' : '$n days';

  @override
  String statsSince(String d) => 'Since $d';

  @override
  String get statsPerWeek => 'Finished per week';

  @override
  String get statsPerMonth => 'Finished per month';

  @override
  String statsBooksRate(double v) => v == 0
      ? '0 books'
      : v < 0.05
      ? 'Under 0.1'
      : '${v < 10 ? v.toStringAsFixed(1) : v.toStringAsFixed(0)} books';

  @override
  String get statsSpeed => 'Reading speed';

  @override
  String get statsSpeedUnknown => 'Read a little more to see';

  @override
  String statsSpeedValue(String n) => 'About $n characters an hour';

  @override
  String statsBookChars(String n) => 'About $n characters in all';

  @override
  String statsReadChars(String n) => 'Read about $n characters';

  @override
  String get statsFinishedLead => 'Finished in Dabei Reader:';

  @override
  String get statsFinishedUnit => 'books';

  @override
  List<String> get finishedViewNames => const [
    'Spines',
    'Stack',
    'Wall',
    'Cards',
  ];
  @override
  String finishedStackHeight(String h) => 'Stacked up, about $h tall';
  @override
  String finishedHeightCm(int cm) => '$cm cm';
  @override
  String finishedHeightM(String m) => '$m m';
  @override
  String finishedMonth(int m) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][m - 1];
  @override
  String get statsFinishedEmpty =>
      'No finished books yet.\nFinish one and it will stand here.';

  @override
  String get catShelf => 'Library';

  @override
  String get catShelfSummary =>
      'Reading area books and style, cover row height, default covers';

  @override
  String get setReadingScope => 'Reading area shows';

  @override
  String get setReadingScopeHint =>
      'On the right of the first shelf row; finished books are not shown';

  @override
  String get setGridRow => 'Cover row height';

  @override
  String get setGridRowHint =>
      'Two or one list rows high, so row lines stay put when switching views';

  @override
  List<String> get gridRowNames => const ['Two list rows', 'One list row'];

  @override
  String get timeUnderMinute => 'Under 1 min';

  @override
  String timeMinutes(int m) => '$m min';

  @override
  String timeHours(String h) => '$h h';

  @override
  String timeHoursMinutes(int h, int m) => '$h h $m min';

  @override
  String get booklistViewSpine => 'Show spines';

  @override
  String get booklistViewCover => 'Show covers';

  @override
  String get booklistManage => 'Manage';

  @override
  String get booklistEmptyShort => 'No books yet; tap “Manage” to add some';

  @override
  String get mottoBackground => 'Background';

  @override
  String get mottoBgGirl => 'Painting girl';

  @override
  String get mottoBgBoardwalk => 'Boardwalk';

  @override
  String get mottoBgWindmill => 'Windmills';

  @override
  String get mottoBgCottage => 'Doodle houses';

  @override
  String get mottoBgPhoto => 'My photo';

  @override
  String get mottoPickPhoto => 'Pick pictures as the background';

  @override
  String get mottoShowText => 'Show my motto';
  @override
  String get mottoPhotoClearHint =>
      'With the motto hidden, the picture fills the block as is';
  @override
  String get mottoPhotoHint =>
      'Your photos are laid underneath faintly, so the text stays easy to read. Pick several to rotate them.';

  @override
  String get mottoPhotoAdd => 'Add photos';
  @override
  String get mottoPhotoRemove => 'Remove this photo';
  @override
  String mottoPhotosFull(int n) => 'Up to $n photos';
  @override
  String get mottoInterval => 'Change every';
  @override
  String mottoIntervalName(int seconds) =>
      seconds < 60 ? '${seconds}s' : '${seconds ~/ 60} min';
  @override
  String get mottoOpacity => 'Photo opacity';
  @override
  String get paperAdd => 'Add a paper book';

  @override
  String get paperEdit => 'Paper book';

  @override
  String get paperTitle => 'Title';

  @override
  String get paperAuthor => 'Author';

  @override
  String get paperAuthorHint => 'You can add it later';

  @override
  String get paperHint =>
      'Paper books you add count as finished and get their own Paper books row under Finished books (not counted in the in-app total or the overview)';

  @override
  String get paperSave => 'Save';

  @override
  String get paperDelete => 'Delete';

  @override
  String get paperAdded => 'Added';

  @override
  String paperRow(int n) => n == 0 ? 'Paper books' : 'Paper books: $n';

  @override
  String get paperEmpty =>
      'You can also keep the paper books you have finished here. Tap "Add a paper book" and enter the title.';

  @override
  String get readStateTitle => 'Status';

  @override
  String get readStateReading => 'Reading';

  @override
  String get readStateUnread => 'Unread';

  @override
  String get readStateDone => 'Finished';

  @override
  String get readStateHint =>
      'If none is chosen, the status follows your progress (never opened = unread, reached the end = finished). Tap the chosen one again to clear it.';

  @override
  String get themeRice => 'Rice paper';

  @override
  String get themeIvory => 'Ivory';

  @override
  String get themeAged => 'Aged paper';

  @override
  String get themeWatercolor => 'Watercolor';

  @override
  String get themeMoon => 'Moon white';

  @override
  String get themeInkwash => 'Ink wash';

  @override
  String get themeLinen => 'Linen';

  @override
  String get themePea => 'Pea green';

  @override
  String get themeMist => 'Mist blue';

  @override
  String get themeGraphite => 'Graphite';

  @override
  String get themeEbony => 'Ebony';

  @override
  String get themeWalnut => 'Walnut';

  @override
  String get themeDusk => 'Dusk';

  @override
  String get themeTeal => 'Teal ink';

  @override
  String get themeMidnight => 'Midnight';

  @override
  String get autoRead => 'Auto read';

  @override
  String get autoReadOpenPanel => 'Auto read: speed, pause, stop';

  @override
  String get autoReadMode => 'Mode';

  @override
  String get autoReadScroll => 'Scroll';

  @override
  String get autoReadPage => 'Page flip';

  @override
  String get autoReadSpeed => 'Speed';

  @override
  String autoReadLinesPerMin(int n) => '$n lines/min';

  @override
  String autoReadSecondsPerPage(int n) => '${n}s per page';

  @override
  String get autoReadRunning => 'Auto reading';

  @override
  String get autoReadPaused => 'Auto read paused';

  @override
  String get autoReadPause => 'Pause';

  @override
  String get autoReadResume => 'Resume';

  @override
  String get autoReadExit => 'Stop auto read';

  @override
  String get autoReadEnd => 'Reached the end, auto read stopped';

  @override
  String get setReadingStyle => 'Reading area style';

  @override
  List<String> get readingStyleNames => const ['Spines', 'Card stack'];

  @override
  String get setReadingStyleHint =>
      'Card stack: swipe left or right through recent books; each card shows the cover, author, progress and notes';

  @override
  List<String> get coverStyleNames => const [
    'Peacock',
    'China red',
    'Jade',
    'Purple',
  ];

  @override
  String get coverLibraryLabel => 'DABEI READING';

  @override
  String get coverChange => 'Cover';

  @override
  String get coverChangeHint =>
      'Pick a built-in cover or a photo; you can switch back any time';

  @override
  String get coverDefault => 'Default';

  @override
  String get coverOriginal => 'Original';

  @override
  String get coverFromPhoto => 'Photo';

  @override
  String get coverRandom => 'Random';

  @override
  String get setCoverStyle => 'Books without a cover';

  @override
  String get setCoverStyleHint =>
      'Random gives each book its own style (it stays the same). To change one book, long-press it on the shelf → Cover';

  @override
  String get coverSampleTitle => 'Quiet Years';

  @override
  String get coverSampleAuthor => 'Author';

  @override
  String pdfPageN(int n) => 'Page $n';

  @override
  String get pdfNoToc => 'This PDF has no outline. Tap a page to jump to it';

  @override
  String get pdfFixWidth => 'Fix width';
  @override
  String get pdfFixWidthAgain => 'Fix this width';
  @override
  String get pdfFixWidthReset => 'Reset';
  @override
  String get pdfFixWidthDone =>
      'Width fixed: zooming out stops here, and you can still zoom in';
  @override
  String get pdfFixWidthNeedZoom =>
      'Zoom in until the text fills the width, then fix it';
  @override
  String get pdfFixWidthResetDone =>
      'Reset: you can zoom out to the whole page';
  @override
  String get pdfExcerpt => 'Excerpt';

  @override
  String get pdfExcerptSaved => 'Saved as an excerpt note';

  @override
  String get pdfTools => 'Tools';

  @override
  String get pdfToolSelect => 'Box excerpt';

  @override
  String get pdfToolLasso => 'Lasso excerpt';

  @override
  String get pdfToolPen => 'Pen';

  @override
  String get pdfToolEraser => 'Eraser';

  @override
  String get pdfToolDone => 'Done';

  @override
  String get pdfToolsFold => 'Fold';

  @override
  String get pdfSelectHint => 'Drag a box around what you want to excerpt';

  @override
  String get pdfLassoHint => 'Draw a loop around what you want to excerpt';

  @override
  String get pdfToolsPlace => 'Tool layout';

  @override
  String get pdfToolsVertical => 'Column';

  @override
  String get pdfToolsHorizontal => 'Row';

  @override
  String get pdfAskNoText =>
      'No text layer here (scanned page), so the question refers to the page number';

  @override
  String get pdfPageColor => 'Page color';

  @override
  String get pdfPageTinted => 'Match background';

  @override
  String get pdfPageOriginal => 'Original';

  @override
  String get pdfFlowPaged => 'Swipe pages';

  @override
  String get pdfFlowScroll => 'Continuous scroll';
  @override
  String get pdfFlowHorizontal => 'Side scroll';

  @override
  String get pdfToolsExpanded => 'Expanded';

  @override
  String get pdfToolsFolded => 'Folded';

  @override
  String get pdfToolOpacity => 'Tool opacity';

  @override
  String get pdfAutoSpeed => 'Auto-read speed';

  @override
  String get pdfNotesPage => 'This page';

  @override
  String get pdfNotesAll => 'All';

  @override
  String get pdfNotesPageEmpty => 'No notes on this page yet';

  @override
  String get pdfNotesExpand => 'Show notes';

  @override
  String get pdfNotesResize =>
      'Drag to resize the notes column, tap to fold or unfold it';

  @override
  String get pdfNotesSide => 'Notes column';

  @override
  String get pdfNotesPosition => 'Notes side';

  @override
  String get pdfNotesShow => 'Show';

  @override
  String get pdfNotesHide => 'Hide';

  @override
  String get pdfNotesPageOrAll => 'Notes on this page or all notes';

  @override
  String get pdfNotesViewCards => 'Cards';

  @override
  String get pdfNotesViewBoard => 'Board';

  @override
  String get pdfNotesViewOutline => 'Outline';

  @override
  String get pdfNotesView => 'Notes column view';

  @override
  String get boardPen => 'Pen';

  @override
  String get boardEraser => 'Eraser';

  @override
  String get boardInkBlack => 'Black ink';

  @override
  String get boardInkBlue => 'Blue ink';

  @override
  String get boardInkRed => 'Red ink';

  @override
  String get boardThin => 'Fine';

  @override
  String get boardMedium => 'Medium';

  @override
  String get boardThick => 'Broad';

  @override
  String get boardUndo => 'Undo';

  @override
  String get boardRedo => 'Redo';

  @override
  String get boardClear => 'Clear board';

  @override
  String get boardClearConfirm =>
      'Clear everything written on the board? Text typed into this note is kept.';

  @override
  String get boardClearOk => 'Clear';

  @override
  String get boardHint =>
      'Write here with a pen or your finger. Scroll with two fingers';

  @override
  String get boardFingerScroll => 'Fingers only scroll (for stylus use)';

  @override
  String get outlineBefore => 'Before the contents';

  @override
  String outlinePages(int from, int to) => 'Pages $from–$to';

  @override
  String get outlineEmpty => 'No notes in this book yet';

  @override
  String outlineCount(int n) => n == 1 ? '1 note' : '$n notes';

  @override
  String get pdfNotesRight => 'Right';

  @override
  String get pdfNotesLeft => 'Left';

  @override
  String get noteImageMissing =>
      'The excerpt image is not ready yet. It will be made when you open this book.';

  @override
  String get noteImagePreview => 'View the original image';

  @override
  String get noteTranscript => 'Transcription';

  @override
  String get noteExtractText => 'Extract text';

  @override
  String get noteNoTextLayer =>
      'This page has no text layer (scanned). Try AI transcription.';

  @override
  String get noteAiTranscribe => 'AI transcribe';

  @override
  String get noteTranscriptMore => 'More';
  @override
  String get noteTranscriptLess => 'Less';
  @override
  String get noteTranscriptHint =>
      'Type the text in the image here for search and export';

  @override
  String get noteTranscriptReplace => 'Replace the existing transcription?';

  @override
  String get noteTranscriptReplaceOk => 'Replace';

  @override
  String get transcribeNoAi =>
      'Set up AI in Settings first (a model that can read images)';

  @override
  String transcribeFailed(String error) => 'Transcription failed: $error';

  @override
  String get aiChatConsentTitle => 'Send this to the AI?';

  @override
  String aiChatConsentBook(String provider) =>
      'To answer questions about this book, its title, author, table of contents and passages of its text (up to about 20,000 characters) are sent to $provider, which you configured, together with your question and the last few messages. Nothing is sent until you ask. How $provider stores and uses this is governed by its own privacy policy. Once you agree, you will not be asked again for this provider.';

  @override
  String aiChatConsentShelf(String provider) =>
      'To answer, the study assistant sends the titles, authors, tags, reading progress and time, and reading lists on your shelf, plus your notes (turn off "Include full notes" in Settings → AI assistant to leave them out), to $provider, which you configured, together with your question and the last few messages. Nothing is sent until you ask. How $provider stores and uses this is governed by its own privacy policy. Once you agree, you will not be asked again for this provider.';

  @override
  String get aiChatConsentOk => 'Agree and send';

  @override
  String get transcribeUploadTitle => 'Send this image to AI?';

  @override
  String transcribeUploadBody(String provider) =>
      'AI transcription sends the excerpt image to $provider, which you configured, to read the text. It is only sent when you tap the button. You will not be asked again.';

  @override
  String get citeTitle => 'Paper info';

  @override
  String get citeAdd => 'Add paper info';

  @override
  String get citeEdit => 'Paper info';

  @override
  String get citeIntro =>
      'For papers and reports, keep the citation details. They go into the note properties when exporting to Obsidian, with a citekey that matches libraries like Zotero.';

  @override
  String get citePaste => 'Paste BibTeX / RIS';

  @override
  String get citePasteTitle => 'Paste BibTeX or RIS';

  @override
  String get citePasteHint => '@article{...} or TY  - JOUR ...';

  @override
  String get citePasteOk => 'Read';

  @override
  String get citePasteBad => 'Could not read it. Is it BibTeX or RIS?';

  @override
  String get citeFilled => 'Filled in';

  @override
  String get citeFromPdf => 'Read from PDF';

  @override
  String get citePdfEmpty => 'No citation details found in the PDF';

  @override
  String get citePdfFilled => 'Filled the empty fields from the PDF';

  @override
  String get citeSaved => 'Saved';

  @override
  String get citeFieldTitle => 'Title';

  @override
  String get citeFieldAuthors => 'Authors';

  @override
  String get citeFieldAuthorsHint => 'One per line, or separated by semicolons';

  @override
  String get citeFieldYear => 'Year';

  @override
  String get citeFieldPages => 'Pages';

  @override
  String get citeFieldJournal => 'Journal / conference';

  @override
  String get citeFieldVolume => 'Volume';

  @override
  String get citeFieldIssue => 'Issue';

  @override
  String get citeFieldPublisher => 'Publisher';

  @override
  String get citeFieldUrl => 'URL';

  @override
  String citeCitekeyAuto(String key) => 'Leave empty to use $key';

  // ---------------- Import methods ----------------
  @override
  String get importFromDevice => 'Import from device';
  @override
  String get importFromDeviceHint =>
      'Pick books with the system file picker, or a zip of books';
  @override
  String get importWifi => 'Wi-Fi transfer';
  @override
  String get importWifiHint =>
      'Open an address on your computer and drop books in';
  @override
  String get importScanFolder => 'Scan a folder';
  @override
  String get importScanFolderHint =>
      'List every book in a folder and choose which to import';
  @override
  String get importSmartScan => 'Smart scan';
  @override
  String get importSmartScanHint =>
      'Scan the whole phone storage, grouped by format';
  @override
  String get wifiStarting => 'Starting…';
  @override
  String get wifiNoNetwork =>
      'The phone is not on Wi-Fi. Connect to Wi-Fi (or turn on the hotspot for your computer) and try again';
  @override
  String get wifiRetry => 'Retry';
  @override
  String get wifiStep1 => 'Put the computer and phone on the same Wi-Fi';
  @override
  String get wifiStep2 => 'Open this address in the computer\'s browser';
  @override
  String get wifiStep3 =>
      'Drop books onto the page; they are imported automatically';
  @override
  String get wifiCopy => 'Copy address';
  @override
  String get wifiCopied => 'Address copied';
  @override
  String get wifiVisited => 'A computer has opened the upload page';
  @override
  String get wifiOthers => 'If it does not open, try these addresses too:';
  @override
  String get wifiHelpTitle => 'The computer cannot open this address?';
  @override
  List<String> get wifiHelp => const [
    'Type the whole address, including http:// at the start and the :port at the end, into the address bar (not a search box).',
    'The computer and the phone must be on the same router. A guest network, a different Wi-Fi, or a cable to another router will not work.',
    'Some routers turn on "AP isolation" (common at offices, hotels, malls and on many guest networks), so devices on the same network cannot reach each other. '
        'If it works over the phone\'s hotspot but not over the same Wi-Fi, this is why: turn it off in the router\'s settings, or connect the computer to the phone\'s hotspot and come back to this page (the address will change).',
    'Turn off any VPN, accelerator or proxy on the phone and try again.',
  ];
  @override
  String get wifiKeepOpen =>
      'Stay on this page while transferring; the screen stays on. It turns off when you leave or after 10 idle minutes';
  @override
  String get wifiStopped =>
      'No transfers for 10 minutes, so Wi-Fi transfer was turned off';
  @override
  String get wifiRestart => 'Turn on again';
  @override
  String get wifiReceived => 'Received';
  @override
  String get wifiNone => 'Nothing received yet';
  @override
  String get wifiFormats => 'TXT, EPUB, PDF, MOBI and AZW3, up to 1 GB each';
  @override
  String get scanTitle => 'Scan results';
  @override
  String get scanSmartTitle => 'Smart scan';
  @override
  String get scanScanning => 'Scanning…';
  @override
  String scanScanned(int n) => '$n files found';
  @override
  String get scanEmpty => 'No books found';
  @override
  String get scanFailed => 'Scan failed';
  @override
  String get scanOnShelf => 'On shelf';
  @override
  String get scanHideOnShelf => 'Hide books already on the shelf';
  @override
  String get scanSelectAll => 'Select all';
  @override
  String scanImport(int n) => n == 0 ? 'Import' : 'Import $n';
  @override
  String get scanSortName => 'Name';
  @override
  String get scanSortSize => 'Size';
  @override
  String get scanSortTime => 'Date';
  @override
  List<String> get scanGroupNames => const [
    'EPUB',
    'TXT',
    'PDF',
    'MOBI / AZW3',
  ];
  @override
  String get scanSourceWechat => 'WeChat';
  @override
  String get scanSourceQq => 'QQ';
  @override
  String get scanSourceDownload => 'Download';
  @override
  String scanLimited(int n) => 'Too many files; only the first $n are listed';
  @override
  String get scanSmallTxt =>
      'TXT files under 20 KB are unchecked (usually readmes or logs)';
  @override
  String get storageTitle => 'Allow reading phone storage';
  @override
  String get storageBody =>
      'Scanning needs "All files access" to see books in Download, WeChat, QQ and other folders.\n\n'
      'The app only looks for books (TXT, EPUB, PDF, MOBI, AZW3), reads only names and sizes, and never uploads anything. '
      'You can turn this off in system settings at any time.';
  @override
  String get storageGo => 'Turn on';
  @override
  String get storageDenied =>
      'Permission not granted. You can pick a folder with the system picker instead';
  @override
  String get storagePickInstead => 'Pick a folder';
  @override
  String get folderPickTitle => 'Choose a folder to scan';
  @override
  String get folderScanHere => 'Scan this folder';
  @override
  String get folderEmpty => 'No subfolders';
  @override
  String get folderRoot => 'Phone storage';

  // ---------------- AI assistant ----------------
  @override
  String get aiTitle => 'AI assistant';
  @override
  String get aiAskBook => 'Ask this book';
  @override
  String get aiShelfTitle => 'AI library assistant';
  @override
  String get aiShelfEntryHint =>
      'Organise the shelf and tags, analyse notes and reading';
  @override
  String get aiSettingsHint => 'Connect your own model API';
  @override
  String get aiNotSet => 'AI is not set up';
  @override
  String get aiNotSetHint =>
      'Add an API key from your own model provider. DeepSeek, Qwen, Kimi, GLM, Claude and others are supported';
  @override
  String get aiGoSettings => 'Set up';
  @override
  String get aiInputHint => 'Ask something…';
  @override
  String get aiRemoveQuote => 'Remove quote';
  @override
  String get aiSend => 'Send';
  @override
  String get aiStop => 'Stop';
  @override
  String get aiRetry => 'Retry';
  @override
  String get aiClear => 'Clear history';
  @override
  String get aiClearConfirm => 'Clear this chat history?';
  @override
  String get aiCopied => 'Copied';
  @override
  String get aiPreparing => 'Gathering what you have read…';
  @override
  String get aiThinking => 'Thinking…';
  @override
  String get aiSwitchChat => 'Switch chat';
  @override
  String get aiNewChat => 'New chat';
  @override
  String get aiChatsShelf => 'DABEI';
  @override
  String get aiChatsBooks => 'Books';
  @override
  String get aiOpenBookToAsk => 'Open this book to keep asking';
  @override
  String aiChatTime(DateTime t) =>
      '${t.month}/${t.day} ${t.hour}:${t.minute.toString().padLeft(2, '0')}';
  @override
  String get aiStopped => '(stopped)';
  @override
  String get aiBookEmpty =>
      'Ask about the plot or characters, or get an outline. Answers use only what you have read, no spoilers';
  @override
  String get aiShelfEmpty =>
      'Ask how to organise your shelf and tags, what the public library has, or get an analysis of your notes and reading habits';
  @override
  List<String> get aiBookQuick => const [
    'Story so far',
    'Outline so far',
    'Main characters',
    'This chapter',
    'Foreshadowing',
  ];
  @override
  List<String> get aiShelfQuick => const [
    'Organise my shelf',
    'My reading taste',
    'Sum up my notes',
    'What to read next',
    'My reading habits',
  ];
  @override
  List<String> get aiBookQuickPrompts => const [
    'Summarise the main plot so far in a few paragraphs to refresh my memory.',
    'Outline the story so far, chapter by chapter.',
    'List the main characters so far, who they are and how they relate.',
    'Summarise the current chapter.',
    'What foreshadowing or open questions are there so far? (No spoilers.)',
  ];
  @override
  List<String> get aiShelfQuickPrompts => const [
    'Look at my shelf and design clearer categories and tags, saying which books get which tags.',
    'Based on my shelf, finished books and reading time, analyse my reading taste.',
    'Summarise my recent notes into a few themes and point out ideas worth revisiting.',
    'From the unread or half-read books on my shelf, recommend what to read next and why.',
    'Based on my reading records, describe my recent reading habits and give some suggestions.',
  ];
  @override
  String get aiSetTitle => 'AI assistant';
  @override
  String get aiProvider => 'Provider';
  @override
  String get aiBaseUrl => 'API address';
  @override
  String get aiModel => 'Model';
  @override
  String get aiKey => 'API key';
  @override
  String get aiKeyHint => 'Paste your API key';
  @override
  String get aiKeySaved => 'Saved on this phone';
  @override
  String get aiTest => 'Test connection';
  @override
  String get aiTesting => 'Testing…';
  @override
  String aiTestOk(String reply) => 'Connected: $reply';
  @override
  String get aiSave => 'Save';
  @override
  String get aiSaved => 'Saved';
  @override
  String get aiIncludeNotes => 'Include full notes';
  @override
  String get aiIncludeNotesHint =>
      'When off, the library assistant only sees how many notes each book has';

  @override
  String get aiSpoilerGuard => 'No spoilers when asking about a book';

  @override
  String get aiSpoilerGuardCost =>
      'Note: without the spoiler guard every question carries a lot of text (up to about 20,000 characters); for long books only the part around the current page is sent. Asking often can use up a lot of AI quota, so keep the guard on for long novels.';

  @override
  String get aiSpoilerGuardHint =>
      'For the selected types, only the part you’ve read is sent and the AI won’t reveal what comes later. Other types send the full text (trimmed if too long) — handy for papers.';
  @override
  String get aiShowFab => 'Show the AI button';
  @override
  String get aiShowFabHint =>
      'Floats over Library, Shelf and Notes; drag it anywhere. When off, open it from the Me tab.';
  @override
  String get aiFormat => 'API format';
  @override
  List<String> get aiFormatNames => const ['OpenAI-compatible', 'Anthropic'];
  @override
  String get aiGuideTitle => 'How to set up a language model';
  @override
  String get aiGuideExample => 'Using DeepSeek as an example';
  @override
  List<String> get aiGuideSteps => const [
    'Open platform.deepseek.com in a browser, sign up and log in.',
    'Top up a small amount, open "API keys", tap "Create API key" and copy the key starting with sk-.',
    'Come back, tap "Add model", choose "DeepSeek" as the provider (address and model are filled in) and paste the key.',
    'Tap "Test connection"; once it says connected, tap "Save". Then ask from the reader menu or the Ai button on Library, Shelf and Notes (the Me tab when the button is off).',
    'You can add more providers or models; they are listed under "Language models". Tap one to make it the default, or switch at the top of the chat window.',
  ];
  @override
  String get aiGuideOthers =>
      'Other providers (Qwen, Doubao, Kimi, GLM, Hunyuan, SiliconFlow, OpenRouter, OpenAI, Gemini, Claude) work the same way: '
      'sign up on their developer platform, get an API key, then add a model, pick the provider and paste the key. The address is filled in for you. '
      'For a service not listed, choose "Other" and follow the notes on that page.';
  @override
  String get aiPrivacyTitle => 'What turning on AI means';
  @override
  String aiPrivacy(String host) =>
      '· The app goes online only when you ask, test the connection or fetch the model list, sending content to your provider (${host.isEmpty ? 'the address you entered' : host}). Nothing is uploaded in the background.\n'
      '· In the reader: the book title, author, the contents and text of the part you have read (about 20,000 characters at most). Unread parts are never sent.\n'
      '· Library assistant: titles, authors, tags, reading status and progress, booklists, reading time, and notes (full text can be turned off above).\n'
      '· Your questions and chat history go to the provider; how it stores and uses them is governed by its privacy policy.\n'
      '· The API key and chat history stay on this phone only: not in backups, not synced.\n'
      '· The provider bills you for usage; Dabei Reading is not involved.';
  @override
  String get aiNeedUrl => 'Enter the address and model first';
  @override
  String get aiManageModels => 'Manage models…';

  @override
  String get aiSwitchModel => 'Switch model';
  @override
  String get aiMyModels => 'Language models';
  @override
  String get aiAddModel => 'Add model';
  @override
  String get aiEditModel => 'Edit model';
  @override
  String get aiNoModels =>
      'No models yet. Follow the guide below to get an API key; it takes a few minutes.';
  @override
  String get aiDefault => 'Default';
  @override
  String get aiEdit => 'Edit';
  @override
  String get aiDelete => 'Delete';
  @override
  String aiDeleteConfirm(String name) =>
      'Delete "$name"? Its API key will be removed from this phone too.';
  @override
  String get aiResetUsage => 'Reset usage';
  @override
  String get aiNoUsage => 'Not used yet · tap to make it the default';
  @override
  String aiUsage(
    int requests,
    String total,
    String input,
    String output,
    bool estimated,
  ) =>
      '$requests ${requests == 1 ? 'question' : 'questions'} · ${estimated ? 'about ' : ''}$total tokens (in $input, out $output)';
  @override
  String get aiModelIncomplete => 'Not finished; tap Edit on the right';
  @override
  String aiUrlAuto(String url) => 'API address: $url (filled in for you)';
  @override
  String get aiUrlChange => 'Change';
  @override
  String get aiCustomUrlHint =>
      'Find the API address in the provider\'s developer docs, usually called base_url, like https://api.example.com/v1 '
      '(without /chat/completions at the end). Most providers use the OpenAI format. Only https is supported.';
  @override
  String aiKeyWhere(String site) => 'Sign in at $site and create an API key.';
  @override
  String get aiModelManual => 'Tap a common model above, or type one';
  @override
  String get aiModelHint =>
      'Not sure? Use the first one. For other models, tap "Get model list" to fetch the provider\'s latest list.';
  @override
  String get aiFetchModels => 'Get model list';
  @override
  String get aiFetchingModels => 'Fetching…';
  @override
  String aiFetchedModels(int n) => '$n models from the provider; tap to choose';
  @override
  String get aiFetchedNone =>
      'The provider returned no models; type the model name';
  @override
  String get aiFetchNeedKey => 'Enter the API key first';
  @override
  String get aiModelSearch => 'Search models';

  @override
  String get aiImageModels => 'Vision models';
  @override
  String get aiImageModelsHint =>
      'Used by the “AI art” note card to turn your photo into an illustration. The app sets the text and the “Dabei Reader” mark on top.';
  @override
  String get aiNoImageModels =>
      'No vision model yet. Follow the guide below to get an API key; it only takes a few minutes.';
  @override
  String get aiAddImageModel => 'Add vision model';
  @override
  String get aiEditImageModel => 'Edit vision model';
  @override
  String aiImageUsage(int n) => '$n images';
  @override
  String get aiImageModelHint =>
      'Use a model you have enabled in the provider’s console; if unsure, pick the first one. Images are billed per picture. After saving, tap “Create” on a note card to try one.';
  @override
  String get aiImageGuideTitle => 'How to set up a vision model';
  @override
  String get aiImageGuideArk => 'Volcano Ark (Doubao Seedream)';
  @override
  List<String> get aiImageGuideArkSteps => const [
    'Open console.volcengine.com/ark in a browser, sign up and sign in, and complete identity verification.',
    'Under “Activation”, find a Doubao-Seedream image model (for example Seedream 5.0 Pro) and enable it. New accounts usually get a free quota; after that it is billed per image. Skip models marked as retiring or retired.',
    'Under “API Key management”, create an API key and copy it.',
    'Come back, tap “Add vision model”, choose “火山方舟 · 豆包 Seedream” and paste the key. Pick the model you enabled; if it isn’t listed, type its Model ID from the console (like doubao-seedream-5-0-pro-260628), then save.',
  ];
  @override
  String get aiImageGuideBailian => 'Alibaba Bailian (Qwen Image Edit)';
  @override
  List<String> get aiImageGuideBailianSteps => const [
    'Open bailian.console.aliyun.com, sign in with an Alibaba Cloud account, enable Bailian and complete verification.',
    'In the model square, find Qwen-Image-Edit and make sure it is available. New accounts usually get a free quota.',
    'Open “API Key” from the avatar menu at the top right, create a key and copy it.',
    'Come back, tap “Add vision model”, choose “阿里百炼 · 千问图像编辑”, paste the key and save.',
  ];
  @override
  String get aiImageGuideCost =>
      'Prices are set by the provider, who bills you directly; Dabei Reader never handles payment. If you set up both, tap one to make it the default.';
  @override
  String aiImagePrivacy(String host) =>
      '· The app only goes online when you tap “Create”: it sends the photo you chose and the style prompt to ${host.isEmpty ? 'the provider you set up' : host}, then downloads the picture. Your note text and book titles are not sent.\n'
      '· The photo and the picture stay on this phone; the old ones are deleted when you replace them.\n'
      '· How the provider stores and uses uploaded photos is governed by its privacy policy.';
  @override
  String get cardAiPhoto => 'Photo';
  @override
  String get cardAiPickPhoto => 'Choose';
  @override
  String get cardAiStyle => 'Style';
  @override
  List<String> get cardAiPresetNames => const [
    'Oil',
    'Watercolor',
    'Ink wash',
    'Hand-drawn',
  ];
  @override
  String get cardAiPrompt => 'Prompt';
  @override
  String get cardAiEditPrompt => 'Edit prompt';
  @override
  String get cardAiPromptReset => 'Reset';
  @override
  String get cardAiGenerate => 'Create';
  @override
  String get cardAiGenerating =>
      'Painting… this takes about half a minute to a minute';
  @override
  String get cardAiNeedPhoto => 'Choose a photo first';
  @override
  String get cardAiNeedArt =>
      'This is just an example: pick a photo and tap "Generate" first';
  @override
  String get cardAiExample => 'Example';
  @override
  String get cardAiNoModel => 'No vision model yet. Set one up first';
  @override
  String get cardAiGoSettings => 'Set up';
  @override
  String get cardAiUploadTitle => 'Send the photo to AI?';
  @override
  String cardAiUploadBody(String who) =>
      'The photo and the style prompt will be sent to $who, and the picture downloaded to this phone. Billed per image by the provider. Your note text is not sent.';
  @override
  String get cardAiUploadOk => 'Send and create';
  @override
  String cardAiFailed(String reason) => 'Couldn’t create it: $reason';
  @override
  String get cardAiDone => 'Done';

  // ---------------- Tablet layout ----------------
  @override
  String get sideLibrary => 'Public domain';
  @override
  String get sideShelf => 'My shelf';
  @override
  String get sidePapers => 'My papers';

  @override
  String get shelfNoPapers =>
      'No papers yet. Choose “Paper” when importing a PDF, or change the resource type in the book details.';

  @override
  String get shelfNoBooks => 'Only papers so far; find them under My papers.';

  @override
  String get sideNotes => 'My notes';
  @override
  String get sideStates => 'Status';
  @override
  String get sideAll => 'All';
  @override
  String get sideReading => 'Reading';
  @override
  String get sideUnread => 'Unread';
  @override
  String get sideDone => 'Finished';
  @override
  String get sideTags => 'Tags';
  @override
  String get sideBookTags => 'Book tags';
  @override
  String get sideNoteTags => 'Note tags';
  @override
  String get sideNoTags => 'No tags in use yet';
  @override
  String get sideCollapse => 'Collapse sidebar';
  @override
  String get sideExpand => 'Expand sidebar';
  @override
  String get sideTagHint => 'Long-press a tag to rename or delete it';
  @override
  String get tagRename => 'Rename';
  @override
  String get tagDelete => 'Delete tag';
  @override
  String get tagRenameTitle => 'Rename tag';
  @override
  String get tagRenameHint => 'Renaming to an existing tag merges the two';
  @override
  String tagDeleteTitle(String tag) => 'Delete the tag “$tag”?';
  @override
  String tagDeleteBooks(int n) =>
      'The tag will be removed from $n ${n == 1 ? 'book' : 'books'}. The books stay.';
  @override
  String get tagDeleteNotes =>
      'The category will be removed from every note that uses it. The notes stay.';
  @override
  String tagUpdatedBooks(int n) => 'Updated $n ${n == 1 ? 'book' : 'books'}';
  @override
  String tagUpdatedNotes(int n) => 'Updated $n ${n == 1 ? 'note' : 'notes'}';
  @override
  String get tagPresetLocked =>
      'The four built-in note categories can’t be renamed or deleted';
  @override
  String get catTablet => 'Tablet layout';
  @override
  String get catTabletSummary => 'Sidebar items, where the AI panel opens';
  @override
  String get setSidebarOpen => 'Expand the sidebar';
  @override
  String get setSidebarOpenHint =>
      'When collapsed only a narrow strip of icons is left. The button at the top of the sidebar does the same';
  @override
  String get setSidebarItems => 'Sidebar items';
  @override
  String get setSidebarItemsHint =>
      'Tick the items to show; drag the handle on the right to reorder';
  @override
  String get sideGroupPages => 'Pages';
  @override
  String get setAiDock => 'AI panel';
  @override
  List<String> get aiDockNames => const ['Between the columns', 'On the right'];
  @override
  String get setAiDockHint =>
      'On a tablet the AI panel stays open beside the page instead of sliding up from the bottom';
  @override
  String get aiCloseDock => 'Close the panel';
  @override
  String get hiddenList => 'Hidden list';
  @override
  String get hiddenSummaryLocked => 'Password required';
  @override
  String get hiddenSummaryNew =>
      'Set a password; books you put here won’t show in your library or notes';
  @override
  String get hiddenSetTitle => 'Set a password for the hidden list';
  @override
  String get hiddenNewTitle => 'Set a new password';
  @override
  String get hiddenSetHint =>
      'The password stays on this phone; set it again on a new phone. If you forget it, verify with Face ID, fingerprint or your screen lock passcode to reset it.';
  @override
  String get hiddenSetHintNoAuth =>
      'The password stays on this phone; set it again on a new phone. This phone has no screen lock, so a forgotten password can’t be reset. Keep it safe.';
  @override
  String get hiddenPassword => 'Password';
  @override
  String get hiddenPasswordAgain => 'Enter it again';
  @override
  String get hiddenPasswordMismatch => 'The two entries don’t match';
  @override
  String get hiddenWrong => 'Wrong password';
  @override
  String get hiddenUnlock => 'Open';
  @override
  String get hiddenLockedHint => 'Enter the password to open the hidden list';
  @override
  String get hiddenForgot => 'Forgot password';
  @override
  String get hiddenForgotReason =>
      'Verify it’s you to reset the hidden list password';
  @override
  String get hiddenNoDeviceAuth =>
      'This phone has no screen lock (or the system doesn’t support it), so it can’t verify you. Set a screen lock first.';
  @override
  String get hiddenBioReason => 'Open the hidden list';
  @override
  String get hiddenUseBio => 'Unlock with Face ID / fingerprint';
  @override
  String get hiddenBioNone =>
      'No face or fingerprint is enrolled on this phone';
  @override
  String get hiddenChangePassword => 'Change password';
  @override
  String get hiddenPasswordChanged => 'Password changed';
  @override
  String get hiddenTabBooks => 'Books';
  @override
  String get hiddenTabNotes => 'Notes';
  @override
  String get hiddenEmpty =>
      'No books here yet.\nTap the top right to add books from your library, or long-press a book in the library and choose “Add to booklist”.';
  @override
  String get hiddenNotesEmpty => 'No notes in hidden books yet';
  @override
  String hiddenAdded(int n) => n == 1
      ? 'Moved 1 book to the hidden list; it no longer shows in your library'
      : 'Moved $n books to the hidden list; they no longer show in your library';
  @override
  String get hiddenRemove => 'Remove from hidden list (back to library)';
  @override
  String get hiddenExportNotes => 'Export these notes';
  @override
  String get hiddenNote => 'In the hidden list';
  @override
  String get setWriting => 'Writing';
  @override
  String get writingHorizontal => 'Horizontal';
  @override
  String get writingVertical => 'Vertical';
  @override
  String get setDirection => 'Page direction';
  @override
  String get directionLtr => 'L→R';
  @override
  String get directionRtl => 'R←L';
  @override
  String get directionLtrFull => 'Left to right (next page on the right)';
  @override
  String get directionRtlFull => 'Right to left (next page on the left)';
  @override
  String get verticalNoScroll =>
      'Vertical text can’t scroll up and down; pages slide instead';
  @override
  String get pdfDirectionSideways =>
      'Page direction only applies to sideways paging and sideways scrolling';
  @override
  String get pdfSelectScanned =>
      'This page has no text layer (it’s a scanned image). Use the box tool to clip it';
}

const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

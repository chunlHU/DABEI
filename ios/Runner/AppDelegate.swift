import Flutter
import Photos
import PhotosUI
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var importChannel: ImportChannelIOS?
  private var readerChannel: ReaderChannelIOS?
  private var platformChannel: PlatformChannelIOS?
  private var shareChannel: ShareChannelIOS?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    AppDelegate.excludeAppDataFromBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// 书、笔记、录音、数据库都放在 Library/Application Support 里：整个文件夹不进 iCloud 备份
  /// （和安卓关掉系统备份一样）
  private static func excludeAppDataFromBackup() {
    let fm = FileManager.default
    guard var url = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return
    }
    try? fm.createDirectory(at: url, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? url.setResourceValues(values)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registry = engineBridge.pluginRegistry
    // 导入书：文件选择器、"用其他应用打开"；选头像图片、备份文件、字体文件
    if let registrar = registry.registrar(forPlugin: "DabeiImportChannel") {
      let channel = ImportChannelIOS(messenger: registrar.messenger())
      registrar.addSceneDelegate(channel)
      importChannel = channel
    }
    // 阅读页：屏幕常亮、电量、打开本 App 的系统设置（iOS 不能用音量键翻页）
    if let registrar = registry.registrar(forPlugin: "DabeiReaderChannel") {
      readerChannel = ReaderChannelIOS(messenger: registrar.messenger())
    }
    // 剩余空间（导入前检查）
    if let registrar = registry.registrar(forPlugin: "DabeiPlatformChannel") {
      platformChannel = PlatformChannelIOS(messenger: registrar.messenger())
    }
    // 保存和分享：系统分享面板、存图到相册、打开网址
    if let registrar = registry.registrar(forPlugin: "DabeiShareChannel") {
      shareChannel = ShareChannelIOS(messenger: registrar.messenger())
    }
  }
}

// MARK: - 导入

/// 书籍导入（Dart 侧见 lib/platform/import_channel.dart）：
/// - pickFiles：系统文件选择器（可多选），选中的文件复制到 App 的临时文件夹，返回本地路径
/// - takePendingUris / incomingUris：从"文件"、微信、隔空投送等"用其他应用打开"进来的文件
/// - pickImage(path)：系统照片选择器，选的图片存成 JPEG 写到 path（头像、书架语录背景）
/// - pickBackup / pickFont：文件选择器选一个 zip（从备份恢复）或字体文件（添加字体），
///   同样复制到临时文件夹，返回本地路径；取消时为 nil
final class ImportChannelIOS: NSObject, FlutterSceneLifeCycleDelegate, UIDocumentPickerDelegate,
  PHPickerViewControllerDelegate
{
  private let channel: FlutterMethodChannel
  private var pending: [String] = []
  private var dartReady = false
  private var pickResult: FlutterResult?
  /// 这次文件选择器是不是只选一个（pickBackup、pickFont）：结果给一个路径，而不是一组
  private var pickSingle = false
  private var imageResult: FlutterResult?
  private var imagePath: String?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dabeidushu/import", binaryMessenger: messenger)
    super.init()
    ImportChannelIOS.cleanOldTemp()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "pickFiles":
      // 任何文件都能选（TXT、EPUB、MOBI、AZW3、PDF、zip），格式在 App 里判断
      presentPicker([UTType.data], single: false, result)
    case "pickBackup":
      presentPicker([UTType.zip], single: true, result)
    case "pickFont":
      // 字体类型包括 TTF、OTF（和 TTC，App 里会提示不支持）
      presentPicker([UTType.font], single: true, result)
    case "takePendingUris":
      dartReady = true
      result(pending)
      pending = []
    case "pickImage":
      let path = (call.arguments as? [String: Any])?["path"] as? String
      pickImage(path, result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // "用其他应用打开"：冷启动时在连接场景时给，运行中通过 openURLContexts 给
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    let urls = connectionOptions?.urlContexts.map { $0.url } ?? []
    if urls.isEmpty { return false }
    receive(urls)
    return true
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    let urls = URLContexts.map { $0.url }
    if urls.isEmpty { return false }
    receive(urls)
    return true
  }

  private func receive(_ urls: [URL]) {
    let paths = urls.filter { $0.isFileURL }.compactMap { copyToTemp($0, move: false) }
    if paths.isEmpty { return }
    if dartReady {
      channel.invokeMethod("incomingUris", arguments: paths)
    } else {
      pending.append(contentsOf: paths)
    }
  }

  /// 临时文件夹 tmp/import/<随机>/原文件名（保留原文件名：书名从文件名来）
  private func copyToTemp(_ url: URL, move: Bool) -> String? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if scoped { url.stopAccessingSecurityScopedResource() }
    }
    let fm = FileManager.default
    let dir = fm.temporaryDirectory
      .appendingPathComponent("import", isDirectory: true)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    do {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      let dest = dir.appendingPathComponent(url.lastPathComponent)
      if move {
        try fm.moveItem(at: url, to: dest)
      } else {
        try fm.copyItem(at: url, to: dest)
        // 系统放进 Documents/Inbox 的副本用完删掉
        if url.path.contains("/Documents/Inbox/") { try? fm.removeItem(at: url) }
      }
      return dest.path
    } catch {
      return nil
    }
  }

  /// 启动时清掉一小时以前的临时导入文件（导入完已经复制进 App 了）
  private static func cleanOldTemp() {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("import", isDirectory: true)
    guard
      let items = try? fm.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: [.creationDateKey])
    else { return }
    let cutoff = Date().addingTimeInterval(-3600)
    for item in items {
      let created = (try? item.resourceValues(forKeys: [.creationDateKey]))?.creationDate
      if let created = created, created < cutoff { try? fm.removeItem(at: item) }
    }
  }

  private func presentPicker(
    _ types: [UTType], single: Bool, _ result: @escaping FlutterResult
  ) {
    guard pickResult == nil, let top = topViewController() else {
      if single {
        result(nil)
      } else {
        result([String]())
      }
      return
    }
    pickResult = result
    pickSingle = single
    // asCopy：系统先复制一份给 App，原文件不受影响，也不用一直拿着访问权限
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.allowsMultipleSelection = !single
    picker.delegate = self
    top.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let paths = urls.compactMap { copyToTemp($0, move: true) }
    if pickSingle {
      finishPick(paths.first)
    } else {
      finishPick(paths)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if pickSingle {
      finishPick(nil)
    } else {
      finishPick([String]())
    }
  }

  private func finishPick(_ value: Any?) {
    pickResult?(value)
    pickResult = nil
    pickSingle = false
  }

  private func pickImage(_ path: String?, _ result: @escaping FlutterResult) {
    guard let path = path, imageResult == nil, let top = topViewController() else {
      result(false)
      return
    }
    var config = PHPickerConfiguration()
    config.filter = .images
    config.selectionLimit = 1
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    imageResult = result
    imagePath = path
    top.present(picker, animated: true)
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let provider = results.first?.itemProvider,
      provider.canLoadObject(ofClass: UIImage.self),
      let path = imagePath
    else {
      finishImage(false)
      return
    }
    provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
      var ok = false
      if let image = object as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        ok = (try? data.write(to: url)) != nil
      }
      DispatchQueue.main.async { self?.finishImage(ok) }
    }
  }

  private func finishImage(_ ok: Bool) {
    imageResult?(ok)
    imageResult = nil
    imagePath = nil
  }
}

// MARK: - 阅读页

/// 阅读页的系统功能（Dart 侧见 lib/platform/reader_platform.dart）：屏幕常亮、电量、打开本 App 的系统设置。
/// iOS 不允许 App 拦截音量键，所以没有音量键翻页；也没有公开的办法直接打开"朗读内容"设置，
/// 所以没有 openTtsSettings（返回未实现，Dart 侧当作打不开）。
final class ReaderChannelIOS {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dabeidushu/reader", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "setKeepScreenOn":
        UIApplication.shared.isIdleTimerDisabled = (call.arguments as? Bool) ?? false
        result(nil)
      case "battery":
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel < 0 ? -1 : Int((device.batteryLevel * 100).rounded())
        let charging = device.batteryState == .charging || device.batteryState == .full
        result(["level": level, "charging": charging])
      case "openAppSettings":
        openURL(UIApplication.openSettingsURLString, result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

// MARK: - 平台信息

/// 平台信息（Dart 侧见 lib/platform/platform_info.dart）：剩余空间。
/// 跟随系统字重（systemFontWeight）还没做：返回未实现，Dart 侧在 iOS 上也不会调用。
final class PlatformChannelIOS {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dabeidushu/platform", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "freeSpace":
        result(PlatformChannelIOS.freeSpace(call.arguments as? String))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// [path] 所在的存储还剩多少字节；拿不到时为 nil（Dart 侧就不检查）。
  /// 用"重要用途可用空间"：它把系统需要时会清掉的缓存也算进去，和"设置 → 通用 → iPhone 存储空间"
  /// 看到的接近；只看 volumeAvailableCapacity 会比实际能用的小很多，容易误报空间不够。
  /// TODO(iOS): 上架前要在隐私清单（PrivacyInfo.xcprivacy）里声明用了磁盘空间 API，理由 E174.1。
  private static func freeSpace(_ path: String?) -> NSNumber? {
    guard let path = path else { return nil }
    let values = try? URL(fileURLWithPath: path).resourceValues(
      forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    guard let bytes = values?.volumeAvailableCapacityForImportantUsage else { return nil }
    return NSNumber(value: bytes)
  }
}

// MARK: - 保存和分享

/// 保存和分享（Dart 侧见 lib/platform/share_channel.dart）：
/// - save：iOS 没有安卓那样的"下载"文件夹，只把图片（笔记卡片）存进相册；文件返回 nil，
///   Dart 侧在 iOS 上直接用 share 弹分享面板，由用户选"存储到文件"、微信、隔空投送等
/// - share(uri)：系统分享面板，uri 是本地文件路径；面板关掉后才返回（Dart 侧这时再删临时文件）
/// - openUrl：打开 https 网址
/// 翻译还没做（TODO(iOS)），Dart 侧在 iOS 上不会调用。
final class ShareChannelIOS {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dabeidushu/share", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "save":
        let path = args?["path"] as? String ?? ""
        if args?["image"] as? Bool == true {
          ShareChannelIOS.saveImage(path, result)
        } else {
          result(nil)
        }
      case "share":
        ShareChannelIOS.share(args?["uri"] as? String ?? "", result)
      case "openUrl":
        let url = args?["url"] as? String ?? ""
        // 和安卓一样只开 https，不让电话、自定义协议之类的地址从这里打开
        if url.hasPrefix("https://") {
          openURL(url, result)
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 存进相册。只申请"添加照片"权限（看不到相册里已有的照片），第一次存时系统会问一次。
  /// 成功返回 path；用户不允许时返回 denied 错误，Dart 侧提示去设置里打开。
  private static func saveImage(_ path: String, _ result: @escaping FlutterResult) {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path) else {
      result(nil)
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async {
          result(FlutterError(code: "denied", message: "photo library add denied", details: nil))
        }
        return
      }
      PHPhotoLibrary.shared().performChanges({
        _ = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
      }) { ok, _ in
        DispatchQueue.main.async { result(ok ? path : nil) }
      }
    }
  }

  /// 系统分享面板。面板关掉（分享完或取消）后返回是否完成；文件不在、弹不出来时返回 false。
  private static func share(_ path: String, _ result: @escaping FlutterResult) {
    guard FileManager.default.fileExists(atPath: path), let top = topViewController() else {
      result(false)
      return
    }
    let sheet = UIActivityViewController(
      activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
    // 有的操作（比如"存储到文件"里取消）结束后面板还开着，回调可能不止一次：只回第一次
    var replied = false
    sheet.completionWithItemsHandler = { _, completed, _, _ in
      if replied { return }
      replied = true
      result(completed)
    }
    // iPad 上分享面板是浮层，必须指定从哪里弹出，否则会闪退：从屏幕底部中间弹出，不带箭头
    if let popover = sheet.popoverPresentationController {
      let view: UIView = top.view
      popover.sourceView = view
      popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 1, width: 1, height: 1)
      popover.permittedArrowDirections = []
    }
    top.present(sheet, animated: true)
  }
}

/// 现在最上层的界面，弹出文件选择器、分享面板时用
private func topViewController() -> UIViewController? {
  let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
  let windows = scenes.flatMap { $0.windows }
  var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
  while let presented = top?.presentedViewController {
    top = presented
  }
  return top
}

/// 交给系统打开一个地址（网页用 Safari，或接管这个链接的 App；设置页用"设置"），
/// 打开了没有回给 Dart。
private func openURL(_ string: String, _ result: @escaping FlutterResult) {
  guard let url = URL(string: string) else {
    result(false)
    return
  }
  UIApplication.shared.open(url, options: [:]) { ok in
    result(ok)
  }
}

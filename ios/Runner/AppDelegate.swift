import Flutter
import PDFKit
import PhotosUI
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var pdfChannel: PdfChannel?
  private var importChannel: ImportChannelIOS?
  private var readerChannel: ReaderChannelIOS?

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
    // PDF 简化版：用 iOS 自带的 PDFKit 渲染页面，不引入第三方库
    if let registrar = registry.registrar(forPlugin: "DabeiPdfChannel") {
      pdfChannel = PdfChannel(messenger: registrar.messenger())
    }
    // 导入书：文件选择器、"用其他应用打开"；选头像图片
    if let registrar = registry.registrar(forPlugin: "DabeiImportChannel") {
      let channel = ImportChannelIOS(messenger: registrar.messenger())
      registrar.addSceneDelegate(channel)
      importChannel = channel
    }
    // 阅读页：屏幕常亮、电量（iOS 不能用音量键翻页）
    if let registrar = registry.registrar(forPlugin: "DabeiReaderChannel") {
      readerChannel = ReaderChannelIOS(messenger: registrar.messenger())
    }
  }
}

// MARK: - 导入

/// 书籍导入（Dart 侧见 lib/platform/import_channel.dart）：
/// - pickFiles：系统文件选择器（可多选），选中的文件复制到 App 的临时文件夹，返回本地路径
/// - takePendingUris / incomingUris：从"文件"、微信、隔空投送等"用其他应用打开"进来的文件
/// - pickImage(path)：系统照片选择器，选的图片存成 JPEG 写到 path（头像、书架语录背景）
final class ImportChannelIOS: NSObject, FlutterSceneLifeCycleDelegate, UIDocumentPickerDelegate,
  PHPickerViewControllerDelegate
{
  private let channel: FlutterMethodChannel
  private var pending: [String] = []
  private var dartReady = false
  private var pickResult: FlutterResult?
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
      pickFiles(result)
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

  private func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  private func pickFiles(_ result: @escaping FlutterResult) {
    guard pickResult == nil, let top = topController() else {
      result([String]())
      return
    }
    pickResult = result
    // 任何文件都能选（TXT、EPUB、MOBI、AZW3、PDF），格式在 App 里判断
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.data], asCopy: true)
    picker.allowsMultipleSelection = true
    picker.delegate = self
    top.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let paths = urls.compactMap { copyToTemp($0, move: true) }
    pickResult?(paths)
    pickResult = nil
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pickResult?([String]())
    pickResult = nil
  }

  private func pickImage(_ path: String?, _ result: @escaping FlutterResult) {
    guard let path = path, imageResult == nil, let top = topController() else {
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

/// 阅读页的系统功能（Dart 侧见 lib/platform/reader_platform.dart）：屏幕常亮、电量。
/// iOS 不允许 App 拦截音量键，所以没有音量键翻页。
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
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

// MARK: - PDF

/// PDF 打开、渲染（Dart 侧见 lib/platform/pdf_channel.dart，安卓见 PdfChannel.kt）。
/// open(path) → {id, widths, heights}；render(id, page, width) → {width, height, pixels(RGBA)}；close(id)。
/// 所有操作在同一个后台队列里排队做（PDFDocument 不是线程安全的），不卡界面。
final class PdfChannel {
  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "com.dabeidushu.pdf")
  private var docs: [Int: PDFDocument] = [:]
  private var nextId = 1

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dabeidushu/pdf", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      let args = call.arguments as? [String: Any] ?? [:]
      self.queue.async {
        let reply: Any?
        switch call.method {
        case "open":
          reply = self.open(args["path"] as? String)
        case "render":
          reply = self.render(
            args["id"] as? Int ?? 0,
            args["page"] as? Int ?? 0,
            args["width"] as? Int ?? 1080
          )
        case "close":
          self.docs.removeValue(forKey: args["id"] as? Int ?? 0)
          reply = nil
        // TODO(iOS): renderRegion（卡片阅读只画页面上的一块）；没实现时 Dart 侧整页渲染后裁出来
        default:
          reply = FlutterMethodNotImplemented
        }
        DispatchQueue.main.async { result(reply) }
      }
    }
  }

  private func open(_ path: String?) -> Any {
    guard let path = path, let doc = PDFDocument(url: URL(fileURLWithPath: path)) else {
      return FlutterError(code: "broken", message: "cannot open", details: nil)
    }
    if doc.isLocked {
      return FlutterError(code: "password", message: "locked", details: nil)
    }
    var widths: [Double] = []
    var heights: [Double] = []
    for i in 0..<doc.pageCount {
      let box = doc.page(at: i)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 1, height: 1)
      widths.append(Double(box.width))
      heights.append(Double(box.height))
    }
    let id = nextId
    nextId += 1
    docs[id] = doc
    return ["id": id, "widths": widths, "heights": heights]
  }

  private func render(_ id: Int, _ index: Int, _ width: Int) -> Any {
    guard let page = docs[id]?.page(at: index) else {
      return FlutterError(code: "broken", message: "no page", details: nil)
    }
    let box = page.bounds(for: .mediaBox)
    let pw = max(box.width, 1)
    let ph = max(box.height, 1)
    let w = max(16, min(4096, width))
    let h = max(16, min(8192, Int((CGFloat(w) * ph / pw).rounded())))
    let bytesPerRow = w * 4
    var pixels = [UInt8](repeating: 255, count: bytesPerRow * h)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress,
          width: w,
          height: h,
          bitsPerComponent: 8,
          bytesPerRow: bytesPerRow,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
      else { return false }
      // 白底，再按比例画这一页
      ctx.setFillColor(UIColor.white.cgColor)
      ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
      ctx.scaleBy(x: CGFloat(w) / pw, y: CGFloat(h) / ph)
      page.draw(with: .mediaBox, to: ctx)
      return true
    }
    if !drawn {
      return FlutterError(code: "broken", message: "no context", details: nil)
    }
    return [
      "width": w,
      "height": h,
      "pixels": FlutterStandardTypedData(bytes: Data(pixels)),
    ]
  }
}

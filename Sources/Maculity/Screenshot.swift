import ScreenCaptureKit
import SwiftUI

enum CaptureAccess {
  static func denied(_ error: Error) -> Bool {
    let ns = error as NSError
    return ns.domain == SCStreamErrorDomain && ns.code == SCStreamError.Code.userDeclined.rawValue
  }

  @MainActor static func openSettings() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
  }

  @MainActor static func explain() {
    let alert = NSAlert()
    alert.messageText = "Maculity 需要录屏权限才能截图"
    alert.informativeText = """
      在「隐私与安全」→「录屏与系统录音」中允许 Maculity 录屏，然后退出并重新打开应用。

      如果已经开启，请确认授权的是当前版本。可用添加按钮，按 ⌘⇧G 输入以下路径：
      \(Bundle.main.bundlePath)
      """
    alert.addButton(withTitle: "打开系统设置")
    alert.addButton(withTitle: "取消")
    NSApp.activate()
    if alert.runModal() == .alertFirstButtonReturn { openSettings() }
  }
}

@MainActor final class ScreenshotTool: MaculityTool {
  let id = "screenshot", name = "截图", icon = "camera.viewfinder"
  let shortcuts = [
    Shortcut(id: "screenshot", name: "截图", key: .init(1, [.command, .shift], "S"), global: true)
  ]
  var panel: Panel?
  private(set) var scrollOutline: NSPanel?
  var session: Task<Void, Never>?
  var filter: SCContentFilter?
  var targets = WindowTargets(frontToBack: [], display: .zero)
  var screenFrame = NSRect.zero
  var scale: CGFloat = 1
  var parts: [CGImage] = []
  var status = NSTextField(labelWithString: "")
  var pins: [NSPanel] = []
  func pin(_ image: CGImage, at rect: NSRect) {
    stop()
    let p = NSPanel(
      contentRect: rect.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY),
      styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered,
      defer: false)
    p.title = "Maculity · 贴图"
    p.level = .floating
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    let view = NSImageView(image: NSImage(cgImage: image, size: rect.size))
    view.imageScaling = .scaleProportionallyUpOrDown
    p.contentView = view
    p.contentAspectRatio = rect.size
    p.orderFrontRegardless()
    pins.removeAll { !$0.isVisible }
    pins.append(p)
  }
  func start() {}
  func stop() {
    session?.cancel()
    session = nil
    hideOutline()
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    filter = nil
    parts = []
  }
  func reset() { stop() }
  func handle(_ action: String) -> Bool { false }
  func makeContentView() -> AnyView { AnyView(EmptyView()) }
  func makeSettingsView() -> AnyView { AnyView(ShotPreferences()) }
  func launch() {
    if panel != nil || session != nil {
      stop()
      return
    }
    PanelManager.shared.hide()
    guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
      CaptureAccess.explain()
      return
    }
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }),
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    else { return }
    screenFrame = screen.frame
    scale = screen.backingScaleFactor
    session = Task {
      do {
        try await Task.sleep(for: .milliseconds(180))
        let available = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let display = available.displays.first(where: { $0.displayID == number.uint32Value })
        else { throw CocoaError(.fileReadUnknown) }
        let own = available.applications.filter {
          $0.processID == ProcessInfo.processInfo.processIdentifier
        }
        filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let eligible = available.windows.filter {
          $0.windowLayer == 0
            && $0.owningApplication?.processID != ProcessInfo.processInfo.processIdentifier
        }
        targets = .current(display: display.frame, eligible: Set(eligible.map(\.windowID)))
        let image = try await capture(CGRect(origin: .zero, size: screen.frame.size))
        try Task.checkCancellation()
        edit(image)
      } catch {
        guard !Task.isCancelled else { return }
        if CaptureAccess.denied(error) {
          stop()
          CaptureAccess.explain()
        } else {
          fail("无法截图。\n" + error.localizedDescription)
        }
      }
    }
  }
  func capture(_ rect: CGRect) async throws -> CGImage {
    guard let filter else { throw CancellationError() }
    let config = SCStreamConfiguration()
    config.sourceRect = CGRect(
      x: rect.minX, y: screenFrame.height - rect.maxY, width: rect.width, height: rect.height)
    config.width = Int(rect.width * scale)
    config.height = Int(rect.height * scale)
    config.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
  }
  func fail(_ message: String) {
    stop()
    let alert = NSAlert()
    alert.messageText = message
    alert.runModal()
  }
  func window(_ frame: NSRect) -> Panel {
    panel?.orderOut(nil)
    let p = Panel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    p.level = .screenSaver
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    p.hidesOnDeactivate = false
    p.hasShadow = false
    p.isOpaque = false
    p.backgroundColor = .clear
    panel = p
    return p
  }
  func edit(_ image: CGImage, long: Bool = false) {
    let p = window(screenFrame)
    let canvas = ShotCanvas(
      frame: NSRect(origin: .zero, size: screenFrame.size), image: image, owner: self, long: long)
    p.acceptsMouseMovedEvents = true
    p.contentView = canvas
    p.makeKeyAndOrderFront(nil)
    p.makeFirstResponder(canvas)
    canvas.preview(at: p.mouseLocationOutsideOfEventStream)
  }
  func showOutline(_ rect: NSRect) {
    hideOutline()
    let outline = NSPanel(
      contentRect: screenFrame, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    outline.level = .screenSaver
    outline.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    outline.hidesOnDeactivate = false
    outline.ignoresMouseEvents = true
    outline.hasShadow = false
    outline.isOpaque = false
    outline.backgroundColor = .clear
    outline.contentView = ScrollOverlay(size: screenFrame.size, selection: rect)
    scrollOutline = outline
    outline.orderFrontRegardless()
  }

  private func hideOutline() {
    scrollOutline?.orderOut(nil)
    scrollOutline = nil
  }

  func progressBanner() -> NSGlassEffectView {
    let bar = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: 350, height: 40))
    bar.cornerRadius = 14
    let content = NSView(frame: bar.bounds)
    bar.contentView = content
    let done = ShotButtons.make("完成", target: self, action: #selector(finish))
    let cancel = ShotButtons.make("取消", target: self, action: #selector(cancel))
    status.lineBreakMode = .byTruncatingTail
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    for view in [status, done, cancel] {
      view.translatesAutoresizingMaskIntoConstraints = false
      content.addSubview(view)
      view.centerYAnchor.constraint(equalTo: content.centerYAnchor).isActive = true
    }
    NSLayoutConstraint.activate([
      status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
      done.leadingAnchor.constraint(equalTo: status.trailingAnchor, constant: 8),
      cancel.leadingAnchor.constraint(equalTo: done.trailingAnchor, constant: 4),
      cancel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
    ])
    return bar
  }

  func scroll(_ rect: NSRect, first: CGImage) {
    showOutline(rect)

    session?.cancel()
    status.stringValue = "在原区域缓慢向下滚动 · 再按截图键取消"
    let bar = progressBanner()
    let box = NSRect(
      x: screenFrame.midX - bar.frame.width / 2, y: screenFrame.maxY - 52 - bar.frame.height,
      width: bar.frame.width, height: bar.frame.height)
    let p = window(box)
    p.isMovableByWindowBackground = true
    p.contentView = bar
    p.orderFrontRegardless()
    parts = [first]
    session = Task {
      var previous = Stitch.signature(first)
      var progress = ScrollProgress(width: first.width, height: first.height)
      do {
        while !Task.isCancelled && progress.height < progress.limit {
          try await Task.sleep(for: .milliseconds(450))
          let image = try await capture(rect)
          try Task.checkCancellation()
          let sig = Stitch.signature(image)
          let old = previous
          let delta = await Task.detached(priority: .userInitiated) {
            Stitch.forwardDelta(old, sig)
          }.value
          try Task.checkCancellation()
          switch progress.advance(delta: delta, frameHeight: image.height) {
          case .retry: continue
          case .idle:
            status.stringValue = "已截取 \(progress.height) px · 可继续滚动或完成"
          case .mismatch:
            status.stringValue = "重叠不足 · 请稍向上滚动或完成已有部分"
          case .limit: break
          case .append(let rows):
            guard
              let bottom = image.cropping(
                to: CGRect(x: 0, y: rows.lowerBound, width: image.width, height: rows.count)),
              let strip = Stitch.join([bottom])
            else { throw CocoaError(.fileReadUnknown) }
            parts.append(strip)
            previous = sig
            status.stringValue = "已拼接至 \(progress.height) px · 继续向下滚动"
          }
        }
        if !Task.isCancelled { status.stringValue = "已达 \(progress.limit) px 上限 · 请点击完成" }
      } catch { if !Task.isCancelled { status.stringValue = "采集已停止，可完成已截取的部分" } }
    }
  }
  @objc func finish() {
    session?.cancel()
    session = nil
    hideOutline()
    guard let result = Stitch.join(parts) else {
      fail("无法生成长截图")
      return
    }
    parts = []
    edit(result, long: true)
  }
  @objc func cancel() { stop() }
}
struct ShotPreferences: View {
  var body: some View {
    Form {
      Section("区域截图") {
        Text("在快捷键设置中配置截图键。单击选择窗口，拖动自由框选，按回车复制，⌘S 保存，⌘Z 撤销，Esc 取消。")
        TimelineView(.periodic(from: .now, by: 2)) { _ in
          Text(CGPreflightScreenCaptureAccess() ? "录屏权限已开启" : "当前进程尚未获得录屏权限。授权后请重新打开 Maculity。")
        }
        Button("打开录屏权限设置") { CaptureAccess.openSettings() }
        Button("在访达中显示当前应用") {
          NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
      }
      Section("长截图") {
        Text("仅框选可滚动的内容，避开固定栏。点击长截图后，在原窗口缓慢向下滚动，每次保留至少一半重叠。等待高度更新后再继续。点击完成后可标注、保存或复制。")
      }
    }.formStyle(.grouped)
  }
}

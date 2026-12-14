import ServiceManagement
import SwiftUI

@MainActor protocol MaculityTool: AnyObject {
  var id: String { get }
  var name: String { get }
  var icon: String { get }
  var shortcuts: [Shortcut] { get }
  func launch()
  func start()
  func stop()
  func reset()
  func handle(_ action: String) -> Bool
  func makeContentView() -> AnyView
  func makeSettingsView() -> AnyView
}
extension MaculityTool { func launch() { PanelManager.shared.show(self) } }
final class Panel: NSPanel { override var canBecomeKey: Bool { true } }
// Keep the shadow inside a transparent margin so AppKit never shadows a rectangular window.
final class PanelSurface: NSView {
  static let inset: CGFloat = 24
  static let radius: CGFloat = 24
  let clip = NSView()
  let glass = NSGlassEffectView()

  init(frame: NSRect, content: AnyView) {
    super.init(frame: frame)
    wantsLayer = true
    clip.wantsLayer = true
    clip.layer?.cornerRadius = Self.radius
    clip.layer?.cornerCurve = .continuous
    clip.layer?.masksToBounds = true
    addSubview(clip)
    glass.cornerRadius = Self.radius
    clip.addSubview(glass)
    let host = NSHostingView(rootView: content)
    host.sizingOptions = []
    host.autoresizingMask = [.width, .height]
    glass.contentView = host
    updateFrames()
  }

  required init?(coder: NSCoder) { nil }

  override func layout() {
    super.layout()
    updateFrames()
  }

  private func updateFrames() {
    let box = bounds.insetBy(dx: Self.inset, dy: Self.inset)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    clip.frame = box
    glass.frame = clip.bounds
    glass.contentView?.frame = glass.bounds
    layer?.shadowColor = NSColor.black.cgColor
    layer?.shadowOpacity = 0.22
    layer?.shadowRadius = 8
    layer?.shadowOffset = CGSize(width: 0, height: -3)
    layer?.shadowPath = CGPath(
      roundedRect: box, cornerWidth: Self.radius, cornerHeight: Self.radius, transform: nil)
    CATransaction.commit()
  }
}

@MainActor final class PanelManager: NSObject, NSWindowDelegate {
  static let shared = PanelManager()
  let panel = Panel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  var current: MaculityTool?
  override init() {
    super.init()
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.hidesOnDeactivate = false
    panel.delegate = self
  }
  func resize(_ wide: Bool) {
    let r =
      (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?
      .visibleFrame ?? .zero
    let w = min(r.width - 20, wide ? 980 : 680)
    let h = min(r.height - 20, 460)
    let visible = NSRect(
      x: r.midX - w / 2, y: r.midY - h / 2 + (r.height - h) * 0.1, width: w, height: h)
    panel.setFrame(
      visible.insetBy(dx: -PanelSurface.inset, dy: -PanelSurface.inset),
      display: true,
      animate: panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
  }
  func show(_ t: MaculityTool) {
    if panel.isVisible && current?.id == t.id {
      hide()
      return
    }
    current = t
    t.reset()
    resize(false)
    installContent(t.makeContentView())
    panel.makeKeyAndOrderFront(nil)
  }
  func installContent(_ content: AnyView) {
    panel.contentView = PanelSurface(
      frame: NSRect(origin: .zero, size: panel.frame.size), content: content)
  }
  func hide() {
    guard current != nil else { return }
    current = nil
    panel.orderOut(nil)
    panel.contentView = nil
  }
  func windowDidResignKey(_ notification: Notification) {
    if panel.isVisible && panel.attachedSheet == nil { hide() }
  }
}
@MainActor @Observable final class ToolRegistry {
  var page: String? = NSPasteboard.general.accessBehavior != .alwaysAllow ? "clipboard" : "general"
  var login = SMAppService.mainApp.status == .enabled
  var issue = ""
  var tools: [MaculityTool] = []
  var disabled: Set<String> = []
  func register(_ t: MaculityTool) {
    tools.append(t)
    enable(t, !UserDefaults.standard.bool(forKey: "off." + t.id))
    Keys.shared.load(tools.flatMap(\.shortcuts))
  }
  func enable(_ t: MaculityTool, _ on: Bool) {
    UserDefaults.standard.set(!on, forKey: "off." + t.id)
    if on {
      disabled.remove(t.id)
      t.start()
    } else {
      disabled.insert(t.id)
      t.stop()
      if PanelManager.shared.current?.id == t.id { PanelManager.shared.hide() }
    }
    Keys.shared.refresh()
  }
  func launch(_ id: String) {
    if let t = tools.first(where: { $0.id == id }), !disabled.contains(id) {
      t.launch()
    }
  }
}
struct SettingsView: View {
  @Bindable var registry: ToolRegistry
  var body: some View {
    NavigationSplitView {
      List(selection: $registry.page) {
        Label("通用", systemImage: "gear").tag("general")
        Label("快捷键", systemImage: "keyboard").tag("keys")
        ForEach(registry.tools, id: \.id) { t in Label(t.name, systemImage: t.icon).tag(t.id) }
      }.navigationSplitViewColumnWidth(155)
    } detail: {
      if registry.page == "general" {
        Form {
          Toggle("登录时启动", isOn: $registry.login).onChange(of: registry.login) { _, v in
            do {
              if v {
                try SMAppService.mainApp.register()
              } else {
                try SMAppService.mainApp.unregister()
              }
            } catch { registry.issue = error.localizedDescription }
          }
          Text(registry.issue)
          ForEach(registry.tools, id: \.id) { t in
            Toggle(
              t.name,
              isOn: Binding(
                get: { !registry.disabled.contains(t.id) }, set: { registry.enable(t, $0) }))
          }
        }.formStyle(.grouped)
      } else if registry.page == "keys" {
        KeySettings()
      } else if let t = registry.tools.first(where: { $0.id == registry.page }) {
        t.makeSettingsView()
      }
    }
  }
}
@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
  let registry = ToolRegistry()
  let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var settings: NSWindow!
  var monitor: Any?
  var history: History!
  func applicationDidFinishLaunching(_ notification: Notification) {
    do { history = try History() } catch {
      NSAlert(error: error).runModal()
      NSApp.terminate(nil)
      return
    }
    let bar = NSMenu()
    let appItem = NSMenuItem()
    bar.addItem(appItem)
    appItem.submenu = NSMenu()
    let edit = NSMenu(title: "编辑")
    for (name, action, key) in [
      ("复制", "copy:", "c"), ("剪切", "cut:", "x"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a"),
      ("撤销", "undo:", "z"),
    ] {
      edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
    }
    let root = NSMenuItem()
    bar.addItem(root)
    root.submenu = edit
    NSApp.mainMenu = bar
    registry.register(Clipboard(history))
    registry.register(ScreenshotTool())
    Keys.shared.trigger = registry.launch
    let icon = Bundle.main.url(forResource: "MenuToolbox", withExtension: "svg")
      .flatMap { NSImage(contentsOf: $0) }
      ?? NSImage(systemSymbolName: "wrench.and.screwdriver", accessibilityDescription: "Maculity")
    icon?.isTemplate = true
    icon?.accessibilityDescription = "Maculity"
    status.button?.image = icon
    let menu = NSMenu()
    menu.delegate = self
    status.menu = menu
    settings = NSWindow(
      contentViewController: NSHostingController(
        rootView: SettingsView(registry: registry).frame(width: 690, height: 530)))
    settings.title = "Maculity"
    settings.isReleasedWhenClosed = false
    settings.center()
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      let k = BindingKey(e)
      let keys = Keys.shared
      let p = PanelManager.shared
      if e.window === self?.settings, let id = keys.recording {
        keys.set(id, k)
        return nil
      }
      guard e.window === p.panel, let t = p.current else { return e }
      if k.matches(.init(8, .command, "C")) {
        let before = NSPasteboard.general.changeCount
        if NSApp.sendAction(NSSelectorFromString("copy:"), to: nil, from: nil) {
          if let clipboard = t as? Clipboard, before != clipboard.h.board.changeCount {
            clipboard.h.poll(internalCopy: true)
          }
          return nil
        }
      }
      if let s = t.shortcuts.first(where: { !$0.global && keys.values[$0.id]?.matches(k) == true }),
        t.handle(s.id)
      {
        return nil
      }
      return e
    }
    if history.board.accessBehavior != .alwaysAllow || !Keys.shared.issue.isEmpty { openSettings() }
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    for t in registry.tools where !registry.disabled.contains(t.id) {
      let item = menu.addItem(
        withTitle: t.name + "   " + (Keys.shared.values[t.id]?.label ?? ""),
        action: #selector(showTool(_:)), keyEquivalent: "")
      item.representedObject = t.id
      item.target = self
    }
    menu.addItem(
      withTitle: history.paused ? "恢复记录" : "暂停记录", action: #selector(pause), keyEquivalent: ""
    ).target = self
    menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",").target =
      self
    menu.addItem(
      withTitle: "退出 Maculity", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
  }
  @objc func showTool(_ item: NSMenuItem) { registry.launch(item.representedObject as! String) }
  @objc func pause() { history.paused.toggle() }
  @objc func openSettings() {
    NSApp.activate()
    settings.makeKeyAndOrderFront(nil)
  }
}

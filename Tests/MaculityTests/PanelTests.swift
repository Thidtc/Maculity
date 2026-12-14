import SwiftUI
import Testing

@testable import Maculity

@Test @MainActor func searchLayout() async throws {
  _ = NSApplication.shared
  let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let history = try History(file)
  history.permission = false
  history.rows = (0..<20).map { Entry(.text, "Sample \($0)") }
  let tool = Clipboard(history)
  let manager = PanelManager()
  manager.panel.setContentSize(NSSize(width: 728, height: 508))
  manager.installContent(tool.makeContentView())
  let surface = try #require(manager.panel.contentView as? PanelSurface)
  let glass = surface.glass
  let host = try #require(glass.contentView)
  #expect(glass.cornerRadius == 24)
  #expect(!manager.panel.hasShadow)
  #expect(surface.clip.layer?.masksToBounds == true)
  #expect(surface.clip.layer?.cornerRadius == glass.cornerRadius)
  for wide in [false, true, false] {
    tool.wide = wide
    let size = NSSize(width: wide ? 1028 : 728, height: 508)
    manager.panel.setContentSize(size)
    for query in ["Sample 12", String(repeating: "abc", count: 200), ""] {
      tool.query = query
      await Task.yield()
      manager.panel.layoutIfNeeded()
      #expect(manager.panel.frame.size == size)
      #expect(glass.frame.size == NSSize(width: wide ? 980 : 680, height: 460))
      let path = try #require(surface.layer?.shadowPath)
      #expect(path.boundingBox == surface.clip.frame)
      #expect(!path.contains(CGPoint(x: 25, y: 25)))
      #expect(host.frame == glass.bounds)
    }
  }
}

@Test func tagPaletteIsStable() {
  var palette = TagPalette()
  let tags = (0..<24).map { "标签\($0)" }
  let hues = tags.map { TagPalette.hue(palette.slot(for: $0)) }
  #expect(Set(hues).count == tags.count)
  var restored = TagPalette(slots: palette.slots)
  let reversed = tags.reversed().map { TagPalette.hue(restored.slot(for: $0)) }
  #expect(hues == Array(reversed.reversed()))
}

@Test @MainActor func screenshotIcons() {
  _ = NSApplication.shared
  for (title, symbol) in ShotButtons.symbols {
    #expect(
      NSImage(systemSymbolName: symbol, accessibilityDescription: title) != nil,
      "Missing symbol: \(symbol)")
  }
}

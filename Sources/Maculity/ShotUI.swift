import AppKit

struct WindowTargets {
  let frames: [CGRect]

  init(frontToBack: [CGRect], display: CGRect) {
    frames = frontToBack.compactMap { frame in
      let clipped = frame.intersection(display)
      guard clipped.width >= 32, clipped.height >= 32 else { return nil }
      // Quartz is top-down in global display coordinates. The canvas is bottom-up.
      return CGRect(
        x: clipped.minX - display.minX, y: display.maxY - clipped.maxY,
        width: clipped.width, height: clipped.height
      ).integral
    }
  }

  func at(_ point: CGPoint) -> CGRect {
    frames.first { $0.contains(point) } ?? .zero
  }

  static func current(display: CGRect, eligible: Set<CGWindowID>) -> WindowTargets {
    let info =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    let frames = info.compactMap { item -> CGRect? in
      guard let number = item[kCGWindowNumber as String] as? NSNumber,
        eligible.contains(number.uint32Value),
        (item[kCGWindowAlpha as String] as? NSNumber)?.doubleValue != 0,
        let bounds = item[kCGWindowBounds as String] as? NSDictionary
      else { return nil }
      return CGRect(dictionaryRepresentation: bounds)
    }
    return WindowTargets(frontToBack: frames, display: display)
  }
}

// Borderless symbol buttons use the entire frame for their selection background.
private final class ShotButton: NSButton {
  override var alignmentRectInsets: NSEdgeInsets { .init() }
}

@MainActor enum ShotButtons {
  static let symbols = [
    "重选": "crop", "矩形": "rectangle", "椭圆": "oval", "箭头": "arrow.up.right",
    "画笔": "pencil.tip", "文字": "textformat", "马赛克": "square.grid.3x3.fill",
    "遮挡": "rectangle.fill", "颜色": "circle.fill", "撤销": "arrow.uturn.backward",
    "长截图": "arrow.up.and.down.square", "贴图": "pin", "保存": "square.and.arrow.down",
    "取消": "xmark", "复制": "doc.on.doc", "完成": "checkmark",
  ]
  static func make(_ title: String, target: AnyObject, action: Selector) -> NSButton {
    let b = ShotButton(title: title, target: target, action: action)
    let shortcuts = ["复制": " ↩", "保存": " ⌘S", "颜色": " · 点击切换"]
    b.toolTip = title + (shortcuts[title] ?? "")
    b.setAccessibilityLabel(title)
    b.image = NSImage(systemSymbolName: symbols[title]!, accessibilityDescription: title)
    b.imagePosition = .imageOnly
    b.symbolConfiguration = .init(pointSize: 13, weight: .medium)
    b.isBordered = false
    b.wantsLayer = true
    b.layer?.cornerRadius = 6
    b.widthAnchor.constraint(equalToConstant: 28).isActive = true
    b.heightAnchor.constraint(equalToConstant: 28).isActive = true
    if title == "完成" { b.contentTintColor = .systemGreen }
    return b
  }
}

final class ScrollOverlay: NSView {
  let selection: CGRect

  init(size: CGSize, selection: CGRect) {
    self.selection = selection
    super.init(frame: CGRect(origin: .zero, size: size))
  }

  required init?(coder: NSCoder) { nil }

  override func draw(_ dirtyRect: NSRect) {
    let mask = NSBezierPath(rect: bounds)
    mask.appendRect(selection)
    mask.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(0.45).setFill()
    mask.fill()

    // Keep the border outside the selection except where it meets the display edge.
    let frame = selection.insetBy(dx: -3, dy: -3).intersection(bounds)
    let edge = NSBezierPath(rect: frame.insetBy(dx: 0.5, dy: 0.5))
    NSColor.black.withAlphaComponent(0.55).setStroke()
    edge.stroke()
    let accent = NSBezierPath(rect: frame.insetBy(dx: 2, dy: 2))
    accent.lineWidth = 2
    NSColor.systemTeal.setStroke()
    accent.stroke()
  }
}

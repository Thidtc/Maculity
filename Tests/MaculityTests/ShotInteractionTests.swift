import AppKit
import Testing

@testable import Maculity

@Test @MainActor func canvasInteraction() throws {
  _ = NSApplication.shared
  let frame = CGRect(x: 0, y: 0, width: 1000, height: 700)
  let target = CGRect(x: 90, y: 120, width: 800, height: 480)
  let tool = ScreenshotTool()
  tool.targets = WindowTargets(frontToBack: [target], display: frame)
  let context = try #require(
    CGContext(
      data: nil, width: 2000, height: 1400,
      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  let image = try #require(context.makeImage())
  let canvas = ShotCanvas(frame: frame, image: image, owner: tool, long: false)
  let window = Panel(
    contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  window.contentView = canvas
  func event(_ type: NSEvent.EventType, _ x: Int, _ y: Int) throws -> NSEvent {
    try #require(
      NSEvent.mouseEvent(
        with: type, location: CGPoint(x: x, y: y), modifierFlags: [],
        timestamp: 1, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
        clickCount: 1, pressure: 1))
  }
  canvas.mouseMoved(with: try event(.mouseMoved, 350, 270))
  #expect(canvas.selection.isEmpty)
  canvas.mouseDown(with: try event(.leftMouseDown, 350, 270))
  canvas.mouseUp(with: try event(.leftMouseUp, 350, 270))
  window.layoutIfNeeded()
  #expect(canvas.selection == CGRect(x: 90, y: 100, width: 800, height: 480))
  #expect(canvas.cropped()?.width == 1600)
  #expect(!canvas.bar.isHidden)
  let buttons = canvas.bar.arrangedSubviews.compactMap { $0 as? NSButton }
  #expect(buttons.count == 15)
  #expect(
    buttons.allSatisfy { $0.image != nil && $0.imagePosition == .imageOnly && $0.toolTip != nil })
  #expect(canvas.bounds.contains(canvas.bar.frame))
  #expect(buttons.allSatisfy { $0.frame.size == CGSize(width: 28, height: 28) })
  #expect(!canvas.hint.stringValue.contains("⌘Z"))
  #expect(buttons.first { $0.title == "撤销" }?.toolTip == "撤销")
  let preview = ShotCanvas(frame: frame, image: image, owner: tool, long: true)
  #expect(abs(preview.bar.frame.midX - preview.selection.midX) <= 0.5)
  let banner = tool.progressBanner()
  let content = try #require(banner.contentView)
  let cancel = try #require(content.subviews.last)
  for message in ["已截取 1192 px · 可继续滚动或完成", "在原区域缓慢向下滚动 · 再按截图键取消"] {
    tool.status.stringValue = message
    content.layoutSubtreeIfNeeded()
    #expect(tool.status.alignmentRect(forFrame: tool.status.frame).minX == 12)
    #expect(content.bounds.maxX - cancel.frame.maxX == 12)
    #expect(tool.status.intrinsicContentSize.width <= tool.status.frame.width)
  }
  let reset = try #require(buttons.first { $0.title == "重选" })
  reset.performClick(nil)
  #expect(canvas.selection.isEmpty)
  canvas.mouseDown(with: try event(.leftMouseDown, 350, 270))
  canvas.mouseDragged(with: try event(.leftMouseDragged, 750, 470))
  canvas.mouseUp(with: try event(.leftMouseUp, 750, 470))
  #expect(canvas.selection == CGRect(x: 350, y: 270, width: 400, height: 200))
  #expect(canvas.cropped()?.height == 400)

  let initial = canvas.selection
  for x in [350, 550, 750] {
    for y in [270, 370, 470] where x != 550 || y != 370 {
      canvas.selection = initial
      canvas.mouseDown(with: try event(.leftMouseDown, x, y))
      #expect(canvas.bar.isHidden)
      canvas.mouseDragged(with: try event(.leftMouseDragged, x + 20, y + 10))
      canvas.mouseUp(with: try event(.leftMouseUp, x + 20, y + 10))
      #expect(canvas.selection.minX == (x == 350 ? 370 : 350))
      #expect(canvas.selection.maxX == (x == 750 ? 770 : 750))
      #expect(canvas.selection.minY == (y == 270 ? 280 : 270))
      #expect(canvas.selection.maxY == (y == 470 ? 480 : 470))
      #expect(canvas.cropped()?.width == Int(canvas.selection.width * 2))
      #expect(!canvas.bar.isHidden)
    }
  }
  canvas.selection = initial
  canvas.mouseDown(with: try event(.leftMouseDown, 754, 472))
  canvas.mouseDragged(with: try event(.leftMouseDragged, 1100, 800))
  #expect(canvas.selection.maxX == 1000 && canvas.selection.maxY == 700)
  canvas.mouseDragged(with: try event(.leftMouseDragged, 100, 100))
  canvas.mouseUp(with: try event(.leftMouseUp, 100, 100))
  #expect(canvas.selection == CGRect(x: 350, y: 270, width: 4, height: 4))
  canvas.selection = initial
  canvas.mouseDown(with: try event(.leftMouseDown, 550, 370))
  canvas.mouseDragged(with: try event(.leftMouseDragged, 560, 390))
  canvas.mouseUp(with: try event(.leftMouseUp, 560, 390))
  #expect(canvas.selection == initial.offsetBy(dx: 10, dy: 20))
}

@Test func stitchToMaximumHeight() throws {
  let width = 48
  let frameHeight = 240
  let sourceHeight = 30100
  let context = try #require(
    CGContext(
      data: nil, width: width, height: sourceHeight,
      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  var seed: UInt64 = 123
  for row in 0..<sourceHeight {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1
    let v = CGFloat(seed >> 56) / 255
    context.setFillColor(red: v, green: v, blue: v, alpha: 1)
    context.fill(CGRect(x: 0, y: row, width: width, height: 1))
  }
  let source = try #require(context.makeImage())
  func page(_ y: Int) throws -> CGImage {
    try #require(source.cropping(to: CGRect(x: 0, y: y, width: width, height: frameHeight)))
  }
  var progress = ScrollProgress(width: width, height: frameHeight)
  var parts = [try page(0)]
  var previous = Stitch.signature(parts[0])
  for y in stride(from: 130, through: sourceHeight - frameHeight, by: 130) {
    let frame = try page(y)
    let signature = Stitch.signature(frame)
    let delta = Stitch.forwardDelta(previous, signature)
    guard case .append(let range) = progress.advance(delta: delta, frameHeight: frameHeight) else {
      Issue.record("Unexpected match failure at row \(y)")
      return
    }
    let strip = try #require(
      frame.cropping(to: CGRect(x: 0, y: range.lowerBound, width: width, height: range.count)))
    parts.append(try #require(Stitch.join([strip])))
    previous = signature
    if progress.height == progress.limit { break }
  }
  let result = try #require(Stitch.join(parts))
  #expect(result.height == 30000)
  let expected = try #require(source.cropping(to: CGRect(x: 0, y: 0, width: width, height: 30000)))
  let sameRows = Stitch.signature(result) == Stitch.signature(expected)
  #expect(sameRows)
}

@Test @MainActor func scrollOutlineLifecycle() throws {
  _ = NSApplication.shared
  let tool = ScreenshotTool()
  let screen = try #require(NSScreen.main)
  tool.screenFrame = screen.frame
  defer { tool.stop() }
  let rect = CGRect(x: 100, y: 120, width: 360, height: 220)
  tool.showOutline(rect)
  let outline = try #require(tool.scrollOutline)
  #expect(outline.ignoresMouseEvents)
  #expect(!outline.isOpaque && !outline.hasShadow)
  #expect(outline.frame == screen.frame)
  let overlay = try #require(outline.contentView as? ScrollOverlay)
  let bitmap = try #require(overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds))
  overlay.cacheDisplay(in: overlay.bounds, to: bitmap)
  func opacity(_ point: CGPoint) throws -> CGFloat {
    let x = Int(point.x * CGFloat(bitmap.pixelsWide) / overlay.bounds.width)
    let y = Int(
      (overlay.bounds.height - point.y) * CGFloat(bitmap.pixelsHigh) / overlay.bounds.height)
    return try #require(bitmap.colorAt(x: x, y: y)).alphaComponent
  }
  #expect(try opacity(CGPoint(x: rect.midX, y: rect.midY)) == 0)
  #expect(try opacity(CGPoint(x: rect.minX + 1, y: rect.minY + 1)) == 0)
  #expect(try opacity(CGPoint(x: rect.minX - 1, y: rect.midY)) > 0.95)
  for point in [
    CGPoint(x: 50, y: 200), CGPoint(x: 480, y: 200), CGPoint(x: 200, y: 80),
    CGPoint(x: 200, y: 400),
  ] {
    #expect(try abs(opacity(point) - 0.45) < 0.01)
  }
  tool.showOutline(CGRect(origin: .zero, size: screen.frame.size))
  #expect(!outline.isVisible)
  #expect(tool.scrollOutline?.frame == screen.frame)
  tool.cancel()
  #expect(tool.scrollOutline == nil)
}

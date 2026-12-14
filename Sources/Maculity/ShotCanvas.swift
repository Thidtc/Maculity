import AppKit

private struct Mark {
  var type: String
  var points: [NSPoint]
  var color: NSColor
  var label: ShotLabel?
  func paint(_ mosaic: () -> Void) {
    guard let a = points.first, let b = points.last else { return }
    let r = NSRect(
      x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    color.set()
    let path = NSBezierPath()
    path.lineWidth = 3
    path.lineCapStyle = .round
    switch type {
    case "矩形": path.appendRect(r)
    case "椭圆": path.appendOval(in: r)
    case "马赛克":
      NSGraphicsContext.saveGraphicsState()
      r.clip()
      mosaic()
      NSGraphicsContext.restoreGraphicsState()
    case "遮挡": r.fill()
    case "文字": label?.draw()
    case "箭头":
      path.move(to: a)
      path.line(to: b)
      let angle = atan2(b.y - a.y, b.x - a.x)
      for t in [angle - 0.5, angle + 0.5] {
        path.move(to: b)
        path.line(to: NSPoint(x: b.x - 14 * cos(t), y: b.y - 14 * sin(t)))
      }
    default:
      path.move(to: a)
      for p in points.dropFirst() { path.line(to: p) }
    }
    path.stroke()
  }
}

final class ShotCanvas: NSView {
  let image: CGImage
  weak var owner: ScreenshotTool?
  let long: Bool
  var display: NSRect
  var selection = NSRect.zero
  private var hover = NSRect.zero
  private var choosing = false
  private var dragged = false
  var anchor = NSPoint.zero
  var moving = NSRect.zero
  private var resizing: (handle: ResizeHandle, original: CGRect)?

  private struct ResizeHandle {
    let position: NSCursor.FrameResizePosition
    let x, y: Int

    static let all = [
      ResizeHandle(position: .topLeft, x: -1, y: 1),
      ResizeHandle(position: .top, x: 0, y: 1),
      ResizeHandle(position: .topRight, x: 1, y: 1),
      ResizeHandle(position: .right, x: 1, y: 0),
      ResizeHandle(position: .bottomRight, x: 1, y: -1),
      ResizeHandle(position: .bottom, x: 0, y: -1),
      ResizeHandle(position: .bottomLeft, x: -1, y: -1),
      ResizeHandle(position: .left, x: -1, y: 0),
    ]

    func center(_ rect: CGRect) -> CGPoint {
      CGPoint(
        x: rect.midX + CGFloat(x) * rect.width / 2,
        y: rect.midY + CGFloat(y) * rect.height / 2)
    }

    func resize(_ rect: CGRect, by delta: CGPoint, within bounds: CGRect) -> CGRect {
      var left = rect.minX
      var right = rect.maxX
      var bottom = rect.minY
      var top = rect.maxY
      if x < 0 { left = max(bounds.minX, min(right - 4, left + delta.x)) }
      if x > 0 { right = min(bounds.maxX, max(left + 4, right + delta.x)) }
      if y < 0 { bottom = max(bounds.minY, min(top - 4, bottom + delta.y)) }
      if y > 0 { top = min(bounds.maxY, max(bottom + 4, top + delta.y)) }
      return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }
  }

  private var handles: [ResizeHandle] {
    long || selection.isEmpty || choosing || !moving.isEmpty ? [] : ResizeHandle.all
  }

  private func hitArea(_ handle: ResizeHandle) -> CGRect {
    let center = handle.center(selection)
    return CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16)
  }

  override func resetCursorRects() {
    super.resetCursorRects()
    if tool == "文字" && !selection.isEmpty {
      addCursorRect(selection, cursor: .iBeam)
    }
    for handle in handles {
      addCursorRect(
        hitArea(handle),
        cursor: .frameResize(position: handle.position, directions: [.inward, .outward]))
    }
  }
  var tool = "选择"
  var color = NSColor.systemRed
  private var marks: [Mark] = []
  private var textEditor: ShotTextEditor?
  private enum Change {
    case added
    case edited(Int, Mark)
    case removed(Int, Mark)
  }
  private var changes: [Change] = []

  private func startText(at point: CGPoint) {
    let index = marks.lastIndex { $0.label?.hitBox.contains(point) == true }
    let existing = index.map { marks[$0] }
    let topLeft =
      existing?.label.map { CGPoint(x: $0.rect.minX, y: $0.rect.maxY) }
      ?? CGPoint(x: point.x, y: point.y + ShotTextEditor.face.ascender)
    if let existing { color = existing.color }
    let editor = ShotTextEditor(
      at: topLeft, in: selection, color: color, text: existing?.label?.storage.string ?? "",
      index: index)
    editor.canvas = self
    textEditor = editor
    addSubview(editor, positioned: .below, relativeTo: bar)
    window?.makeFirstResponder(editor)
    editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
    refresh()
  }

  func finishText(cancel: Bool = false) {
    guard let editor = textEditor else { return }
    textEditor = nil
    editor.canvas = nil
    if !cancel {
      editor.unmarkText()
      let text = editor.string
      let label = editor.snapshot()
      let mark = Mark(type: "文字", points: [label.rect.origin], color: color, label: label)
      let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      if let index = editor.index {
        let old = marks[index]
        if empty {
          changes.append(.removed(index, old))
          marks.remove(at: index)
        } else if old.label?.storage.string != text || old.color != color {
          changes.append(.edited(index, old))
          marks[index] = mark
        }
      } else if !empty {
        changes.append(.added)
        marks.append(mark)
      }
    }
    window?.makeFirstResponder(self)
    editor.removeFromSuperview()
    refresh()
  }
  let bar = NSStackView()
  let hint = NSTextField(labelWithString: "")
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  init(frame: NSRect, image: CGImage, owner: ScreenshotTool, long: Bool) {
    self.image = image
    self.owner = owner
    self.long = long
    display = frame
    super.init(frame: frame)
    if long {
      let ratio = min(
        (frame.width - 60) / CGFloat(image.width), (frame.height - 140) / CGFloat(image.height))
      let w = CGFloat(image.width) * ratio
      let h = CGFloat(image.height) * ratio
      display = NSRect(x: (frame.width - w) / 2, y: (frame.height - h) / 2, width: w, height: h)
      selection = display
      tool = "画笔"
    }
    bar.wantsLayer = true
    bar.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.98).cgColor
    bar.layer?.cornerRadius = 12
    bar.appearance = NSAppearance(named: .darkAqua)
    bar.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
    bar.spacing = 3
    let titles =
      (long ? [] : ["重选"]) + ["矩形", "椭圆", "箭头", "画笔", "文字", "马赛克", "遮挡", "颜色", "撤销"]
      + (long ? [] : ["长截图"]) + ["贴图", "保存", "取消", "复制"]
    for t in titles {
      if ["颜色", "贴图", "取消"].contains(t) {
        let divider = NSBox()
        divider.boxType = .separator
        divider.widthAnchor.constraint(equalToConstant: 1).isActive = true
        divider.heightAnchor.constraint(equalToConstant: 16).isActive = true
        bar.addArrangedSubview(divider)
      }
      let button = ShotButtons.make(t, target: self, action: #selector(command(_:)))
      bar.addArrangedSubview(button)
    }
    addSubview(bar)
    hint.textColor = .white
    hint.backgroundColor = NSColor.black.withAlphaComponent(0.75)
    hint.drawsBackground = true
    addSubview(hint)
    refresh()
  }
  required init?(coder: NSCoder) { nil }
  func refresh() {
    bar.isHidden = selection.isEmpty || choosing || !moving.isEmpty || resizing != nil
    let size = bar.fittingSize
    let originX = long ? selection.midX - size.width / 2 : selection.maxX - size.width
    bar.frame = NSRect(
      x: max(4, min(bounds.width - size.width - 4, originX)),
      y: selection.minY > size.height + 10
        ? selection.minY - size.height - 8
        : min(bounds.height - size.height - 6, selection.maxY + 8), width: size.width,
      height: size.height)
    hint.stringValue =
      selection.isEmpty
      ? "  单击选择窗口 · 拖动自由框选 · ⌘A 全屏 · Esc 取消  "
      : "  \(Int(selection.width*factor)) × \(Int(selection.height*factor))  ·  \(tool)  "
    if tool == "文字" {
      hint.stringValue =
        textEditor == nil ? "  点击选区输入文字 · 点击已有文字修改  " : "  回车确认 · ⇧↩ 换行 · Esc 取消编辑  "
    }
    hint.sizeToFit()
    hint.setFrameOrigin(
      NSPoint(
        x: bounds.midX - hint.frame.width / 2,
        y: bar.frame.midY > bounds.midY ? 20 : bounds.height - 60))
    if !bar.isHidden && handles.contains(where: { hitArea($0).intersects(bar.frame) }) {
      bar.setFrameOrigin(NSPoint(x: bar.frame.minX, y: max(4, selection.maxY - size.height - 12)))
    }
    if let editor = textEditor, bar.frame.intersects(editor.frame) {
      bar.setFrameOrigin(
        NSPoint(
          x: bar.frame.minX,
          y: editor.frame.midY > bounds.midY ? 12 : bounds.height - size.height - 12))
    }
    hint.isHidden =
      textEditor?.frame.intersects(hint.frame) == true || bar.frame.intersects(hint.frame)
      || handles.contains { hitArea($0).intersects(hint.frame) }
    if resizing == nil { window?.invalidateCursorRects(for: self) }
    for case let b as NSButton in bar.arrangedSubviews {
      let active = b.title == tool || b.title == "复制"
      b.layer?.backgroundColor = active ? NSColor.systemTeal.withAlphaComponent(0.28).cgColor : nil
      b.contentTintColor = b.title == "颜色" ? color : active ? .systemTeal : .white
      b.isEnabled = b.title != "撤销" || !changes.isEmpty || textEditor != nil
    }
    needsDisplay = true
  }
  var factor: CGFloat { CGFloat(image.width) / display.width }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.black.setFill()
    bounds.fill()
    NSImage(cgImage: image, size: display.size).draw(in: display)
    NSGraphicsContext.saveGraphicsState()
    let dim = NSBezierPath(rect: bounds)
    let outline = selection.isEmpty ? hover : selection
    dim.appendRect(outline)
    dim.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(0.45).setFill()
    dim.fill()
    NSColor.systemTeal.setStroke()
    if !outline.isEmpty {
      let border = NSBezierPath(rect: outline.insetBy(dx: 1, dy: 1))
      border.lineWidth = 2
      border.stroke()
    }
    selection.clip()
    paintMarks()
    NSGraphicsContext.restoreGraphicsState()
    for handle in handles {
      let dot = NSBezierPath(ovalIn: hitArea(handle).insetBy(dx: 3.5, dy: 3.5))
      NSColor.white.setFill()
      dot.fill()
      NSColor.systemTeal.setStroke()
      dot.lineWidth = 2
      dot.stroke()
    }
  }
  private lazy var pixelated: CGImage? = {
    let w = max(1, Int(display.width / 10))
    let h = max(1, Int(display.height / 10))
    guard
      let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return c.makeImage()
  }()
  private func paintMarks() {
    for index in marks.indices.sorted(by: { marks[$0].type == "马赛克" && marks[$1].type != "马赛克" })
    where index != textEditor?.index {
      let mark = marks[index]
      mark.paint {
        guard let pixelated, let c = NSGraphicsContext.current?.cgContext else {
          NSColor.black.setFill()
          selection.fill()
          return
        }
        c.interpolationQuality = .none
        c.draw(pixelated, in: display)
      }
    }
  }
  func preview(at point: NSPoint) {
    guard !long, !choosing, selection.isEmpty else { return }
    let target = owner?.targets.at(point) ?? .zero
    if target != hover {
      hover = target
      needsDisplay = true
    }
  }
  override func mouseMoved(with event: NSEvent) {
    preview(at: convert(event.locationInWindow, from: nil))
  }
  override func mouseDown(with event: NSEvent) {
    anchor = convert(event.locationInWindow, from: nil)
    func distance(_ h: ResizeHandle) -> CGFloat {
      let point = h.center(selection)
      return hypot(point.x - anchor.x, point.y - anchor.y)
    }
    if let handle = handles.filter({ hitArea($0).contains(anchor) }).min(by: {
      distance($0) < distance($1)
    }) {
      finishText()
      resizing = (handle, selection)
      refresh()
      return
    }
    if textEditor != nil {
      finishText()
      return
    }
    if !selection.contains(anchor) {
      if !long && marks.isEmpty {
        selection = .zero
        preview(at: anchor)
        choosing = true
        dragged = false
        tool = "选择"
        refresh()
      }
      return
    }
    if event.clickCount == 2 && tool == "选择" {
      export(false)
      return
    }
    if tool == "选择" {
      moving = selection
      return
    }
    if tool == "文字" {
      startText(at: anchor)
      return
    } else {
      changes.append(.added)
      marks.append(Mark(type: tool, points: [anchor], color: color))
    }
    refresh()
  }
  override func mouseDragged(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    if let resizing {
      let delta = CGPoint(
        x: ((p.x - anchor.x) * factor).rounded() / factor,
        y: ((p.y - anchor.y) * factor).rounded() / factor)
      selection = resizing.handle.resize(resizing.original, by: delta, within: bounds)
    } else if !moving.isEmpty {
      selection.origin = NSPoint(
        x: max(0, min(bounds.width - moving.width, moving.minX + p.x - anchor.x)),
        y: max(0, min(bounds.height - moving.height, moving.minY + p.y - anchor.y)))
    } else if choosing {
      guard dragged || hypot(p.x - anchor.x, p.y - anchor.y) >= 4 else { return }
      dragged = true
      hover = .zero
      selection = NSRect(
        x: min(anchor.x, p.x), y: min(anchor.y, p.y), width: abs(p.x - anchor.x),
        height: abs(p.y - anchor.y)
      ).integral.intersection(bounds)
    } else if selection.contains(anchor), tool != "文字", !marks.isEmpty {
      marks[marks.count - 1].points.append(p)
    }
    refresh()
  }
  override func mouseUp(with event: NSEvent) {
    resizing = nil
    moving = .zero
    if choosing && !dragged { selection = hover }
    choosing = false
    hover = .zero
    if !long && min(selection.width, selection.height) < 4 { selection = .zero }
    refresh()
  }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 {
      owner?.stop()
      return
    }
    if selection.isEmpty {
      if event.keyCode == 36 && !hover.isEmpty {
        selection = hover
        refresh()
        return
      }
      if event.modifierFlags.contains(.command), event.keyCode == 0 {
        selection = bounds
        refresh()
      }
      return
    }
    if event.keyCode == 36 { export(false) }
    if event.modifierFlags.contains(.command) {
      switch event.keyCode {
      case 6: undoMark()
      case 1: export(true)
      case 8: export(false)
      default: break
      }
    }
  }
  func undoMark() {
    if textEditor != nil {
      finishText(cancel: true)
      return
    }
    guard let change = changes.popLast() else { return }
    switch change {
    case .added: marks.removeLast()
    case .edited(let index, let old): marks[index] = old
    case .removed(let index, let old): marks.insert(old, at: index)
    }
    refresh()
  }
  @objc func command(_ sender: NSButton) {
    if sender.title != "颜色" && sender.title != "撤销" {
      finishText(cancel: sender.title == "取消" || sender.title == "重选")
    }
    switch sender.title {
    case "取消": owner?.stop()
    case "复制": export(false)
    case "保存": export(true)
    case "贴图": export(false, pin: true)
    case "重选":
      selection = .zero
      marks = []
      changes = []
      tool = "选择"
      if let window { preview(at: window.mouseLocationOutsideOfEventStream) }
    case "撤销": undoMark()
    case "颜色":
      let colors: [NSColor] = [
        .systemRed, .systemYellow, .systemGreen, .systemBlue, .white, .black,
      ]
      color = colors[((colors.firstIndex(of: color) ?? 0) + 1) % colors.count]
      textEditor?.applyColor(color)
      if let textEditor { window?.makeFirstResponder(textEditor) }
    case "长截图":
      guard marks.isEmpty, selection.height * factor >= 64, let first = cropped() else {
        hint.stringValue = "请先撤销标注，选区高度至少 64 像素"
        hint.sizeToFit()
        return
      }
      owner?.scroll(selection, first: first)
      return
    default: tool = sender.title
    }
    refresh()
  }
  func cropped() -> CGImage? {
    if long { return image }
    return image.cropping(
      to: CGRect(
        x: selection.minX * factor, y: (bounds.height - selection.maxY) * factor,
        width: selection.width * factor, height: selection.height * factor))
  }
  func renderedImage() -> CGImage? {
    finishText()
    guard var result = cropped() else { return nil }
    if !marks.isEmpty {
      guard
        let c = CGContext(
          data: nil, width: result.width, height: result.height, bitsPerComponent: 8,
          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return nil }
      c.draw(result, in: CGRect(x: 0, y: 0, width: result.width, height: result.height))
      c.scaleBy(x: factor, y: factor)
      c.translateBy(x: -selection.minX, y: -selection.minY)
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
      paintMarks()
      NSGraphicsContext.restoreGraphicsState()
      guard let output = c.makeImage() else { return nil }
      result = output
    }
    return result
  }
  func export(_ save: Bool, pin: Bool = false) {
    guard let result = renderedImage() else { return }
    if pin {
      owner?.pin(result, at: selection)
      return
    }
    guard let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
    else { return }
    if save {
      let picker = NSSavePanel()
      picker.allowedContentTypes = [.png]
      picker.nameFieldStringValue = "截图-\(Int(Date().timeIntervalSince1970)).png"
      window?.orderOut(nil)
      NSApp.activate()
      guard picker.runModal() == .OK, let url = picker.url else {
        window?.makeKeyAndOrderFront(nil)
        return
      }
      do { try png.write(to: url, options: .atomic) } catch {
        NSAlert(error: error).runModal()
        window?.makeKeyAndOrderFront(nil)
        return
      }
    } else {
      NSPasteboard.general.clearContents()
      guard NSPasteboard.general.setData(png, forType: .png) else { return }
    }
    owner?.stop()
  }
}

import AppKit

// Use a native text client so the input method handles marked text and candidate
// selection before Return or Escape reaches the annotation editor.
final class ShotTextEditor: NSTextView {
  static let face = NSFont.boldSystemFont(ofSize: 22)
  private let edits = UndoManager()
  private let storage = NSTextStorage()
  override var undoManager: UndoManager? { edits }
  weak var canvas: ShotCanvas?
  let index: Int?
  private let origin: CGPoint
  private let region: CGRect
  private let padding: CGFloat = 5
  private(set) var textRect = CGRect.zero

  init(at point: CGPoint, in region: CGRect, color: NSColor, text: String, index: Int?) {
    self.region = region
    self.index = index
    origin = point
    let layout = NSLayoutManager()
    let container = NSTextContainer(
      size: NSSize(width: region.width, height: CGFloat.greatestFiniteMagnitude))
    storage.addLayoutManager(layout)
    layout.addTextContainer(container)
    super.init(frame: NSRect(x: 0, y: 0, width: region.width, height: 40), textContainer: container)
    isRichText = false
    allowsUndo = true
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    drawsBackground = false
    isHorizontallyResizable = false
    isVerticallyResizable = false
    textContainerInset = NSSize(width: padding, height: padding)
    textContainer?.lineFragmentPadding = 0
    textContainer?.widthTracksTextView = false
    textContainer?.heightTracksTextView = false
    textContainer?.containerSize = NSSize(
      width: max(1, region.width - 2 * padding), height: .greatestFiniteMagnitude)
    string = text
    font = Self.face
    applyColor(color)
    wantsLayer = true
    layer?.borderWidth = 1
    layer?.borderColor = NSColor.systemTeal.cgColor
    layer?.cornerRadius = 5
    layer?.backgroundColor = NSColor.black.withAlphaComponent(0.12).cgColor
    setAccessibilityLabel("截图文字")
    fitText()
  }

  required init?(coder: NSCoder) { nil }

  func applyColor(_ color: NSColor) {
    textColor = color
    insertionPointColor = color
    typingAttributes = [.foregroundColor: color, .font: Self.face]
  }

  override func didChangeText() {
    super.didChangeText()
    fitText()
    canvas?.refresh()
  }

  private func fitText() {
    guard let layoutManager, let textContainer else { return }
    layoutManager.ensureLayout(for: textContainer)
    let used = layoutManager.usedRect(for: textContainer)
    let height = ceil(
      max(
        used.maxY, layoutManager.extraLineFragmentRect.maxY,
        layoutManager.defaultLineHeight(for: Self.face)))
    // A forced line break can make usedRect span the entire text container.
    var lineWidth: CGFloat = 0
    layoutManager.enumerateLineFragments(
      forGlyphRange: layoutManager.glyphRange(for: textContainer)
    ) {
      _, fragment, _, _, _ in lineWidth = max(lineWidth, fragment.maxX)
    }
    let width = min(region.width, max(84, ceil(lineWidth) + 2 * padding + 3))
    let boxHeight = min(region.height, height + 2 * padding)
    let x = min(max(origin.x - padding, region.minX), region.maxX - width)
    let y = min(max(origin.y + padding - boxHeight, region.minY), region.maxY - boxHeight)
    frame = CGRect(x: x, y: y, width: width, height: boxHeight)
    textRect = CGRect(
      x: x + padding, y: y + boxHeight - padding - height, width: textContainer.containerSize.width,
      height: height)
    scrollRangeToVisible(selectedRange())
  }

  func snapshot() -> ShotLabel {
    fitText()
    return ShotLabel(storage: storage, rect: textRect, hitBox: frame)
  }

  override func keyDown(with event: NSEvent) {
    if !hasMarkedText(), event.modifierFlags.contains(.shift), [36, 76].contains(event.keyCode) {
      insertText("\n", replacementRange: selectedRange())
      return
    }
    super.keyDown(with: event)
  }

  override func doCommand(by selector: Selector) {
    if !hasMarkedText() {
      switch selector {
      case #selector(insertNewline(_:)):
        canvas?.finishText()
        return
      case #selector(cancelOperation(_:)):
        canvas?.finishText(cancel: true)
        return
      default: break
      }
    }
    super.doCommand(by: selector)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
      && event.keyCode == 1
    {
      canvas?.export(true)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}

// Keep the exact font runs chosen by the input system, including fallback fonts.
final class ShotLabel {
  let storage: NSTextStorage
  let rect: CGRect
  let hitBox: CGRect
  private let layout = NSLayoutManager()
  private let container: NSTextContainer

  init(storage: NSTextStorage, rect: CGRect, hitBox: CGRect) {
    self.storage = NSTextStorage(attributedString: storage)
    self.rect = rect
    self.hitBox = hitBox
    container = NSTextContainer(
      size: CGSize(width: rect.width, height: CGFloat.greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    self.storage.addLayoutManager(layout)
    layout.addTextContainer(container)
  }

  func draw() {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    NSGraphicsContext.saveGraphicsState()
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    layout.drawGlyphs(forGlyphRange: layout.glyphRange(for: container), at: .zero)
    NSGraphicsContext.restoreGraphicsState()
  }
}

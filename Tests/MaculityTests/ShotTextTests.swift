import AppKit
import Testing

@testable import Maculity

@Test @MainActor func inlineAnnotation() throws {
  _ = NSApplication.shared
  let frame = CGRect(x: 0, y: 0, width: 800, height: 600)
  let bitmap = try #require(
    CGContext(
      data: nil, width: 1600, height: 1200,
      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  bitmap.setFillColor(gray: 1, alpha: 1)
  bitmap.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200))
  let image = try #require(bitmap.makeImage())
  let tool = ScreenshotTool()
  let panel = Panel(
    contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  let canvas = ShotCanvas(frame: frame, image: image, owner: tool, long: false)
  panel.contentView = canvas
  canvas.selection = CGRect(x: 100, y: 100, width: 600, height: 400)
  canvas.refresh()
  func click(_ x: Int, _ y: Int) throws {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 1,
          windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
        ))
      if type == .leftMouseDown {
        canvas.mouseDown(with: event)
      } else {
        canvas.mouseUp(with: event)
      }
    }
  }
  func pixels() throws -> Data {
    let output = try #require(canvas.renderedImage())
    return try #require(output.dataProvider?.data) as Data
  }
  let buttons = canvas.bar.arrangedSubviews.compactMap { $0 as? NSButton }
  let textButton = try #require(buttons.first { $0.title == "文字" })
  textButton.performClick(nil)
  try click(200, 350)
  let editor = try #require(panel.firstResponder as? ShotTextEditor)
  let replacement = NSRange(location: NSNotFound, length: 0)
  editor.setMarkedText(
    "ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: replacement)
  #expect(editor.hasMarkedText())
  editor.insertText("你好", replacementRange: replacement)
  #expect(editor.string == "你好")
  let initialHeight = editor.frame.height
  let newline = try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 1,
      windowNumber: panel.windowNumber, context: nil, characters: "\r",
      charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
  editor.keyDown(with: newline)
  #expect(editor.superview === canvas)
  editor.insertText("Maculity", replacementRange: replacement)
  #expect(editor.frame.width < 200)
  #expect(editor.frame.height > initialHeight)
  #expect(canvas.selection.contains(editor.frame))
  #expect(editor.frame.contains(CGPoint(x: 200, y: 350)))
  editor.doCommand(by: #selector(NSTextView.insertNewline(_:)))
  #expect(panel.firstResponder === canvas)
  #expect(editor.superview == nil)
  let original = try pixels()
  let output = try #require(canvas.renderedImage())
  let rep = NSBitmapImageRep(cgImage: output)
  // The top of the two-line label should stay near the click on a 2x display.
  let firstLine = (180..<320).contains { x in rep.colorAt(x: x, y: 300)!.greenComponent < 0.8 }
  let secondLine = (180..<400).contains { x in rep.colorAt(x: x, y: 330)!.greenComponent < 0.8 }
  #expect(firstLine && secondLine)
  try click(200, 350)
  let edit = try #require(panel.firstResponder as? ShotTextEditor)
  #expect(edit.string.contains("Maculity"))
  edit.insertText("!", replacementRange: replacement)
  edit.doCommand(by: #selector(NSTextView.cancelOperation(_:)))
  let cancelled = try pixels()
  #expect(cancelled == original)
  try click(200, 350)
  let changed = try #require(panel.firstResponder as? ShotTextEditor)
  changed.insertText("!", replacementRange: replacement)
  try click(500, 300)
  #expect(panel.firstResponder === canvas)
  let modified = try pixels()
  #expect(modified != original)
  canvas.undoMark()
  let restored = try pixels()
  #expect(restored == original)
  try click(200, 350)
  let emptied = try #require(panel.firstResponder as? ShotTextEditor)
  emptied.selectAll(nil)
  emptied.deleteBackward(nil)
  canvas.finishText()
  let deleted = try pixels()
  #expect(deleted != original)
  canvas.undoMark()
  let undeleted = try pixels()
  #expect(undeleted == original)
  canvas.undoMark()
  #expect(canvas.renderedImage()?.width == 1200)
  try click(690, 110)
  let edge = try #require(panel.firstResponder as? ShotTextEditor)
  edge.insertText("边缘文字", replacementRange: replacement)
  #expect(canvas.selection.contains(edge.frame))
  let exported = try #require(canvas.renderedImage())
  #expect(edge.superview == nil)
  #expect(exported.height == 800)

  let preview = ShotCanvas(frame: frame, image: image, owner: tool, long: true)
  panel.contentView = preview
  let actions = preview.bar.arrangedSubviews.compactMap { $0 as? NSButton }
  try #require(actions.first { $0.title == "文字" }).performClick(nil)
  let event = try #require(
    NSEvent.mouseEvent(
      with: .leftMouseDown, location: CGPoint(x: 250, y: 230), modifierFlags: [], timestamp: 1,
      windowNumber: panel.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 1))
  preview.mouseDown(with: event)
  let annotation = try #require(panel.firstResponder as? ShotTextEditor)
  annotation.insertText("长图", replacementRange: replacement)
  try #require(actions.first { $0.title == "颜色" }).performClick(nil)
  #expect(panel.firstResponder === annotation)
  #expect(annotation.textColor == NSColor.systemYellow)
  let longOutput = try #require(preview.renderedImage())
  #expect(longOutput.width == image.width && longOutput.height == image.height)
  #expect(panel.firstResponder === preview)
}

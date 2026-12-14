import CoreGraphics
import ScreenCaptureKit
import Testing

@testable import Maculity

@Test func overlapDetection() {
  let pixels: [UInt8] = (0..<400).flatMap { (y: Int) -> [UInt8] in
    [UInt8](repeating: UInt8((y * y + 37 * y) % 251), count: Stitch.columns)
  }
  func page(_ y: Int) -> [UInt8] {
    Array(pixels[(y * Stitch.columns)..<((y + 160) * Stitch.columns)])
  }
  #expect(Stitch.shift(page(0), page(0)) == 0)
  #expect(Stitch.shift(page(0), page(57)) == 57)
  #expect(Stitch.shift(page(0), page(180)) == nil)
  #expect(Stitch.shift(page(57), page(0)) == nil)
  #expect(Stitch.forwardDelta(page(57), page(52)) == 0)
  #expect(Stitch.forwardDelta(page(57), page(58)) == 1)
}
@Test func imageOrder() throws {
  let c = try #require(
    CGContext(
      data: nil, width: 48, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
  for y in 0..<160 {
    c.setFillColor(gray: CGFloat((y * y + 37 * y) % 251) / 255, alpha: 1)
    c.fill(CGRect(x: 0, y: y, width: 48, height: 1))
  }
  let image = try #require(c.makeImage())
  let top = try #require(image.cropping(to: CGRect(x: 0, y: 0, width: 48, height: 120)))
  let next = try #require(image.cropping(to: CGRect(x: 0, y: 40, width: 48, height: 120)))
  #expect(Stitch.shift(Stitch.signature(top), Stitch.signature(next)) == 40)
  let bottom = try #require(next.cropping(to: CGRect(x: 0, y: 80, width: 48, height: 40)))
  let joined = try #require(Stitch.join([top, bottom]))
  #expect(joined.height == 160)
  #expect(Stitch.shift(Stitch.signature(image), Stitch.signature(joined)) == 0)
}

@Test func capturePermissionErrors() {
  #expect(CaptureAccess.denied(NSError(domain: SCStreamErrorDomain, code: -3801)))
  #expect(!CaptureAccess.denied(NSError(domain: SCStreamErrorDomain, code: -3803)))
  #expect(!CaptureAccess.denied(NSError(domain: NSCocoaErrorDomain, code: -3801)))
}

@Test func windowPriorityAndClipping() {
  let display = CGRect(x: -1200, y: 100, width: 1200, height: 800)
  let front = CGRect(x: -1250, y: 150, width: 450, height: 300)
  let targets = WindowTargets(frontToBack: [front, display], display: display)
  #expect(targets.at(CGPoint(x: 150, y: 600)) == CGRect(x: 0, y: 450, width: 400, height: 300))
  #expect(targets.at(CGPoint(x: 800, y: 600)) == CGRect(origin: .zero, size: display.size))
  #expect(targets.at(CGPoint(x: -5, y: 300)) == .zero)
}

@Test func scrollLimitAndRecovery() {
  var normal = ScrollProgress(width: 1000, height: 29990)
  #expect(normal.advance(delta: 10, frameHeight: 800) == .append(790..<800))
  #expect(normal.advance(delta: nil, frameHeight: 800) == .limit)
  var wide = ScrollProgress(width: 2000, height: 19993)
  #expect(wide.limit == 20000)
  #expect(wide.advance(delta: 30, frameHeight: 800) == .append(770..<777))
  #expect(wide.height == 20000)
  var scrolling = ScrollProgress(width: 1000, height: 800)
  #expect(scrolling.advance(delta: nil, frameHeight: 800) == .retry)
  #expect(scrolling.advance(delta: nil, frameHeight: 800) == .retry)
  #expect(scrolling.advance(delta: nil, frameHeight: 800) == .mismatch)
  #expect(scrolling.advance(delta: 0, frameHeight: 800) == .idle)
  #expect(scrolling.advance(delta: nil, frameHeight: 800) == .retry)
  #expect(scrolling.advance(delta: 1, frameHeight: 800) == .append(799..<800))
  #expect(scrolling.height == 801)
}

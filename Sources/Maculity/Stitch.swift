import CoreGraphics

// Compare narrow grayscale strips, preserving the original vertical pixel scale.
struct Stitch {
  static let columns = 48
  static func signature(_ image: CGImage) -> [UInt8] {
    var pixels = [UInt8](repeating: 0, count: columns * image.height)
    pixels.withUnsafeMutableBytes { bytes in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: columns, height: image.height, bitsPerComponent: 8,
          bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
      else { return }
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: image.height))
    }
    return pixels
  }
  // Reject ambiguous alignments (blank pages or repetitive rows).
  static func shift(_ a: [UInt8], _ b: [UInt8]) -> Int? {
    let h = a.count / columns
    guard h >= 64, a.count == b.count else { return nil }
    var best = Double.infinity
    var second = Double.infinity
    var offset = 0
    for d in 0...(h * 3 / 4) {
      var diff = 0
      var n = 0
      for y in stride(from: 0, to: h - d, by: max(1, (h - d) / 80)) {
        for x in 1..<(columns - 1) {
          diff += abs(Int(a[(y + d) * columns + x]) - Int(b[y * columns + x]))
          n += 1
        }
      }
      let score = Double(diff) / Double(n)
      if d == 0 && score < 0.6 { return 0 }
      if score < best {
        second = best
        best = score
        offset = d
      } else {
        second = min(second, score)
      }
    }
    return best < 6 && second > best * 1.12 + 0.12 ? offset : nil
  }
  static func forwardDelta(_ previous: [UInt8], _ current: [UInt8]) -> Int? {
    if let d = shift(previous, current) { return d }
    // At the bottom, elastic scrolling briefly moves content backwards.
    if let back = shift(current, previous), back <= previous.count / columns / 5 { return 0 }
    return nil
  }

  static func join(_ parts: [CGImage]) -> CGImage? {
    guard let first = parts.first else { return nil }
    let height = parts.reduce(0) { $0 + $1.height }
    guard
      let c = CGContext(
        data: nil, width: first.width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    var y = height
    for part in parts {
      y -= part.height
      c.draw(part, in: CGRect(x: 0, y: y, width: first.width, height: part.height))
    }
    return c.makeImage()
  }
}

// Track only confirmed forward progress. A scroll bounce must not move the reference frame.
struct ScrollProgress {
  enum Step: Equatable {
    case append(Range<Int>)
    case idle, retry, mismatch, limit
  }
  let limit: Int
  private(set) var height: Int
  private var misses = 0

  init(width: Int, height: Int) {
    self.height = height
    limit = min(30_000, 40_000_000 / max(1, width))
  }

  mutating func advance(delta: Int?, frameHeight: Int) -> Step {
    guard height < limit else { return .limit }
    guard let delta, delta >= 0, delta <= frameHeight else {
      misses += 1
      return misses >= 3 ? .mismatch : .retry
    }
    misses = 0
    guard delta > 0 else { return .idle }
    // New rows start at frameHeight - delta, even when the final strip is truncated.
    let start = frameHeight - delta
    let count = min(delta, limit - height)
    height += count
    return .append(start..<(start + count))
  }
}

import SwiftUI

struct TagPalette {
  private(set) var slots: [String: Int]
  init(slots: [String: Int] = [:]) { self.slots = slots }

  mutating func slot(for tag: String) -> Int {
    if let existing = slots[tag] { return existing }
    let index = slots.count
    slots[tag] = index
    return index
  }

  // Space adjacent assignments apart, then offset each new round of hues.
  static func hue(_ index: Int) -> Double {
    let degrees = [265, 150, 22, 335, 195, 48, 225, 0, 85, 300, 175, 115]
    return (Double(degrees[index % degrees.count]) / 360 + Double(index / degrees.count) * 0.381966)
      .truncatingRemainder(dividingBy: 1)
  }
}

@MainActor private enum TagColors {
  static let key = "clipboard.tagColors"
  static var palette = TagPalette(
    slots: UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:])
  static func hue(for tag: String) -> Double {
    let count = palette.slots.count
    let slot = palette.slot(for: tag)
    if count != palette.slots.count { UserDefaults.standard.set(palette.slots, forKey: key) }
    return TagPalette.hue(slot)
  }
}

struct TagBadge: View {
  let tag: String
  var removable = false
  let action: () -> Void
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let hue = TagColors.hue(for: tag)
    let dark = scheme == .dark
    let ink = Color(hue: hue, saturation: dark ? 0.45 : 0.92, brightness: dark ? 1 : 0.36)
    let fill = Color(hue: hue, saturation: dark ? 0.65 : 0.24, brightness: dark ? 0.29 : 1)
    Button(action: action) {
      HStack(spacing: 4) {
        Text("#" + tag).lineLimit(1).truncationMode(.tail)
        if removable { Image(systemName: "xmark").imageScale(.small) }
      }
      .font(.caption.weight(.semibold)).foregroundStyle(ink)
      .padding(.horizontal, 7).padding(.vertical, 2)
      .background(fill, in: Capsule()).contentShape(Capsule())
    }.buttonStyle(.plain).help(tag)
  }
}

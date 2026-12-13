import Carbon
import SwiftUI

struct BindingKey: Codable, Equatable {
  var code: Int
  var flags: UInt
  var title: String
  init(_ key: Int, _ mods: NSEvent.ModifierFlags, _ name: String) {
    code = key
    flags = mods.rawValue
    title = name
  }
  init(_ event: NSEvent) {
    let k = Int(event.keyCode)
    self.init(
      k, event.modifierFlags.intersection([.command, .shift, .option, .control]),
      [126: "↑", 125: "↓", 123: "←", 124: "→", 36: "↩", 48: "Tab", 51: "⌫", 53: "Esc"][k] ?? event
        .charactersIgnoringModifiers?.uppercased() ?? "")
  }
  var mods: NSEvent.ModifierFlags { .init(rawValue: flags) }
  var label: String {
    (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "")
      + (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + title
  }
  func matches(_ other: Self) -> Bool { code == other.code && flags == other.flags }
}
struct Shortcut: Identifiable {
  let id: String, name: String, key: BindingKey
  var global = false
}
@MainActor @Observable final class Keys {
  static let shared = Keys()
  var actions: [Shortcut] = []
  var values: [String: BindingKey] = [:]
  var refs: [EventHotKeyRef] = []
  var trigger: (String) -> Void = { _ in }
  var issue = ""
  var recording: String?
  init() {
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, e, _ in
        var id = EventHotKeyID()
        GetEventParameter(
          e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &id)
        let idx = Int(id.id)
        MainActor.assumeIsolated {
          let keys = Keys.shared
          if keys.actions.indices.contains(idx) { keys.trigger(keys.actions[idx].id) }
        }
        return noErr
      }, 1, &spec, nil, nil)
  }
  func load(_ list: [Shortcut]) {
    actions = list
    for s in list {
      values[s.id] =
        (UserDefaults.standard.data(forKey: "key." + s.id).flatMap {
          try? JSONDecoder().decode(BindingKey.self, from: $0)
        }) ?? s.key
    }
    refresh()
  }
  func set(_ id: String, _ k: BindingKey) {
    recording = nil
    if k.code >= 0
      && (values.contains { $0.key != id && $0.value.matches(k) }
        || k.matches(.init(8, .command, "C")))
    {
      issue = "快捷键冲突"
      return
    }
    if actions.first(where: { $0.id == id })?.global == true && k.code >= 0
      && k.mods.intersection([.control, .option, .command]).isEmpty
    {
      issue = "全局快捷键需要 ⌘、⌥ 或 ⌃"
      return
    }
    values[id] = k
    UserDefaults.standard.set(try? JSONEncoder().encode(k), forKey: "key." + id)
    refresh()
  }
  func refresh() {
    refs.forEach { UnregisterEventHotKey($0) }
    refs = []
    issue = ""
    for (i, s) in actions.enumerated()
    where s.global && UserDefaults.standard.object(forKey: "off." + s.id) as? Bool != true {
      guard let k = values[s.id], k.code >= 0 else { continue }
      var m = 0
      if k.mods.contains(.command) { m |= cmdKey }
      if k.mods.contains(.shift) { m |= shiftKey }
      if k.mods.contains(.option) { m |= optionKey }
      if k.mods.contains(.control) { m |= controlKey }
      var ref: EventHotKeyRef?
      if RegisterEventHotKey(
        UInt32(k.code), UInt32(m), EventHotKeyID(signature: 0x4d41_4355, id: UInt32(i)),
        GetApplicationEventTarget(), 0, &ref) == noErr, let ref
      {
        refs.append(ref)
      } else {
        issue = "无法注册 " + k.label + "，请更换快捷键"
      }
    }
  }
}
struct KeySettings: View {
  var body: some View {
    Form {
      ShortcutSection(title: "全局快捷键", actions: Keys.shared.actions.filter(\.global))
    }.formStyle(.grouped)
  }
}

struct ShortcutSection: View {
  let title: String
  let actions: [Shortcut]
  private var keys: Keys { .shared }
  var body: some View {
    Section(title) {
      if !keys.issue.isEmpty { Text(keys.issue).foregroundStyle(.red) }
      ForEach(actions) { s in
        HStack {
          Text(s.name)
          Spacer()
          Button(keys.recording == s.id ? "请按键…" : keys.values[s.id]?.label ?? "") {
            keys.recording = s.id
          }
          Button("停用") { keys.set(s.id, .init(-1, [], "已停用")) }
          Button("恢复") { keys.set(s.id, s.key) }
        }
      }
    }.onDisappear { keys.recording = nil }
  }
}

import SwiftUI

@MainActor @Observable final class Clipboard: MaculityTool {
  let id = "clipboard", name = "剪切板历史", icon = "clipboard"
  let shortcuts: [Shortcut] = [
    .init(id: "clipboard", name: "剪切板历史", key: .init(9, [.command, .shift], "V"), global: true),
    .init(id: "up", name: "上一条", key: .init(126, [], "↑")),
    .init(id: "down", name: "下一条", key: .init(125, [], "↓")),
    .init(id: "copy", name: "复制项目", key: .init(36, [], "↩")),
    .init(id: "pin", name: "置顶", key: .init(35, .command, "P")),
    .init(id: "delete", name: "删除", key: .init(51, .command, "⌫")),
    .init(id: "next", name: "下一类型", key: .init(48, [], "Tab")),
    .init(id: "prev", name: "上一类型", key: .init(48, .shift, "Tab")),
    .init(id: "detail", name: "展开详情", key: .init(124, [], "→")),
    .init(id: "back", name: "收起详情", key: .init(123, [], "←")),
    .init(id: "tag", name: "编辑标签", key: .init(17, .command, "T")),
    .init(id: "close", name: "关闭", key: .init(53, [], "Esc")),
  ]
  let h: History
  var query = ""
  var tag = ""
  var selection = ""
  var draft = ""
  var kind = Kind.all
  var wide = false
  var editing = false
  var list: [Entry] { h.rows.filter { $0.matches(query, kind, tag) } }
  var selected: Entry? { list.first { $0.key == selection } ?? list.first }
  init(_ history: History) { h = history }
  func start() {
    h.seen = h.board.changeCount
    h.start()
  }
  func stop() { h.timer?.invalidate() }
  func reset() {
    query = ""
    tag = ""
    selection = ""
    kind = .all
    wide = false
    editing = false
  }
  func makeContentView() -> AnyView { AnyView(ClipboardView(tool: self)) }
  func makeSettingsView() -> AnyView {
    AnyView(Preferences(h: h, shortcuts: shortcuts.filter { !$0.global }))
  }
  @discardableResult func handle(_ action: String) -> Bool {
    let p = PanelManager.shared
    if editing {
      if action == "close" {
        editing = false
        return true
      }
      if action == "copy" {
        saveTags()
        return true
      }
      return false
    }
    h.error = ""
    let items = list
    let i = items.firstIndex { $0.key == selection } ?? 0
    switch action {
    case "close": p.hide()
    case "detail", "back":
      if !query.isEmpty && !wide && action == "back" { return false }
      wide = action == "detail"
      p.resize(wide)
    case "next", "prev":
      let types = Kind.allCases
      kind =
        types[
          (types.firstIndex(of: kind)! + (action == "next" ? 1 : types.count - 1)) % types.count]
      selection = ""
    default:
      guard let row = selected else { return true }
      switch action {
      case "up", "down":
        selection = items[max(0, min(items.count - 1, i + (action == "up" ? -1 : 1)))].key
      case "copy": if h.copy(row) { p.hide() }
      case "pin":
        selection = row.key
        row.pin = row.pin == nil ? Date() : nil
        h.commit()
      case "delete":
        guard row.pin == nil else {
          h.error = "请先取消置顶"
          return true
        }
        h.remove([row])
        selection = list.isEmpty ? "" : list[min(i, list.count - 1)].key
      case "tag":
        selection = row.key
        draft = row.tags.joined(separator: ", ")
        editing = true
      default: return false
      }
    }
    return true
  }
  func saveTags() {
    h.rows.first(where: { $0.key == selection })?.tags = Array(
      Set(
        draft.components(separatedBy: CharacterSet(charactersIn: ",，")).map {
          $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })
    ).sorted()
    editing = false
    h.commit()
  }
}
struct Preferences: View {
  @Bindable var h: History
  let shortcuts: [Shortcut]
  @AppStorage("exclude") var excluded = Privacy.defaults
  var body: some View {
    Form {
      if h.permission {
        Section("剪切板访问") {
          Text("后台记录需要始终允许访问。首次请求后，请在系统设置中将 Maculity 的粘贴权限改为始终允许。")
          Button("请求访问") { _ = h.board.string(forType: .string) }
          Button("打开系统设置") {
            NSWorkspace.shared.open(
              URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
          }
        }
      }
      Toggle("暂停记录", isOn: $h.paused)
      Stepper("普通历史上限  \(h.limit)", value: $h.limit, in: 1...10000)
      Section("忽略这些应用（每行一个 Bundle ID）") {
        TextEditor(text: $excluded).frame(height: 110)
        Button("恢复默认排除列表") { excluded = Privacy.defaults }
      }
      if !h.error.isEmpty { Text(h.error) }
      ShortcutSection(title: "浮窗内快捷键", actions: shortcuts)
    }.formStyle(.grouped)
  }
}

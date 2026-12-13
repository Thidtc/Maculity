import SwiftUI

struct ClipboardView: View {
  @Bindable var tool: Clipboard
  @FocusState var search: Bool
  @Environment(\.colorScheme) private var scheme
  private var selectionFill: Color {
    scheme == .dark
      ? Color(red: 0.43, green: 0.69, blue: 1) : Color(red: 0.06, green: 0.34, blue: 0.78)
  }
  private var selectionText: Color { scheme == .dark ? .black : .white }
  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("搜索剪切板历史", text: $tool.query).lineLimit(1).frame(minWidth: 0, maxWidth: .infinity)
          .textFieldStyle(.plain).focused($search).onChange(
            of: tool.query
          ) { tool.selection = "" }
        if !tool.tag.isEmpty { TagBadge(tag: tool.tag, removable: true) { tool.tag = "" } }
      }.font(.title2).padding(.horizontal, 10).padding(.top, 6)
      HStack {
        ForEach(Kind.allCases, id: \.self) { k in
          Button(k.rawValue) {
            tool.kind = k
            tool.selection = ""
          }.padding(.horizontal, 12).padding(.vertical, 5).background(
            tool.kind == k ? Color.primary.opacity(0.12) : .clear, in: Capsule())
        }
        Spacer()
      }.buttonStyle(.plain)
      Divider()
      GeometryReader { area in
        HStack(spacing: 10) {
          results.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .clipped()
          if tool.wide {
            Divider()
            Group {
              if let item = tool.selected {
                detail(item).id(item.key)
              } else {
                Text("未选择项目").foregroundStyle(.secondary)
              }
            }.frame(width: max(0, area.size.width - 21) * 0.60).frame(maxHeight: .infinity)
              .clipped()
          }
        }
      }.frame(minHeight: 0, maxHeight: .infinity)
      Divider()
      HStack {
        Text(tool.h.error.isEmpty ? "\(tool.list.count) 条记录" : tool.h.error)
        Spacer()
        ForEach(["copy", "detail", "tag", "pin"], id: \.self) { id in
          if let s = tool.shortcuts.first(where: { $0.id == id }) {
            Button(s.name + " " + (Keys.shared.values[id]?.label ?? "")) { tool.handle(id) }
          }
        }
      }.font(.caption).foregroundStyle(.secondary).buttonStyle(.plain)
    }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).onAppear { search = true }
      .sheet(isPresented: $tool.editing) {
        VStack(alignment: .leading) {
          Text("编辑标签").font(.headline)
          TextField("用逗号分隔", text: $tool.draft).onSubmit { tool.saveTags() }
          ScrollView(.horizontal) {
            HStack {
              ForEach(Set(tool.h.rows.flatMap(\.tags)).sorted(), id: \.self) { t in
                TagBadge(tag: t) { tool.draft += ", " + t }
              }
            }
          }
          HStack {
            Spacer()
            Button("取消") { tool.editing = false }.keyboardShortcut(.cancelAction)
            Button("保存") { tool.saveTags() }.keyboardShortcut(.defaultAction)
          }
        }.padding().frame(width: 340)
      }
  }
  @ViewBuilder var results: some View {
    let selected = tool.selected?.key
    if tool.list.isEmpty {
      ContentUnavailableView(
        tool.h.permission ? "请在设置中允许剪切板访问" : "暂无匹配记录", systemImage: "clipboard")
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 3) {
            ForEach(tool.list, id: \.key) { item in
              let active = selected == item.key
              row(item, active: active).foregroundStyle(active ? selectionText : Color.primary)
                .padding(9).background(
                  active ? selectionFill : .clear,
                  in: RoundedRectangle(cornerRadius: 12)
                ).contentShape(Rectangle())
                .onTapGesture { tool.selection = item.key }
                .simultaneousGesture(
                  TapGesture(count: 2).onEnded {
                    tool.selection = item.key
                    tool.handle("copy")
                  })
            }
          }
        }.onChange(of: selected) { _, key in if let key { proxy.scrollTo(key) } }
      }
    }
  }
  func row(_ item: Entry, active: Bool) -> some View {
    let secondary = active ? selectionText.opacity(0.9) : Color.secondary
    return HStack(spacing: 10) {
      if item.type == Kind.image.rawValue, let thumb = NSImage(contentsOf: item.thumb) {
        Image(nsImage: thumb).resizable().scaledToFit().frame(width: 32, height: 32)
      } else {
        Image(
          systemName: item.paths.isEmpty
            ? (item.type == Kind.link.rawValue ? "link" : "text.alignleft") : "folder"
        ).frame(width: 32).font(.title3)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(item.body.prefix(200)).lineLimit(1)
        HStack {
          if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundle) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(
              width: 14, height: 14)
          }
          Text(item.source)
          ForEach(item.tags, id: \.self) { tag in
            TagBadge(tag: tag) { tool.tag = tag }
          }
        }.font(.caption).foregroundStyle(secondary).lineLimit(1)
      }
      Spacer()
      Text(item.date, style: .relative).font(.caption).foregroundStyle(secondary)
      if item.pin != nil {
        Image(systemName: "pin.fill").foregroundStyle(active ? selectionText : Color.orange)
      }
    }
  }
  func detail(_ item: Entry) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(item.source + " · " + item.date.formatted()).foregroundStyle(.secondary)
        if item.type == Kind.link.rawValue, let host = URL(string: item.body)?.host {
          Text(host).bold()
        }
        if item.type == Kind.image.rawValue {
          if let im = NSImage(contentsOf: item.picture) {
            Image(nsImage: im).resizable().scaledToFit()
          } else {
            Text("图片不可用")
          }
        }
        Text(item.body).textSelection(.enabled)
        ForEach(item.paths, id: \.self) { path in
          HStack {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(
              width: 24, height: 24)
            Text(path).textSelection(.enabled)
          }
          if !FileManager.default.fileExists(atPath: path) { Text("文件失效").foregroundStyle(.red) }
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
    }
  }
}

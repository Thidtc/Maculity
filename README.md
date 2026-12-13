# Maculity

macOS 26+ 菜单栏工具集。使用 Swift 6.4 Command Line Tools 构建，无第三方依赖。

```sh
swift build
swift test
./build.sh
open .build/Maculity.app
```

脚本生成本机架构的临时签名应用，未公证。重新打包后可能需要重新授权。建议固定应用位置后再设置登录启动。

## 首次使用

从菜单栏四格图标进入设置 → 剪切板历史，点击请求访问。按系统提示将 Maculity 剪切板访问设为始终允许。授权后新复制的项目才会进入历史。可在菜单栏暂停，或在通用设置禁用工具。

⌘⇧V 打开浮窗，直接键入搜索。↑ ↓ 选择，Tab 和 ⇧Tab 切换分类，→ 展开，← 收起。回车写回剪切板，返回原应用后按 ⌘V 粘贴。详情中选中文字后按 ⌘C。⌘P 切换置顶，⌘⌫ 删除，⌘T 编辑标签，点击标签筛选。Esc 关闭。快捷键设置中点击按键名称再输入组合键。

## 数据与隐私

记录保存在 ~/Library/Application Support/Maculity/history.plist，图片和缩略图在同目录的 Images 下。数据未单独加密。文件只保留路径。普通历史默认 500 条，降低上限将立即淘汰更旧的普通记录。需要取消置顶才能删除置顶项。

每 300ms 检查系统剪切板，可能漏掉间隔内的多次复制。优先读取 org.nspasteboard.source，否则用前台应用估算来源。排除列表按 Bundle ID 及其子标识匹配。密码扩展、缺失标记或切换应用都可能导致误判，处理敏感内容前建议暂停记录。退出后暂停状态重置。

## 扩展工具

在 Sources/Maculity 内实现 @MainActor MaculityTool，提供唯一 id、名称、图标、shortcuts、内容和设置视图。全局唤起动作的 id 必须等于工具 id，局部动作使用全局唯一的标识，如 notes.save。start 和 stop 管理后台资源，reset 重置展示状态，handle 返回是否消费按键。调用 PanelManager.shared.hide() 关闭浮窗。

在 AppDelegate.applicationDidFinishLaunching 中调用 registry.register(MyTool())。注册表负责菜单、设置、快捷键和启停。使用新工具验证菜单与热键唤起、禁用后资源释放、重启后配置恢复。

## 手工验收

使用无敏感信息的文本、URL、截图和 Finder 多选文件测试记录与回写。核对快捷键冲突、详情部分复制、标签编辑及多屏和全屏切换。检查浅色、深色及减少透明度设置。测试暂停、拒绝访问和恢复授权。

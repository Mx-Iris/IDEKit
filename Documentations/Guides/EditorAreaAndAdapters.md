# 编辑区状态机与 AppKitPlus 脱 Rx 适配器使用指南

本指南介绍如何在 `@Observable` 应用（如 `Machina`）或 `RxSwift` 应用（如 `RuntimeViewer`）中接入 `IDEKitCore` 的编辑区状态机与 `IDEKit` 的闭包装配适配器。

## 1. 在纯 Swift 层驱动 `EditorArea<Entry>`

将你的导航步骤类型遵循 `EditorNavigationEntry`：

- `==` 与 `hash(into:)` 按步骤**逻辑身份**比较，避免重复进入同一目标时产生冗余历史项；
- 若同一身份可能带有不同展示形态（如侧边栏补全后的泛型特化节点、额外分析详情），覆写 `hasSameContent(as:)`，使 `record(_:)` 与 `bringForward(_:showing:)` 在命中同一步骤时原地刷新内容。

```swift
import IDEKitCore

struct EditorStep: EditorNavigationEntry {
    let targetIdentifier: String
    let presentationRevision: Int

    static func == (left: Self, right: Self) -> Bool {
        left.targetIdentifier == right.targetIdentifier
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(targetIdentifier)
    }

    func hasSameContent(as other: Self) -> Bool {
        presentationRevision == other.presentationRevision
    }
}
```

打开条目时的推荐路由模式：

1. 先查 `editorArea.tabIdentifierToBringForward(insteadOfOpening: step, in: destination)`；
2. 命中已有标签时调用 `editorArea.bringForward(existingTab, showing: step)`；
3. 未命中时调用 `editorArea.open(step, in: destination)`。

`EditorOpenDestination` 只有当前标签、新标签、下一个分栏三个去处，都相对焦点分栏而言。要开到**指定的**分栏，或者在指定分栏旁边插入新分栏，用 `open(_:at:)`：

```swift
editorArea.open(step, at: .pane(paneIdentifier))
editorArea.open(step, at: .newPane(.below, relativeTo: paneIdentifier))
```

- 开到已有分栏时，条目记入它的当前标签；开到新分栏时，新分栏的历史里只有这一条。两种情况焦点都跟过去。
- 目标里的分栏已经不在时返回 `nil`，状态不变。
- `EditorLayout.paneTargets(includingNewPanes:)` 列出布局里的全部目标。让用户自己挑一个，用[分栏选择浮层](NavigationOverlay.md)。

## 2. 将 `EditorArea` 接到 `EditorTabBarAdapter` 与 `EditorJumpBarAdapter`

所有适配器均通过闭包输出事件，不引入任何响应式框架依赖：

- **`EditorTabBarAdapter<TabIdentifier, Icon>`**：通过 `TabBarSnapshot(pane:title:icon:)` 投影当前窗格标签并调用 `apply(_:)`；用户点击、关闭、拖拽重排分别经 `onSelectTab`、`onCloseTab`、`onReorderTabs` 回调回宿主路由器。若宿主拒绝关闭标签（不从快照中移除），适配器会在下一 runloop 回合自动恢复原标签。
- **`EditorJumpBarPathControl` + `EditorJumpBarAdapter<Item>`**：点击跳转栏路径项时适配器会立即把 `pathControl.selectedItem` 复原到当前展示项，再经 `onSelectItem` 上报目标项和修饰键（`NSEvent.ModifierFlags`），保证单一数据源始终由宿主控制；窗格失焦时设置 `adapter.isPaneFocused = false` 自动切换次级标签色。

## 3. 过滤字段与多级弹出菜单适配器

- **`NavigatorTextFilterFieldAdapter`**：默认使用 `UserDefaultsFilterFieldStateStore.shared` 持久化并跨页同步最近过滤历史；过滤代码文本行（如 Find 结果）时传 `endsTokensAtCommas: false`。自定义 `FilterFieldStateStoring` 的 `observeExternalStateChanges` 返回自取消的 `FilterFieldStateObservation`（可直接用 `init(notificationCenter:observer:)` 包装），确保适配器析构时从正确的中心精准注销。测试中可注入内存替身。
- **`NavigationPopoverAdapter<ItemIdentifier>`**：接收纯值类型 `NavigationPopoverContent<ItemIdentifier>`，点击带 `submenu` 的条目自动执行 push 导航，关闭选中叶子项后经 `onSelectItem` / `onSelectFooterItem` 回调。
- **`FindModePathControlAdapter` / `FindQueryFieldMenuAdapter`**：分别绑定查找模式路径树与 `NSFindPatternSearchField` 最近查询/模式插入菜单。
- **`RxSwift` 宿主接入**：在宿主 App 侧只需把闭包回调转发到 `PublishRelay.accept(_:)`，即可保持现有 ViewModel 不变。

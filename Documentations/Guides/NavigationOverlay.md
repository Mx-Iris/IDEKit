# 分栏选择浮层使用指南

`NavigationOverlay` 在窗口上盖一层透明浮层，让用户用鼠标或方向键从几个位置里挑一个，挑完把结果交回调用方。最常见的用法是打开条目之前选「开在哪个分栏，或者在哪里插入新分栏」。

所在模块：`IDEKit`。配套提案：[分栏选择浮层](../Evolutions/draft-navigation-overlay.md)。能打开看的例子：示例 App 的 Navigation Overlay 页。

## 1. 什么时候用

- **打开条目，去处由用户定**：分栏有三个以上，或者想插在某个指定分栏旁边。去处能由规则定的（当前标签、新标签、下一个分栏），直接用 `EditorArea.open(_:in:)`，不必弹浮层。
- **把焦点移到某个分栏**：同一个浮层，只列分栏。
- **在窗口里别的几块区域之间挑一个**：用第 4 节的通用入口，它不认识编辑器。

哪种点击、哪个快捷键弹出浮层由宿主决定，IDEKit 不管。

## 2. 编辑区一行接入

```swift
Task {
    guard let target = await NavigationOverlay.selectEditorPaneTarget(
        in: window,
        layout: editorArea.layout,
        initialPaneIdentifier: editorArea.focusedPaneIdentifier,
        accessibilityTitle: "Choose where to open \(entry.name)",
        paneTitle: { paneTitle(for: $0) },
        paneView: { paneViews[$0] }
    ) else { return }
    editorArea.open(entry, at: target)
}
```

- `paneTitle` 返回分栏的名字，只给 VoiceOver 读；`paneView` 返回占满那个分栏的视图。
- 默认高亮 `initialPaneIdentifier`，所以用户直接按 Return 就是「在当前分栏打开」。
- 高亮上的文字默认是 "Open in Editor" 与 "Open in New Editor"，用 `paneLabel`、`newPaneLabel` 改，传空串就不显示。

## 3. 只选分栏

`includesNewPanes: false` 时不列插入位置。移动焦点时高亮本身已经说清楚了，提示文字传空串：

```swift
Task {
    guard case .pane(let paneIdentifier)? = await NavigationOverlay.selectEditorPaneTarget(
        in: window,
        layout: editorArea.layout,
        initialPaneIdentifier: editorArea.focusedPaneIdentifier,
        includesNewPanes: false,
        paneLabel: "",
        accessibilityTitle: "Choose the editor to focus",
        paneTitle: { paneTitle(for: $0) },
        paneView: { paneViews[$0] }
    ) else { return }
    editorArea.focus(paneIdentifier)
}
```

## 4. 自定义目标

目标不是编辑区分栏时，自己列出目标，标识用任何 `Hashable` 类型：

```swift
let overlay = NavigationOverlay(
    targets: [
        NavigationOverlayTarget(id: "navigator", views: [navigatorView], accessibilityLabel: "Navigator"),
        NavigationOverlayTarget(
            id: "belowNavigator",
            views: [navigatorView],
            shape: .edge(.minY),
            label: "Insert Here",
            accessibilityLabel: "New area below the navigator"
        ),
    ],
    initialTargetIdentifier: "navigator",
    accessibilityTitle: "Choose where to put the list"
)
let selectedIdentifier = await overlay.selectTarget(in: window)
```

- 目标的区域是 `views` 里每个视图「安全区内、看得见」的部分合起来的外接矩形。
- `.edge` 用窗口坐标，y 向上：`.minY` 是下边，视图自己是不是 flipped 都一样。
- 方向键默认去几何上最近的目标。相邻的区域往往比自己的边更近，**有 `.edge` 目标时要设 `targetIdentifierForMove`，否则方向键可能越过插入位置**。第 2 节的入口已经设好。
- 同一个 `NavigationOverlay` 可以反复使用；`cancel()` 从外面结束正在进行的选择。

## 5. 按键与鼠标

| 操作 | 结果 |
|---|---|
| 方向键，或 `h` `j` `k` `l` | 移动高亮。列了插入位置时按分栏结构走，依次经过分栏与它们之间的插入位置 |
| ⌘ 加上面的键 | 只在分栏之间移动，跳过插入位置 |
| Return、Enter | 选中当前高亮 |
| Esc、⌘. | 取消 |
| 移动鼠标 | 高亮跟到指针下的目标；指针下没有目标时保持原来的 |
| 按下再在同一目标上松开 | 选中；在别处松开不算，浮层继续等 |

其余按键与快捷键都被浮层吃掉，不会触发主菜单。

## 6. 哪些情况返回 `nil`

每次调用恰好返回一次。返回 `nil` 表示用户没有选，调用方什么都不要做：

- 用户按了 Esc 或 ⌘.，或者调用方调了 `cancel()`；
- App 失去活跃、有菜单打开、别的窗口（包括被盖住的窗口自己）成为 key；
- 被盖住的窗口关闭、最小化或被移出屏幕；
- 同一个窗口上又弹出一个浮层，前一个先以 `nil` 结束；
- 调用方所在的 `Task` 被取消；
- 一个目标都没有（例如 `paneView` 对每个分栏都返回 `nil`），或者窗口本来就不在屏幕上。这两种情况浮层不出现，立刻返回。

## 7. 调用方必须遵守的契约

- **浮层开着时不要重建分栏视图。** 浮层认的是调用那一刻 `paneView` 给的视图对象；视图一离开窗口，对应的目标就不可选，换上来的新视图它不认识。要换布局就先结束选择。
- **`layout` 也是调用那一刻的。** 浮层开着时关掉的分栏不再可选，方向键会越过它；新开的分栏不会出现在浮层里。
- **选完之后仍要处理分栏已经不在的情况。** `EditorArea.open(_:at:)` 这时返回 `nil`，状态不变。
- **`paneView` 要返回占满分栏的视图，不要返回里面的文档视图。** 高亮只盖住给它的视图看得见的部分，文档比分栏短时就只盖住一截。

## 8. VoiceOver 文案

- `accessibilityTitle` 是浮层窗口的标题，说明这次选择是为了什么；带上条目名更清楚。
- 高亮的目标是一个按钮，随高亮改名，按下等于确认。分栏读 `paneTitle` 的返回值；分栏的插入位置读 "New editor to the right of Pane 1"、"New editor below Pane 1"；插在一整组分栏之后读出全组，如 "New editor to the right of Pane 2 and Pane 3"。
- `paneTitle` 要能区分各个分栏。两个分栏显示同一个文件时，给名字加上序号或位置。
- 插入位置的这几句固定是英文，便捷入口暂不支持本地化；需要时用第 4 节的通用入口自己写 `accessibilityLabel`。

## 延伸阅读

- [编辑区状态机与适配器](EditorAreaAndAdapters.md)：`EditorArea` 与 `open(_:at:)`
- [回归契约](../Internal/AppKitRegressionContracts.md)：改浮层实现之前先读「浮层窗口」一节

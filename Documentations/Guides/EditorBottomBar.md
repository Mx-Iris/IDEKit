# 编辑器底栏使用指南

`EditorBottomBarContainerView` 在编辑区底部放一条横贯全部分栏的栏。两端是宿主的固定按钮，中间是焦点分栏自己的条目，例如行列号。编辑器的内容从栏底下穿过，滚到底时最后一行停在栏的上边。

所在模块：`IDEKit`。配套提案：[编辑器底栏](../Evolutions/draft-editor-bottom-bar.md)。能打开看的例子：示例 App 的 Editor Bottom Bar 页。

## 1. 什么时候用

- **有些信息或开关要一直看得见**：光标在哪、选中了多少、文件名、面板的开关。
- 只在编辑区里用。窗口级的状态放工具栏；列表底下「一个筛选框加几个按钮」的那种栏，用 AppKitPlus 的 `NSFilterControlBar`。

整个编辑区只有一条栏，不是每个分栏一条，与 Xcode 一致。

## 2. 最小例子

栏里的条目是 AppKitPlus 的 `NSControlBarItem`，所以宿主也要依赖 `AppKitPlus-Release`（0.31.0 起）并 `import AppKitPlus`。

```swift
let container = EditorBottomBarContainerView(contentView: splitView)

let button = NSButton(image: image, target: self, action: #selector(toggleDebugArea(_:)))
button.isBordered = false
button.setFrameSize(NSSize(width: 30, height: 24))
container.bottomBar.areaContent.leadingItemGroups = [[NSControlBarItem(view: button)]]
```

- 外层数组是组，组与组之间自动有分隔线；内层是一组里的条目，按看到的顺序排。
- 条目用视图自己的大小，所以先定大小再建条目：标签改了字体要重新 `sizeToFit()`。`widthMode` 还可以让条目贴合内容或占满剩余的宽度。
- 一个视图只建一个条目，并且留着它反复用。

## 3. 焦点分栏的条目

每个分栏的控制器各有一份 `EditorBottomBarContent`，焦点到了哪个分栏，就把那一份交给栏：

```swift
// 分栏的控制器
let positionItem = EditorStatusTextItem()
lazy var bottomBarContent = EditorBottomBarContent(trailingItemGroups: [[positionItem]])

func selectionDidChange() {
    positionItem.text = "Line: \(line)  Col: \(column)"
}

// 焦点变化时
container.bottomBar.editorContent = focusedPaneController.bottomBarContent
```

- 只改文字不用动分组，栏会自己重排。条目有增减时才改 `leadingItemGroups`、`trailingItemGroups`；没显示着的那份也可以随时改，换上它时就是最新的。
- 没有分栏有焦点条目时设成 `nil`，只剩固定条目。
- 一份内容同时只在一条栏里：交给另一条栏，原来那条的 `editorContent` 就变成 `nil`。`areaContent` 是栏自己的，拿去当 `editorContent` 会直接终止。
- 条目要在 `areaContent` 与 `editorContent` 之间挪动时，先从原来那份去掉，再加进另一份：同一侧把一个条目列两次是使用错误。

## 4. 文字条目

`EditorStatusTextItem` 的样式与 Xcode 的行列号一样，数字等宽，光标移动时文字不会左右抖。文字写什么由宿主定，Xcode 有四种写法：

| 情形 | 文字 |
|---|---|
| 只有光标 | `Line: 12  Col: 5`（中间两个空格） |
| 选中一行以内 | `24 characters` |
| 选中跨行 | `3 lines` |
| 选中了几段 | `2 selected ranges` |

- 文字为空时条目连同旁边的分隔线一起消失。
- 用户可以关掉的条目，设它的 `isHidden`；之后文字再变也不会把它带回来。文字为空时它读到的也是 `true`，所以用户的选择要记在自己的设置里，不要拿读到的值取反。
- 文字只有一行，换行符不会把条目撑高。
- 放在后侧：放不下时整个隐藏，不会截掉半截数字。前侧固定宽度的条目从不隐藏，太窄时会被切掉。

## 5. 放不下的时候

依次让位：贴合内容或占满宽度的条目先变窄，窄到 `minimumWidth` 以下就隐藏，不分前后侧；然后焦点分栏的后侧条目隐藏，最后是固定的后侧条目。前侧固定宽度的条目不隐藏，必须留住的按钮放在那里。没有溢出菜单。

## 6. 容器做了什么

- 栏的高度算进内容的底部安全区。滚动视图默认会自己避开它；自己关掉 `automaticallyAdjustsContentInsets` 的，要自己留出 `safeAreaInsets.bottom`。
- 你在自己的视图上设的 `additionalSafeAreaInsets` 不会被改动，两者相加。
- 侧边栏盖住编辑区的一部分时，背景仍然铺满，条目只排在没被盖住的那段里。
- 容器的底部已经被别的东西盖住时（它自己有底部安全区），栏停在那上面。
- `isBottomBarHidden` 收起整条栏，并把高度还给内容。没有条目时栏仍然在，要不要收起由宿主定。
- 栏上点击不会落到底下的编辑器，指针是箭头。
- 背景：开着 `AppleInternal` trait 且是 macOS 26 起，用系统的滚动边缘效果，与 Xcode 一样；否则是系统材质。
- 栏贴着窗口底角时，macOS 26 起两侧各留 16 点，避开圆角；别处是 8 点。

要把栏放到别的地方（例如调试区顶部），单独用 `EditorBottomBar`：给它宽度就行，高度是它自己的，背景要自己放。

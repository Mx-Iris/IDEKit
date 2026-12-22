# 代码片段画廊使用指南

`ExhibitGalleryViewController` 是一个可滚动的页面，竖排多张可折叠的卡片，每张卡片一个标题栏加一段由宿主提供的内容。最常见的用法是把一个符号的全部引用处排在一页里，每张卡片放一段代码，不必逐条点开再返回。

所在模块：`IDEKit`。配套提案：[代码片段画廊](../Evolutions/draft-exhibit-gallery.md)。能打开看的例子：示例 App 的 Exhibit Gallery 页。

## 1. 什么时候用

- **要同时对照好几段内容**，而且每段的高度不一样、可能很长。
- 只是一张可以选的列表，用 `NSTableView`；同屏固定两三块内容，用 `EditorSplitView`。

画廊只管卡片：滚动、折叠、选中、浮在页面顶部的标题。卡片里显示什么、折叠与选中状态要不要保存，由宿主决定。

## 2. 最小例子

```swift
let gallery = ExhibitGalleryViewController<ReferenceIdentifier>()
gallery.exhibits = references.map { reference in
    Exhibit(id: reference.id, title: reference.functionName, subtitle: reference.address) {
        SnippetViewController(text: reference.snippet)
    }
}
gallery.onActivateExhibit = { identifier in
    router.open(identifier)
}
```

- 列表变了就再设一次 `exhibits`。标识没变的卡片保留内容、展开状态和选中状态，标题栏跟着新值刷新。
- 闭包在卡片第一次出现在屏幕上且展开时才调用。折叠或滚远后内容会被拆掉，再出现时重新调用；需要留住的状态放在宿主的模型里。
- 要重建某张卡片的内容，调 `reloadContent(of:)`。
- 标题栏右侧放控件用 `makeHeaderControls`。`toolTip` 在整个标题栏上显示；指针停在被截断的标题或副标题上时，系统改为显示那段文字的全文。
- 没有卡片时只有背景。要提示时设画廊的 `contentUnavailableConfiguration`。

## 3. 内容怎么上报高度

内容控制器设自己的 `preferredContentSize.height`，画廊跟着变；宽度不用管，由画廊给。

```swift
override func viewDidLayout() {
    super.viewDidLayout()
    guard view.bounds.width != measuredWidth else { return }
    measuredWidth = view.bounds.width
    preferredContentSize.height = measureHeight(forWidth: measuredWidth)
}
```

- 高度取决于宽度时，照上面在 `viewDidLayout()` 里按宽度算。画廊会在同一次布局里用上新高度，用户看不到跳动。
- 没上报之前用 `estimatedContentHeight`（默认 400）。估得接近一些，滚动条的长度就准一些。
- 0、负数与非有限的高度不算数，卡片保持原来的高度。

## 4. 长文本怎么只排可见部分

内容要整高放进卡片，不能自带竖向滚动，外层只有画廊一个滚动视图。几千行的文本因此必须只排看得见的部分。

**不能只放一个 `NSTextView` 了事。** 它确实只排可见的行，但总高和每行的位置是按已经排过的行估计的：几千行时会差几百行，末尾几百行可能滚不到，滚动途中还会往回跳。

要自己做两件事：

1. **量高度。** 等宽字体只需要真排两种行：会折行的，以及含制表符或中日韩等其他字体字符的（它们的宽度不能按字数乘出来）。五千行约几毫秒到几十毫秒。
2. **按可见区摆正文本。** 让内容控制器遵循 `ExhibitVisibleRectObserving`，在 `exhibitVisibleRectDidChange(_:)` 里找出第一个可见的行，把文本视图挪到这一行该在的位置。

完整做法见示例 App 的 [`SnippetViewController.swift`](../../Examples/IDEKitExample/IDEKitExample/Demos/SnippetViewController.swift)。

`exhibitVisibleRectDidChange(_:)` 的约定：

- 矩形用内容视图自己的坐标；内容滚出屏幕时收到一次空矩形。
- 工具栏底下透出来的部分也算可见。
- 在画廊布局的过程中调用，可以在里面设 `preferredContentSize`。

## 5. 滚动

| 方法 | 作用 |
|---|---|
| `scrollToExhibit(_:placement:animated:)` | 滚到某张卡片 |
| `scrollToVisible(_:inExhibit:placement:animated:)` | 滚到某张卡片内容里的一块矩形，用内容视图的坐标；卡片折叠着就先展开 |

`placement` 有三种：`.minimal`（走最短的路，已经看得见就不动）、`.centeredIfNeeded`（看不见才居中）、`.centered`（总是居中）。比页面还高的目标居中时对齐上沿。

- **目标会一直有效，直到用户自己滚动。** 途中的卡片陆续报出真实高度时，目标不会漂走，不需要延迟再滚一次。
- 视图还没加载、内容还没建时也可以调用。
- 动画只用于不到一页的距离；用户打开了「减弱动态效果」时直接到位。
- 设 `selectedExhibitIdentifiers` 不会滚动，需要时自己接着调 `scrollToExhibit`。
- **内容要把自己的某一行滚出来时，也调画廊的 `scrollToVisible(_:inExhibit:)`**，不要调 `NSView.scrollToVisible(_:)`。后者不知道有浮动标题，目标会贴着页面顶部，被标题盖住 36 pt。系统文本视图扩选到屏幕上沿以外时走的也是后者，画廊拦不到，这时最上面一两行可能在标题底下。

## 6. 选中、键盘与打开

点标题栏选中卡片，并让页面得到键盘焦点。内容得到键盘焦点时，它所在的卡片随之成为唯一选中的一张。

| 操作 | 结果 |
|---|---|
| 单击标题栏，或内容四周的边缘 | 只选这一张 |
| ⌘ 单击 | 加选或取消 |
| ⇧ 单击 | 从上次点的那张选到这一张 |
| 单击卡片之间的空白 | 全部取消选中；按着 ⌘ 或 ⇧ 时不变 |
| 双击标题栏 | 选中并触发 `onActivateExhibit` |
| ⌘ 点折叠按钮 | 全部折叠或全部展开 |
| ↑ ↓ | 选上一张、下一张 |
| ⌥↑ ⌥↓ | 选第一张、最后一张 |
| ⇧ 加上面两行的键 | 扩选 |
| ← → | 折叠、展开选中的卡片 |
| ⌘← ⌘→ | 全部折叠、全部展开 |
| Return、Enter | 恰好选中一张时触发 `onActivateExhibit` |
| ⌘A（Edit 菜单的 Select All） | 全选 |
| Page Up、Page Down、Home、End | 滚动页面，不改变选中 |

- 点折叠按钮和标题栏里的控件不改变选中；点内容也不直接改变，要看内容接不接受键盘焦点。
- 键盘表只在页面自己有焦点时有效。焦点在内容里时，按键全归内容，内容没处理的也不会作用于页面；Select All 此时是灰的，除非内容自己实现了它。
- 想让用户一打开就能用方向键，显示后把焦点交给页面：`window.makeFirstResponder(gallery.preferredFirstResponder)`。
- 选中的环有两种深浅：页面有键盘焦点且窗口在用时是深色，焦点在内容或标题栏控件里、或窗口不在用时是淡色。
- ⌘A 要求 App 有 Edit 菜单，且 Select All 的 action 是 `selectAll(_:)`、target 为空。

三个回调 `onSelectionChange`、`onExpansionChange`、`onActivateExhibit` **只在用户操作时触发**，代码设置时不触发。`exhibits` 里去掉了选中的卡片也不触发，需要时设完自己读一次 `selectedExhibitIdentifiers`。

## 7. 调用方必须遵守的契约

- **标识在一组卡片里唯一。** 重复时调试构建会断言失败，发布构建只保留第一个。
- **内容不要来回报两个高度。** 例如内容因为出现滚动条而变窄、变高，又因为变高而不需要滚动条。画廊会忽略这一轮里已经报过的高度，卡片停在上一个高度，看起来就是内容被截掉一截或多出空白。每次布局都多要一点高度的内容也会被停下。
- **不要在布局之外异步地来回改高度。** 每次改动都算新的一轮，画廊挡不住，页面会一直重排。
- **标题栏控件的状态不要存在控件里。** `makeHeaderControls` 会对同一张卡片调用两次以上：卡片自己一份，标题浮动时另有一份。每次都要返回新的视图，状态从宿主的模型读，改动写回模型。**两份控件不会自动同步，重设 `exhibits` 也不会重建它们**：显示状态的控件（例如复选框）要自己跟着模型变，比如观察模型，否则在浮动那份上改了，滚回去看到的还是旧值。
- **标题栏里的输入框可能随滚动失去焦点。** 卡片自己的标题栏被浮动的那份替代时（反过来也一样），正在编辑的控件会结束编辑，键盘焦点交给页面；值不合法、控件拒绝结束编辑时也一样。不要依赖滚动之后还能接着输入。
- **不要长时间占用主线程。** 画廊的滚动与布局都在主线程上，这样浮动标题才不会比卡片晚一拍；代价是主线程一忙，滚动就跟着卡。解析、着色这类工作放到后台。

## 8. VoiceOver

画廊是一个列表，每张卡片是以标题命名的组，会报出是否选中、是否展开。每张卡片提供「Expand / Collapse」与「Open」两个动作，后者只在设了 `onActivateExhibit` 时才有。这几个词固定是英文，暂不支持本地化。

标题栏里的控件由宿主自己加标签，只有图标的按钮不要漏掉。

## 延伸阅读

- [回归契约](../Internal/AppKitRegressionContracts.md)：改画廊实现之前先读「画廊布局」一节
- [分栏选择浮层](NavigationOverlay.md)：打开一张卡片时，让用户挑开在哪个分栏

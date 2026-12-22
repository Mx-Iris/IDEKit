# Draft - 分栏选择浮层

- **状态**: In Progress
- **作者**: JH
- **创建日期**: 2026-12-22
- **最后更新**: 2026-12-22
- **所属愿景**: 无
- **关联提案**: [`0001`](0001-initial-idekit-package.md)（`EditorLayout` / `EditorArea` 的来源）、[`draft-exhibit-gallery`](draft-exhibit-gallery.md)（同一批从 Xcode 移植的组件，互不依赖）
- **实现分支 / PR**: `feature/navigation-overlay`
- **配套文档**: [`NavigationOverlay.md`](../Guides/NavigationOverlay.md)、[`AppKitRegressionContracts.md`](../Internal/AppKitRegressionContracts.md) 第 7 节
- **网页版**: 同目录同名的 `.html`

## 摘要

打开一个条目之前，在窗口上盖一层透明浮层，让用户用鼠标或方向键选「在哪个分栏打开」，也可以选两个分栏之间的位置插入新分栏。
选中的地方用强调色标出，并写明会发生什么（Open in Editor / Open in New Editor）。
同一个浮层也能只列分栏、不列插入位置，用来做「把焦点移到某个分栏」。
Machina 与 RuntimeViewer 分栏一多，就不必再靠「下一个分栏」去猜条目会开在哪。

## 动机

`EditorArea.open(_:in:)` 现在只有三个去处：当前标签、新标签、下一个分栏（`Sources/IDEKitCore/EditorArea/EditorIdentifiers.swift` 的 `EditorOpenDestination`）。

- **三个以上分栏时，用户指定不了目标。** `.nextEditorPane` 按阅读顺序取下一个（`EditorArea.swift` 的 `open(_:in:)`）。要开到别的分栏，只能先点那个分栏，再回来点条目；而条目常在被点掉的那个分栏里。
- **已有多个分栏时，没有「打开到新分栏」。** `.nextEditorPane` 只在仅有一个分栏时才新建；其余情况要先 `addPane` 再 `open`，而 `addPane` 会把当前条目放进新分栏，它的后退历史里就多出一条用户没打开过的内容。
- **插入位置只能相对当前焦点分栏。** `EditorArea.insertPane` 固定以 `focusedPaneIdentifier` 为基准，宿主没有办法在别的分栏旁边插入。

Machina 是看反汇编、引用和类型的工具，同时开三四个分栏对照是常态，正好落在这三个缺口上。Xcode 用 `IDENavigationOverlay` 解决同一个问题。

## 前期调研

以下地址都属于 IDEKit.framework，Xcode 27.2（27B52，UUID `443917F3-EEF8-3ED5-AB2F-30D51C54231C`），取自 `/Volumes/RE/Xcode/27.2-27B52/IDEKit/` 的导出，用 `swift-disassembler` 读 `/Applications/Xcode-27.2.0.app` 里的同一份二进制。

### Xcode 的浮层怎么工作

- **两个入口用同一个浮层**：打开目标设为「询问」时（`_doOpenIn_Ask_…` 0x14A0C8，分栏加插入位置）；⌘J「Move focus to editor」（`moveFocusToEditor:` 0x3C152C，只列分栏，提示文字为空）。
- **浮层是一个透明的子窗口**：盖在父窗口上方，四边各比父窗口大 10 pt（0x8350EC）；接收鼠标移动，能成为 key window；淡入 0.2 s（0x83F2A8）。父窗口移动或缩放时跟着调整，自己的 frame 被别人改动就取消（0x83F464）。
- **目标是一组矩形**：
  - 分栏取视图的安全区与可见区之交（0x83AA84），命中区再向内缩 2 pt（0x83AC64）。
  - 插入位置是贴着某条边的 4 pt 粗条，沿边两端各长出 2 pt（0x839D94），命中区向两侧各扩 50 pt（0x839FC0）。
  - 插入位置排在分栏前面（0x8352C0），所以 50 pt 的重叠带里插入位置优先。
- **给哪些目标**（`_navigationOverlayTargetsForWindowController:` 0x1499A8）：
  - 根分栏：分栏本身、右边、下边；
  - 子分栏组里的分栏：分栏本身，以及沿子组方向的那条边；
  - 每个子分栏组：再加一条沿根方向的边，表示插在整组之后。
- **方向键按分栏结构走，不按几何**（`IDENavigationOverlayEditorAreaDelegate`，0x837360、0x837AE4、0x838CB8）：规则整理在「详细设计」。按住 ⌘ 时跳过插入位置，改用几何规则：取该方向上更远的目标里（按朝向当前目标的那一侧比），离当前那条边中点最近的一个（0x83EAC4、0x84497C、0x8447BC）。
- **按键**（0x83D108）：方向键与 `h` `j` `k` `l` 移动，Return / Enter 确认，Esc 取消，其余快捷键一律吃掉（只放行新建窗口、新建标签、切换标签五个菜单动作，0x840E2C）。
- **这些事会取消浮层**：App 失去活跃、任何菜单开始跟踪、别的窗口成为 key（0x834548、0x83B3D8）。
- **样式**：
  - 分栏高亮：强调色填充 25%（按下时 35%）、2 pt 强调色边框、圆角 5。
  - 插入条：强调色、圆角 2，两端各一个直径 8 pt 的圆点，外圈 1 pt 对比描边（浅色下白、深色下黑）；分栏高亮没有对比描边。
  - 提示文字：高亮正中的强调色胶囊，圆角 5，13 pt medium 白字，内边距左右各 12、上下各 6，超出浮层时推回来（0x83C620）。
  - 高亮移动动画 0.15 s，按下的闪动 0.025 s。
- **提示文字**（0x14A74C）：分栏是 "Open in Editor"，插入位置是 "Open in New Editor"。
- **无障碍**：窗口标题说明意图（"Choose navigation destination for document"），里面放一个按钮元素，标题随高亮更新并发出 title changed 通知，按下等于确认。

### 查证后推翻的假设

- **「按住 ⌘ / ⌥ 能改成在新窗口、新标签打开」在 27.2 里是死代码。** 提示文字（"Open in New Tab"、"Open in New Window"）和目标类型 `IDENavigationOverlayNewWindowTarget` 都在，但开关 `allowAlternateSelectionTypes` 除了构造时写 `false`，整个镜像里没有第二处写入。所以不移植。
- **App 失去活跃时 Xcode 不回报取消**：关闭浮层的那条路径没有调用 `selectionHandler`（0x836428）。照抄会让等结果的一方永远等下去，本提案改成恰好回报一次。

### IDEKit 已有的部分

- `EditorLayout` 就是照 Xcode 的两层分栏规则写的，`insert(_:placed:relativeTo:)` 覆盖了浮层的全部插入结果，包括「插在整个子分栏组之后」（对组内任一分栏、按根方向插入时走的就是这一支）和「只有一个分栏时改变根方向」。
- 缺的是：列出目标、方向键规则、相对任意分栏打开条目。
- 使用方：Machina 刚接入 IDEKit 0.1.0，还没有编辑区代码；RuntimeViewer 的 `next` 分支仍用自己的一份 `EditorLayout`。没有需要迁就的旧调用。

## 提议方案

分两层，与 IDEKit 现有分层一致：

1. **`IDEKitCore` 加「目标」模型**：一个值类型 `EditorPaneTarget`，表示「某个分栏」或「某个分栏旁边的新分栏」。`EditorLayout` 能列出全部目标、按方向给出下一个目标，`EditorArea` 能把条目直接打开到一个目标。这一层不碰视图，可以单独测。
2. **`IDEKit` 加浮层**：`NavigationOverlay` 只认识「一组带标识的目标，每个目标由几个视图围出一块区域」，不知道编辑器的存在。另给一个便捷入口，直接收 `EditorLayout` 和「分栏标识 → 视图」的闭包。

行为规则：

- **一次选择，恰好一个结果**：入口是 `async` 函数，返回选中的目标；取消、App 失活、菜单打开、父窗口关闭、调用方的 `Task` 被取消，都返回 `nil`。
- **同一个窗口同时只有一个浮层**：再开一个时，前一个先以取消结束。
- **鼠标**：移动时高亮跟到指针下的目标，移到空处保持原高亮；按下时高亮加深，拖出时变回、拖回再加深，在同一目标上松开才算选中，在别处松开则继续等待。Xcode 不看松开的位置，这里照按钮的习惯改了。
- **键盘**：与 Xcode 一致。默认高亮在焦点分栏，所以直接按 Return 就是「在当前分栏打开」。
- **选完之后**：浮层关闭，父窗口重新成为 key window，原来的 first responder 不变。
- **减弱动态效果**：系统开启「减弱动态效果」时，高亮直接跳到位，不做移动动画。
- **目标失效**：浮层开着时分栏被关掉，它的视图离开了窗口，对应目标随即不可选；`EditorArea.open(_:at:)` 收到已不存在的分栏时返回 `nil`，状态不变。

### 非目标

- **⌘ / ⌥ 改成新窗口、新标签打开**：Xcode 自己也没启用，见调研。
- **一次覆盖多个窗口**：Xcode 会给同一工作区的每个窗口各盖一层。IDEKit 的 `EditorArea` 是单窗口的值类型，没有「工作区里的所有窗口」这个概念，等宿主有了再说。
- **浮层开着时还能点窗口标签栏**：只在多窗口版本里才有意义，跟着上一条走。
- **决定什么时候弹浮层**：哪种点击、哪个快捷键触发，由宿主定。
- **最大化分栏的处理**：IDEKit 没有最大化。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Sources/IDEKitCore/Presentation/MoveDirection.swift` · `MoveDirection` | 新增 | 上下左右四个方向 | 浮层不认识编辑器，方向类型要中立 | 1 |
| `Sources/IDEKitCore/EditorArea/EditorPaneTarget.swift` · `EditorPaneTarget` | 新增 | 目标枚举 | 浮层与编辑区之间的共同语言 | 1 |
| 同上 · `extension EditorLayout` | 新增 | `paneTargets(includingNewPanes:)`、`paneIdentifiers(spannedBy:)`、`paneTarget(_:from:)` | 列目标、算区域、方向键规则 | 1 |
| `Sources/IDEKitCore/EditorArea/EditorLayout.swift` · `Location`、`location(of:)` | 修改 | `private` 改成 `internal` | 同模块的扩展要用到 | 1 |
| `Sources/IDEKitCore/EditorArea/EditorArea.swift` · `EditorArea` | 修改 | 新增 `open(_:at:)`；`insertPane` 加「相对哪个分栏」参数 | 打开到任意目标 | 2 |
| `Sources/IDEKit/NavigationOverlay/NavigationOverlayTarget.swift` · `NavigationOverlayTarget` | 新增 | 目标的标识、围成区域的视图、形状、提示文字 | 浮层的输入 | 3 |
| `Sources/IDEKit/NavigationOverlay/NavigationOverlayGeometry.swift` | 新增 | 高亮区、命中区、几何最近规则（纯函数） | 不开窗口就能测 | 3 |
| `Sources/IDEKit/NavigationOverlay/NavigationOverlayWindow.swift` · `NavigationOverlayWindow` | 新增 | 透明子窗口、键盘与鼠标入口、无障碍元素 | 承载浮层 | 5 |
| `Sources/IDEKit/NavigationOverlay/NavigationOverlayHighlightView.swift` · `NavigationOverlayHighlightView` | 新增 | 高亮、插入条、圆点、提示胶囊的图层 | 显示 | 5 |
| `Sources/IDEKit/NavigationOverlay/NavigationOverlaySession.swift` · `NavigationOverlaySession` | 新增 | 非泛型的会话：当前高亮、确认、取消、父窗口跟踪、每窗口唯一 | 行为集中一处，泛型外壳保持很薄 | 5、6 |
| `Sources/IDEKit/NavigationOverlay/NavigationOverlay.swift` · `NavigationOverlay` | 新增 | 公开入口：泛型标识与 `async` 结果 | 宿主调用 | 6 |
| `Sources/IDEKit/NavigationOverlay/NavigationOverlay+EditorPane.swift` | 新增 | 收 `EditorLayout` 的便捷入口 | 编辑区一行接入 | 7 |
| `Examples/IDEKitExample/IDEKitExample.xcodeproj` | 新增 | 只放演示页的 macOS App，源码目录与磁盘同步，引用本地包 `../..` | IDEKit 没有能打开看的地方 | 4 |
| `Examples/IDEKitExample/IDEKitExample/`：`AppDelegate`、`ExampleLaunchArguments`、`Browser/`、`Catalog/` | 新增 | 左侧演示列表、右侧演示页；启动参数可直接进某一页、某个状态 | 截图验收时不用点击 | 4 |
| 同上 · `Demos/NavigationOverlayDemoViewController.swift` | 新增 | 三个分栏的编辑区，按钮与 ⌘J 弹出浮层 | 演示与验收 | 4、7 |
| `Tests/IDEKitCoreTests/EditorPaneTargetTests.swift` | 新增 | 目标清单、方向键规则、`open(_:at:)` | 核心规则 | 1、2 |
| `Tests/IDEKitTests/NavigationOverlayTests.swift` | 新增 | 几何、会话、按键、取消路径 | 浮层行为 | 3、5–7 |
| `Documentations/Guides/NavigationOverlay.md` | 新增 | 使用指南 | 宿主怎么接 | 7 |
| `Documentations/Guides/EditorAreaAndAdapters.md` | 修改 | 补 `open(_:at:)`，链接到新指南 | 它是 `EditorArea` 的使用指南 | 7 |
| `Documentations/Internal/AppKitRegressionContracts.md` | 修改 | 加「浮层窗口」一节 | 记录不能改坏的几条 | 7 |
| `AGENTS.md`、`README.md`、`.gitignore` | 修改 | 示例 App 的位置、构建命令与启动参数；`.gitignore` 原来忽略所有 `.xcodeproj`，给示例工程开例外 | 新增了工程 | 4 |
| `Documentations/README.md`、`Documentations/Evolutions/README.md` | 修改 | 登记指南与提案 | 索引 | 7 |

## 架构图

```text
IDEKitCore
  Presentation/
+   MoveDirection                     .up .down .left .right
  EditorArea/
    EditorLayout                    ~ Location becomes internal
+   EditorPaneTarget                  .pane(id) | .newPane(placement, relativeTo: id)
+   EditorLayout.paneTargets / paneTarget(_:from:) / paneIdentifiers(spannedBy:)
    EditorArea                      ~ + open(_:at:)

IDEKit
+ NavigationOverlay/
+   NavigationOverlay<ID>             public, generic, async result
+     └─ NavigationOverlaySession     internal, targets by index, one per parent window
+          ├─ NavigationOverlayWindow          child window: keys, mouse, accessibility
+          ├─ NavigationOverlayHighlightView   layers only
+          └─ NavigationOverlayGeometry        pure functions
+   NavigationOverlayTarget<ID>       public value
+   NavigationOverlay+EditorPane      the only file here that knows EditorLayout

+ Examples/IDEKitExample              app, local package ../.. ; not a package target
```

```text
host: click on an entry
  └─ NavigationOverlay.selectEditorPaneTarget(in: window, layout:, …)
       ├─ layout.paneTargets(includingNewPanes:)
       ├─ paneView(paneID) ──────────────► frames, re-read on every change
       ├─ arrow key ──► layout.paneTarget(direction, from:)     ⌘ held ──► Geometry.nearest
       └─ returns EditorPaneTarget?
  └─ editorArea.open(entry, at: target)
       ├─ .pane(id)                 record in that pane's active tab, focus it
       └─ .newPane(placement, id)   layout.insert(new, placed:, relativeTo: id), focus it
```

## 界面原型图

三个分栏（左右两列，右列上下叠放），焦点在左侧分栏，指针停在左侧分栏的右边：

```text
┌─ parent window : NSWindow (stays main) ─────────────────────────────────────┐
│ ┌ + NavigationOverlayWindow : NSWindow (child, clear, key) ───────────────┐ │
│ │  toolbar / tab bar area: covered, not a target                          │ │
│ │ ┌ pane A ───────────────────────●┌ pane B ────────────────────────────┐ │ │
│ │ │                               ┃│                                    │ │ │
│ │ │                               ┃├────────────────────────────────────┤ │ │
│ │ │            ┌──────────────────┸┴─┐ pane C                           │ │ │
│ │ │            │ Open in New Editor  │                                  │ │ │
│ │ │            └──────────────────┰┬─┘                                  │ │ │
│ │ │                               ┃│                                    │ │ │
│ │ └───────────────────────────────●└────────────────────────────────────┘ │ │
│ └─────────────────────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────────┘
  ┃ insertion bar, 4 pt, dots at both ends      hit area: 50 pt to each side
```

高亮在分栏本身时：

```text
│ ┌═ pane A ══════════════════════┐┌ pane B ────────────────────────────┐ │
│ ║ accent fill 25 %, 2 pt border ║│                                    │ │
│ ║       ┌────────────────┐      ║├────────────────────────────────────┤ │
│ ║       │ Open in Editor │      ║│ pane C                             │ │
│ ║       └────────────────┘      ║│                                    │ │
│ └═══════════════════════════════┘└────────────────────────────────────┘ │
```

```text
  parent window : NSWindow
    contentViewController …                 untouched, keeps its first responder
+   NavigationOverlayWindow : NSWindow      childWindows, ordered above
+     NavigationOverlayHighlightView : LayerBackedView   contentView, not flipped
+       contrastLayers : [CALayer]          edges only: bar and dots, 1 pt larger, behind them
+       highlightLayer : CALayer            fill / border from the current target
+       endDotLayers : [CALayer]            edges only
+       labelLayer : CALayer → CATextLayer  text: NavigationOverlayTarget.label
+     accessibilityElement : NSAccessibilityElement   role .button, press = confirm
```

## 详细设计

### `IDEKitCore`

```swift
/// Where an entry can be opened in a laid-out editor area.
public enum EditorPaneTarget: Hashable, Sendable {
    /// A pane that is already there.
    case pane(EditorPaneIdentifier)

    /// A new pane beside an existing one, placed as `EditorLayout.insert(_:placed:relativeTo:)` places it.
    case newPane(EditorPanePlacement, relativeTo: EditorPaneIdentifier)
}

/// The way an arrow key moves, shared by everything in IDEKit the arrow keys move through.
public enum MoveDirection: Hashable, Sendable, CaseIterable {
    case up, down, left, right
}

extension EditorLayout {
    /// Every target of the layout, in reading order, each pane followed by the edges a new pane can take.
    public func paneTargets(includingNewPanes includesNewPanes: Bool = true) -> [EditorPaneTarget]

    /// The panes whose combined area `target` belongs to: one pane, or every pane of a child split
    /// when the new pane goes after the whole split.
    public func paneIdentifiers(spannedBy target: EditorPaneTarget) -> [EditorPaneIdentifier]

    /// The target an arrow key moves to from `target`, or `nil` at the edge of the layout.
    public func paneTarget(_ direction: MoveDirection, from target: EditorPaneTarget) -> EditorPaneTarget?
}

extension EditorArea {
    /// Shows `entry` at `target`, returning the pane that displays it and now has focus, or `nil`
    /// when the target's pane is no longer in the area.
    @discardableResult
    public mutating func open(_ entry: Entry, at target: EditorPaneTarget) -> EditorPaneIdentifier?
}
```

**目标清单**。根方向 `side`，子分栏组方向 `cross = side.opposite`：

| 分栏所在 | 给出的目标 |
|---|---|
| 根上的分栏 | `.pane(p)`、`.newPane(.onRight, p)`、`.newPane(.below, p)` |
| 子分栏组里的分栏 | `.pane(p)`、`.newPane(cross, p)` |
| 每个子分栏组，列在组内分栏之后 | `.newPane(side, 组内最后一个分栏)` |

最后一行固定用组内**最后一个**分栏作代表，保证同一处位置只有一个值。`paneIdentifiers(spannedBy:)` 对它返回组内全部分栏，其余目标返回自己的一个分栏。用组内别的分栏表示同一条边也认，返回值一律是代表写法；但两种写法作为枚举值不相等，拿外来的目标去清单里查找前要留意。

**方向键规则**（照 0x837AE4、0x837360、0x838CB8 整理）。「前进」指右与下，「后退」指左与上；「自己的方向」指该分栏所在那一级的排列方向：

| 当前高亮 | 按键 | 去处 |
|---|---|---|
| 分栏 | 前进，自己的方向 | 自己的那条边 |
| 分栏 | 前进，另一个方向 | 根分栏：自己的另一条边；组内分栏：整组的边 |
| 分栏 | 后退，自己的方向 | 前一个兄弟的边，没有就不动 |
| 分栏 | 后退，另一个方向 | 根分栏：不动；组内分栏：整组前一项的边 |
| 分栏的边 | 后退，沿这条边的朝向 | 分栏自己 |
| 分栏的边 | 前进，沿这条边的朝向 | 边在自己的方向上：下一个兄弟（是子组就取第一个分栏）；否则不动 |
| 分栏的边 | 前进，垂直方向 | 根分栏：自己的另一条边；组内分栏：整组的边 |
| 分栏的边 | 后退，垂直方向 | 根分栏：该方向是根方向时取前一个兄弟的边，否则不动；组内分栏：整组前一项的边 |
| 整组的边 | 后退（根方向或组方向） | 组内第一个分栏 |
| 整组的边 | 前进，组方向 | 组内最后一个分栏 |
| 整组的边 | 前进，根方向 | 下一项（是子组就取第一个分栏） |

`includingNewPanes` 为 `false` 的浮层不走这张表，方向键用几何规则。

去处不可用时（没有视图，或浮层开着时关掉了），沿同一方向从那个去处继续走，直到有可用的或到头。选中整组的边、而代表它的分栏已经关掉时，返回值改用组内还在的分栏命名。

窗口不在屏幕上时不弹浮层，立刻返回 `nil`：没人看得见，也不会再有通知来结束它。

### `IDEKit`

```swift
/// What a `NavigationOverlayTarget` covers of its area. The edges are those of window coordinates,
/// where y grows upward.
public enum NavigationOverlayTargetShape: Hashable, Sendable {
    /// The whole area, filled.
    case region
    /// A bar along one edge of the area, for inserting something there.
    case edge(NSRectEdge)
}

/// One place a `NavigationOverlay` offers.
public struct NavigationOverlayTarget<Identifier: Hashable>: Identifiable {
    public typealias Shape = NavigationOverlayTargetShape

    public typealias ID = Identifier

    public let id: ID

    /// The views whose visible parts, inside their safe areas, make up the area.
    public var views: [NSView]

    public var shape: Shape

    /// Shown in the middle of the highlight; empty shows nothing.
    public var label: String

    /// Read by VoiceOver when the target is highlighted.
    public var accessibilityLabel: String

    public init(id: ID, views: [NSView], shape: Shape = .region, label: String = "", accessibilityLabel: String)
}

/// A transparent layer over a window that lets the user pick one of several places in it.
@MainActor
public final class NavigationOverlay<TargetIdentifier: Hashable> {
    public init(
        targets: [NavigationOverlayTarget<TargetIdentifier>],
        initialTargetIdentifier: TargetIdentifier? = nil,
        accessibilityTitle: String
    )

    /// Which target an arrow key moves to, or `nil` to stay. Left unset, the nearest target in that
    /// direction is taken; that is also the rule while ⌘ is held, which skips the edges.
    public var targetIdentifierForMove: ((_ direction: MoveDirection, _ current: TargetIdentifier) -> TargetIdentifier?)?

    /// Covers `window` until the user picks a target or gives up, and returns the pick.
    public func selectTarget(in window: NSWindow) async -> TargetIdentifier?

    /// Ends a selection in progress with no target.
    public func cancel()
}

extension NavigationOverlay where TargetIdentifier == EditorPaneTarget {
    /// Lets the user pick a pane of `layout`, or a place for a new one.
    public static func selectEditorPaneTarget(
        in window: NSWindow,
        layout: EditorLayout,
        initialPaneIdentifier: EditorPaneIdentifier,
        includesNewPanes: Bool = true,
        paneLabel: String = "Open in Editor",
        newPaneLabel: String = "Open in New Editor",
        accessibilityTitle: String = "Choose where to open",
        paneTitle: (EditorPaneIdentifier) -> String,
        paneView: (EditorPaneIdentifier) -> NSView?
    ) async -> EditorPaneTarget?
}
```

调用点：

```swift
guard let target = await NavigationOverlay.selectEditorPaneTarget(
    in: window,
    layout: editorArea.layout,
    initialPaneIdentifier: editorArea.focusedPaneIdentifier,
    paneTitle: { title(ofPane: $0) },
    paneView: { paneViewControllers[$0]?.view }
) else { return }
editorArea.open(entry, at: target)
```

**区域计算**（`NavigationOverlayGeometry`，坐标都在父窗口的 window 坐标系，y 向上）：

```swift
enum NavigationOverlayGeometry {
    static let edgeThickness: CGFloat = 4
    static let edgeHitOutset: CGFloat = 50
    static let regionHitInset: CGFloat = 2

    /// The smallest rectangle around the visible, safe parts of the views that are in `window`.
    @MainActor static func area(of views: [NSView], in window: NSWindow) -> NSRect
    /// `area` for a region; a 4-point bar centered 1.5 points outside the edge, 2 points longer at each
    /// end, otherwise.
    static func highlightFrame(area: NSRect, shape: NavigationOverlayTargetShape) -> NSRect
    static func hitFrame(area: NSRect, shape: NavigationOverlayTargetShape) -> NSRect
    /// Edges before regions, so an edge wins where its band overlaps a region.
    static func hitTestOrder(_ shapes: [NavigationOverlayTargetShape]) -> [Int]
    /// Among the targets whose side facing the current one lies further in `direction` than the same
    /// side of the current one, the one whose facing side's midpoint is closest to the midpoint of the
    /// side the move leaves through.
    static func nearest(_ direction: MoveDirection, from current: NSRect, among candidates: [NSRect]) -> Int?
}
```

一个目标的区域，是它每个视图的 `safeAreaRect ∩ visibleRect` 换到窗口坐标后的并集。每次高亮变化、父窗口尺寸变化时重算，不缓存。插入条的中心比区域边缘再往外 1.5 pt，正好落在 `EditorSplitView` 3 pt 分割线的中线上（Xcode 用的是 1 pt）。

**会话的取消路径**，每一条都走同一个 `finish(with:)`，它只在第一次调用时恢复 continuation：

| 触发 | 来源 |
|---|---|
| Esc、`cancel()`、同窗口开了新浮层 | 会话自己 |
| App 失活 | `NSApplication.didResignActiveNotification` |
| 菜单开始跟踪 | `NSMenu.didBeginTrackingNotification` |
| 别的窗口成为 key，父窗口自己重新成为 key 也算 | `NSWindow.didBecomeKeyNotification` |
| 父窗口关闭或最小化 | `NSWindow.willCloseNotification`、`didMiniaturizeNotification` |
| 父窗口被 `orderOut`，它没有自己的通知 | 观察 `NSWindow.isVisible`（KVO） |
| 调用方 `Task` 取消 | `withTaskCancellationHandler` |

App 在后台时打开浮层，浮层拿不到 key；等 App 激活、父窗口先成为 key 时，浮层把 key 接过来，不算取消。

**按键细则**：⌃ 或 ⌥ 加 `hjkl` 不移动，只吃掉；方向键、Return、Esc 不看这两个修饰键，因为用户可能还按着唤出浮层的组合键。唤出浮层的那次按键还没松开时，它的重复事件一律不理，直到浮层里新按下过一个键；否则按住 ⌘J 会让高亮一路往下走。⌘. 等同 Esc。

**目标失效的刷新**：听父窗口的 `NSWindow.didUpdateNotification` 重算高亮，结果没变就不动图层。

**测试约束**：macOS 27.2 上，`swift test` 的进程一旦处理窗口事件就会被系统以退出码 0 结束，所以测试不投递事件，而是把构造好的 `NSEvent` 直接交给浮层窗口或高亮视图的方法，并检查输出里有汇总行。测试窗口不上屏，suite 用 `NavigationOverlayRequirements.needsWindowOnScreen` 关掉「窗口要在屏幕上」的检查。

## 影响

### 源码兼容性（source compatibility）

纯新增。`EditorOpenDestination` 不加 case，已有的穷举 `switch` 不受影响。

### 下游影响

- 本仓库：`IDEKitCore`、`IDEKit` 两个 target。
- `Machina`：建编辑区时直接使用。
- `RuntimeViewer`：换用 IDEKit 的编辑区之后可用；在那之前没有影响。

### 文档与示例

- release note 写一句：新增分栏选择浮层 `NavigationOverlay`，以及 `EditorArea.open(_:at:)`。
- 示例 App 按 `../..` 引用本地包，从任何检出（包括 `.worktrees/` 下的工作树）都能直接构建。

## 落地步骤

界面验收都用示例 App：带启动参数在后台打开，直接落到要看的状态，再截图，不点击、不输入。

1. **[完成] 目标模型与方向键规则** —— `MoveDirection.swift`、`EditorPaneTarget.swift`、`EditorLayout.swift`
   - 依赖：无
   - 行为：一个分栏给出自己、右边、下边三个目标；左右两栏给出六个目标；子分栏组里的分栏只有一条边，整组另有一条边；不含新分栏时只列分栏；整组的边跨越组内全部分栏；方向键规则表的每一行各有一个用例；从每个目标出发按任意方向，结果要么是 `nil`、要么在目标清单里
   - 验收：`queued-build swift test --filter EditorPaneTargetTests` → 退出码 0，输出以汇总行结尾（只有单元测试）
   - 证据：`queued-build swift test --filter EditorPaneTargetTests` → 退出码 0，`Test run with 20 tests in 1 suite passed`；`--filter IDEKitCoreTests` → 退出码 0，36 个测试通过，零警告
2. **[完成] 打开到目标** —— `EditorArea.swift`
   - 依赖：步骤 1
   - 行为：打开到已有分栏时记入它的当前标签并取得焦点；打开到新分栏时插入位置与目标的边一致，新分栏的历史里只有这一条；只有一个分栏、选下边时根方向变成上下；选整组的边时插在整组之后；分栏已不存在时返回 `nil` 且状态不变；`addPane(placed:)` 的行为不变
   - 验收：`queued-build swift test --filter IDEKitCoreTests` → 退出码 0，原有编辑区用例全部保留且通过（只有单元测试）
   - 证据：`queued-build swift test --filter IDEKitCoreTests` → 退出码 0，`Test run with 44 tests in 8 suites passed`（原有 36 个全部保留），零警告
3. **[完成] 目标与几何** —— `NavigationOverlayTarget.swift`、`NavigationOverlayGeometry.swift`
   - 依赖：步骤 1
   - 行为：分栏的命中区向内缩 2 pt；右边与下边的插入条贴着边、粗 4 pt；插入条命中区两侧各 50 pt；重叠带里边优先于分栏；几何规则取同方向最近的目标；几何规则在没有更远目标时返回 `nil`
   - 验收：`queued-build swift test --filter NavigationOverlayTests` → 退出码 0（只有单元测试）
   - 证据：`queued-build swift test --filter NavigationOverlayTests` → 退出码 0，`Test run with 20 tests in 1 suite passed`；关掉默认 trait 再跑一次同样通过，零警告
4. **[完成] 示例 App 骨架** —— `Examples/IDEKitExample/`、`AGENTS.md`、`README.md`
   - 依赖：无
   - 行为：打开后左侧是演示列表、右侧是所选演示页；启动参数能直接进某一页；浮层演示页显示左一右二三个分栏；包的两种 trait 配置构建不受影响
   - 验收：`swift-xcode-build build --project Examples/IDEKitExample/IDEKitExample.xcodeproj --scheme IDEKitExample` → 成功；带 `-IDEKitExampleDemo navigationOverlay` 启动后截图 → 看到三个分栏
   - 证据：示例工程构建 → 退出码 0，`** BUILD SUCCEEDED **`，零警告；两种 trait 配置的测试各 98 个全部通过。截图：左侧列表选中 Navigation Overlay，右侧 Pane 1 占左半边、Pane 2 与 Pane 3 上下均分
5. **[完成] 窗口与高亮** —— `NavigationOverlayWindow.swift`、`NavigationOverlayHighlightView.swift`、`NavigationOverlaySession.swift`
   - 依赖：步骤 3、4
   - 行为：浮层盖住父窗口并随它缩放；浮层能成为 key 而父窗口仍是 main；插入条两端有圆点和对比描边，分栏高亮没有；提示文字为空时不显示胶囊；提示胶囊超出浮层时推回来；减弱动态效果时没有移动动画；VoiceOver 标题随高亮更新
   - 验收：示例 App 带 `-IDEKitExampleState region` 与 `edge` 各启动一次并截图，浅色、深色各一遍 → 高亮、插入条、圆点、胶囊与「界面原型图」一致，插入条的描边在深色下为黑、浅色下为白
   - 证据：`queued-build swift test` 两种 trait 配置都退出码 0，各 119 个测试通过，零警告。截图四张：分栏高亮为淡强调色加 2 pt 边框与 "Open in Editor"；插入条压在分割线中线上、两端有圆点、写着 "Open in New Editor"，描边深色下为黑、浅色下为白；分栏高亮没有描边
6. **[完成] 选择的完整流程** —— `NavigationOverlay.swift`、`NavigationOverlaySession.swift`
   - 依赖：步骤 5
   - 行为：Return 返回当前高亮；Esc 返回 `nil`；`hjkl` 与方向键等价；按住 ⌘ 跳过插入位置；在同一目标上松开鼠标才算选中；取消路径表的每一行都返回 `nil`；同一窗口再开一个时前一个返回 `nil`；结束后父窗口重新成为 key、first responder 不变；结果只回报一次
   - 验收：`queued-build swift test --filter NavigationOverlayTests` 在两种 trait 配置下各跑一次 → 退出码 0、零警告、有汇总行
   - 证据：`queued-build swift test --filter NavigationOverlayTests` 两种 trait 配置都退出码 0，`Test run with 72 tests in 1 suite passed`；全套各 150 个通过，零警告。示例 App 两个状态在后台启动 4 秒后浮层仍在，没有误取消。要你看：见检查点 C1
7. **[完成] 编辑区入口与文档** —— `NavigationOverlay+EditorPane.swift`、演示页、指南、回归契约、索引
   - 依赖：步骤 2、6
   - 行为：便捷入口列出的目标与 `EditorLayout.paneTargets` 一致；取不到视图的分栏不出现在浮层里；浮层开着时分栏视图被移出窗口，它不再可选
   - 验收：指南里的示例代码与演示页用的是同一段调用，示例 App 构建成功
   - 证据：示例工程构建 → 退出码 0，`** BUILD SUCCEEDED **`；指南第 2、3 节与演示页的 `openEntry`、`moveFocus` 是同一段调用。`NavigationOverlayTests` 81 个、全套每种配置 159 个通过（当时的数目），零警告。截图：经便捷入口弹出的插入条与第 5 步一致，页面顶部有两个按钮

C1. **检查点：在三个分栏里挑任意位置打开条目** —— 依赖：步骤 1–7
   - 验收：要你看：示例 App 的浮层页里，用鼠标和方向键各选一次插入位置，新分栏出现在插入条所在处；按 Esc 后编辑区不变；⌘J 移动焦点；选完或取消后主窗口能直接接收键盘；从别的 App 直接点浮层，第一下就生效
   - 证据：等用户操作示例 App 后填

## 实测结果

| 验证 | 结果 |
|---|---|
| `queued-build swift test`，默认与 `--disable-default-traits` 两种配置 | 退出码 0，各 163 个测试通过（其中浮层 85 个），零警告，三条汇总行齐全 |
| 示例 App 构建 | 成功，零警告 |
| 截图：分栏高亮、插入条，各浅色与深色 | 与「界面原型图」一致 |

- **与预期不符**：macOS 27.2 上，测试里调 `performClick(_:)` 会让测试进程约 35 ms 后以退出码 0 结束，没跑完的测试悄悄不跑。两处旧用例因此改为直接发送动作，`AGENTS.md` 写明还要看汇总行。
- **与预期不符**：窗口 `orderOut` 时不发遮挡状态通知，改为观察 `isVisible`。
- **没做的验证**：真实按键、点击与触控，key 窗口的归还，VoiceOver 实听。这些要人操作，列在检查点 C1。

## 后续项

- **插入位置的 VoiceOver 文案固定是英文**：便捷入口没有留参数，等第一个要本地化的宿主提出具体需要再加。
- **一组三个以上分栏，首尾都在浮层开着时关掉，中间那个用普通方向键到不了**：⌘ 加方向键或鼠标可以；要补得改方向键规则，场景太窄。
- **一次覆盖多个窗口**：等 Machina 定下「一个程序数据库、多个窗口」的窗口模型再做。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-22 | Created as Draft | 盘点 Xcode 27.2 可移植的 IDE 组件时选中，用户同意移植并要求先写提案 |
| 2026-12-22 | 不给 `EditorOpenDestination` 加 case，另立 `EditorPaneTarget` | 前者相对焦点分栏描述意图，后者指名道姓；加 case 会破坏穷举 `switch` |
| 2026-12-22 | 不移植 ⌘ / ⌥ 的替代打开方式 | 27.2 里开关从未打开，是死代码 |
| 2026-12-22 | 浮层用子窗口，不用盖在 `contentView` 上的视图 | 视图盖不住工具栏，还会改动父窗口的 first responder |
| 2026-12-22 | 结果用 `async` 返回值，不用回调 | 取消路径有六条，返回值能保证恰好一次；Xcode 的回调在 App 失活时就漏报 |
| 2026-12-22 | 首版只覆盖一个窗口 | IDEKit 没有多窗口工作区的概念 |
| 2026-12-22 | 可选工序：用了带验收，没用独立方案对比、做小实验 | 用户选择 |
| 2026-12-22 | 新增示例 App | 用户决定；IDEKit 原来没有能打开看效果的地方，画廊提案共用它 |
| 2026-12-22 | 方向枚举叫 `MoveDirection`，不带 Editor | 浮层本身不认识编辑器，画廊的键盘移动也用它 |
| 2026-12-22 | 状态改为 Accepted | 用户批准，开始实现 |
| 2026-12-22 | 可选工序：每步交给 subagent 实现 | 用户选择；主会话负责核对、重跑测试与提交 |
| 2026-12-22 | 整组的边接受组内任一分栏作写法，返回值统一用最后一个分栏 | 宿主自己构造目标时不必知道代表是谁 |
| 2026-12-22 | 形状枚举提到顶层，叫 `NavigationOverlayTargetShape`，原名留作 typealias | 嵌在泛型结构体里会随标识类型各不相同，非泛型的几何与会话收不了 |
| 2026-12-22 | 示例 App 不必先复制成名为 `IDEKit` 的目录 | 实测从工作树直接构建成功；早先照 UIFoundation 示例工程的经验写的限制不适用 |
| 2026-12-22 | 对比描边画成垫在后面、大 1 pt 的同形状，圆点用 `CALayer` 加圆角 | 直接描边会有线横穿圆点与插入条相接的地方 |
| 2026-12-22 | 父窗口被 `orderOut` 也算取消 | 子窗口会跟着消失，不处理的话调用方永远等不到结果 |
| 2026-12-22 | ⌃ 或 ⌥ 加 `hjkl` 不移动 | 这类组合是别的命令，误触会挪动高亮 |
| 2026-12-22 | 唤出浮层的按键没松开前，重复事件一律不理 | 按住 ⌘J 时 J 会被当成「向下」，⌘ 又可能先松开 |
| 2026-12-22 | 窗口不在屏幕上时立刻返回 `nil` | 浮层不会出现，也不会再有通知来结束它 |
| 2026-12-22 | 实现完成，待用户看过后收尾 | 使用指南 `NavigationOverlay.md` 已写；没有新术语要进术语表 |

# 0004 - 编辑器底栏

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-22
- **最后更新**: 2026-12-23
- **所属愿景**: 无
- **关联提案**: [`0002-navigation-overlay`](0002-navigation-overlay.md)、[`0003-exhibit-gallery`](0003-exhibit-gallery.md)（同一批从 Xcode 移植的组件；示例 App 由前者建立）
- **实现分支 / PR**: `feature/editor-bottom-bar`（已合进 `main`）
- **配套文档**: [`Guides/EditorBottomBar.md`](../Guides/EditorBottomBar.md)、[`Internal/AppKitRegressionContracts.md`](../Internal/AppKitRegressionContracts.md) 第 9 节
- **网页版**: 同目录同名的 `.html`

## 摘要

编辑区底部加一条横贯全部分栏的栏。两端放宿主的固定按钮，中间一侧放焦点分栏自己的条目，例如行列号。
焦点换到别的分栏，这部分条目跟着换；窗口变窄时，后侧离边最远的先隐藏。
编辑器的内容从栏底下穿过，滚到底时最后一行仍能完整露出来。

## 动机

- **IDEKit 只有编辑区顶部的栏。** 标签栏、跳转栏和它们的尺寸（`EditorPaneBarMetrics`）都有，底部什么都没有。光标在哪、选中了多少、调试区开关这类一直要看见的东西没有固定的位置。
- **自己搭容易错在三处。** 每个分栏各放一条栏，分栏一多就很碎；栏直接盖在编辑器上，最后几行滚不出来；焦点切换时要自己摘下旧条目、换上新条目，还要排好与固定按钮的先后。
- **栏本身的排布规则已经有了。** AppKitPlus 新增的 `NSControlBar` 管分组、分隔线、伸缩和隐藏，这里只差把它接到编辑区上。

## 前期调研

### Xcode 的底栏怎么工作

读自 Xcode 27.2（27B52）的代码，除标明「推测」外都读过汇编。

- **整个编辑区只有一条**，不是每个分栏一条。编辑器被隐藏、只剩调试区时，它挪到调试区顶部。
- **尺寸**：内容高 36（macOS 26 起的设计）或 27（之前），上边另有 1 pt 边线；条目区左右各缩 8、上下各缩 2。
- **背景**：栏自己不画。底下另铺一块滚动边缘效果，把滚到栏底下的内容模糊、压暗。编辑器的内容从栏底下穿过。
- **条目来源**：各处登记的提供者每次一起交出条目，按优先级混排。编辑器一侧的条目来自最后活动的那个编辑器，焦点一换就重新收集。
- **刷新**：只标脏，下一次布局时统一收集一遍。只有条目增减才走这条路；行列号变了直接改标签的文字。
- **放不下时**：前侧不隐藏；后侧离边最远的先隐藏。
- **没有条目时**栏照样在，是一条空栏。
- **行列号**：在后侧，11 号 medium 字重、等宽数字、次要文字色，左右各留 6。文字有四种：`Line: 12  Col: 5`（中间两个空格）、`N characters`、`N lines`、`N selected ranges`。点它没有反应。
- **拖栏的空白处**可以移动编辑区与调试区之间的分栏。

### 依赖已有的能力

- **AppKitPlus 的 `NSControlBar`**（0.31.0 起）：
  - `leadingItemGroups`、`trailingItemGroups` 是二维数组，外层是组，组间自动画分隔线；
  - `NSControlBarItem(view:)` 有宽度方式、最小与最大宽度、两侧边距和 `isHidden`；
  - 改分组或 item 的属性只标脏，下一趟布局一起生效；新旧分组里都有的 item，视图留在原处；
  - 固有高度 36 或 27，与 Xcode 一致；不画背景与边线；
  - 贴着窗口底角时，macOS 26 起两侧自动各缩 16，与 `contentInsets` 取大者，目前没有开关。Xcode 在同一位置缩 8；
  - 一个视图只能建一个 `NSControlBarItem`。
- **UIFoundation 的 `ScrollPocketView(edge: .bottom)`**（`AppleInternal` trait，macOS 26 起）：不属于任何滚动视图的一块滚动边缘效果，能同时盖住并排的几个滚动视图。它的 `captureView` 要放在被盖内容的后面、同一位置。Xcode 的底栏用的就是这种做法。
- **`NSView.additionalSafeAreaInsets`**（macOS 11 起）：设在分栏容器上，底边挨着它的各个滚动视图会自动把内容多缩一截。

## 提议方案

一个包住编辑区的容器视图 `EditorBottomBarContainerView`，里面是一条 `EditorBottomBar`；条目由内容对象 `EditorBottomBarContent` 提供。

- **两份内容**：
  - 栏自己的 `areaContent`：宿主的固定条目，一直显示，例如调试区开关；
  - `editorContent`：焦点分栏的条目。每个分栏的控制器各持有一份 `EditorBottomBarContent`，焦点变了，宿主把新的那份交给栏。这与 `UINavigationItem` 跟着视图控制器走是同一个思路。
- **先后**：固定条目在最外边，分栏的条目在里面。这样切换焦点时固定按钮不挪位置，窗口变窄时也是分栏的条目先隐藏。
- **更新**：分栏随时可以改自己那份内容的分组，栏正显示着它就立刻跟上；没显示的那份只记着。只改文字的条目不用动分组。
- **文字条目 `EditorStatusTextItem`**：样式照 Xcode 的行列号。文字为空时自己隐藏；放不下时整个隐藏，不截断成半截数字。文字写什么由宿主定，Xcode 的四种写法记在使用指南里。
- **内容从栏底下穿过**：容器把分栏内容铺满整个区域，并把栏的高度加进它的底部安全区。
- **背景**：
  - 开着 `AppleInternal` trait 且是 macOS 26 起：底部边缘效果，与 Xcode 一样；
  - 其余情况：系统的 `headerView` 材质（`NSVisualEffectView`，窗口内混合）。
- **侧边栏盖住编辑区的一部分时**：背景铺满，条目只排在没被盖住的那段里。
- **隐藏**：`isBottomBarHidden` 收起整条栏，内容的底部安全区随之还原。没有条目时栏仍在，与 Xcode 一致，要不要收起由宿主定。
- **点击与指针**：栏的空白处接住点击，不落到底下的编辑器；指针在栏上是箭头，不是文本光标。
- **无障碍**：栏是一个组，名字是「Editor Bottom Bar」。

### 非目标

- **每个分栏各一条栏**：Xcode 不这样做，分栏多了很碎。
- **条目提供者的登记机制与优先级**：Xcode 要让几十个互不相识的插件往同一条栏里放东西，这里只有宿主和焦点分栏两处。
- **调试区顶部的位置**：IDEKit 没有调试区；宿主可以把 `EditorBottomBar` 单独放到别处。
- **拖空白处移动分栏**：要改分栏视图的命中范围，没有调试区时也用不上。
- **溢出菜单**：Xcode 没有，`NSControlBar` 也不做。
- **算出行列号**：要认识文本，归编辑器。
- **显示与隐藏的动画**：先直接到位。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Package.swift` | 修改 | AppKitPlus 的最低版本升到 0.31.0 | 栏的排布靠它 | 1 |
| `Sources/IDEKit/BottomBar/EditorBottomBarContent.swift` · `EditorBottomBarContent` | 新增 | 一处来源的前侧、后侧分组；改动时通知正显示它的栏 | 分栏各持一份，换焦点只换引用 | 1 |
| `Sources/IDEKit/BottomBar/EditorBottomBar.swift` · `EditorBottomBar` | 新增 | 内含 `NSControlBar` 与上边线；合并两份内容 | 栏本身 | 1 |
| `Sources/IDEKit/BottomBar/EditorStatusTextItem.swift` · `EditorStatusTextItem` | 新增 | 文字条目的样式、空时隐藏、不截断 | 最常见的条目，样式要一致 | 2 |
| `Sources/IDEKit/BottomBar/EditorBottomBarContainerView.swift` · `EditorBottomBarContainerView` | 新增 | 铺满内容、底部安全区、背景、隐藏 | 三处容易搭错的地方收在一起 | 3 |
| `Tests/IDEKitTests/EditorBottomBarTests.swift` | 新增 | 合并次序、切换、文字条目、安全区、点击 | 行为 | 1–3 |
| `Sources/IDEKit/Presentation/String+OneLine.swift` | 新增 | 把文字里的换行换成空格 | 单行标签每有一个换行就高一行，`usesSingleLineMode` 也不管 | 2 |
| `Sources/IDEKit/Gallery/ExhibitHeaderView.swift`、`Tests/IDEKitTests/ExhibitGalleryTests.swift` | 修改 | 画廊的标题与副标题也用它 | 同样的问题 | 2 |
| `Tests/IDEKitTests/FindAndPresentationHelpersTests.swift` | 修改 | 拆开一处嵌套的 `#require` | 合进上游后多出一条编译警告 | 1 |
| `Tests/TestingSupport/TestWindowHost.swift` | 修改 | 先让窗口布局一次，再按 `contentLayoutRect` 放内容视图 | 内容视图带约束时，第一次布局之前这个值差一个窗口高 | 3 |
| `Examples/IDEKitExample/IDEKitExample/Demos/EditorBottomBarDemoViewController.swift` | 新增 | 两个文本分栏加一条底栏，带改宽度的滑块和收起的开关 | 演示与验收 | 4 |
| `Examples/IDEKitExample/IDEKitExample/Catalog/DemoCatalog.swift` | 修改 | 登记这一页 | 示例入口 | 4 |
| `Documentations/Guides/EditorBottomBar.md` | 新增 | 怎么接、焦点切换、Xcode 的文字写法、契约 | 宿主怎么用 | 5 |
| `Documentations/Internal/AppKitRegressionContracts.md` | 修改 | 加「编辑器底栏」一节 | 看着能简化、其实不能 | 5 |
| `Documentations/Internal/ReviewDecisions.md` | 修改 | 登记几轮审查的裁决 | 下次审查先对照 | 5 |
| `Documentations/README.md`、`Documentations/Evolutions/README.md`、`README.md`、`AGENTS.md` | 修改 | 登记指南与提案、能力清单、目录说明、示例的启动参数 | 索引 | 4、5 |

## 架构图

### 改了什么

```text
IDEKit
+ BottomBar/
+   EditorBottomBarContainerView : LayerBackedView   public, wraps the editor area
+     ├─ contentSafeAreaView : NSView                adds the bar's height to the bottom safe area
+     │    └─ contentView                            host's split view of panes, fills the container
+     └─ EditorBottomBar : LayerBackedView           public
+          ├─ areaContent   : EditorBottomBarContent    host's fixed items
+          ├─ editorContent : EditorBottomBarContent?   the focused pane's items
+          └─ NSControlBar                             AppKitPlus: groups, separators, hiding
+   EditorBottomBarContent                           public, leading and trailing groups of one source
+   EditorStatusTextItem : NSControlBarItem          public, "Line: 12  Col: 5"
```

### 切换焦点

```text
focused pane changes (host)
  -> bottomBar.editorContent = pane.bottomBarContent
       -> old content lets go of the bar, new content points to it
       -> controlBar.leadingItemGroups  = area leading  + editor leading
          controlBar.trailingItemGroups = editor trailing + area trailing
            -> next layout: items of both stay in place, the others are swapped

pane changes its content
  -> shown in a bar?  yes: merge again     no: only remembered

caret moves (editor)
  -> positionItem.text = "Line: 13  Col: 1"
       -> label resizes -> the bar lays out again, no groups touched
```

## 界面原型图

两个分栏并排，焦点在右边；下面是变窄之后：

```text
┌─ EditorBottomBarContainerView ───────────────────────────────────────────────┐
│ ┌ pane A : NSScrollView ─────────────┐ ┌ pane B : NSScrollView (focused) ──┐ │
│ │ text                               │ │ text                              │ │
│ │ last lines pass under the bar      │ │ last lines pass under the bar     │ │
├─┴────────────────────────────────────┴─┴───────────────────────────────────┴─┤ 1 pt border
│ [debug area] ¦ [branch]                       Line: 12  Col: 5 ¦ [minimap]   │ 36 pt (27 before macOS 26)
└──────────────────────────────────────────────────────────────────────────────┘
   areaContent    editorContent                 editorContent        areaContent

┌─ narrower ───────────────────────────┐
│ [debug area] ¦ [branch]    [minimap] │   the pane's trailing item goes first, whole
└──────────────────────────────────────┘
```

```text
+ EditorBottomBarContainerView : LayerBackedView
+   captureView                              AppleInternal and macOS 26: behind the content, bar's strip
+   contentSafeAreaView : NSView             fills the container; its bottom safe area is the bar's height
      contentView                            host's
+   background                               ScrollPocketView(edge: .bottom) or NSVisualEffectView (.headerView)
+   EditorBottomBar : LayerBackedView        accessibility: group "Editor Bottom Bar"
+     borderView                             1 pt, separatorColor
+     NSControlBar                           insets 8 at the sides, 2 above and below; within the safe area
+       area items                           actions stay the host's
+       editor items                         from the focused pane
+         EditorStatusTextItem               text: set by the pane
```

## 详细设计

### 公开接口

```swift
/// What one source shows in an `EditorBottomBar`: the host itself, or the editor of a pane.
@MainActor
public final class EditorBottomBarContent {
    public init(leadingItemGroups: [[NSControlBarItem]] = [], trailingItemGroups: [[NSControlBarItem]] = [])

    /// Groups in visual order, from the leading edge.
    public var leadingItemGroups: [[NSControlBarItem]]

    /// Groups in visual order, up to the trailing edge.
    public var trailingItemGroups: [[NSControlBarItem]]
}

/// A bar along the bottom of an editor area, with items of the host at both ends and those of the
/// focused pane between them.
@MainActor
public final class EditorBottomBar: LayerBackedView {
    /// The host's items. They stay while the focus moves, outside of the pane's.
    public let areaContent: EditorBottomBarContent

    /// The items of the pane with the focus. Content shows in one bar at a time.
    public var editorContent: EditorBottomBarContent?
}

/// Lays out an editor area with a bottom bar that the content passes under.
@MainActor
public final class EditorBottomBarContainerView: LayerBackedView {
    public let contentView: NSView
    public let bottomBar: EditorBottomBar

    /// The bar leaves no room behind while it is hidden. Default: `false`.
    public var isBottomBarHidden: Bool

    public init(contentView: NSView)
}

/// A line of text in a bar, such as the position of the caret.
///
/// It is hidden while it is empty. Among the bar's trailing items it is hidden as well when there is no
/// room for all of it. A bar never hides its leading items of a fixed width.
public final class EditorStatusTextItem: NSControlBarItem {
    public init(text: String = "")
    public var text: String

    /// What is set here holds for every later text.
    public override var isHidden: Bool
}
```

调用点：

```swift
// Once
let container = EditorBottomBarContainerView(contentView: splitView)
container.bottomBar.areaContent.leadingItemGroups = [[debugAreaItem]]
container.bottomBar.areaContent.trailingItemGroups = [[minimapItem]]

// In the controller of a pane
let positionItem = EditorStatusTextItem()
lazy var bottomBarContent = EditorBottomBarContent(trailingItemGroups: [[positionItem]])

func selectionDidChange() {
    positionItem.text = "Line: \(line)  Col: \(column)"
}

// Whenever the focus moves
container.bottomBar.editorContent = paneController(for: editorArea.focusedPaneIdentifier)?.bottomBarContent
```

### 栏

- **合并**：前侧 = `areaContent` 的组 + `editorContent` 的组；后侧 = `editorContent` 的组 + `areaContent` 的组。两份内容的组不会并成一组，中间总有分隔线。
- **不另设标脏**：两份内容一变就把合并好的数组交给 `NSControlBar`，它自己攒到下一趟布局。
- **内容指回栏**：弱引用。把一份内容交给另一条栏时，先让原来那条的 `editorContent` 变成 `nil`，否则同一个 item 会有一刻同时在两条栏里，`NSControlBar` 把这列为使用错误（发布版不报错，只是把它挪过去）。某条栏的 `areaContent` 不能拿去当 `editorContent`，这样写会直接终止。
- **高度**：`NSControlBar` 的固有高度加 1 pt 边线，不自己写死 36 与 27。
- **边距**：`controlBar.contentInsets` 上下 2、左右 8。`controlBar` 左右钉在安全区上，避开侧边栏；窗口圆角由它自己让：贴着底角时两侧是 16，不是 8。

### 文字条目

- 视图是单行标签：11 号 medium、`monospacedDigitSystemFont`、`secondaryLabelColor`；item 两侧边距各 6。
- 宽度方式用「固定」，改 `text` 时标签自己 `sizeToFit()`，栏看到它的大小变了会重排。不用「贴合内容」：那种方式放不下时会压窄，数字被截掉一半反而误导人。
- `text` 为空时设 `isHidden`，旁边的分隔线随之消失。
- 宿主自己设的 `isHidden` 单独记着，与「文字为空」取或：用户关掉了行列号，光标再动也不会把它带回来。
- 放在前侧时不会因为放不下而隐藏，`NSControlBar` 对前侧固定宽度的条目一律如此；文字条目因此应该放后侧。

### 容器

- 从后到前：`captureView`（有的话）、`contentSafeAreaView`、背景、栏。`captureView`、背景与栏都框在底部那一条。
- `contentView` 外面包一层 `contentSafeAreaView`，栏的总高设在这一层的 `additionalSafeAreaInsets.bottom`，隐藏时设 0。直接设在 `contentView` 上会盖掉宿主自己设的值。高度在一个系统上是固定的，不需要跟踪栏的大小变化。
- 栏的底边钉在容器的安全区上，不是容器的底边：内容让出的是「容器原有的底部安全区加栏高」，栏要停在同一个位置。
- 栏盖在内容上面，点击自然落在它身上；指针用 AppKitPlus 的 `NSCursorInteraction` 固定成箭头。

## 影响

### 源码兼容性（source compatibility）

纯新增。AppKitPlus 的最低版本要升，宿主跟着解析到新版。

### 下游影响

本仓库只动 `IDEKit`。`IDEKitCore` 不变。

### 文档与示例

release note 写一句：新增编辑器底栏 `EditorBottomBarContainerView`。

## 落地步骤

**前提**：AppKitPlus 0.31.0，第一个含 `NSControlBar` 的版本。

1. ✅ **内容与栏** —— `Package.swift`、`EditorBottomBarContent.swift`、`EditorBottomBar.swift`
   - 依赖：无
   - 行为：
     - 固定条目在两端最外边，分栏的条目在里面，两份之间有分隔线
     - 换 `editorContent` 后旧条目离开、新条目出现，固定条目的视图没有被移出再加回
     - 改正在显示的内容，栏跟着变；改没显示的内容，栏不变，换上它时是最新的
     - `editorContent` 设成 `nil` 后只剩固定条目
     - 一份内容交给另一条栏后，原来那条不再显示它
     - 栏变窄时分栏的后侧条目先隐藏，固定的后侧条目后隐藏，前侧固定宽度的不隐藏
     - 栏销毁后内容不留着它
     - 栏是一个有名字的组
     - 某条栏的 `areaContent` 拿去当 `editorContent` 会直接终止
   - 验收：`queued-build swift test --filter EditorBottomBarTests` 两种 trait 配置各跑一次 → 退出码 0，有汇总行（只有单元测试）
   - 证据：默认配置与 `--disable-default-traits` 都是退出码 0，`Test run with 9 tests in 1 suite passed`，零警告；合并条目的函数留空时 9 个里有 21 处失败。升级前后比过 0.30.0 与 0.31.0 的头文件，没有与本仓库类型重名的成员
2. ✅ **文字条目** —— `EditorStatusTextItem.swift`
   - 依赖：步骤 1
   - 行为：
     - 文字变长、变短后，旁边的条目跟着移动，分组没有重设
     - 文字为空时连同分隔线一起消失，再有文字时回来
     - 放不下时整个隐藏，不截断
     - 数字等宽：`111` 与 `888` 一样宽
     - 宿主藏起来的条目，文字怎么变都不回来
     - 文字里有换行符时仍是一行高；只有换行符时算空
   - 验收：同一条命令 → 退出码 0（只有单元测试）
   - 证据：两种配置都是退出码 0，`Test run with 15 tests in 1 suite passed`，零警告；换成不跟随文字的实现时 5 个测试失败。审查后补的测试见「实测结果」
3. ✅ **容器** —— `EditorBottomBarContainerView.swift`
   - 依赖：步骤 1
   - 行为：
     - 内容铺满容器；并排的两个滚动视图底部都多缩一个栏高，滚到底时最后一行在栏的上边
     - `isBottomBarHidden` 后安全区还原，恢复后再加回
     - 两种 trait 配置各用自己的背景；背景不接点击
     - 点栏的空白处，底下的视图收不到
     - 侧边栏盖住一部分时，条目从安全区里开始排，背景铺满
     - 宿主设在自己内容上的安全区不被改动
     - 容器自己有底部安全区时，栏停在它上面，最后一行仍在栏上边
     - 容器比栏还矮时，栏不会从上边伸出去
   - 验收：同一条命令 → 退出码 0；指针形状与背景效果放到步骤 4 的示例里看
   - 证据：两种配置跑全部测试都是退出码 0，三条汇总行 2、290、87 个通过，零警告；去掉安全区、隐藏、背景位置与指针的实现时 6 个测试失败。审查后补的测试见「实测结果」
4. ✅ **示例页** —— `EditorBottomBarDemoViewController.swift`、`DemoCatalog.swift`、`AGENTS.md`
   - 依赖：步骤 2、3
   - 行为：两个文本分栏，点哪个哪个有焦点，行列号跟着光标走；页顶的滑块改编辑区的宽度，复选框收起整条栏；`-IDEKitExampleDemo editorBottomBar`，状态 `trailingPane`（焦点在右边）、`narrow`（编辑区收到最窄）、`scrolledToEnd`（两边滚到底）
   - 验收：三个状态在浅色、深色下各截一张图 → 与「界面原型图」一致；`scrolledToEnd` 里两边最后一行都完整露在栏上面；没滚到底的状态里，栏底下隐约有内容
   - 证据：示例编译退出码 0、零警告；四个状态在测试进程里渲染成图并量过位置，与原型图一致，`narrow` 里只少了行列号。默认页与三个状态在浅色、深色下各截了一张真实窗口（窗口在后台），与原型图一致：滚到底时两边末行都完整露在栏上面；没滚到底时，栏底下透出模糊的文字
5. ✅ **文档** —— 使用指南、回归契约、索引
   - 依赖：步骤 4
   - 行为：指南里的例子能编译；契约写明内容对象只能在一条栏里、文字条目为什么不用贴合内容、`captureView` 为什么在内容后面
   - 验收：`queued-build swift test` 两种 trait 配置各跑一次 → 退出码 0、零警告、汇总行齐全
   - 证据：两种配置都是退出码 0、零警告，三条汇总行 2、296、87 个通过；指南里的例子放进测试目标编译过

C1. ✅ **检查点：像 Xcode 那样的一条底栏** —— 依赖：步骤 1–5
   - 验收：要你看，在示例页里试：
     - 在两个分栏之间切换焦点，行列号跟着换，两端的按钮不动
     - 用页顶的 Width 滑块慢慢收窄再拉宽，行列号先整个消失，再完整回来
     - 指针移到栏上变成箭头，点空白处光标不动
     - 快速滚动时栏底下的模糊效果不闪
   - 证据：用户试用后同意收尾（2026-12-23），没有逐条记录结果

## 实测结果

在 macOS 27.2、Xcode 27.2 上：

- `swift test` 与 `swift test --disable-default-traits`：都是退出码 0、零警告，三条汇总行 2、296、87 个通过，其中底栏 27 个。
- 示例 App 编译退出码 0、零警告。
- `IDEKitCore` 按 iOS、Mac Catalyst、tvOS、visionOS 各编译一次，都是退出码 0。
- 示例页的布局在测试进程里量过：栏高 37（36 加 1 点上边线）；两个文本视图滚到底时，末行正好停在栏的上边；光标跳到文末时停在栏上方 6 点，不会躲到栏底下。
- 没做的：macOS 14、15、26 上没有跑过；指针形状、滚动时的模糊效果没有自动验证，用户试用过示例 App（检查点 C1），没有逐条记录结果。

## 后续项

- **拖空白处移动分栏**：等有宿主在编辑区下面放了调试区再做。
- **显示与隐藏的动画**：等有宿主需要频繁收起底栏再说。
- **工具栏标题与弹出列表里的换行**：`TitleToolbarItem`、`PopoverMenuItemCellView` 的标签也没有处理换行符，标题里真有换行时会长高。它们的布局有各自的契约，没有跟着这次一起改，也没有复现过。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-22 | Created as Draft | 从 Xcode 移植的第三个编辑器组件；行列号与常驻开关没有固定位置 |
| 2026-12-22 | 可选工序：用了带验收，没用独立方案对比、做小实验 | 用户选择 |
| 2026-12-22 | 用内容对象，不照搬 Xcode 的提供者登记与优先级 | 只有宿主和焦点分栏两处来源；各持一份、换焦点只换引用，与 `UINavigationItem` 同一思路 |
| 2026-12-22 | 不用 `NSSplitViewItemAccessoryViewController` | 系统自带底部附件与边缘效果，但只有 macOS 26 起才有，还要求编辑区是 `NSSplitViewController` 的一栏；14 与 15 得另写一套 |
| 2026-12-22 | 固定条目放最外边 | 切换焦点时不挪位置，变窄时最后才隐藏 |
| 2026-12-22 | 不提供拼行列号的函数 | 有的编辑器显示地址而不是行列；写法记在指南里 |
| 2026-12-22 | 等 AppKitPlus 发版再动工 | 0.30.0 不含 `NSControlBar`；包对它用远端版本，不能对着没发布的分支编 |
| 2026-12-22 | 状态改为 Accepted | 用户批准；AppKitPlus 发布含 `NSControlBar` 的版本后开始实现 |
| 2026-12-22 | 贴着窗口底角时两侧留 16，不照 Xcode 的 8 | 用户选择：用 AppKit 公开接口给的圆角留白，按钮不会挤进圆角，也不必给控制条加开关 |
| 2026-12-23 | 状态改为 In Progress，在当前会话里实现 | AppKitPlus 0.31.0 已发布；步骤少，用户选择不交给 subagent |
| 2026-12-23 | 从本地 `main` 切分支，并先合进 `origin/main` | 上游新加了「仓库会公开」与「`IDEKitCore` 要能在各平台编译」两条约束，底栏照新约束写 |
| 2026-12-23 | 栏高设在内容外面的一层上，不设在 `contentView` 上 | 宿主可能也给自己的内容设了 `additionalSafeAreaInsets`，直接赋值会盖掉它 |
| 2026-12-23 | 文字条目记住宿主设的 `isHidden` | 否则关掉行列号之后，光标一动它又出现 |
| 2026-12-23 | 指针用 `NSCursorInteraction`，不自己加跟踪区域 | AppKitPlus 已有，栏里的输入框还能保留自己的光标 |
| 2026-12-23 | 示例页用滑块改编辑区的宽度，不靠窗口 | 示例窗口有最小宽度，收到最窄时栏上仍放得下行列号 |
| 2026-12-23 | 实现完成，待用户看过后收尾 | 五步都做完，独立审查三轮；配套指南已写，没有新术语 |
| 2026-12-23 | Implemented | 正式编号 `0004`，随实现进入 `main`；使用指南与回归契约第 9 节已随批交付，没有新术语 |

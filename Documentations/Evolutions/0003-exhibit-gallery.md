# 0003 - 代码片段画廊

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-22
- **最后更新**: 2026-12-23
- **所属愿景**: 无
- **关联提案**: [`0001`](0001-initial-idekit-package.md)、[`0002-navigation-overlay`](0002-navigation-overlay.md)（同一批从 Xcode 移植的组件；示例 App 与 `MoveDirection` 由它建立，若本提案先落地则由本提案建立）
- **实现分支 / PR**: `feature/exhibit-gallery`（已合进 `main`）
- **配套文档**: [使用指南](../Guides/ExhibitGallery.md)、[回归契约第 8 节](../Internal/AppKitRegressionContracts.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

新增一个可滚动的页面，竖排多张可折叠的卡片，每张卡片一个标题栏加一段由宿主提供的内容。
宿主可以用它把一个条目的全部引用处排在一页里，每张卡片放一段代码，不必逐条点开再返回。
卡片可以选中、用键盘移动和折叠；读到长卡片中段时，它的标题浮在页面顶部。
IDEKit 只管卡片，不认识代码编辑器：内容是宿主给的视图控制器。

## 动机

- **看引用要来回切换。** 列出引用的现有做法是一张列表加一个编辑区（RuntimeViewer `next` 分支的 `InspectorReferencesViewController`、`FindViewController`）。每看一处就换掉编辑区的内容，看下一处要回列表再点，前一处的上下文随即消失。逆向时常要同时对照十几处调用的参数准备过程，这种切换最费时间。
- **IDEKit 没有能放多段内容的容器。** 现有的只有分栏（`EditorSplitView`，同屏三四个就到头）和导航器标签页。
- **SourceEditor 仓库里已有卡片内部要用的那一半。** `GalleryExhibitCollapsedLinesController` 负责「只显示引用附近几行、其余折叠」，缺的正是把多张卡片排起来的外层。

## 前期调研

地址除另外标明外都属于 IDEKit.framework，Xcode 27.2（27B52，UUID `443917F3-EEF8-3ED5-AB2F-30D51C54231C`），用 `swift-disassembler` 读 `/Applications/Xcode-27.2.0.app`。标「推测」的没有运行时证据。

### Xcode 的画廊怎么工作

- **结构**：`IDEEditorGallery`（视图控制器）→ `EditorGalleryView`（滚动视图加自定义布局）→ `CollapsibleExhibitView`（一张卡片）。Xcode 自己把它用在提交查看器、查找结果、工作区改动、线程画廊和聊天里。
- **卡片**（0x687E1C、0x68BEC8、0x6A02DC）：
  - 标题栏高 36；内容四周留 9（顶部紧贴标题栏）；总高折叠时 36，展开时 36 + 内容高 + 9。
  - 底板圆角 18、内容圆角 13，都是 continuous 曲线；没有边框和阴影。
  - 折叠时内容整个拆掉，展开时重建。
- **标题栏**（0x68D624、0x68DA2C）：折叠按钮 x = 10；图标 18 × 18，距按钮 2；标题距图标 3；副标题距标题 10；右侧控件组距右缘 10、间距 4。放不下时默认先截副标题，标题至少留 40，副标题至少留 20。
- **选中**（0x6889E8）：画在卡片外 2 pt 的环，线宽 2、圆角 20。焦点在画廊本身且窗口是 key 时用 `selectedContentBackgroundColor`，否则用强调色、透明度 0.34。
- **列表**（0x69F9FC、0x69FEC0）：四周留白上 10、左右 10、下 14，卡片间距 14。只建可见卡片，视口外已建的按距离最多留 5 张（0x6A1A90）。
- **浮动标题**（0x6A9440）：视口顶落在一张展开的卡片里时出现，`y = min(max(卡片.minY, 卡片.maxY − 36 − 20), 0)`。也就是跟着自己卡片的底边走，不是被下一张推走。
- **滚动**（0x69E4E4、0x69E840）：滚动目标是持久状态，每次布局都重新满足，直到用户自己滚动。所以卡片高度陆续上报时，目标不会漂走。
- **高度**（0x695924）：由内容主动上报；同一轮里报出一个之前报过的高度，就当成布局循环，放弃这次更新。
- **键盘**（0x69A584）：↑↓ 移动，⌥↑↓ 到首尾，⇧ 扩选，←→ 折叠与展开选中的卡片，⌘←→ 全部折叠与展开。
- **按住 ⌘ 点折叠按钮**是全部展开或折叠（0x689764），不是 Option。
- **折叠与展开没有动画**；动画只出现在重载后顺序变化时。
- **展开状态有三层**（0x693EBC、0x694064）：单张的显式状态 → 「全部展开/折叠」的覆盖值 → 默认值。
- **长内容整高铺开**，由外层滚动。代码卡片关掉自己的竖滚动条，把布局用的可见区换成外层视口（IDESourceEditorGalleryExhibit 0x8D84、SourceEditor 0x11E2C），几千行也只排看得见的部分。

### 不照抄的地方

- **差量只看标识**：Xcode 的 `reloadData` 在标识顺序不变时直接返回，标题变了也不刷新（0x68F470）。本提案改成标题栏内容变了就刷新。
- **底板配色**来自 Xcode 编辑器主题的配方，离开主题没有意义，改用系统的 `quaternarySystemFill`（macOS 14 起可用，与 IDEKit 的最低版本一致），宿主可换。
- **两趟布局依赖 `DVTStructuredLayoutKit`**，那是进程级的方法替换，搬不动，用自己的 `layout()` 实现。

### AppKit 已有的能力

- 子视图控制器的 `preferredContentSize` 变化时，父控制器会收到 `preferredContentSizeDidChange(for:)`（`NSViewController.h:220`，macOS 10.10 起）。内容上报高度可以直接用它，不必另造协议。
- 实现时查明：这个通知要到下一轮 run loop 才发，而且会沿所有上级控制器往上发。所以布局期间不等它，每趟排完内容直接读 `preferredContentSize`；布局之外的高度变化晚一轮 run loop 生效。
- 实现时查明：视图在自己的 `layout()` 里设 `needsLayout = true` 会被系统忽略，要留到下一轮 run loop 再设。
- 实现时查明：响应式滚动由后台线程先移动 clip view 的图层，主线程之后才布局，浮动标题会晚一帧以上。文档视图因此退出响应式滚动（`isCompatibleWithResponsiveScrolling` 为 `false`），位置与布局一起上屏；代价是主线程繁忙时滚动跟着卡。
- 实现时实测：`addFloatingSubview(_:for:)` 的容器从内缩之下开始，纵向不滚动，浮动标题的 y 就是它到视口顶的距离。
- 实测（五千行，TextKit 2 的 `NSTextView` 去掉滚动视图、整高放进卡片）：
  - **只排可见部分，成立**：跳着滚时每次排 24–43 行；连续滚动会累积，最多见到 1846 行。
  - **高度和行的位置可信，不成立**：两者都靠已排过的行估计。总高 75000 估成 81526；就算给了准确总高，直接滚到底看到的是第 4562–4600 行，最后 400 行到不了；连续滚到接近末尾时会往回跳近 500 行。
  - **所以长文本走可见区回调**：高度由内容自己量，收到可见区后把首个可见行摆到准确位置。改后来回滚完误差为 0，末行能到。等宽字体只需真排会折行的行和含制表符或其他字体字符的行，五千行量一遍约 3 ms，其中七百多行折行时约 28 ms。

## 提议方案

一个视图控制器 `ExhibitGalleryViewController`，加一个描述卡片的值类型 `Exhibit`。

- **给数据**：宿主把 `exhibits` 设成一组 `Exhibit`。每个带标识、标题、副标题、图标、标题栏控件，以及一个建内容控制器的闭包。再次设置时按标识比较：
  - 新的插入、没了的移除、顺序照新的排；
  - 标识没变的卡片保留内容与展开状态，只刷新标题栏；
  - 要重建某张的内容，调 `reloadContent(of:)`。
- **内容**：卡片第一次变得可见且展开时才调闭包；折叠就拆掉。视口外最多保留 5 张已建好的内容，持有键盘焦点的那张永远不拆。
- **高度**：内容控制器设自己的 `preferredContentSize`，画廊跟着变。没报之前用 `estimatedContentHeight`；拆掉后记住上次的高度，重建时不跳；标识消失后也记着，因为列表刷新常先清空再填回。上报的高度向上取整到整点。
- **长内容**：整高放进卡片。几千行的文本自己量高度，并遵循一个可选协议，在可见区变化时把看得见的行摆到准确位置；只靠系统文本视图估计，位置会差几百行。
- **滚动位置稳定**：
  - 折叠或展开时，被点的标题栏留在原地；
  - 完全在视口上方的卡片高度变了，看到的内容不动；
  - `scrollToExhibit` 设的目标在高度陆续更新时继续满足，用户一滚动就作废。
- **浮动标题**：规则与 Xcode 一致，底色不透明。
- **选中与键盘**：单选、⌘ 点选、⇧ 范围选，键盘规则与 Xcode 一致。
  - 内容四周的边缘算标题区；点卡片之间的空白清除选中，按着 ⌘ 或 ⇧ 时不变；点内容、折叠按钮与标题栏控件不改变选中。
  - 内容得到焦点时，它所在的卡片成为唯一选中的一张；在同一段内容里换焦点不重选。
  - Page Up、Page Down、Home、End 滚动页面，不改变选中；翻页时多留出浮动标题的高度，不会漏行。
  - 焦点在内容里时，内容没处理的按键、命令和 Select All 都不作用于页面。
  - `exhibits` 里去掉了选中的卡片，算代码改动，不触发 `onSelectionChange`。
  - 宿主用 `preferredFirstResponder` 把键盘焦点交给页面，不必等用户先点一下。
- **打开**：双击标题栏或按 Return 触发 `onActivateExhibit`，由宿主决定（例如跳到那处引用）。Xcode 只有双击，Return 是这里加的，免得键盘用户打不开。
- **无障碍**：画廊是列表，每张卡片是带标题的组，折叠按钮读出「展开 / 折叠」和卡片标题。

### 非目标

- **跳转栏、底栏条目、预览、文档位置、编辑器状态保存**：Xcode 专属，要什么由宿主接。
- **卡片里折叠掉的行怎么显示**：SourceEditor 仓库的 `GalleryExhibitCollapsedLinesController` 已经负责。
- **重排与增删动画**：引用列表很少重排，首版直接到位。
- **折叠动画**：Xcode 也没有。
- **没有标题栏的自定义卡片、整页的顶部视图**：宿主可以在画廊外面放。
- **视图复用池**：Xcode 只复用折叠的卡片，它们本来就轻，收益小。
- **保存展开与选中状态**：宿主能读到这些状态，要不要存由它定。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Sources/IDEKitCore/Gallery/ExhibitGalleryLayout.swift` · `ExhibitGalleryMetrics`、`ExhibitGalleryLayout` | 新增 | 尺寸常量；卡片位置、文档高度、可见范围、浮动标题、滚动偏移 | 纯计算，不开窗口就能测；`package` 可见 | 1 |
| `Sources/IDEKitCore/Gallery/ExhibitGalleryExpansion.swift` · `ExhibitGalleryExpansion` | 新增 | 三层展开状态 | 同上 | 1 |
| `Sources/IDEKitCore/Gallery/ExhibitGallerySelection.swift` · `ExhibitGallerySelection` | 新增 | 单选、点选、范围选、键盘移动 | 同上 | 1 |
| `Sources/IDEKitCore/Gallery/ExhibitScrollPlacement.swift` · `ExhibitScrollPlacement` | 新增 | 公开的滚动位置枚举 | 纯计算与控制器共用 | 1 |
| `Sources/IDEKit/Gallery/Exhibit.swift` · `Exhibit`、`ExhibitVisibleRectObserving` | 新增 | 公开的输入类型与可选协议 | 宿主的接入面 | 2 |
| `Sources/IDEKit/Gallery/ExhibitHeaderView.swift` · `ExhibitHeaderView` | 新增 | 折叠按钮、图标、标题、副标题、控件组 | 卡片内与浮动共用一个类 | 2 |
| `Sources/IDEKit/Gallery/ExhibitCardView.swift` · `ExhibitCardView` | 新增 | 底板、内容容器、选中环 | 一张卡片 | 2 |
| `Sources/IDEKit/Gallery/ExhibitGalleryDocumentView.swift` · `ExhibitGalleryDocumentView` | 新增 | 翻转的文档视图；`layout()` 转给控制器；键盘与鼠标入口；无障碍列表 | 承载布局与事件 | 3 |
| `Sources/IDEKit/Gallery/ExhibitGalleryViewController.swift` · `ExhibitGalleryViewController` | 新增 | 公开的控制器：差量、内容生命周期、多趟布局、滚动目标、焦点跟踪 | 主体 | 3–6 |
| `Tests/IDEKitCoreTests/ExhibitGalleryLayoutTests.swift`、`ExhibitGalleryStateTests.swift` | 新增 | 布局、滚动、展开、选中的规则 | 核心规则 | 1 |
| `Tests/IDEKitTests/ExhibitGalleryTests.swift` | 新增 | 差量、内容生命周期、高度上报、浮动标题、滚动目标 | 视图行为 | 2–5 |
| `Tests/IDEKitTests/ExhibitGalleryInteractionTests.swift` | 新增 | 点击、键盘、焦点、无障碍 | 交互行为 | 6 |
| `Examples/IDEKitExample/IDEKitExample/Demos/ExhibitGalleryDemoViewController.swift` | 新增 | 一页文本卡片，含一张五千行的 | 演示与验收 | 4、6 |
| 同上 · `SnippetViewController.swift` | 新增 | 只读代码的内容控制器：自己量高度，按可见区摆正文本 | 长文本内容的范例，指南引用它 | 4 |
| `Documentations/Guides/ExhibitGallery.md` | 新增 | 使用指南，含「内容怎么报高度」「内容怎么只排可见部分」 | 宿主怎么接 | 6 |
| `Documentations/Internal/AppKitRegressionContracts.md` | 修改 | 加「画廊布局」一节：多趟布局与循环保护、滚动锚定、不用响应式滚动 | 看着能简化、其实不能 | 6 |
| `Examples/IDEKitExample/IDEKitExample/Catalog/DemoCatalog.swift` | 修改 | 登记画廊页 | 示例入口 | 4 |
| `Examples/IDEKitExample/IDEKitExample/Browser/DemoSidebarViewController.swift` | 修改 | 载入行之后才禁止空选中 | 否则表格先自动选中第一页，把启动参数指定的状态用掉 | 4 |
| `Examples/IDEKitExample/IDEKitExample/AppDelegate.swift` | 修改 | 加 Edit 菜单 | 让 ⌘A 与拷贝可用 | 6 |
| `Documentations/README.md`、`Documentations/Evolutions/README.md`、`README.md`、`AGENTS.md` | 修改 | 登记指南与提案、能力清单、目录说明、示例的启动参数 | 索引 | 4–6 |

## 架构图

```text
IDEKitCore                                   (package visibility, no AppKit)
+ Gallery/
+   ExhibitGalleryMetrics                    36 / 9 / 14 / 18 / 13 …
+   ExhibitGalleryLayout                     frames, visible range, floating header, scroll offset
+   ExhibitGalleryExpansion<ID>              explicit > expand-all override > default
+   ExhibitGallerySelection<ID>              click, command-click, shift-click, arrow keys

IDEKit
+ Gallery/
+   Exhibit<ID>                              public value: title, icon, makeContentViewController
+   ExhibitVisibleRectObserving              public protocol, optional for the content
+   ExhibitGalleryViewController<ID>         public, owns state and child view controllers
+     ├─ ExhibitGalleryDocumentView          layout() and events, forwards to the controller
+     ├─ ExhibitCardView                     one per built card
+     │    └─ ExhibitHeaderView
+     └─ ExhibitHeaderView (floating)        one, addFloatingSubview(_:for: .vertical)
```

```text
content sets preferredContentSize
  └─ gallery.preferredContentSizeDidChange(for:)
       ├─ height already reported in this round ──► ignored   (loop guard)
       └─ heights[id] = new ─► documentView.needsLayout

documentView.layout()                        passes until no new height, at most 20
  ├─ ExhibitGalleryLayout(items, width)
  ├─ keep in place:  active scroll target  or  card at the viewport top
  ├─ build cards in the visible range, drop far ones (keep 5 nearest + focused)
  ├─ place cards, floating header
  ├─ content lays out ──► heights changed? ──► another pass
  └─ visibleRect changed ──► ExhibitVisibleRectObserving
```

## 界面原型图

第二张卡片选中，第三张折叠；第一张已滚过一半，标题浮在顶部：

```text
┌─ ExhibitGalleryViewController : NSLayerBackedViewController ────────────┐
│ NSScrollView (vertical scroller only)                                   │
│ ╭ + ExhibitHeaderView (floating, opaque) ─────────────────────────────╮ │
│ │ ▾ [icon] sub_100004A10   3 references              [controls]       │ │
│ ├─────────────────────────────────────────────────────────────────────┤ │
│ │ ╭ + content (NSViewController.view, corner 13) ───────────────────╮ │ │
│ │ │ …                                                               │ │ │
│ │ ╰─────────────────────────────────────────────────────────────────╯ │ │
│ ╰─────────────────────────────────────────────────────────────────────╯ │
│                               14 pt                                     │
│ ┏ + ExhibitCardView (selected: ring 2 pt outside) ━━━━━━━━━━━━━━━━━━━━┓ │
│ ┃ ▾ [icon] sub_100005B20   1 reference               [controls]  36pt ┃ │
│ ┃ ╭ content ────────────────────────────────────────────────────────╮ ┃ │
│ ┃ │ …                                                               │ ┃ │
│ ┃ ╰─────────────────────────────────────────────────────────────────╯ ┃ │
│ ┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛ │
│ ╭ + ExhibitCardView (collapsed) ──────────────────────────────────────╮ │
│ │ ▸ [icon] sub_100007C30   2 references              [controls]       │ │
│ ╰─────────────────────────────────────────────────────────────────────╯ │
└─────────────────────────────────────────────────────────────────────────┘
```

```text
+ ExhibitGalleryViewController : NSLayerBackedViewController
+   NSScrollView
+     ExhibitGalleryDocumentView : LayerBackedView   isFlipped, acceptsFirstResponder; accessibility role .list
+       ExhibitCardView : LayerBackedView      one per visible card; no corner radius of its own;
+                                              role .group, label: Exhibit.title
+         platterView : LayerBackedView        corner 18, the card's background color
+         selectionRingLayer : CALayer         selected only, 2 pt outside the card
+         ExhibitHeaderView : LayerBackedView
+           disclosureButton : NSButton        action: toggles the card; with ⌘, all cards
+           iconView : NSImageView             image: Exhibit.icon
+           titleLabel : NSTextField           value: Exhibit.title
+           subtitleLabel : NSTextField        value: Exhibit.subtitle
+           controlsStackView : NSStackView    views: Exhibit.makeHeaderControls()
+         contentContainerView : LayerBackedView   expanded only, corner 13, clips
+           content view                       child view controller from Exhibit.makeContentViewController()
+     ExhibitHeaderView (floating)             same data as the card it belongs to
```

空状态（`exhibits` 为空）只有背景。要提示时，宿主设 AppKitPlus 加在视图控制器上的 `contentUnavailableConfiguration`。

## 详细设计

### 公开接口

```swift
/// One card of an `ExhibitGalleryViewController`: a header, and content made when it is first shown.
public struct Exhibit<Identifier: Hashable>: Identifiable {
    public typealias ID = Identifier

    public let id: ID
    public var title: String
    public var subtitle: String
    public var icon: NSImage?
    public var toolTip: String?

    /// Whether the card starts expanded; what the user does to it afterwards wins.
    public var isInitiallyExpanded: Bool

    /// The content's height until the content sets its `preferredContentSize`.
    public var estimatedContentHeight: CGFloat

    /// Controls at the trailing end of the header, made once per header view.
    public var makeHeaderControls: @MainActor () -> [NSView]

    /// The card's content, made when the card first shows expanded and again after it was dropped.
    /// It reports its height through `preferredContentSize`.
    public var makeContentViewController: @MainActor () -> NSViewController

    public init(
        id: ID,
        title: String,
        subtitle: String = "",
        icon: NSImage? = nil,
        toolTip: String? = nil,
        isInitiallyExpanded: Bool = true,
        estimatedContentHeight: CGFloat = 400,
        makeHeaderControls: @escaping @MainActor () -> [NSView] = { [] },
        makeContentViewController: @escaping @MainActor () -> NSViewController
    )
}

/// Adopted by content that lays out only what is on screen and cannot tell from `visibleRect` itself.
@MainActor
public protocol ExhibitVisibleRectObserving: NSViewController {
    /// The part of the content on screen changed, in the content view's coordinates. Empty when none is.
    func exhibitVisibleRectDidChange(_ visibleRect: NSRect)
}

public enum ExhibitScrollPlacement: Hashable, Sendable {
    /// The shortest way that shows it; nothing when it is already on screen.
    case minimal
    /// To the middle of the page, unless it is already on screen.
    case centeredIfNeeded
    /// To the middle of the page.
    case centered
}

/// A scrolling page of collapsible cards.
@MainActor
public final class ExhibitGalleryViewController<ExhibitIdentifier: Hashable>: NSLayerBackedViewController {
    public init()

    /// The cards from top to bottom, with unique identifiers. Cards whose identifier stays keep
    /// their content, expansion and selection; their headers follow the new values.
    public var exhibits: [Exhibit<ExhibitIdentifier>]

    /// Drops the content of these cards and makes it again when it is next shown.
    public func reloadContent(of identifiers: [ExhibitIdentifier])

    public func contentViewController(for identifier: ExhibitIdentifier) -> NSViewController?

    // Expansion
    public func isExpanded(_ identifier: ExhibitIdentifier) -> Bool
    public func setExpanded(_ isExpanded: Bool, for identifier: ExhibitIdentifier)
    /// Applies to every card, those added later included, until one is changed on its own.
    public func setAllExpanded(_ isExpanded: Bool)

    // Selection, in page order
    public var selectedExhibitIdentifiers: [ExhibitIdentifier]

    /// The page. Give it the keyboard focus for the arrow keys to work before the user has clicked a card.
    public override var preferredFirstResponder: NSResponder? { get }

    // Scrolling
    public func scrollToExhibit(_ identifier: ExhibitIdentifier, placement: ExhibitScrollPlacement = .minimal, animated: Bool = false)
    /// `contentRect` is in the coordinates of the card's content view.
    public func scrollToVisible(_ contentRect: NSRect, inExhibit identifier: ExhibitIdentifier, placement: ExhibitScrollPlacement = .minimal, animated: Bool = false)

    // Appearance
    public var backgroundColor: NSColor          // .textBackgroundColor
    public var cardBackgroundColor: NSColor      // .quaternarySystemFill

    // Events, called for changes the user makes
    public var onSelectionChange: (([ExhibitIdentifier]) -> Void)?
    public var onExpansionChange: ((_ identifiers: [ExhibitIdentifier], _ isExpanded: Bool) -> Void)?
    /// Double-click on a header, or Return with one card selected.
    public var onActivateExhibit: ((ExhibitIdentifier) -> Void)?
}
```

调用点：

```swift
let gallery = ExhibitGalleryViewController<ReferenceIdentifier>()
gallery.exhibits = references.map { reference in
    Exhibit(id: reference.id, title: reference.functionName, subtitle: reference.address) {
        SnippetViewController(reference: reference)     // sets preferredContentSize
    }
}
gallery.onActivateExhibit = { router.open($0) }
```

重复的标识是调用方的错误：调试构建 `assertionFailure`，发布构建保留第一个。

### 布局计算

```swift
package struct ExhibitGalleryMetrics: Hashable, Sendable {
    package var pageInsets = PageInsets(top: 10, leading: 10, bottom: 14, trailing: 10)
    package var cardSpacing: CGFloat = 14
    package var headerHeight: CGFloat = 36
    package var contentInset: CGFloat = 9
    package var floatingHeaderTail: CGFloat = 20
    package var minimumPageWidth: CGFloat = 60
    package var minimumCardWidth: CGFloat = 20
}

package struct ExhibitGalleryLayout: Sendable {
    package struct Item: Hashable, Sendable {
        package var isExpanded: Bool
        package var contentHeight: CGFloat
    }

    package init(items: [Item], pageWidth: CGFloat, metrics: ExhibitGalleryMetrics = .init())

    package let cardFrames: [CGRect]
    package let documentHeight: CGFloat

    /// Binary search: cards are sorted by position.
    package func indices(intersecting visibleRange: Range<CGFloat>) -> Range<Int>

    /// The expanded card the top of the viewport lies in, and its header's position below that top.
    package func floatingHeader(viewportTop: CGFloat) -> (index: Int, offset: CGFloat)?

    /// How far the viewport moves to show `target`; 0 when `placement` asks for nothing.
    package static func scrollDistance(
        toShow target: Range<CGFloat>, in viewport: Range<CGFloat>, placement: ExhibitScrollPlacement
    ) -> CGFloat

    /// Where the top of the viewport is on a card, in a form that outlasts a change of the card's height.
    package struct CardAnchor: Hashable, Sendable
    package func anchor(toCardAt index: Int, viewportTop: CGFloat) -> CardAnchor
    package func viewportTop(keeping anchor: CardAnchor, ofCardAt index: Int) -> CGFloat

    /// The positions the top of a viewport of this height can scroll to.
    package func scrollableRange(viewportHeight: CGFloat) -> ClosedRange<CGFloat>
}
```

- 卡片高：折叠 `36`，展开 `36 + contentHeight + 9`；宽：`max(max(pageWidth, 60) − 10 − 10, 20)`。
- 浮动标题的 `offset = min(max(card.minY, card.maxY − 36 − 20) − viewportTop, 0)`，视口顶已扣除滚动视图的 `contentInsets.top`。
- `scrollDistance`：目标完全可见，或目标已盖满视口时为 0（`centered` 除外）；`minimal` 从下方进来时最多滚到目标顶对齐视口顶，从上方进来时最多滚到目标底对齐视口底；居中时对齐两者中点，比视口高的目标改为对齐上沿，免得看不到标题栏。结果再夹进可滚动范围。

### 一次布局

1. 取标识、展开状态与已知高度，算 `ExhibitGalleryLayout`。
2. 定滚动位置，三者取第一个成立的：
   - 有未作废的滚动目标 → 重新满足它；
   - 有折叠锚点（刚点过的标题栏）→ 让它回到点击时的视口相对位置；
   - 否则视口顶所在的卡片保持与视口顶的相对位置。刚从上方滚进来的卡片高度还是估计的，不当锚点，改用之前已在屏上的第一张；页面在最顶端时不补偿，顶上新插入的卡片才看得到。
3. 建可见卡片、拆远的、摆位置、摆浮动标题。
4. 让内容布局。期间有高度更新就回到第 1 步，直到没有新高度为止，最多 20 趟：卡片比估计的矮时，要补上好几批卡片才填满首屏，留到下一帧用户会看到卡片跳位。
5. 把变化了的可见区告诉遵循 `ExhibitVisibleRectObserving` 的内容。

循环保护：由一次布局引出的后续布局算同一轮。一轮里，某张卡片报出它已经报过的高度就忽略，保留上一个；每张卡片每轮最多接受 8 个不同的高度，防止内容每次都多要一点。外部报来新高度、滚动或尺寸变化开始新的一轮。不写日志：IDEKit 限定只依赖 UIFoundation 与 AppKitPlus，这种情况写进使用指南，由测试守着。

滚动目标：

- **作废**：clip view 的原点变了，而这次变化不是布局或窗口缩放造成的；用户点了折叠按钮；目标卡片被移除。
- **留白**：`scrollToExhibit` 上下各留 20 pt；`scrollToVisible` 只在上方让出浮动标题的 36 pt。
- **每趟重新算，布局结束才定案**：第一趟里内容高度还是估计的，按它决定要不要居中、要不要动画都不可靠。
- **End 键也是滚动目标**，指向最后一张卡片下面的页尾：末尾的卡片上屏后才知道真实高度。之后再追加卡片时不跟着走。
- **`centeredIfNeeded` 只判断一次**：需要居中的之后一直居中，本来就看得见的之后只保证看得见。
- **动画**：0.25 秒，只用于不到一个视口高的距离；减弱动态效果打开或窗口看不见时直接到位。

### 展开与选中

- `ExhibitGalleryExpansion`：`setAllExpanded` 写覆盖值并清空单张状态；单独改一张且与覆盖值不同时，先把覆盖值写进每张卡片再撤掉覆盖，这样其余卡片不变，之后新增的卡片回到自己的默认值。消失的卡片保留它的显式状态：列表刷新常常先清空再填回。
- `ExhibitGallerySelection`：保存选中集合与范围选的两端；消失的卡片自动移出选中。多选时 ↓ 从最后一张往下，↑ 从第一张往上。⇧ 选出的恰好是起点到这张之间，之前用 ⌘ 另外点选的会被取消。
- 圆角只设在 `platterView` 与 `contentContainerView` 上，不设在 `ExhibitCardView` 上：macOS 27.2 上设 `cornerRadius` 会同时打开 `clipsToBounds`（UIFoundation 的 `LayerBackground.md` 有记录），卡片自己设圆角会把外圈的选中环切掉。
- 选中环的颜色取决于画廊文档视图是不是 first responder、窗口是不是 key。
- 选中用 `mouseDown(with:)`，不用手势识别器：识别器松手才认定点击，浮动标题又不是文档视图的子视图，挂在文档视图上的识别器看不到它。macOS 27 上系统控件会把 `mouseDown` 继续往上传，所以按位置排除控件与内容。
- 标题栏隐藏、内容拆掉之前，若焦点在里面就先交给文档视图：AppKit 会把焦点留给窗口，方向键随之失灵。卡片与浮动标题各有一份控件，焦点不能在两份之间转移，否则正在输入的文字会丢。

## 影响

### 源码兼容性（source compatibility）

纯新增。

### 下游影响

- 本仓库：`IDEKitCore`（`package` 类型）、`IDEKit`。
- 另一个宿主应用：引用页直接使用。
- 源码编辑器桥接库：要把 SourceEditor 放进卡片，需要在那边写一个内容控制器：关掉自己的竖滚动、上报高度、遵循 `ExhibitVisibleRectObserving` 换掉布局可见区。这是那个仓库的另一份改动，不在本提案里。

### 文档与示例

release note 写一句：新增代码片段画廊 `ExhibitGalleryViewController`。

## 落地步骤

界面验收同浮层提案：示例 App 带启动参数在后台打开、直接落到要看的状态，再截图。

1. **[完成] 布局与状态的纯计算** —— `ExhibitGalleryLayout.swift`、`ExhibitGalleryExpansion.swift`、`ExhibitGallerySelection.swift`
   - 依赖：无
   - 行为：卡片高度与位置符合尺寸表；可见范围在首尾与间隙处正确；浮动标题在卡片底边离视口顶不到 56 pt 时跟着上移；视口顶在间隙或折叠卡片上时没有浮动标题；三种滚动位置在目标可见、偏上、偏下、比视口高时各有用例；全部折叠后单独展开一张，其余不变；⇧ 范围选从起点算；↑↓ 停在首尾；选中的卡片消失后移出选中
   - 验收：`queued-build swift test --filter ExhibitGallery` → 退出码 0，有汇总行（只有单元测试）
   - 证据：`queued-build swift test --filter ExhibitGallery` → 退出码 0，`Test run with 41 tests in 3 suites passed`；`--filter IDEKitCoreTests` 85 个全部通过，零警告
2. **[完成] 卡片与标题栏** —— `Exhibit.swift`、`ExhibitHeaderView.swift`、`ExhibitCardView.swift`
   - 依赖：步骤 1
   - 行为：标题栏各项位置符合调研的尺寸；空间不够时先截副标题，标题至少 40；没有图标时标题左移；折叠时没有内容容器；选中环在卡片外 2 pt
   - 验收：`queued-build swift test --filter ExhibitGalleryTests` → 退出码 0（只有单元测试）
   - 证据：`queued-build swift test --filter ExhibitGalleryTests` → 退出码 0，`Test run with 31 tests in 3 suites passed`；全套两种 trait 配置各 235 个通过，零警告
3. **[完成] 列表与内容生命周期** —— `ExhibitGalleryDocumentView.swift`、`ExhibitGalleryViewController.swift`
   - 依赖：步骤 2
   - 行为：不可见的卡片不建内容；滚远后最多保留 5 张；持有焦点的卡片不拆；标识不变时内容控制器是同一个实例、标题栏跟着更新；移除的卡片同时移出子控制器；重新展开时先用上次的高度；内容报高度后卡片在同一次布局里到位；来回报两个高度时布局会停下
   - 验收：同上过滤条件，两种 trait 配置各跑一次 → 退出码 0、零警告
   - 证据：`queued-build swift test --filter ExhibitGallery` → 退出码 0，视图与核心两组共 101 个通过；全套两种 trait 配置各 264 个通过，零警告
4. **[完成] 长内容** —— `ExhibitVisibleRectObserving`、演示页
   - 依赖：步骤 3，浮层提案的步骤 4（示例 App 骨架）
   - 行为：可见区变化时只通知遵循协议的内容；滚出视口时收到空矩形；可见区没变时不通知；五千行的 `NSTextView` 卡片只排可见部分
   - 验收：示例 App 带 `-IDEKitExampleDemo exhibitGallery -IDEKitExampleState longContent` 启动，读它打印的已排版行数 → 远小于 5000；截图 → 内容完整显示
   - 证据：示例 App 打印 `exhibitGallery longContent: 101 of 5000 lines laid out`；全套两种 trait 配置各 275 个通过，零警告。截图：长卡片停在第 2486–2517 行，折行正常、没有空白；默认页的折叠卡片两端是完整圆角
5. **[完成] 浮动标题与滚动** —— `ExhibitGalleryViewController.swift`
   - 依赖：步骤 3
   - 行为：浮动时卡片自己的标题隐藏；浮动标题的折叠按钮能用，折叠后卡片顶对到视口顶；点折叠按钮时标题栏留在原地；上方卡片变高时看到的内容不动；`scrollToExhibit` 的目标在高度更新后仍满足；用户滚动后目标作废
   - 验收：示例 App 以 `-IDEKitExampleState floatingHeader` 启动并截图，浅色、深色各一次 → 与「界面原型图」一致，浮动标题不透出下面的内容
   - 证据：示例 App 构建退出码 0；浅色、深色截图里浮动标题不透明、与卡片左右对齐、没有重影；全套两种 trait 配置各 311 个通过，零警告。真实滚动手势要用户看，归检查点 C1
6. **[完成] 选中、键盘、打开与文档** —— 控制器、文档视图、指南、回归契约、索引
   - 依赖：步骤 5
   - 行为：调研里键盘表的每一行各有一个用例；⌘ 点折叠按钮作用于全部卡片；内容得到焦点时选中所在卡片且环变淡；双击标题栏与 Return 都触发 `onActivateExhibit`；点标题栏里的控件不改变选中；VoiceOver 能读到卡片标题与折叠状态
   - 验收：`queued-build swift test` 在两种 trait 配置下各跑一次 → 退出码 0、零警告、有汇总行
   - 证据：`queued-build swift test` 两种 trait 配置都是退出码 0、三条汇总行齐全（2、251、87 个通过）、零警告；审查修复之后的结果见「实测结果」。浅色、深色截图里折叠卡片的选中环两端是完整圆角。触控轻点、前台窗口的深色环与 VoiceOver 朗读要用户看，归检查点 C1

C1. ✅ **检查点：在一页里看完全部片段** —— 依赖：步骤 1–6
   - 验收：要你看，在示例 App 的画廊页里各试一次：
     - 用触控板滚过几张卡片，含惯性滚动与拉过头回弹：浮动标题跟手，五千行的卡片不卡
     - 折叠、⌘ 点折叠按钮、Collapse All：被点的标题栏留在原地
     - 点标题栏后用方向键、⇧、⌘A、Return：前台窗口里选中环是深色，换到别的 App 变淡
     - VoiceOver：能读出卡片标题、是否展开，往后走到没加载的卡片时能不能继续
     - 有触控屏时，轻点标题栏与浮动标题都能选中
   - 证据：用户试用后同意收尾（2026-12-23），没有逐条记录结果

## 实测结果

环境：macOS 27.2，Xcode 27。没有在 macOS 14 上跑过。

- `queued-build swift test`（默认配置）与加 `--disable-default-traits`：都是退出码 0，三条汇总行齐全（2、265、87 个通过），零警告。
- 示例 App 构建退出码 0。五千行的卡片停在中段时打印 `94 of 5000 lines laid out`。
- 截图（浅色、深色）用最终代码核对过长卡片中段、浮动标题与选中环；默认页只在审查修复之前拍过。
- 五千行卡片在调试构建里每次滚动平均 7 ms，最慢一次 194 ms，没有查是哪一步。
- 没有自动验证的：触控板惯性滚动与回弹、前台窗口的深色选中环、VoiceOver 朗读、触控屏轻点。用户试用过示例 App（检查点 C1），没有逐条记录结果。

## 后续项

- **浮动标题下的模糊效果**：Xcode 用私有的 scroll pocket。先用不透明底色，观感不够再在 `AppleInternal` trait 下加。
- **长卡片的横向滚动条浮到视口底部**：Xcode 有。引用片段通常只有几行，等 SourceEditor 接进来、确实有长卡片时再做。
- **重排与增删动画**：等有内容会流式增加的使用场景。
- **内容自己滚动时避开浮动标题**：`NSView.scrollToVisible(_:)` 经私有方法逐级传到 clip view，画廊没有公开的拦截点，目标行会被标题盖住 36 pt。指南要求内容改调画廊的方法；系统文本视图扩选时仍会遇到，等 SourceEditor 接入时再看要不要处理。
- **VoiceOver 知道一共有多少张卡片**：无障碍列表只列出已建视图的卡片，单用 VoiceOver 光标往后走可能停在最后一张已建的。等有人用 VoiceOver 实际走过一遍再决定。
- **无障碍动作名的本地化**：Expand、Collapse、Open 目前固定英文，与浮层的 VoiceOver 文案一样，有需要时一起做。
- **画布缩放控件的无障碍标签**：`CanvasControlsView` 把标签设在按钮上而不是 cell 上，VoiceOver 可能读不到。实现画廊标题栏时发现，未验证，不在本提案内修。
- **拖动改变高度时钉住底边**：SourceEditor 拖动折叠边界的上缘时需要，随它的接入一起做。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-22 | Created as Draft | 盘点 Xcode 27.2 可移植的 IDE 组件时选中，宿主要用它列出一个条目的全部引用处 |
| 2026-12-22 | 自己排布卡片，不用 `NSCollectionView` | 组合布局有吸顶标题，但一张卡片可能高几万点、高度随时上报，集合视图的自适应高度难以保证同一帧到位 |
| 2026-12-22 | 用一组值类型描述卡片，不照搬 Xcode 的数据源协议 | Xcode 的协议有二十多个方法，且标识不变时不刷新标题 |
| 2026-12-22 | 内容用视图控制器，高度走 `preferredContentSize` | AppKit 已有父子通知，内容不必认识画廊 |
| 2026-12-22 | 保留多选 | 键盘的批量折叠依赖它，规则都在纯计算层，代价小 |
| 2026-12-22 | 可选工序：用了带验收，没用独立方案对比、做小实验 | 用户选择 |
| 2026-12-22 | 状态改为 Accepted | 用户批准，排在分栏选择浮层之后实现 |
| 2026-12-22 | 可选工序：每步交给 subagent 实现 | 用户选择；主会话负责核对、重跑测试与提交 |
| 2026-12-22 | 比视口高的目标居中时对齐上沿 | 对齐中点会把标题栏滚出视口 |
| 2026-12-22 | 消失的卡片保留显式展开状态 | 引用列表刷新时常先清空再填回，丢了就要重新折叠一遍 |
| 2026-12-22 | 无障碍的组放在卡片上，不放在底板上；按钮的标签设在它的 cell 上 | 底板没有子元素，放在那里组是空的；系统读到的按钮元素是 cell |
| 2026-12-22 | 循环保护跨越连续几次布局，并限定每轮最多接受 8 个高度 | 只在单次布局里去重，来回报两个高度的内容会让布局一轮接一轮，停不下来 |
| 2026-12-22 | 工具栏底下透出来的部分算可见 | 工具栏是半透明的，不排那里的内容会露出空白 |
| 2026-12-22 | 长文本走可见区回调，不靠 `NSTextView` 自己估计 | 实测估计的高度与位置会差几百行，末尾到不了 |
| 2026-12-22 | 文档视图不用响应式滚动 | 用了它，浮动标题会比卡片晚一帧以上 |
| 2026-12-22 | 一次布局排到没有新高度为止，上限 20 趟 | 只排两趟时，首屏要好几帧才填满，用户会看到卡片跳位 |
| 2026-12-22 | 选中用 `mouseDown(with:)`，不用手势识别器 | 识别器松手才认定，也看不到浮动标题；触控由 AppKit 转成鼠标事件 |
| 2026-12-22 | 标题浮动时，标题栏控件里的焦点交给页面 | 两份控件是不同的视图，转交会丢正在输入的文字 |
| 2026-12-22 | 补 `preferredFirstResponder` | 文档视图不公开，宿主原本没有办法让用户一打开就用键盘 |
| 2026-12-22 | 滚动目标等布局结束才定案，End 键也改成滚动目标 | 审查发现：第一趟里高度还是估计的，据此决定居中、动画或页尾都会错 |
| 2026-12-22 | 宿主代码跑过之后按标识重新取 `Exhibit` | 审查发现：宿主在建控件、建内容途中重设 `exhibits` 时，旧值会写回标题栏 |
| 2026-12-22 | 内容没处理的命令不作用于页面 | 审查发现：在内容里按 Return 会打开卡片 |
| 2026-12-22 | 不加刷新标题栏控件的接口 | 控件由宿主建，宿主可以自己观察模型；写进指南 |
| 2026-12-22 | 实现完成，待用户看过后收尾 | 使用指南与回归契约已同批写好；没有新术语 |
| 2026-12-23 | Implemented | 正式编号 `0003`，随实现进入 `main`；使用指南与回归契约第 8 节已随批交付，没有新术语 |

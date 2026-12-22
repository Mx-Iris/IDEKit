# 0001 - 初始化共享桌面 IDE 壳层包 IDEKit

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-22
- **最后更新**: 2026-12-22
- **所属愿景**: 无
- **关联提案**: `UIFoundation` [`0054`](file:///Volumes/Repositories/Private/Personal/Library/Multi/UIFoundation/Documentations/Evolutions/0054-reusable-appkit-widgets-and-scroll-pocket-layout.md)、`SourceEditorExtensions` [`0001`](file:///Volumes/Repositories/Private/Personal/Library/macOS/SourceEditorExtensions/Documentations/Evolutions/0001-initial-source-editor-extensions-package.md)
- **实现分支 / PR**: `feature/initial-idekit-package`
- **配套文档**: [`EditorAreaAndAdapters.md`](../Guides/EditorAreaAndAdapters.md)、[`ToolbarActivityAndNavigation.md`](../Guides/ToolbarActivityAndNavigation.md)、[`AppKitRegressionContracts.md`](../Internal/AppKitRegressionContracts.md)、[`ReviewDecisions.md`](../Internal/ReviewDecisions.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

新建独立 macOS SwiftPM 共享库包 `IDEKit`（仓库位于 `/Volumes/Repositories/Private/Personal/Library/macOS/IDEKit`），将 `RuntimeViewer` 中打磨成熟的桌面 IDE 壳层能力抽离为零 `RxSwift`、零 `CocoaCoordinator`、零业务依赖的两层产物：纯 Swift 的 `IDEKitCore`（多分栏编辑区泛型状态机、活动汇报调度、导航器文本过滤、排序与语义行文本）与 AppKit 层的 `IDEKit`（工具栏标题进度环、活动胶囊与选择器、分栏与导航器容器、脱 Rx 的 `AppKitPlus` 控件适配器以及加载/画布辅助）。供 `Machina`（基于 `@Observable` 与 `swift-navigation`）与 `RuntimeViewer`（在宿主侧保留薄 `.rx` 封装）直接共用同一套 IDE 基础设施。

## 动机

在完成 `UIFoundation` 通用控件上移（`0054`）与 `SourceEditorExtensions` 源码编辑器桥接独立（`0001`）之后，`RuntimeViewer`（`next` 分支 `4ae9900d`）仍承载着整套经 macOS 15–27 实测验证的桌面 IDE 壳层实现，覆盖编辑区分栏、活动进度胶囊、侧边栏切换器与多个 `AppKitPlus` 控件适配器。随着 `Machina` 启动 macOS 逆向 IDE 外壳建设，继续把这套壳层留在 `RuntimeViewer` 内部存在三类具体问题：

- **响应式与业务框架绑定阻断复用**：`TabViewController`（`RuntimeViewerUsingAppKit/.../Base/TabViewController.swift:13,386`）耦合 `RxSwift` `Driver`、`CocoaCoordinator` 与 `SFSymbols`；`EditorTabBarAdapter`、`EditorJumpBarAdapter`、`NavigatorTextFilterFieldAdapter`、`RuntimeSourcePopoverAdapter`、`FindModePathControlAdapter`、`FindQueryFieldMenuAdapter` 全部通过 `PublishRelay` / `Signal` 输出事件并直连 `RuntimeViewerAppCore` / `RuntimeViewerCore`。而 `Machina` 明确采用纯 Swift 6 + `@Observable` + `swift-navigation`，禁止引入 `RxSwift`。
- **关键跨版本行为红线难以在第二仓重演**：`TitleToolbarItem` 依赖四组精确耦合的布局优先级与 `compressedMinSize` 防止长标题把其他工具栏项挤进溢出菜单或推偏居中项；`EditorSplitView` 包含 macOS 27.2 移除分栏后 `NSSplitView` 分割线残影的重绘修复；`EditorTabBarAdapter` 包含 `isHandlingClose` 阻止关闭非焦点窗格标签时误抢焦点；`NavigatorTextFilter` 禁止走 `localizedStandardContains` 以规避土耳其语 `I`/`ı` 漏匹配。在 `Machina` 重新手写将重复踩坑并造成两仓行为漂移。
- **结构性重复与遗留缺陷**：原 `RuntimeViewerAppCore.ToolbarActivity` 与 `RuntimeViewerUI.ToolbarActivityState` 为绕开模块循环而被迫维护两份字段镜像；`OpenQuicklyRanking`（`OpenQuicklyRanking.swift:19-24`）依赖 `ranges.last` 升序假设并丢弃次级分数键，不利于接入不同模糊匹配后端。

## 前期调研

逐文件审计 `RuntimeViewer` `next` 分支（`/Volumes/Repositories/Private/Org/MxIris-Reverse-Engineering/RuntimeViewer/.worktrees/RuntimeViewer`，`4ae9900d`），对照 `UIFoundation`（`main` `6128a8a`）、`AppKitPlus-Release`（`0.28.1`）、`SourceEditorExtensions`（`main` `4726acf`）与 `Machina` 架构选型文档（`Documentations/Architecture/ArchitectureSelection.md`），核实以下事实：

- **增量状态核查**：`RuntimeViewer` 自盘点基准 `c0654fc6` 至 `4ae9900d` 共 27 个提交，全部属于 kernelcache 支持（提案 `0138`），未新增或改动任何 IDE 壳层视图或纯 Swift 状态机。
- **`IDEKitCore` 纯 Swift 候选与耦合点**：
  - 零业务依赖纯值类型：`EditorLayout`（201L）、`EditorPaneOrientation`（18L）、`EditorPanePlacement`（16L）、`EditorPaneBarMetrics`（76L）、`EditorTabStripMetrics`（40L）、`EditorTabDirection`（8L）、`NavigationStackChange`（43L）、`NavigatorTextFilter`（296L）、`RowText`（84L，使用 `NSRange` 与 `CGFloat`）、`ToolbarActivityState`（106L）。
  - 轻度业务耦合可泛型化：`EditorArea`（341L）、`EditorPane`（45L）、`DocumentTab`（59L）、`NavigationHistory`（98L）、`NavigationStackStep`（34L）、`TabBarSnapshot`（81L）仅耦合 `RuntimeObject`（`==` 身份比较与 `hasSameContent(as:)` 内容形态比较）、`RuntimeInterfaceLanguage`、`RuntimeImageKind`、`RuntimeObjectKind` 与 `SelectionRoute`；`ActivityReport` / `ActivityRunTracker` / `ActivityReportSelector` 仅透传 `ReportCategory` 标签并在 `ActivityText` 中做文案映射。
  - 第三方依赖隔离：`FilterEngine.swift`（181L）引入 `Ifrit`、`FuzzySearch` 与 `FoundationToolbox`，其余所有 `IDEKitCore` 候选仅依赖 `Foundation`（与 `CoreGraphics` 标量 `CGFloat`）。
  - **OKLCH 调暗归属结论**：全仓检索 `RuntimeViewer` 证实，OKLCH 非聚焦窗格调暗仅用于代码编辑器视图（`ContentTextViewController`、`ContentSourceEditorViewController`）；Tab Bar 采用 `alphaValue = 0.55`（`EditorPaneViewController.swift:326-332`），Jump Bar 采用 `.secondaryLabelColor`（`EditorJumpBarAdapter.swift:49-53`）。该算法已完整落地在 `SourceEditorExtensionsCore/Dimming/`，本包不再重复维护。
- **`IDEKit` AppKit 候选、私有接口边界与已覆盖组件**：
  - `TitleToolbarItem`（444L）、`TitleActivityIndicatorView`（576L）、`CollapsibleProgressLayer`（189L）、`TitleDocumentIcon`（62L）、`ToolbarActivityView`（728L）、`ActivityProgressRing`（193L）、`RuntimeSourcePicker`（582L）、`RuntimeSourcePickerToolbarView`（74L）、`RuntimeSourcePopoverCellView`（165L）、`EditorSplitView`（73L）、`AreaSegmentedControl`（329L）、`BaseNavigationController`（27L）、`EditorJumpBarPathControl`（46L）、`CommonLoadingView`（111L）、`NSView+Skeleton`（367L）、`SkeletonPlaceholderView`（288L）、`CanvasControlsView`（139L）、`RuntimeObjectCellLayout`（166L）均已零 `RxSwift`、零 `RuntimeViewerCore`。
  - 私有接口集中于三处：`TitleToolbarItem`（L319）与 `TitleActivityIndicatorView`（L155）使用 `NSAppearance.box.vibrancyCompositingFilter`（`"plusL"` / `"plusD"`）；`TabViewController`（L86）使用 `ScrollPocketBarView`。二者均已由 `UIFoundation 0054` 收归 `UIFoundationAppleInternal`（受 `AppleInternal` trait 守卫）。
  - 已被 `AppKitPlus` 覆盖无需重复抽取：`CenteringClipView` 由 `AppKitPlus.NSCanvasClipView` 覆盖；`FloatingPlatterView` 由 `AppKitPlus.NSEffectView` 覆盖，`CanvasControlsView` 迁移时直接切换为 `NSEffectView`。
  - 外部轻量依赖剥离：源代码中 `SnapKit` 仅用于少量简单贴边/居中约束，`SFSymbols` 仅用于系统符号名；统一改用原生 `NSLayoutConstraint` 与 `NSImage(systemSymbolName:accessibilityDescription:)` 后，本包可做到零 `SnapKit`、零 `SFSymbols`。
  - 上游版本现状：`UIFoundation` 最新 tag 为 `0.55.0`，`0054` 合在 `main`（`6128a8a`）尚未打 `0.56.0` tag；`AppKitPlus-Release` 最新 tag 为 `0.28.0`（本地工作区 `0.28.1`）。本包 `Package.swift` 采用 `USING_LOCAL_DEPENDENCIES=1` 本地路径优先、远端暂指 `UIFoundation` `main` 分支（待 `0.56.0` 发布后切语义版本）的声明方式。
- **可迁入测试资产**：`RuntimeViewerAppCoreTests` 与 `RuntimeViewerAppUITests` 中存在逾 20 份高价值行为回归测试（包括 `TitleToolbarItemOverflowTests`、`ToolbarCenteredItemTests`、`EditorSplitViewTests` 的 Metal 离屏残影测试、`EditorTabBarAdapterTests`、`EditorJumpBarTests`、`NavigatorTextFilterTests` 土耳其语子进程测试、`NavigatorTextFilterFieldAdapterTests`、`RuntimeSourcePopoverAdapterTests` 等），可在剥离业务与 Rx 依赖后重构成 Swift Testing 测试套件。

## 提议方案

按两层产物、零响应式框架绑定、Swift 6 严格并发模式（`.macOS(.v14)`）组织 `IDEKit` 共享包：

1. **包拓扑与 `AppleInternal` trait 设计**：
   - 提供两个 library product：`IDEKitCore`（纯 Swift，零第三方依赖、零 `AppKit` 依赖）与 `IDEKit`（`@_exported import IDEKitCore`，依赖 `UIFoundation` 与 `AppKitPlus-Release`，零 `RxSwift`、零 `CocoaCoordinator`、零 `SnapKit`、零 `SFSymbols`）。
   - 声明 `AppleInternal` trait 并设为默认开启（`.default(enabledTraits: ["AppleInternal"])`），通过条件透传开启 `UIFoundation` 的 `AppleInternal` trait（`UIFoundation` 的 `AppKitPlus` trait 始终开启）。启用时完整呈现 Xcode 26/27 滚动口袋顶栏（`ScrollPocketBarView`）与标题进度环 vibrancy 合成滤镜（`NSAppearance.box.vibrancyCompositingFilter`）；通过 `--disable-default-traits` 关闭后，顶栏退化为普通 `LayerBackedView`，标题环合成滤镜置空，全部公开 API 与测试保持正常构建运行。
   - 非产物测试支持 target `TestingSupport` 集中放置窗口测试宿主与内存过滤状态存储替身（核心调度类型直接接受 `now: Date`，无需额外时钟替身）。

2. **`IDEKitCore`（纯 Swift 壳层状态与算法）**：
   - **多分栏编辑区泛型状态机**：引入独立标识类型 `EditorPaneIdentifier`、`DocumentTabIdentifier`（使 `EditorLayout` 无泛型负担）与 `EditorNavigationEntry` 协议（`==` 比较步骤身份，`hasSameContent(as:)` 判断展示形态是否需要原地刷新）。泛化 `NavigationHistory<Entry>`、`DocumentTab<Entry>`、`EditorPane<Entry>`、`EditorArea<Entry>`、`NavigationStackStep<Entry>`、`NavigationStackChange<Entry>` 与 `TabBarSnapshot<TabIdentifier, Icon>`，引入 `EditorOpenDestination` 取代业务路由枚举，完整保留三项结构不变量（至少一窗格、每窗格至少一标签、焦点必在窗格集内）、关闭唯一窗格清空留壳、`⌘W` 三级关闭顺序（tab → pane → window）与精确测量常量 `EditorPaneBarMetrics` / `EditorTabStripMetrics`。
   - **统一活动汇报与调度**：泛型化 `ActivityReport<Category>`、`ActivityReportsSnapshot<Category>`、`ActivityRunTracker<Category>`、`ActivityReportSelector<Category>`（锁定 4 s 后台延迟、3 s 最小驻留与用户请求优先规则），将原跨模块重复的 `ToolbarActivity` 与 `ToolbarActivityState` 合并为单一 `ToolbarActivityState` + `ActivityTextSegment`，并通过 `ActivityCategoryDescribing` 协议提供通用文案装配。
   - **零第三方依赖过滤、快开排序与语义行文本**：迁入纯 Foundation 的 `NavigatorTextFilter`（锁定语言无关匹配、孤立 `*` 输入保护、`!x`/`\!x` 可逆往返）；提供 `FilterMatchResult`、`FilterMatchVerdict`、`FilterMatching` 协议与内置 `SubstringFilterMatcher`（消费端可自由注入 `FuzzySearch`、`Ifrit` 或自定义匹配器）；迁入 `OpenQuicklyRanking` 并同步修复无序 range 端点计算（取所有 range 的最小起点与最大终点，防整数溢出）及保留次级相关性权重；迁入纯 Swift `RowText`（`marking(_:as:)` 采用防溢出范围校验）。

3. **`IDEKit`（AppKit 视图、容器与脱 Rx 适配器）**：
   - **工具栏标题与活动胶囊体系**：迁入 `CollapsibleProgressLayer`、`TitleActivityIndicatorView`、`TitleDocumentIcon`、`TitleToolbarItem`（完整保留四组布局优先级、`compressedMinSize` + 8 pt viewer padding、20 pt 悬停防抖与空白穿透）与泛化后的 `NavigationHistoryToolbarItem`（内置非空 `target/action` 长按菜单保活与空菜单隐藏）。泛化 `RuntimeSourcePicker` 为 `ToolbarPopoverPicker`（及 `ToolbarPopoverPickerToolbarView`、`PopoverMenuItemCellView`），将硬编码无障碍标签改为可配置属性 `pickerAccessibilityLabel`，与 `ActivityProgressRing`、`ToolbarActivityView`（支持可选 `leadingPicker: ToolbarPopoverPicker?`，保留 `legacyBackgroundHuggingPriority = 1` 与悬停展宽状态机）协同工作。
   - **分栏与导航器容器**：迁入 `EditorSplitView`（3 pt 安全区裁剪分割线 + macOS 27 `didAddSubview`/`willRemoveSubview` 残影重绘修复）、`AreaSegmentedControl` + `SegmentedControl`（使用 `UIFoundation.Divider`）、`IDENavigationController`（原 `BaseNavigationController`，显式隐藏 `navigationBar`），以及脱 Rx/Coordinator 后的 `NavigatorTabViewController`（`NavigatorTabItem` 使用 `NSImage` 替代 `SFSymbols`，通过 `setActivity(_:forTabAt:)` 公开方法驱动标签活动红点替代 `Driver<Bool>`，完整保留 `NSTabView` 属性初始化防负 rect、`preferredFirstResponder` 转发、原位差量更新与 `FloatingBarSafeAreaLayout` 同帧同步）。
   - **脱 Rx 的 `AppKitPlus` 控件适配器**：全部通过清晰闭包回调与协议注入对外输出事件（`RuntimeViewer` 仅需在宿主侧包数行 `.rx` 转发，`Machina` 直接接 `@Observable` 动作方法）：
     - `EditorTabBarAdapter<TabIdentifier, Icon>`：注入 `iconImageProvider`，保留 `isHandlingClose` 拦截关闭后自动选中与下个 runloop 拒关恢复。
     - `EditorJumpBarPathControl` + `EditorJumpBarAdapter<Item>`：保留右键与 Control-click 单段菜单、点击后先复原 `selectedItem` 再上报、`NSApp?.currentEvent` 防空与非聚焦次级文字色。
     - `NavigatorTextFilterFieldAdapter`：注入 `FilterFieldStateStoring`（内置 `UserDefaultsFilterFieldStateStore`），以 `NotificationCenter` 监听 `NSMenu.didSendActionNotification` 捕捉 Clear Recents，保留 `endsTokensAtCommas`、多页面空字段同步防环与不触发重 tokenize 规则。
     - `NavigationPopoverAdapter<ItemIdentifier>`（泛化自 `RuntimeSourcePopoverAdapter`）：支持多级 push 列表、语言无关子串加粗过滤、防双击重开 `lastCloseEventTimestamp`、`componentWidth` 锚点与 366 pt 宽度上限。
     - `FindModePathControlAdapter<ChoiceIdentifier>` 与 `FindQueryFieldMenuAdapter<Payload>`：泛化查找模式路径切换与最近查询/正则模板菜单。
   - **通用展示与画布辅助**：迁入 `RowTextStyle`（`.list`、`.openQuicklyResult(isSelected:)`、`.findResult(_:)` 与自定义构造）、`CommonLoadingView`（保留防 `updateLayer` 重绘死循环与按背景亮度切换 spinner 外观）、`NSView+Skeleton`、`SkeletonPlaceholderView`（去除 `RuntimeViewer` 业务命名预设，提供通用 `.listPlaceholder(rowCount:)`）、`CanvasControlsView`（内部底板切换为 `AppKitPlus.NSEffectView`）与 `IconTitleTagRowLayout`（泛化自 `RuntimeObjectCellLayout`，保留真实 `Label` 高度缓存与像素取整）。

### 非目标

- **不同步修改 `RuntimeViewer` 或 `Machina` 接入本包**：本提案仅完成 `IDEKit` 独立仓库、全量测试与文档交付；两座消费仓库的接入与旧代码删除另开独立批次。
- **不引入 `RxSwift`、`Combine`、`CocoaCoordinator`、`SnapKit`、`SFSymbols`、`Ifrit` 或 `FuzzySearch`**：保持 `IDEKitCore` 零第三方依赖、`IDEKit` 仅依赖 `UIFoundation` 与 `AppKitPlus-Release`，避免把特定响应式或搜索库强加给所有消费方。
- **不重复实现 OKLCH 非聚焦窗格调暗**：已由 `SourceEditorExtensionsCore` 承载，编辑区非源码部分不需要 OKLCH 调暗。
- **不迁入 `FloatingPlatterView`、`CenteringClipView`、`HUDView`、`WordCloudView` 与 UIKit（iOS/visionOS）控件**：前两者已被 `AppKitPlus` 覆盖，其余无共享桌面 IDE 需求。
- **不创建 GitHub 远端、不推送、不打正式发版 tag**：待本包实现验收与收尾后再按用户指示发布。

## 改动地图

所有文件均位于新建仓库 `/Volumes/Repositories/Private/Personal/Library/macOS/IDEKit` 下：

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Package.swift`、`.gitignore`、`LICENSE`、`AGENTS.md`、`CLAUDE.md` | 新增 | 声明 `IDEKitCore`/`IDEKit`/`TestingSupport`、`AppleInternal` 默认 trait、本地 `UIFoundation` 覆盖与仓库规则 | 建立两层包边界与 Swift 6 构建基线 | 1 |
| `Sources/IDEKitCore/EditorArea/EditorIdentifiers.swift` · `EditorPaneIdentifier`, `DocumentTabIdentifier`, `EditorPaneOrientation`, `EditorPanePlacement`, `EditorTabDirection`, `EditorOpenDestination` | 新增 | 独立标识符与编辑区枚举类型 | 让 `EditorLayout` 不携带泛型参数，剥离业务路由枚举 | 2 |
| `Sources/IDEKitCore/EditorArea/EditorPaneBarMetrics.swift` · `EditorPaneBarMetrics`, `EditorTabStripMetrics` | 新增 | 编辑区顶栏与标签带精确几何计算 | 保留 Xcode 27.2 实测尺寸常量 | 2 |
| `Sources/IDEKitCore/EditorArea/EditorLayout.swift` · `EditorLayout` | 新增 | 两层分栏树插入、删除折叠、转置、焦点巡航与均分判定 | 与 Xcode 27.2 分栏规则对齐 | 2 |
| `Sources/IDEKitCore/EditorArea/NavigationHistory.swift` · `EditorNavigationEntry`, `NavigationHistory`, `NavigationStackStep`, `NavigationStackChange` | 新增 | 泛型导航历史栈（身份去重 + 内容形态原地刷新）与导航栈变更归约 | 同时适配 `RuntimeViewer` 与 `Machina` 历史项 | 2 |
| `Sources/IDEKitCore/EditorArea/EditorArea.swift` · `DocumentTab`, `EditorPane`, `EditorArea`, `TabBarItem`, `TabBarSnapshot` | 新增 | 泛型多分栏多标签状态机、防重复打开、三级 `⌘W` 关闭与标签快照 | 锁定编辑区三大结构不变量 | 2 |
| `Sources/IDEKitCore/Activity/ActivityReport.swift` · `ActivityOutcome`, `ActivityWorkItem`, `ActivityReport`, `ActivityReportsSnapshot`, `ActivityCategoryDescribing` | 新增 | 泛型后台活动报告、工作项、合并快照与分类描述协议 | 剥离业务 `ReportCategory` 枚举 | 3 |
| `Sources/IDEKitCore/Activity/ActivityRunTracker.swift` · `ActivityRunTracker`, `ActivityReportSelector` | 新增 | 单类运行追踪器与 4 s 延迟 / 3 s 驻留 / 用户优先选择器 | 复刻 Xcode 活动汇报调度时序 | 3 |
| `Sources/IDEKitCore/Activity/ToolbarActivityState.swift` · `ActivityTextSegment`, `ToolbarActivityState` | 新增 | 合并原两份重复结构，支持按优先级裁剪段与直接由 `Selection` 构造 | 消除跨模块字段镜像与转换胶水 | 3 |
| `Sources/IDEKitCore/Filtering/NavigatorTextFilter.swift` · `NavigatorTextFilter` | 新增 | 文本过滤语法解析、可逆编辑串、语言无关 5 算子匹配器 | 规避土耳其语 Locale 陷阱与孤立 `*` 清空 | 3 |
| `Sources/IDEKitCore/Filtering/FilterMatching.swift` · `FilterMatchResult`, `FilterMatchVerdict`, `FilterMatching`, `SubstringFilterMatcher`, `OpenQuicklyRanking` | 新增 | 零第三方依赖的可插拔匹配协议、子串匹配器与修复后的快开排序器 | 解耦 `Ifrit`/`FuzzySearch` 并修复无序 range 与次级权重 | 3 |
| `Sources/IDEKitCore/Presentation/RowText.swift` · `RowText` | 新增 | 语义化行文本模型与防溢出 UTF-16 `marking(_:as:)` | 让模型层无 AppKit 依赖地描述高亮行文本 | 3 |
| `Sources/IDEKit/IDEKit.swift` | 新增 | `@_exported import IDEKitCore` 伞文件 | AppKit 调用方单行导入完整栈 | 1 |
| `Sources/IDEKit/Toolbar/CollapsibleProgressLayer.swift`、`TitleActivityIndicatorView.swift`、`TitleDocumentIcon.swift` | 新增 | 18 pt 窗口标题进度环、计数徽标、文档图标与 `#if AppleInternal` 滤镜退化 | 复刻 Xcode 27 标题栏活动指示器并防组透明度变黑 | 4 |
| `Sources/IDEKit/Toolbar/TitleToolbarItem.swift` · `TitleToolbarItem` | 新增 | 标题/副标题/活动进度工具栏项（原生约束，保留四组优先级、`compressedMinSize` 与 20 pt 悬停防抖） | 防止长标题挤出右侧工具栏项或推偏居中项 | 4 |
| `Sources/IDEKit/Toolbar/NavigationHistoryToolbarItem.swift` · `NavigationHistoryToolbarItem` | 新增 | 前进/后退分段控制与长按历史菜单工具栏项 | 固化非空 `target/action` 保活长按菜单与空菜单隐藏 | 4 |
| `Sources/IDEKit/Toolbar/ActivityProgressRing.swift`、`ToolbarPopoverPicker.swift`、`ToolbarPopoverPickerToolbarView.swift`、`PopoverMenuItemCellView.swift`、`ToolbarActivityView.swift` | 新增 | 活动进度环、泛化双样式路径选择器、胶囊活动视图与弹出菜单单元格 | 复刻 Xcode 26/27 活动胶囊与选择器并去业务命名 | 5 |
| `Sources/IDEKit/Containers/EditorSplitView.swift` · `EditorSplitView` | 新增 | 3 pt 安全区裁剪分割线与 macOS 27 移除子视图残影修复 | 消除关闭窗格后的 3 pt 分割线残影 | 6 |
| `Sources/IDEKit/Containers/AreaSegmentedControl.swift` · `SegmentedControl`, `AreaSegmentedControl` | 新增 | `< macOS 26` 导航/检查区底部横线分段控件（基于 `UIFoundation.Divider`） | 补齐低版本系统切换条外观 | 6 |
| `Sources/IDEKit/Containers/NavigatorTabViewController.swift` · `NavigatorTabPage`, `NavigatorTabItem`, `NavigatorTabViewController`, `IDENavigationController` | 新增 | 脱 Rx/Coordinator 导航器标签容器与隐藏栏导航控制器（`#if AppleInternal` 滚动口袋退化） | 锁定 `NSTabView` 初始化、焦点转发与悬浮栏安全区同步 | 6 |
| `Sources/IDEKit/Adapters/EditorTabBarAdapter.swift` · `EditorTabBarAdapter` | 新增 | 泛型 `NSTabBar` 闭包适配器（保留 `isHandlingClose` 竞态拦截与拒关恢复） | 彻底剥离 `RxSwift` 并维持非焦点关闭行为 | 7 |
| `Sources/IDEKit/Adapters/EditorJumpBarPathControl.swift`、`EditorJumpBarAdapter.swift` | 新增 | 右键菜单 `NSPopUpPathControl` 子类与泛型跳转栏闭包适配器 | 保留点击复原 `selectedItem` 与 `NSApp` 防空保护 | 7 |
| `Sources/IDEKit/Adapters/NavigatorTextFilterFieldAdapter.swift` · `FilterFieldStateStoring`, `UserDefaultsFilterFieldStateStore`, `NavigatorTextFilterFieldAdapter` | 新增 | 脱 Rx 过滤 token 字段适配器与可注入持久化存储协议 | 保留 Clear Recents 监听、逗号开关与跨页防环同步 | 7 |
| `Sources/IDEKit/Adapters/NavigationPopoverAdapter.swift` · `NavigationPopoverContent`, `NavigationPopoverAdapter` | 新增 | 泛化 `NSNavigationPopoverController` 多级菜单与语言无关过滤适配器 | 保留防双击重开 timestamp 与 366 pt 宽度上限 | 7 |
| `Sources/IDEKit/Adapters/FindModePathControlAdapter.swift`、`FindQueryFieldMenuAdapter.swift` | 新增 | 泛化查找模式路径控件适配器与查找框最近查询/模板菜单适配器 | 补齐 IDE 查找栏复用能力 | 8 |
| `Sources/IDEKit/Presentation/RowTextStyle.swift` · `FindResultRowStyleMetrics`, `RowTextStyle` | 新增 | `RowText` 到 `NSAttributedString` 渲染样式（列表、Open Quickly、查找结果） | 统一列表与快开文本排版规则 | 8 |
| `Sources/IDEKit/Presentation/CommonLoadingView.swift`、`NSView+Skeleton.swift`、`SkeletonPlaceholderView.swift` | 新增 | 安全区居中加载遮罩（自动亮度反色）与骨架屏占位视图 | 复刻通用加载与骨架屏展示并去 `SnapKit` | 8 |
| `Sources/IDEKit/Canvas/CanvasControlsView.swift`、`Presentation/IconTitleTagRowLayout.swift` | 新增 | 改用 `AppKitPlus.NSEffectView` 的画布缩放控制条与零 AutoLayout 行布局引擎 | 服务 CFG/NodeGraph 画布与高频大列表 | 8 |
| `Tests/TestingSupport/...`、`Tests/IDEKitCoreTests/...`、`Tests/IDEKitTests/...` | 新增 | Swift Testing 替身、Core 全量测试与 AppKit 布局/残影/适配器回归测试 | 逐步骤验收并永久锁定全部系统红线 | 1–8 |
| `Documentations/README.md`、`Documentations/Evolutions/0001-initial-idekit-package.{md,html}`、`Documentations/Guides/...`、`Documentations/Internal/AppKitRegressionContracts.md`、`README.md` | 新增 | 提案归档、使用指南与 AppKit 回归契约维护说明 | 同步沉淀包契约与接入指引 | 1, 9 |

## 架构图

### 1. 包边界、Trait 透传与上下游依赖

```text
+ IDEKit (SwiftPM Package, Swift 6, .macOS(.v14))
  │
  ├── + product IDEKitCore (zero third-party deps, zero AppKit)
  │     ├── + EditorArea/   (EditorLayout, EditorArea<Entry>, NavigationHistory<Entry>, TabBarSnapshot, Metrics)
  │     ├── + Activity/     (ActivityRunTracker<Category>, ActivityReportSelector<Category>, ToolbarActivityState)
  │     ├── + Filtering/    (NavigatorTextFilter, FilterMatching, SubstringFilterMatcher, OpenQuicklyRanking)
  │     └── + Presentation/ (RowText)
  │
  ├── + product IDEKit (@_exported import IDEKitCore, zero RxSwift / SnapKit / SFSymbols)
  │     ├── + Toolbar/      (TitleToolbarItem, TitleActivityIndicatorView, ToolbarActivityView,
  │     │                    ToolbarPopoverPicker, PopoverMenuItemCellView, NavigationHistoryToolbarItem)
  │     ├── + Containers/   (EditorSplitView, NavigatorTabViewController, AreaSegmentedControl, IDENavigationController)
  │     ├── + Adapters/     (EditorTabBarAdapter, EditorJumpBarPathControl/Adapter, NavigatorTextFilterFieldAdapter,
  │     │                    NavigationPopoverAdapter, FindModePathControlAdapter, FindQueryFieldMenuAdapter)
  │     ├── + Presentation/ (RowTextStyle, CommonLoadingView, NSView+Skeleton, SkeletonPlaceholderView, IconTitleTagRowLayout)
  │     └── + Canvas/       (CanvasControlsView -> AppKitPlus.NSEffectView)
  │     │
  │     ├── depends on ──▶ UIFoundation (traits: ["AppKitPlus", when(IDEKit.AppleInternal): "AppleInternal"])
  │     └── depends on ──▶ AppKitPlus-Release (>= 0.28.0)
  │
  └── + target TestingSupport (test-only: TestWindowHost, InMemoryFilterFieldStateStore)

Downstream Consumers (wired in later proposals, not touched here):
  RuntimeViewer ──▶ IDEKitCore + IDEKit (wraps closure callbacks into thin .rx relays)
  Machina       ──▶ IDEKitCore + IDEKit (drives directly via @Observable + swift-navigation)
```

### 2. 核心数据流（编辑区状态机与活动汇报链路）

```text
User Action (Click / Close / Reorder / Jump / Filter)
  │
  ├──▶ + EditorTabBarAdapter (isHandlingClose guard) ── closure ──▶ Host Router
  ├──▶ + EditorJumpBarAdapter (reverts selectedItem) ── closure ──▶ Host Router
  └──▶ + NavigatorTextFilterFieldAdapter ────────────── closure ──▶ Host ViewModel
                                                                         │
                                                                         ▼
                                                              + EditorArea<Entry>
                                                                (layout, panes, focus)
                                                                         │
                                                                         ▼
                                                     + TabBarSnapshot / NavigationHistory
                                                                         │
                                                                         ▼
                                                        EditorTabBarAdapter.apply(_:)

Background Work Items ([ActivityWorkItem])
  └──▶ + ActivityRunTracker<Category>
         └──▶ + ActivityReportsSnapshot<Category>
                └──▶ + ActivityReportSelector<Category> (4s delay, 3s min dwell, user-first)
                       └──▶ + ToolbarActivityState (priority-ordered ActivityTextSegment)
                              ├── (macOS 27+) ──▶ + TitleToolbarItem + TitleActivityIndicatorView
                              └── (< macOS 27) ──▶ + ToolbarActivityView + ToolbarPopoverPicker
```

## 界面原型图

本包提供独立可组合的桌面 IDE 窗口壳层视图族。以下以典型三栏主窗口装配为例，展示本包所有核心 AppKit 视图与适配器在窗口中的空间排布与层级关系（容器窗口与业务控制器由消费 App 提供，未标 `+`）：

```text
┌─ HostWindowController : NSWindowController ──────────────────────────────────────────────────────┐
│ NSToolbar                                                                                        │
│ [+ NavigationHistoryToolbarItem] [+ TitleToolbarItem]     [+ ToolbarActivityView / Picker]       │
│  [ < | > ]  (long-press menus)    [○] Title                [▸ ScopePicker | Indexing │ 4/12 ○]   │
│                                       Subtitle / Activity                                        │
├─ HostSplitViewController : NSSplitViewController ────────────────────────────────────────────────┤
│ + NavigatorTabViewController    │ + EditorSplitView (3pt clipped divider, redraws on remove)     │
│   : NSLayerBackedViewController │ ┌─ Pane 1 (Focused) ─────────────┬─ Pane 2 (Unfocused) ──────┐ │
│ ┌─────────────────────────────┐ │ │ NSTabBar                       │ NSTabBar (alpha 0.55)     │ │
│ │ + ScrollPocketBarView       │ │ │  delegate: +EditorTabBarAdapter│  delegate: +Adapter       │ │
│ │   NSSegmentedControl /      │ │ ├────────────────────────────────┼───────────────────────────┤ │
│ │   + AreaSegmentedControl    │ │ │ + EditorJumpBarPathControl     │ + EditorJumpBarPathControl│ │
│ ├─────────────────────────────┤ │ │  delegate: +EditorJumpBarAdptr │  delegate: +Adapter       │ │
│ │ NSTabView (noTabsNoBorder)  │ │ ├────────────────────────────────┼───────────────────────────┤ │
│ │  ┌ HostListViewController ┐ │ │ │ Host Content / Canvas View     │ Host Content View         │ │
│ │  │  + IconTitleTagRowLayout│ │ │ │  + CommonLoadingView (hidden)  │  + SkeletonPlaceholderView│ │
│ │  │  + RowTextStyle (.list) │ │ │ │  + CanvasControlsView          │                           │ │
│ │  └────────────────────────┘ │ │ │    (NSEffectView platter)      │                           │ │
│ │  NSFilterTokenField         │ │ └────────────────────────────────┴───────────────────────────┘ │
│ │   delegate: +NavigatorText  │ │                                                                │
│ │             FilterFieldAdptr│ │   Overlay Popover (anchored to ToolbarPopoverPicker):          │
│ └─────────────────────────────┘ │   NSNavigationPopoverController                                │
│                                 │    delegate: + NavigationPopoverAdapter                        │
│                                 │     + PopoverMenuItemCellView (check + icon + bold match)      │
└─────────────────────────────────┴────────────────────────────────────────────────────────────────┘
```

```text
  HostWindowController : NSWindowController
    NSToolbar
+     NavigationHistoryToolbarItem : NSToolbarItem
        NSSegmentedControl                          action: navigationSegmentPressed(_:) -> onGoBackward / onGoForward
        backwardHistoryMenu, forwardHistoryMenu : NSMenu
+     TitleToolbarItem : NSToolbarItem              compressedMinSize, prefersWholeText
+       TitleActivityIndicatorView : NSControl      state: ToolbarActivityState
+         CollapsibleProgressLayer : CALayer
+       TitleDocumentIcon (enum helper)             renders 18pt-aligned NSImage
        titleLabel, subtitleLabel : NSTextField
+     ToolbarActivityView : NSControl               state: ToolbarActivityState, action -> click callback
+       ToolbarPopoverPicker : NSControl            style: .activityView / .toolbar, opens NavigationPopoverAdapter
+       ActivityProgressRing : LayerBackedView
+     ToolbarPopoverPickerToolbarView : NSView      hosts ToolbarPopoverPicker (.toolbar)
    HostSplitViewController : NSSplitViewController
+     NavigatorTabViewController : NSLayerBackedViewController
+       segmentedControlBarView : ScrollPocketBarView (AppleInternal) / LayerBackedView (public fallback)
+         NSSegmentedControl (>= macOS 26) / AreaSegmentedControl : Control (< macOS 26)
        NSTabView (noTabsNoBorder)                  switches NavigatorTabItem.viewController
+         IDENavigationController : NSNavigationController (navigationBar.isHidden = true)
          NSFilterTokenField                        delegate: + NavigatorTextFilterFieldAdapter (onFilterChange)
          NSFilterSearchField                       delegate: + FindQueryFieldMenuAdapter (onSelectRecentQuery)
          NSPopUpPathControl                        delegate: + FindModePathControlAdapter (onSelectChoice)
+     EditorSplitView : NSSplitView                 3pt top-safe-area clipped divider
        HostEditorPaneViewController
          NSTabBar                                  delegate: + EditorTabBarAdapter (onSelectTab / onCloseTab / onReorderTabs)
+         EditorJumpBarPathControl : NSPopUpPathControl  delegate: + EditorJumpBarAdapter (onSelectItem)
+         CommonLoadingView : XiblessView           safe-area centered spinner, auto luminance appearance
+         SkeletonPlaceholderView : NSView          shimmer rows
+         CanvasControlsView : NSView               platter: AppKitPlus.NSEffectView, zoom callbacks
    NSNavigationPopoverController                   delegate: + NavigationPopoverAdapter (onSelectItem / onSelectFooterItem)
+     PopoverMenuItemCellView : TableCellView       check + icon + filterMatchRanges highlight
```

## 详细设计

所有公开声明遵循 Swift 6 严格并发模式与 Apple 风格命名规范（零单字母泛型参数；除遵循 `Identifiable` 时的标准关联类型 `ID` 外，自有标识符全部拼写完整 `Identifier`）。

### 1. `Package.swift` 声明骨架

```swift
// swift-tools-version: 6.2
import Foundation
import PackageDescription

let package = Package(
    name: "IDEKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "IDEKitCore", targets: ["IDEKitCore"]),
        .library(name: "IDEKit", targets: ["IDEKit"]),
    ],
    traits: [
        .trait(
            name: "AppleInternal",
            description: "Enable UIFoundation AppleInternal capabilities (ScrollPocketBarView and vibrancy compositing filters)."
        ),
        .default(enabledTraits: ["AppleInternal"]),
    ],
    dependencies: [
        // Local override via USING_LOCAL_DEPENDENCIES=1 (checks ../../Multi/UIFoundation and ../../../../Multi/UIFoundation);
        // remote temporarily tracks `main` until UIFoundation tags 0.56.0.
        .package(
            url: "https://github.com/Mx-Iris/UIFoundation",
            branch: "main",
            traits: [
                "AppKitPlus",
                .trait(name: "AppleInternal", condition: .when(traits: ["AppleInternal"])),
            ]
        ),
        .package(url: "https://github.com/AppKitSupportProgram/AppKitPlus-Release", from: "0.28.0"),
    ],
    targets: [
        .target(name: "IDEKitCore"),
        .target(
            name: "IDEKit",
            dependencies: [
                "IDEKitCore",
                .product(name: "UIFoundation", package: "UIFoundation"),
                .product(name: "UIFoundationToolbox", package: "UIFoundation"),
                .product(name: "AppKitPlus", package: "AppKitPlus-Release"),
            ]
        ),
        .target(name: "TestingSupport", dependencies: ["IDEKitCore", "IDEKit"], path: "Tests/TestingSupport"),
        .testTarget(name: "TestingSupportTests", dependencies: ["TestingSupport"]),
        .testTarget(name: "IDEKitCoreTests", dependencies: ["IDEKitCore"]),
        .testTarget(
            name: "IDEKitTests",
            dependencies: [
                "IDEKit",
                "TestingSupport",
                .product(name: "AppKitPlus", package: "AppKitPlus-Release"),
                .product(name: "UIFoundation", package: "UIFoundation"),
            ]
        ),
    ]
)
```

### 2. `IDEKitCore` 核心公开签名

```swift
// MARK: - Editor Area

public struct EditorPaneIdentifier: Hashable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public struct DocumentTabIdentifier: Hashable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
}

public enum EditorPaneOrientation: Hashable, Sendable { case sideBySide, stacked }
public enum EditorPanePlacement: Hashable, Sendable { case onRight, below }
public enum EditorTabDirection: Hashable, Sendable { case previous, next }
public enum EditorOpenDestination: Hashable, Sendable { case focusedTab, newTab, nextEditorPane }

/// An entry placed into a tab's navigation history.
/// `==` compares step identity; `hasSameContent(as:)` distinguishes presentation forms of the same step.
public protocol EditorNavigationEntry: Hashable, Sendable {
    func hasSameContent(as other: Self) -> Bool
}

public extension EditorNavigationEntry {
    func hasSameContent(as other: Self) -> Bool { self == other }
}

public struct NavigationHistory<Entry: EditorNavigationEntry>: Hashable, Sendable {
    public private(set) var entries: [Entry]
    public private(set) var currentIndex: Int?
    public init()
    public init(entry: Entry)
    public var currentEntry: Entry? { get }
    public var canGoBackward: Bool { get }
    public var canGoForward: Bool { get }
    public mutating func record(_ entry: Entry)
    public mutating func takeOnForm(of entry: Entry) -> Bool
    public mutating func goBackward()
    public mutating func goForward()
    public mutating func go(to index: Int)
    public mutating func reset(to entry: Entry)
}

public struct DocumentTab<Entry: EditorNavigationEntry>: Hashable, Identifiable, Sendable {
    public typealias ID = DocumentTabIdentifier
    public let id: ID
    public var history: NavigationHistory<Entry>
    public var currentEntry: Entry? { get }
    public var isEmpty: Bool { get }
    public init(id: ID = ID(), history: NavigationHistory<Entry> = NavigationHistory())
}

public struct EditorPane<Entry: EditorNavigationEntry>: Hashable, Identifiable, Sendable {
    public typealias ID = EditorPaneIdentifier
    public let id: ID
    public internal(set) var tabs: [DocumentTab<Entry>]
    public internal(set) var activeTabIdentifier: DocumentTabIdentifier
    public var activeTab: DocumentTab<Entry> { get }
    public var activeTabIndex: Int { get }
    public var isEmpty: Bool { get }
    public init(id: ID = ID(), tab: DocumentTab<Entry> = DocumentTab())
    public func index(ofTab tabIdentifier: DocumentTabIdentifier) -> Int?
}

public struct EditorArea<Entry: EditorNavigationEntry>: Hashable, Sendable {
    public enum CloseTarget: Hashable, Sendable {
        case tab(DocumentTabIdentifier)
        case pane(EditorPaneIdentifier)
        case window
    }
    public private(set) var layout: EditorLayout
    public private(set) var panes: [EditorPaneIdentifier: EditorPane<Entry>]
    public private(set) var focusedPaneIdentifier: EditorPaneIdentifier
    public init()
    public var focusedPane: EditorPane<Entry> { get }
    public var orderedPanes: [EditorPane<Entry>] { get }
    public var closeTarget: CloseTarget { get }
    public func canClosePane(_ paneIdentifier: EditorPaneIdentifier) -> Bool
    @discardableResult
    public mutating func open(_ entry: Entry, in destination: EditorOpenDestination) -> EditorPaneIdentifier
    public func tabIdentifierToBringForward(insteadOfOpening entry: Entry, in destination: EditorOpenDestination) -> DocumentTabIdentifier?
    public func tabIdentifier(showing entry: Entry) -> DocumentTabIdentifier?
    public func shownEntry(matching predicate: (Entry) -> Bool) -> Entry?
    public mutating func bringForward(_ tabIdentifier: DocumentTabIdentifier, showing entry: Entry) -> Bool
    public mutating func goBackward() -> Bool
    public mutating func goForward() -> Bool
    public mutating func goToHistoryEntry(at index: Int) -> Bool
    public func historyIndex(afterStackShrankTo topStep: NavigationStackStep<Entry>?) -> Int?
    public mutating func resetFocusedTab(to entry: Entry)
    public mutating func addEmptyTab()
    public mutating func selectTab(_ tabIdentifier: DocumentTabIdentifier) -> Bool
    public mutating func closeTab(_ tabIdentifier: DocumentTabIdentifier) -> Bool
    public mutating func moveTab(_ tabIdentifier: DocumentTabIdentifier, to destinationIndex: Int) -> Bool
    public mutating func addPane(placed placement: EditorPanePlacement)
    public mutating func closePane(_ paneIdentifier: EditorPaneIdentifier) -> Bool
    public mutating func closeOtherPanes() -> Bool
    public mutating func focus(_ paneIdentifier: EditorPaneIdentifier) -> Bool
    public mutating func changeOrientation()
}

public struct TabBarItem<TabIdentifier: Hashable & Sendable, Icon: Hashable & Sendable>: Hashable, Identifiable, Sendable {
    public typealias ID = TabIdentifier
    public let id: ID
    public let title: String
    public let icon: Icon?
}

public struct TabBarSnapshot<TabIdentifier: Hashable & Sendable, Icon: Hashable & Sendable>: Hashable, Sendable {
    public let items: [TabBarItem<TabIdentifier, Icon>]
    public let activeIndex: Int
}

// MARK: - Activity Reporting & Scheduling

public enum ActivityOutcome: Hashable, Sendable { case succeeded, failed, cancelled }

public protocol ActivityCategoryDescribing: Hashable, Sendable {
    var runningTitle: String { get }
    var subject: String { get }
    func itemNoun(forCount count: Int) -> String
    func outcomeText(for outcome: ActivityOutcome) -> String
}

public struct ActivityReport<Category: Hashable & Sendable>: Hashable, Identifiable, Sendable {
    public typealias ID = UUID
    public let id: ID
    public let kind: Category
    public let startDate: Date
    public var isUserRequested: Bool
    public var finishedCount: Int
    public var totalCount: Int
    public var fractionCompleted: Double?
    public var completion: Completion?
}

public struct ActivityRunTracker<Category: Hashable & Sendable>: Sendable {
    public let kind: Category
    public private(set) var currentReport: ActivityReport<Category>?
    public init(kind: Category)
    public func isInCurrentRun(_ identifier: String) -> Bool
    public mutating func update(items: [ActivityWorkItem], now: Date) -> ActivityReport<Category>?
}

public struct ActivityReportSelector<Category: Hashable & Sendable>: Sendable {
    public static var backgroundDisplayDelay: TimeInterval { 4 }
    public static var minimumDisplayDuration: TimeInterval { 3 }
    public struct Selection: Hashable, Sendable {
        public var report: ActivityReport<Category>?
        public var activityCount: Int
        public var nextUpdateDate: Date?
    }
    public init()
    public mutating func update(with snapshot: ActivityReportsSnapshot<Category>, now: Date) -> Selection
}

// MARK: - Filtering, Ranking & RowText

public struct FilterMatchResult: Hashable, Sendable {
    public var ranges: [NSRange]
    public var relevanceWeight: Double
    public var secondaryRelevanceWeight: Double
}

public struct FilterMatchVerdict: Hashable, Sendable {
    public var haystackIndex: Int
    public var result: FilterMatchResult?
}

public protocol FilterMatching: Sendable {
    func match(query: String, isCaseSensitive: Bool, in haystacks: [String]) -> [FilterMatchVerdict]
}

public enum OpenQuicklyRanking {
    /// Ranks verdicts by relevanceWeight, secondaryRelevanceWeight, matchesOwnName
    /// (using max end across all ranges, safe for unsorted ranges), min match start,
    /// shorter displayNameLength, and lexicographic displayName.
    public static func rank(
        _ verdicts: [FilterMatchVerdict],
        limit: Int,
        displayName: (_ haystackIndex: Int) -> String
    ) -> [FilterMatchVerdict]
}
```

### 3. `IDEKit` 脱 Rx 适配器与容器公开接口摘要

泛型适配器（`EditorTabBarAdapter`、`EditorJumpBarAdapter`、`NavigationPopoverAdapter`、`FindModePathControlAdapter`、`FindQueryFieldMenuAdapter`）因 Swift 不允许泛型类直接声明 `@objc` 代理方法，统一通过内部非泛型 `@MainActor NSObject` 代理对象对接 `AppKitPlus` 协议（`AppKitPlus` 已标注 `NS_SWIFT_UI_ACTOR`）。

```swift
@MainActor
public final class EditorTabBarAdapter<TabIdentifier: Hashable & Sendable, Icon: Hashable & Sendable> {
    public var onSelectTab: ((TabIdentifier) -> Void)?
    public var onCloseTab: ((TabIdentifier) -> Void)?
    public var onReorderTabs: (([TabIdentifier]) -> Void)?
    public var menuProvider: ((TabIdentifier) -> NSMenu?)?
    public init(tabBar: NSTabBar, iconImageProvider: @escaping @MainActor (Icon) -> NSImage?)
    public func apply(_ snapshot: TabBarSnapshot<TabIdentifier, Icon>)
}

@MainActor
public final class EditorJumpBarAdapter<Item: NSPopUpPathItem> {
    public var isPaneFocused: Bool
    public var onSelectItem: ((Item, NSEvent.ModifierFlags) -> Void)?
    public var contextMenuProvider: ((Item) -> NSMenu?)?
    public init(pathControl: NSPopUpPathControl)
    public func display(_ item: Item?)
}

public final class FilterFieldStateObservation: @unchecked Sendable {
    public init(onInvalidate: @escaping @Sendable () -> Void)
    public convenience init(notificationCenter: NotificationCenter, observer: NSObjectProtocol)
    public func invalidate()
}

@MainActor
public protocol FilterFieldStateStoring: AnyObject {
    func filterFieldState(forGroup groupIdentifier: String) -> Data?
    func setFilterFieldState(_ state: Data?, forGroup groupIdentifier: String)
    func observeExternalStateChanges(forGroup groupIdentifier: String, handler: @escaping @MainActor () -> Void) -> FilterFieldStateObservation
}

@MainActor
public final class NavigatorTextFilterFieldAdapter: NSObject, NSFilterTokenFieldDelegate {
    public var onFilterChange: ((NavigatorTextFilter) -> Void)?
    public var currentFilter: NavigatorTextFilter { get }
    public init(
        filterField: NSFilterTokenField,
        recentFiltersGroupIdentifier: String,
        stateStore: any FilterFieldStateStoring = UserDefaultsFilterFieldStateStore.shared,
        endsTokensAtCommas: Bool = true
    )
    public func clear()
}

@MainActor
public final class NavigationPopoverAdapter<ItemIdentifier: Hashable & Sendable> {
    public var content: NavigationPopoverContent<ItemIdentifier>
    public var onSelectItem: ((ItemIdentifier) -> Void)?
    public var onSelectFooterItem: ((ItemIdentifier) -> Void)?
    public init()
    public func showPopover(from picker: ToolbarPopoverPicker)
    public func closePopover()
}

@MainActor
public struct NavigatorTabItem {
    public var normalImage: NSImage
    public var selectedImage: NSImage
    public var viewController: NSViewController
    public var accessibilityLabel: String?
    public init(normalImage: NSImage, selectedImage: NSImage, viewController: NSViewController, accessibilityLabel: String? = nil)
}

@MainActor
open class NavigatorTabViewController: NSLayerBackedViewController {
    public enum PageLayout: Hashable, Sendable { case underSegmentedControl, belowSegmentedControl }
    open var pageLayout: PageLayout { .belowSegmentedControl }
    public var autosaveName: String?
    public var onUserSelectIndex: ((Int) -> Void)?
    public var selectedTabIndex: Int { get }
    public func setTabItems(_ items: [NavigatorTabItem], initialIndex: Int? = nil)
    public func selectTab(at index: Int)
    public func setActivity(_ isActive: Bool, forTabAt index: Int)
}
```

### 4. 必须锁定的关键回归红线

- **`TitleToolbarItem` 优先级组合**：`labelCompressionResistance = 199`、`textStackHuggingPriority = 198`、`containerFillPriority = 150`、`wholeTextPriority = 300`；`minimumWidthConstraint >= insets + leading + ellipsis`（严禁为 0）；`@objc compressedMinSize` 须包含 `4 * 2 = 8 pt` viewer padding 且 `height = 0`；悬停活动文本按 20 pt 向上取整且同 `reportIdentifier` 内单调不减。
- **`TitleActivityIndicatorView` 混合层级**：`allowsGroupOpacity = false`（视图层与 `ringContainerLayer`），`trackLayer` 须直接挂在 `view.layer` 下，禁止放进 `ringContainerLayer`。
- **`ToolbarActivityView` 低版本约束**：`< macOS 26` 背景按钮水平 hugging 须为 `1`（`< 200`），避免把胶囊锁在 160 pt 最小宽。
- **`EditorSplitView` macOS 27 残影**：`didAddSubview` 与 `willRemoveSubview` 必须触发 `needsDisplay = true`；`drawDivider(in:)` 须裁剪 `safeAreaInsets.top`。
- **`NavigatorTabViewController` 初始化与焦点**：`NSTabView` 在属性声明期即设置 `.noTabsNoBorder` / `.none` / `.none`；`preferredFirstResponder` 仅返回 `acceptsFirstResponder == true` 的子视图，否则返回 `nil`；`underSegmentedControl` 经 `FloatingBarSafeAreaLayout` 同帧同步安全区。
- **`EditorTabBarAdapter` 关闭竞态**：`didClose` 置 `isHandlingClose = true` 屏蔽紧随其后的自动 `didSelect`，下一 runloop turn 复原标志并检查 `currentSnapshot` 决定是否回滚拒绝的关闭。
- **`EditorJumpBarAdapter` 与 `FindModePathControlAdapter`**：`didSelect` 先把 `pathControl.selectedItem` 复原为当前展示项再触发回调；读取修饰键用 `NSApp?.currentEvent?.modifierFlags ?? []`。
- **`NavigatorTextFilter` 与 `NavigationPopoverAdapter` 语言无关性**：全部比较显式使用 `String.CompareOptions`（`[.caseInsensitive, .diacriticInsensitive]`），绝不调用 `localizedStandardContains`；`NavigationPopoverAdapter` 记录 `lastCloseEventTimestamp` 拦截点击关闭瞬间重开。
- **`CommonLoadingView` 防重绘死循环**：`updateLayer()` 仅在目标值变化时写入 `backgroundEffectView.isHidden` 与 `progressIndicator.appearance`。

## 影响

### 源码兼容性（source compatibility）

纯新增独立包，不破坏任何现有仓库的源码兼容性。

### 下游影响

- **本仓库内**：新增 `IDEKitCore`、`IDEKit`、`TestingSupport` 及两个测试 target。
- **下游仓库**：`Machina` 与 `RuntimeViewer` 为既定消费方；本批次不修改这两个仓库，后续接入时 `RuntimeViewer` 在宿主侧为闭包适配器包一层薄 `.rx` 桥接即可无缝迁移，`Machina` 直接结合 `@Observable` 与 `swift-navigation` 使用。

### 文档与示例

待 `UIFoundation` 发布 `0.56.0` tag 且 `IDEKit` 准备首版发布前，将 `Package.swift` 中 `UIFoundation` 远端约束从 `branch: "main"` 切换为 `from: "0.56.0"`。

## 落地步骤

1. **搭建 `IDEKit` 仓库骨架与双 trait 包配置** —— 改动地图第 1、13 行及基础文档（已完成）
   - 依赖：无
   - 行为：
     - `IDEKitCore` 与 `IDEKit` 在 Swift 6 严格并发模式下可独立解析并编译（含本地 `UIFoundation` 路径覆盖）
     - `TestingSupport` 提供离屏测试窗口宿主与内存过滤存储替身
   - 验收：分别运行默认构型与 `--disable-default-traits` 的 `queued-build swift build --scratch-path /Volumes/DerivedData/Agents.noindex/antigravity/SwiftPM/IDEKit` → 退出码均为 0、0 警告
   - 证据：默认与 `--disable-default-traits` 下 `USING_LOCAL_DEPENDENCIES=1 queued-build swift test` 退出码均为 0，3 个测试套件（3 个测试）在两构型下均 0 警告通过。

2. **实现 `IDEKitCore` 多分栏编辑区布局与泛型状态机** —— 改动地图第 2–6 行及 `IDEKitCoreTests` 编辑区测试（已完成）
   - 依赖：步骤 1
   - 行为：
     - `EditorLayout` 满足两层分栏插入、折叠回根、转置、循环焦点与精确 `splitsToEqualize` 判定
     - `NavigationHistory<Entry>` 去重同身份步骤并在 `hasSameContent` 为假时原地刷新形态，分支写入截断未来步
     - `EditorArea<Entry>` 保持三大结构不变量、关闭唯一窗格清空留壳、`⌘W` 三级关闭次序、`tabIdentifierToBringForward` 与 `historyIndex(afterStackShrankTo:)`
     - `EditorPaneBarMetrics` 与 `EditorTabStripMetrics` 符合 Xcode 27.2 精确像素测量与零宽度除零保护
   - 验收：运行 `queued-build swift test --filter IDEKitCoreTests.Editor` → 退出码 0，编辑区全部测试套件通过
   - 证据：`USING_LOCAL_DEPENDENCIES=1 queued-build swift test --filter IDEKitCoreTests.Editor` 退出码 0，0 警告，7 tests in 2 suites passed。

3. **实现 `IDEKitCore` 活动汇报调度、导航器过滤、排序与 `RowText`** —— 改动地图第 7–12 行及对应测试（已完成）
   - 依赖：步骤 1
   - 行为：
     - `ActivityRunTracker<Category>` 正确归并活动项、隔离历史已完成项、处理消失项为 `.ended` 并按 `failed > cancelled > succeeded` 定结局
     - `ActivityReportSelector<Category>` 遵循用户请求优先、4 s 后台延迟、3 s 最小驻留与精确 `nextUpdateDate`
     - `ToolbarActivityState` 与 `ActivityTextSegment` 按优先级逐段丢弃并输出分隔文本
     - `NavigatorTextFilter` 正确解析 5 类算子、`!x`/`\!x` 可逆往返、忽略输入中孤立 `*`，且在土耳其语（`tr_TR`）子进程下仍能用 `uiview` 匹配 `UIView`
     - `OpenQuicklyRanking` 在无序多段 range、次级权重与满分打平场景下产出确定性最优排序
     - `RowText.marking(_:as:)` 安全忽略越界或溢出 `NSRange` 并合并相邻同角色片段
   - 验收：运行 `queued-build swift test --filter IDEKitCoreTests` → 退出码 0，全部 Core 测试通过（含 `tr_TR` 环境变量子进程验证）
   - 证据：`swift test --filter IDEKitCoreTests` 退出码 0（15 tests in 6 suites passed，0 警告）；`LC_ALL=tr_TR.UTF-8 LANG=tr_TR.UTF-8` 下 `NavigatorTextFilterAndRankingTests` 退出码 0。

C1. **检查点：`IDEKitCore` 零外部依赖与纯 Swift 独立性验收** —— 依赖：步骤 2、3（已完成）
   - 验收：检查 `Package.swift` 中 `IDEKitCore` `dependencies` 为空且 `Sources/IDEKitCore` 无 `import AppKit` / `import RxSwift`；运行 `queued-build swift test --filter IDEKitCoreTests` → 退出码 0、0 警告
   - 证据：`Package.swift` 中 `IDEKitCore` 无任何依赖，`grep` 确认零禁用 `import`，全部 15 个 Core 测试 0 警告通过。

4. **实现 `IDEKit` 工具栏标题、活动进度环与导航历史项** —— 改动地图第 14–16 行及对应测试（已完成）
   - 依赖：步骤 3
   - 行为：
     - `TitleToolbarItem` 长标题不把后续项挤进溢出菜单、不推偏居中项；开启 `prefersWholeText` 时按预期先挤出可溢出项并响应 `compressedMinSize`；悬停活动文本按 20 pt 阶梯单调展宽
     - `TitleActivityIndicatorView` 与 `CollapsibleProgressLayer` 正确切换文档图标、确定/不确定进度环与 99+ 计数，且非 key 窗口保持 `allowsGroupOpacity = false` 与 `trackLayer` 层级不变量
     - `NavigationHistoryToolbarItem` 保持非空 `target/action` 支持长按历史菜单，空菜单时不挂载 `NSMenu`
   - 验收：运行 `queued-build swift test --filter IDEKitTests.Title` 与 `NavigationHistoryToolbarItem` 测试 → 退出码 0，全部通过
   - 证据：`swift test --filter IDEKitTests.TitleToolbarItemAndIndicatorTests` 退出码 0，0 警告，5 tests in 1 suite passed。

5. **实现 `IDEKit` 活动胶囊与双样式工具栏选择器** —— 改动地图第 17 行及对应测试（已完成）
   - 依赖：步骤 3
   - 行为：
     - `ToolbarPopoverPicker` 支持 `.activityView` 与 `.toolbar` 两种度量、可配置 `pickerAccessibilityLabel`、mouseDown 即刻发动作、超长标题尾端淡出
     - `ToolbarActivityView` 按比例预留选择器宽度、同活动期内不回弹、悬停展宽与离开延迟回缩，低版本背景按钮 hugging 为 `1`
     - `PopoverMenuItemCellView` 正确布局勾选标记、图标、标题与匹配区间加粗高亮
   - 验收：运行 `queued-build swift test --filter IDEKitTests.ToolbarActivity` 与 `ToolbarPopoverPicker` 测试 → 退出码 0，全部通过
   - 证据：`swift test --filter IDEKitTests.ToolbarActivityAndPickerTests` 退出码 0，0 警告，4 tests in 1 suite passed。

6. **实现 `IDEKit` 分栏与导航器容器** —— 改动地图第 18–20 行及对应测试（已完成）
   - 依赖：步骤 1
   - 行为：
     - `EditorSplitView` 绘制 3 pt 裁剪顶部安全区的分割线，并在移除子视图后通过离屏渲染验证无残影残留
     - `NavigatorTabViewController` 在 `view` 未加载前调用 `setTabItems` 无负几何警告，正确转发 `preferredFirstResponder`，`setActivity(_:forTabAt:)` 控制标签活动点，`underSegmentedControl` 同帧同步悬浮栏安全区
     - `AreaSegmentedControl` 固有高度 27 pt 并响应选中态切换（同步修复反选恢复 `normalImage`）；`IDENavigationController` 显式隐藏 `navigationBar`
   - 验收：运行 `queued-build swift test --filter IDEKitTests.EditorSplitView`、`NavigatorTab`、`IDENavigationController` 测试 → 退出码 0，全部通过
   - 证据：`SplitAndNavigatorContainerTests`（4 项测试）与 `IDEKitTests` 14 tests in 4 suites 退出码 0、0 警告全部通过。

C2. **检查点：双 `AppleInternal` trait 构型编译与核心视图回归验收** —— 依赖：步骤 4、5、6（已完成）
   - 验收：默认构型（`AppleInternal` 开）与 `--disable-default-traits`（`AppleInternal` 关）分别执行 `queued-build swift test` → 两者退出码均为 0、0 警告，确认无私有 API 泄漏到公开构型
   - 证据：默认与 `--disable-default-traits` 构型全量 `swift test` 均退出码 0、0 警告，各通过 30 tests in 11 suites（1 + 14 + 15）。

7. **实现 `IDEKit` 核心 `AppKitPlus` 脱 Rx 适配器** —— 改动地图第 21–24 行及对应测试（已完成）
   - 依赖：步骤 2、3、5
   - 行为：
     - `EditorTabBarAdapter` 按 tab 身份复用 `NSTabBarItem`、`isHandlingClose` 拦截关闭后自动选中并在拒绝关闭时恢复快照
     - `EditorJumpBarPathControl` 支持右键与 Control-click 单段菜单；`EditorJumpBarAdapter` 点击后先还原 `selectedItem` 再发回调且非聚焦切 `.secondaryLabelColor`
     - `NavigatorTextFilterFieldAdapter` 支持 `endsTokensAtCommas` 开关、经 `FilterFieldStateStoring` 持久化最近过滤、捕获 Clear Recents 并无环同步空字段
     - `NavigationPopoverAdapter` 支持多级 push 导航、语言无关过滤加粗高亮、`lastCloseEventTimestamp` 防双击重开与 366 pt 宽度上限
   - 验收：运行 `queued-build swift test --filter IDEKitTests.*Adapter` → 退出码 0，全部通过
   - 证据：`swift test --filter "CoreAdaptersTests|TestingSupportTests"` 退出码 0，0 警告，4 项核心适配器测试 + 2 项测试支持测试全绿。

8. **实现 `IDEKit` 查找适配器与展示/画布辅助组件** —— 改动地图第 25–28 行及对应测试（已完成）
   - 依赖：步骤 3
   - 行为：
     - `FindModePathControlAdapter` 禁用根节点点击、非默认项高亮强调色、点击先还原 `selectedItem`；`FindQueryFieldMenuAdapter` 正确管理模式插入项与最近查询菜单
     - `RowTextStyle` 准确渲染 `.list`、`.openQuicklyResult(isSelected:)` 与 `.findResult(_:)` 属性字符串
     - `CommonLoadingView` 初始隐藏、按背景亮度切换 spinner 外观且 `updateLayer` 不触发重绘循环；`NSView+Skeleton` 屏蔽并恢复 `NSTextView` 编辑态；`SkeletonPlaceholderView` 跨窗口重启脉冲动画
     - `CanvasControlsView` 使用 `AppKitPlus.NSEffectView` 底板且保持 40 pt 缩放按钮定宽；`IconTitleTagRowLayout` 像素取整并使用真实 `Label` 行高缓存
   - 验收：运行 `queued-build swift test --filter IDEKitTests` → 退出码 0，全部通过
   - 证据：`swift test --filter IDEKitTests` 退出码 0，0 警告，25 tests in 6 suites passed（含 7 项步骤 8 新增测试）。

9. **编写库使用指南、回归契约维护说明与仓库索引** —— 改动地图第 29–30 行（已完成）
   - 依赖：步骤 7、8
   - 行为：
     - 新增 `Documentations/Guides/EditorAreaAndAdapters.md`、`Documentations/Guides/ToolbarActivityAndNavigation.md`、`Documentations/Internal/AppKitRegressionContracts.md`、`Documentations/README.md` 与 `README.md`
     - 同步提案网页版样式并通过校验脚本
   - 验收：运行 `python3 -I .../sync_proposal_styles.py --check Documentations/Evolutions` → 退出码 0
   - 证据：三份内部文档、`Documentations/README.md` 与 `README.md` 已落盘，`sync_proposal_styles.py --check` 退出码 0（`unchanged 0001-initial-idekit-package.html`）。

C3. **检查点：全量双构型最终交付验收** —— 依赖：步骤 1–9（已完成）
   - 验收：在默认构型与 `--disable-default-traits` 构型分别执行 `queued-build swift test`；静态 grep `Sources/` 确认零 `RxSwift`/`CocoaCoordinator`/`SnapKit`/`SFSymbols`/`SourceEditor`/`localizedStandardContains` → 退出码 0、0 警告、全部测试通过
   - 证据：默认与 `--disable-default-traits` 构型全量 `swift test` 均退出码 0、0 警告，各通过 50 tests in 13 suites（2 + 32 + 16）；静态扫描确认零禁用依赖与 `localizedStandardContains`。

## 实测结果

- **默认构型（`AppleInternal` 开）**：`USING_LOCAL_DEPENDENCIES=1 queued-build swift test --scratch-path /Volumes/DerivedData/Agents.noindex/antigravity/SwiftPM/IDEKit` → 退出码 `0`，0 警告，**50 tests in 13 suites passed**（`TestingSupportTests` 2/1，`IDEKitTests` 32/6，`IDEKitCoreTests` 16/6）。
- **公开构型（`--disable-default-traits`，`AppleInternal` 关）**：`USING_LOCAL_DEPENDENCIES=1 queued-build swift test --disable-default-traits --scratch-path /Volumes/DerivedData/Agents.noindex/antigravity/SwiftPM/IDEKit-Public` → 退出码 `0`，0 警告，**50 tests in 13 suites passed**。
- **土耳其语 Locale 回归**：`LC_ALL=tr_TR.UTF-8 LANG=tr_TR.UTF-8` 下 `IDEKitCoreTests.NavigatorTextFilterAndRankingTests` → 退出码 `0`，全部通过。
- **静态隔离检查**：`IDEKitCore` 零外部依赖、零 `AppKit`；全仓 `Sources/` 零 `RxSwift`、`CocoaCoordinator`、`SnapKit`、`SFSymbols`、`Ifrit`、`FuzzySearch`、`SourceEditor` 与 `localizedStandardContains`。

## 后续项

- **发布 `UIFoundation 0.56.0` 并切换版本依赖**：待 `UIFoundation` 为 `0054` 打出 `0.56.0` tag 后，将本包 `Package.swift` 中 `UIFoundation` 从 `branch: "main"` 改为 `from: "0.56.0"`。
- **创建 GitHub 远端仓库并发布 `0.1.0`**：待本包落地验收后按用户决策建远端并推送。
- **`Machina` 与 `RuntimeViewer` 接入本包**：另开批次升级 `Machina` 依赖基线并接入 `IDEKit`；将 `RuntimeViewer` 切到 `UIFoundation 0054`、`SourceEditorExtensions` 与 `IDEKit` 并删除旧重复文件。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-22 | Created as Draft | 承接 `RuntimeViewer` 可复用 UI 第三批抽取计划，新建零 `RxSwift` 共享桌面 IDE 壳层包 `IDEKit`（`IDEKitCore` + `IDEKit`）。 |
| 2026-12-22 | 可选工序选定 | 可选工序：用了「带验收」，没用「独立方案对比」、「做小实验」。 |
| 2026-12-22 | 核心架构拍板 | 定为泛型化整套编辑区状态机、`IDEKitCore` 零第三方依赖可插拔过滤匹配器、默认开启的 `AppleInternal` trait，以及首版一次收齐核心壳层与配套适配器；否掉只抽纯布局几何、直接依赖 `Ifrit`/`FuzzySearch`、硬依赖 `AppleInternal` 及精简拆分首版。 |
| 2026-12-22 | 排除重复组件 | 经全仓调研证实 OKLCH 调暗仅编辑器使用且已在 `SourceEditorExtensionsCore` 落地，`FloatingPlatterView`/`CenteringClipView` 已被 `AppKitPlus` 覆盖，故不再重复抽入本包。 |
| 2026-12-22 | Accepted | 用户批准提案，初始化 `IDEKit` 仓库并开始按步实现。 |
| 2026-12-22 | 泛型适配器内部代理与 `FilterFieldStateObservation` | 泛型适配器改用内部非泛型 `@MainActor NSObject` 代理对接 `AppKitPlus`（规避 Swift 泛型类不可声明 `@objc` 限制）；`FilterFieldStateStoring` 观察返回值改为自取消的 `FilterFieldStateObservation`，避免析构时误从 `NotificationCenter.default` 注销造成泄漏。 |
| 2026-12-22 | 第 1 轮自审修复与裁决 | 修复 `NaN` 钳位崩溃、`NSView+Skeleton` 快速隐藏再显示破坏文本属性、`NavigatorTabViewController` 首次默认选末位/残余 tooltip/`autosaveName` 覆盖、`TitleActivityIndicatorView` 不确定旋转状态机、`SkeletonPlaceholderView` 高图标约束冲突、`NavigationStackChange` 缩减重建与 Glass 模式选择器间距，并补齐行为清单回归测试；保留 Xcode 27 标题环不确定态隐藏计数徽标设计并记入 `ReviewDecisions.md`。 |
| 2026-12-22 | 第 2 轮自审修复与对齐 | 修复 `NSView+Skeleton` 圆角钳位与 `lineHeight` 守卫、`TitleActivityIndicatorView` 独立 `rollbackGeneration`、多适配器共享分组下 Clear Recents 状态覆写、`OpenQuicklyRanking` `NaN` 严格弱序、先设 `autosaveName` 恢复、`ToolbarActivityView` 对比度刷新、`NavigationPopoverAdapter` 空子菜单过滤、`AreaSegmentedControl` 重复点击复原、`TitleToolbarItem` 换报告同文案收缩，补齐剩余行为测试并修正 `AGENTS.md` 与提案细节。 |
| 2026-12-22 | 第 3 轮自审修复与收尾准备 | 修复自由文本兄弟适配器误覆写 Clear Recents、`SkeletonPlaceholderView` 固定宽约束优先级、`EditorJumpBarPathControl` 禁用态守卫与右键测试、越界 `initialIndex` 同步、`playRetraction` 切不确定态竞态与提案残余字样；实现完成，待用户看过后收尾。 |
| 2026-12-22 | Implemented | 正式编号 `0001` 并落盘至 `main`；两份使用指南（`EditorAreaAndAdapters.md`、`ToolbarActivityAndNavigation.md`）与内部契约/裁决文档已随批交付，无新增共享术语表需求。 |

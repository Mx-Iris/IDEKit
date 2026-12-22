# 活动汇报调度、工具栏控件与导航器容器使用指南

本指南说明如何将后台分析任务接入 `IDEKitCore` 的活动调度管线，并装配窗口工具栏与侧边栏容器。

## 1. 后台任务到 `ToolbarActivityState`

1. 定义描述后台工作分类的枚举并遵循 `ActivityCategoryDescribing`（提供 `runningTitle`、`subject`、`itemNoun(forCount:)` 与 `outcomeText(for:)`）。
2. 每类后台工作维护一个 `ActivityRunTracker<Category>`，状态变化时调用 `update(items:now:)`，汇总各 tracker 当前运行中报告与最近完成报告组成 `ActivityReportsSnapshot<Category>`（多引擎可用 `ActivityReportsSnapshot.merged(_:)` 合并）。
3. 每个窗口维护一个 `ActivityReportSelector<Category>`：调用 `update(with:now:)` 获取 `Selection`。若 `selection.nextUpdateDate != nil`，在宿主时钟（`Clock.sleep` 或计时器）于该时刻 +1 ms 后再触发一次 `update`，即可精确满足 4 s 后台延迟与 3 s 最小驻留。
4. 用 `ToolbarActivityState.make(for: selection, sourceName: ..., readyDate: ...)` 生成统一状态值。

## 2. 窗口工具栏装配

- **macOS 27+ 标题进度环**：使用 `TitleToolbarItem(itemIdentifier:showsActivity: true)`，通过 `applyActivity(_:animated:)` 同步进度环与悬停副标题，通过 `TitleDocumentIcon.image(symbol:color:)` 生成像素居中文档图标。
- **macOS 15–26 活动胶囊**：使用 `ToolbarActivityView(showsLeadingPicker: true, pickerAccessibilityLabel: ...)`，将 `leadingPicker` 的 `target`/`action` 连接到 `NavigationPopoverAdapter.showPopover(from:)`；macOS 27 居中选择器可使用 `ToolbarPopoverPickerToolbarView`。
- **前后导航历史项**：使用 `NavigationHistoryToolbarItem(itemIdentifier:)`，向 `backwardHistoryMenu` / `forwardHistoryMenu` 填充菜单项后调用 `attachHistoryMenus(hasBackwardItems:hasForwardItems:)`。

## 3. 分栏与导航器容器

- **`EditorSplitView`**：作为编辑区根/子分栏容器，内置 3 pt 裁剪顶部安全区的分割线与 macOS 27 移除窗格防残影重绘。
- **`NavigatorTabViewController`**：子类覆写 `pageLayout` 为 `.underSegmentedControl`（导航区）或保持 `.belowSegmentedControl`（检查区）；通过 `setTabItems(_:initialIndex:)` 原位差量更新标签页，通过 `setActivity(_:forTabAt:)` 控制标签右上角活动点。
- **`IDENavigationController`**：用于侧边栏、检查器与编辑窗格内部压栈，自动隐藏 `navigationBar` 与 `toolbar` 并禁用侧滑返回。
- **`AppleInternal` 开关**：默认开启以启用 `ScrollPocketBarView` 与标题环 vibrancy 合成滤镜；若消费方需要纯公开 API 构建，可在依赖 `IDEKit` 时关闭默认 traits（`traits: []`）。

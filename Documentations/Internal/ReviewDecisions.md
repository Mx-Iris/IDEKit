# 审查已裁决清单（Review Decisions）

本清单记录 `IDEKit` 历轮代码审查的裁决结论（`已修` / `不修` / `误报`）与依据。后续审查开始前须先核对本文件：理由仍然成立的条目直接跳过；仅当新证据推翻原有依据时才重新报告并更新本清单。

## 2026-12-22 — `0001-initial-idekit-package` 第 1 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| R1-1 | `Sources/IDEKitCore/Activity/ActivityReport.swift`、`ToolbarActivityState.swift`、`Sources/IDEKit/Toolbar/ActivityProgressRing.swift`、`CanvasControlsView.swift`、`CollapsibleProgressLayer.swift`、`TitleActivityIndicatorView.swift` | `Double.nan` 穿透 `min(max(...))` 钳位并在 `Int(...)` 转换处触发崩溃，或将 `strokeEnd`/半径置为 `NaN` | 已修 | 全仓横向排查所有浮点钳位与 `Int(...)` 转换并显式守卫 `isNaN` / `isFinite`；回归测试：`activityProgressSanitizesNonFiniteValues`、`activityProgressRingStates`、`canvasControlsViewContracts` | 2026-12-22 |
| R1-2 | `Sources/IDEKit/Presentation/NSView+Skeleton.swift` | `hideSkeleton(animated: true)` 0.25 s 淡出期间再次 `showSkeleton()` 覆盖 `originalEditable`/`originalSelectable`/`originalTextColor`，导致 `NSTextView` 永久不可编辑且文字透明 | 已修 | 在 `SkeletonState` 改用可选 `savedTextViewState`（仅首次捕获，待活跃与淡出浮层全部清空才恢复并清零）并管理 `fadingOverlayViews`；回归测试：`skeletonOverlayPreservesTextViewStateAcrossRapidHideAndShow` | 2026-12-22 |
| R1-3 | `Sources/IDEKit/Containers/NavigatorTabViewController.swift` | 首次 `setTabItems(_:initialIndex:)` 省略 `initialIndex`（`nil`）时因 `selectedTabIndex == NSNotFound` 错选末位标签页 | 已修 | 当 `selectedTabIndex == NSNotFound` 或 `< 0` 时回退为索引 `0`，空数组保持 `NSNotFound`；回归测试：`navigatorTabViewControllerInitialSelectionTooltipsAndAutosave` | 2026-12-22 |
| R1-4 | `Sources/IDEKit/Adapters/NavigatorTextFilterFieldAdapter.swift`、`Tests/TestingSupport/InMemoryFilterFieldStateStore.swift` | `deinit` 从 `NotificationCenter.default` 注销而非 store 私有 `NotificationCenter`，导致单例 `UserDefaultsFilterFieldStateStore.shared` 永久泄漏观察者 | 已修 | 新增自取消句柄 `FilterFieldStateObservation`（含 `init(notificationCenter:observer:)`，析构自动精准注销）并更新 `FilterFieldStateStoring` 返回该句柄；回归测试：`navigatorTextFilterFieldAdapterObserverCleanupAndLiveSync`、`inMemoryFilterFieldStateStoreWorks` | 2026-12-22 |
| R1-5 | `Sources/IDEKit/Toolbar/TitleActivityIndicatorView.swift` | 不确定进度环在首次/无动画入口未启动旋转、无动画切确定态未停转、0.25 s 内快速往返叠加双递归计时链 | 已修 | 引入 `rotationGeneration` 代际校验并在 `jumpToRun` / `jumpToEndOfRun` / `setFractionCompleted` / `rollBack` 完整同步旋转与回退状态；回归测试：`titleActivityIndicatorIndeterminateAndNonKeyContracts` | 2026-12-22 |
| R1-6 | `Sources/IDEKit/Toolbar/TitleActivityIndicatorView.swift:setActivityCount` | 不确定进度且 `activityCount >= 2` 时隐藏 `countLabel` | **不修** | 有意行为，严格还原 Xcode 27.2 `IDEActivityWindowTitleView` 逆向规范（`countBadge` closure #2 `0xA547E8`，见 `RuntimeViewerUI/AppKit/TitleActivityIndicatorView.swift` 第 475–476 行）：仅在 `activityCount >= 2` 且进度为确定值 `< 1` 时显示计数徽标，不确定态与已完成态均隐藏。已在源码注释、`AppKitRegressionContracts.md` 与 `titleActivityIndicatorIndeterminateAndNonKeyContracts` 中显式锁定。 | 2026-12-22 |
| R1-7 | `Sources/IDEKit/Presentation/SkeletonPlaceholderView.swift` | `iconLength` 大于所有 `bars` 累计高度时触发 Auto Layout 必选约束冲突 | 已修 | 为 `rowView` 设定确切高度 `max(iconLength ?? 0, barsHeight)` 并将 `bars` 封装到垂直居中的 `barsContainerView` 内；回归测试：`skeletonPlaceholderTallIconWithShortBarLayout` | 2026-12-22 |
| R1-8 | `Documentations/Evolutions/0001-initial-idekit-package.html` | 提案网页版内容滞后于 `.md` | 已修 | 同步更新 `.html` 状态、接口、已完成步骤与证据、实测结果与决策日志，并重新运行 `sync_proposal_styles.py --check` 通过 | 2026-12-22 |
| R1-9 | `Tests/IDEKitCoreTests/ActivitySchedulingTests.swift`、`Tests/IDEKitTests/*Tests.swift` | 提案行为清单多项缺测试，且 `ActivitySchedulingTests` 的 `.failed > .cancelled` 项未加入活跃运行 | 已修 | 修正 `runTrackerLifecycle` 使 `"C"` 实际参与运行并补测 `.cancelled > .succeeded`；补齐 `centeredItemIdentifiers` 与 `prefersWholeText`、不确定态与非 key 窗口、`underSegmentedControl` 安全区同步、Clear Recents、已存在空适配器跨页同步及 `lastCloseEventTimestamp` 防双击重开测试 | 2026-12-22 |
| R1-10 | `Sources/IDEKit/Containers/NavigatorTabViewController.swift` | `setTabItems` 未清除置空的 segment tooltip，未持久化的 `autosaveName` 用默认值 `0` 覆盖现有选中项 | 已修 | 无条件写入 `setToolTip(item.accessibilityLabel, forSegment: index)`；`autosaveName` 改用 `UserDefaults.standard.object(forKey:) as? Int`；回归测试：`navigatorTabViewControllerInitialSelectionTooltipsAndAutosave` | 2026-12-22 |
| R1-11 | `Sources/IDEKitCore/EditorArea/NavigationHistory.swift` | `NavigationStackChange.init` 在栈缩减（`.pop`）同时传 `rebuildingTopPage: true` 时忽略重建 | 已修 | 将 `rebuildingTopPage` 推广至所有 `keepingCount == desiredSteps.count`（含栈缩减），缩减时返回 `isAnimated: true` 的 `.replace`；回归测试：`navigationStackChangeTransitions` | 2026-12-22 |
| R1-12 | `Sources/IDEKit/Toolbar/ToolbarActivityView.swift` | Glass 模式下 `leadingPicker` 收窄受限时 `room` 未扣除 `leadingPickerLeadingInset`（6 pt），吃掉选择器与状态文案间距 | 已修 | 改为 `max(0, textFrame.minX - Self.textInset - metrics.leadingPickerLeadingInset)`；回归测试：`toolbarActivityViewContracts` | 2026-12-22 |

## 2026-12-22 — `0001-initial-idekit-package` 第 2 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| R2-1 | `Sources/IDEKit/Presentation/NSView+Skeleton.swift`、`Sources/IDEKit/Toolbar/CollapsibleProgressLayer.swift` | `SkeletonOverlayView.setupMaskShape(bounds:)` 未钳位 `cornerRadius` 到 `barRect` 半宽/半高，也未守卫 `lineHeight > 0` 与有限性，窄视图或非法配置下会生成异常路径或在 macOS 14 CoreGraphics 断言崩溃 | 已修 | 增加全部尺寸与配置参数有限性/`lineHeight > 0` 守卫并按 `min(rawCornerRadius, barRect.width / 2, barRect.height / 2)` 钳位，同步为 `CollapsibleProgressLayer` 补充 `halfSide > 0` 守卫；回归测试：`skeletonOverlayPreservesTextViewStateAcrossRapidHideAndShow` | 2026-12-22 |
| R2-2 | `Sources/IDEKit/Toolbar/TitleActivityIndicatorView.swift` | `rollBack()` 复用 `sequenceGeneration` 导致同步 `playRetraction()` 或 1 s 内 `playCompletion()` 递增代际后 `isRollingBack` 永久卡死在 `true`（同时对应 R1-5 复核没修好） | 已修 | 引入独立 `rollbackGeneration`（仅在 `jumpToEndOfRun`/`jumpToRun` 与下一次 `rollBack` 递增），且 `setFractionCompleted` 仅在 `!wasComplete` 时立即回退，避免与 `playRetraction` 竞态；回归测试：`titleActivityIndicatorRollbackDoesNotLockUp` | 2026-12-22 |
| R2-3 | `Tests/IDEKitTests/CoreAdaptersTests.swift`、`Sources/IDEKit/Adapters/NavigatorTextFilterFieldAdapter.swift` | Clear Recents 测试在发菜单通知前先置 `filterTokens = []` 形成假阳性（对应 R1-9 复核没修好）；改成真实 `clearRecentFilters()` 测试后进一步暴露多适配器共享同组时 `menuActionObserver` 误用旧状态覆盖 `store` 的真实缺陷 | 已修 | 将适配器内 `lastSyncedState` 拆分为 `lastStoreState` 与 `lastFieldEncodedState`，仅在本字段自身编码变化时写回 store；测试改用 `clearRecentFilters()` 验证通知前 store 滞后、通知后同步且与 `encodedState` 一致；回归测试：`navigatorTextFilterFieldAdapterObserverCleanupAndLiveSync` | 2026-12-22 |
| R2-4 | `Sources/IDEKitCore/Filtering/FilterMatching.swift` | `OpenQuicklyRanking.rank` 排序比较器未归一化 `relevanceWeight` / `secondaryRelevanceWeight` 中的 `NaN`，违反严格弱序 | 已修 | 构建 `RankingKey` 时将 `NaN` 归一化为 `-.infinity` 保证严格弱序且排在有限权重之后；回归测试：`rankingWithUnsortedRangesAndSecondaryWeights` | 2026-12-22 |
| R2-5 | `Sources/IDEKit/Containers/NavigatorTabViewController.swift` | 先设 `autosaveName` 再首次调用 `setTabItems(_:initialIndex:)`（`initialIndex: nil`）时未恢复已持久化索引 | 已修 | 抽离 `savedAutosaveIndex(forItemCount:)`，首次加载（`selectedTabIndex == NSNotFound`）优先恢复 `autosaveName` 已存有效索引再回退 `0`；回归测试：`navigatorTabViewControllerInitialSelectionTooltipsAndAutosave` | 2026-12-22 |
| R2-6 | `Sources/IDEKit/Toolbar/ToolbarActivityView.swift`、`ActivityProgressRing.swift` | `accessibilityDisplayOptionsDidChange()` 仅标脏父视图 `indicatorView`，未标脏子视图 `indicatorView.progressRing` 导致增强对比度切换不刷新轨道色 | 已修 | 在 `accessibilityDisplayOptionsDidChange()` 中同步设置 `indicatorView.progressRing.needsDisplay = true`；回归测试：`toolbarActivityViewContracts`（实测触发 `ActivityProgressRing.updateLayer()`） | 2026-12-22 |
| R2-7 | `Sources/IDEKit/Adapters/NavigationPopoverAdapter.swift` | 推入无 `sections` 的空子菜单后过滤，`activeGroups(for:)` 错误回退到根级分组导致根级条目串入子菜单 | 已修 | `controller.items.isEmpty` 或无匹配层级时返回 `[]`，不再回退 `levelGroupsHistory.first`；回归测试：`navigationPopoverAdapterContracts` | 2026-12-22 |
| R2-8 | `AGENTS.md` | `AGENTS.md` 声称 `USING_LOCAL_DEPENDENCIES=1` 同时覆盖 `AppKitPlus-Release`，与 `Package.swift` 刻意保留远端声明（避免与 `UIFoundation` 产生 SwiftPM 包身份冲突警告）不符 | 已修 | 修正 `AGENTS.md` 说明 `USING_LOCAL_DEPENDENCIES=1` 用于本地 `UIFoundation`，并注明 `AppKitPlus-Release` 与 `UIFoundation` 保持一致使用远端 URL | 2026-12-22 |
| R2-9 | `Tests/IDEKitCoreTests/*Tests.swift`、`Tests/IDEKitTests/*Tests.swift` | 提案步骤 2/3/5/8 行为清单部分项缺测试（`EditorArea.closeTab`、`.beginsWith`/`.endsWith`/`.like` `Matcher.matches`、`ToolbarPopoverPicker` `mouseDown`、`clampedLeadingPickerWidth` 不回弹与离悬停延迟回缩、`SkeletonPlaceholderView` 跨窗重启脉冲） | 已修 | 逐项补齐上述全部行为回归测试，双构型共 50 项测试全绿 | 2026-12-22 |
| R2-10 | `Sources/IDEKit/Containers/AreaSegmentedControl.swift` | `.selectOne` 下重复点击已选中分段或 `.momentary` 下点击分段后，AppKit `NSButtonCell` 翻转 `state` 且 `handleButtonClick` 未复原（实测确认成立，非推测） | 已修 | 在 `.selectOne` 已选中分支复原 `sender.state = .on`，在 `.momentary`/`.momentaryAccelerator` 分支复原 `sender.state = .off`；回归测试：`areaSegmentedControlRestoresNormalImage` | 2026-12-22 |
| R2-11 | `Sources/IDEKit/Toolbar/TitleToolbarItem.swift` | 悬停期间切换到新 `reportIdentifier` 但活动文案相同时早退跳过 `updateWidthLimits()`，滞留旧报告最大宽度 | 已修 | `didChangeReport` 为真但文案相同时仍调用 `updateWidthLimits()`；回归测试：`titleToolbarItemLayoutAndHoverRatchet` | 2026-12-22 |
| R2-12 | `Documentations/Evolutions/0001-initial-idekit-package.{md,html}` | 提案存在若干次要文案漂移（`TestClock`、`IDEKitCoreTests` 依赖、`CanvasControlsView` 等父类名、属性可变性与 `EditorJumpBarAdapter.init` 参数类型） | 已修 | 同步修正 `.md` 与 `.html` 全部上述细节，并重跑 `sync_proposal_styles.py --check` 通过 | 2026-12-22 |

## 2026-12-22 — `0001-initial-idekit-package` 第 3 轮（终轮）独立审查

> 注：本轮为最后一轮审查，以下修复均带回归测试并在双构型下全量验证通过，按多轮审查规则在交付报告中归为「修了但没复审」。

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| R3-1 | `Sources/IDEKit/Adapters/NavigatorTextFilterFieldAdapter.swift` | 兄弟适配器存在未成 token 的自由文本时，`NSMenu.didSendActionNotification` 仍误触发 `saveState()` 覆写 Clear Recents（对应 R2-3 复核没修好） | 已修（未复审） | 同步在 `controlTextDidChange`、`filterTokenFieldDidChangeFilter` 自由文本早退分支与 `handleMenuDidSendAction()` 中追踪 `lastEditingString` 与 `lastFieldEncodedState`，仅在真实 recent filters 变化时写回 store；回归测试：`navigatorTextFilterFieldAdapterObserverCleanupAndLiveSync` | 2026-12-22 |
| R3-2 | `Sources/IDEKit/Presentation/SkeletonPlaceholderView.swift` | `Bar.Width.points(_:)` 使用 `.required` 宽度约束，在窄容器下与 `trailing <= barsContainerView.trailing` 冲突 | 已修（未复审） | 改为 `.defaultHigh` 与 `.fraction` 对齐，窄容器下无冲突压缩；回归测试：`skeletonPlaceholderTallIconWithShortBarLayout` | 2026-12-22 |
| R3-3 | `Sources/IDEKit/Adapters/EditorJumpBarPathControl.swift`、`Tests/IDEKitTests/CoreAdaptersTests.swift` | `popUpContextMenu` 未检查 `isEnabled`，且 `EditorJumpBarAdapter.contextMenuProvider` 缺少测试覆盖 | 已修（未复审） | 抽离 `resolvedContextMenu(at:)` 并增加 `guard isEnabled` 守卫；回归测试：`editorJumpBarAdapterContracts` | 2026-12-22 |
| R3-4 | `Documentations/Evolutions/0001-initial-idekit-package.{md,html}` | 提案正文残余 `FindModePathControlAdapter<ComponentIdentifier>`/`FindQueryFieldMenuAdapter<Query>` 与网页版图 1 `Metal` / `subprocess` 字样漂移 | 已修（未复审） | 改为与源码一致的 `ChoiceIdentifier`/`Payload` 以及离屏位图 / `tr_TR` locale 测试描述，并通过 `sync_proposal_styles.py --check` | 2026-12-22 |
| R3-5 | `Sources/IDEKit/Containers/NavigatorTabViewController.swift` | `setTabItems(_:initialIndex:)` 传入越界 `initialIndex` 时跳过 `selectTab`，使 `tabView` 与 `segmentedControl` 选中态失同步 | 已修（未复审） | 越界 `initialIndex` 回退至 `fallbackIndex` 保证两者同步；回归测试：`navigatorTabViewControllerInitialSelectionTooltipsAndAutosave` | 2026-12-22 |
| R3-6 | `Sources/IDEKit/Toolbar/TitleActivityIndicatorView.swift` | `playRetraction` 按值捕获发起时的 `isDeterminate`，0.15 s 回缩期内切不确定态仍触发 `rollBack()` | 已修（未复审） | 延迟回调改为读取当前 `self.fractionCompleted`，仅仍为确定进度 `< 1` 时触发 `rollBack()`；回归测试：`titleActivityIndicatorRollbackDoesNotLockUp` | 2026-12-22 |
| R3-7 | `Tests/IDEKitCoreTests/EditorAreaStateMachineTests.swift` | `closeTab` 注释与实现相反且未覆盖单标签窗格分支 | 已修（未复审） | 修正注释并补测唯一窗格唯一标签返回 `false`、多窗格单标签联动关闭该窗格两条分支 | 2026-12-22 |

## 2026-12-22 — `draft-navigation-overlay` 第 1 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| NO-R1-1 | `Sources/IDEKit/NavigationOverlay/NavigationOverlay+EditorPane.swift` | 浮层开着时关掉子分栏组的最后一个分栏，整组的边仍可选，返回的目标却以已关掉的分栏命名，`EditorArea.open(_:at:)` 打不开 | 已修 | 返回前改用组内还在窗口里的分栏命名；回归测试：`edgeOfSplitWithClosedLastPane` | 2026-12-22 |
| NO-R1-2 | `Sources/IDEKit/NavigationOverlay/NavigationOverlay.swift` | 窗口已经关闭、最小化或 `orderOut` 时调用 `selectTarget(in:)`，浮层不出现，调用一直不返回 | 已修 | 先查 `window.isVisible`，不在屏幕上就立刻返回 `nil`；测试窗口从不上屏，用任务局部值 `NavigationOverlayRequirements.needsWindowOnScreen` 关掉检查；回归测试：`windowOffScreen` | 2026-12-22 |
| NO-R1-3 | `Sources/IDEKit/NavigationOverlay/NavigationOverlaySession.swift` | `orderOut` 靠遮挡状态通知得知，窗口原本被完全遮住时收不到 | 已修 | 探针实测 `orderOut` 时遮挡通知不来，而 `isVisible` 的 KVO 当场触发，改为观察后者；回归测试：`cancellation(.coveredWindowOrderedOut)` 改用真实的 `orderOut` | 2026-12-22 |
| NO-R1-4 | `Documentations/Evolutions/draft-navigation-overlay.md` | 「测试约束」写的内部方法与实际测试方式不符 | 已修 | 改成现状：把构造的 `NSEvent` 直接交给窗口或视图的方法 | 2026-12-22 |

## 2026-12-22 — `draft-navigation-overlay` 第 2 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| NO-R2-1 | `Sources/IDEKit/NavigationOverlay/NavigationOverlay+EditorPane.swift` | 整组的边改名只看视图是否还在窗口里，宿主用隐藏视图关分栏时仍返回以已关分栏命名的目标（NO-R1-1 只修了一半） | 已修 | 改按可见区域非空判断，与会话一致；回归测试：`edgeOfSplitWithClosedLastPane` 加上隐藏视图的情形 | 2026-12-22 |
| NO-R2-2 | `Sources/IDEKit/NavigationOverlay/NavigationOverlaySession.swift` | 弹出前的 `layoutIfNeeded()` 里宿主若结束了选择，浮层窗口仍会弹出且关不掉 | 已修 | 布局后先查会话是否还在进行；回归测试：`endingDuringLayout` | 2026-12-22 |
| NO-R2-3 | `Sources/IDEKit/NavigationOverlay/NavigationOverlayWindow.swift` | 只挡带 ⌘ 的重复字母，先松开 ⌘ 时高亮仍会一路往下走 | 已修 | 浮层里新按下过键之前，重复事件一律不理；回归测试：`repeatsOfTheShortcutAreIgnored` | 2026-12-22 |
| NO-R2-4 | `Tests/IDEKitTests/NavigationOverlayTests.swift` | `coveredWindowBecomingKeyFirst` 没有断言浮层请求成为 key，删掉那行实现测试照样通过 | 已修 | 用记录 `makeKey()` 次数的浮层窗口补上断言，并确认删掉实现后变红 | 2026-12-22 |
| NO-V-1 | `Tests/IDEKitTests/TitleToolbarItemAndIndicatorTests.swift` | 旧用例 `navigationHistoryToolbarItemContracts` 调 `performClick(_:)`，约 35 ms 后测试进程被系统以退出码 0 结束，尚未跑完的浮层测试悄悄不跑（验证时发现，非审查者报告） | 已修 | 改为直接发送动作；修后两种配置共连跑 8 次，每次三条汇总行齐全。`AGENTS.md` 写明只看退出码不够 | 2026-12-22 |

## 2026-12-22 — `draft-navigation-overlay` 第 3 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| NO-R3-1 | `Sources/IDEKit/Containers/AreaSegmentedControl.swift`、`Tests/IDEKitTests/SplitAndNavigatorContainerTests.swift` | `simulateClick(forSegment:)` 内部调 `performClick(_:)`，违反「测试不得调用」的新规则（NO-V-1 横向排查漏掉的同类） | 已修 | 改为 `setNextState()` 加发送动作；去掉控件的状态复原后 `areaSegmentedControlRestoresNormalImage` 仍会变红，说明它守的行为没丢 | 2026-12-22 |
| NO-R3-2 | `Documentations/Evolutions/draft-navigation-overlay.md` | 流程图里的入口名与参数名、几何函数注释与实现不符 | 已修 | 照实现改正 | 2026-12-22 |

## 2026-12-22 — `draft-exhibit-gallery` 第 1 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| EG-R1-1 | `Sources/IDEKit/Gallery/ExhibitGalleryViewController.swift` | 宿主在 `makeHeaderControls` 里去掉正在建的那张卡片，返回后仍被放到页面上，没人再摆放或移除它 | 已修 | 建完控件后再查一次标识；回归测试：`removalWhileMakingHeaderControls` | 2026-12-22 |
| EG-R1-2 | 同上 | 建卡片、折叠卡片途中宿主更新了 `exhibits`，标题栏被事先取出的旧值写回，内容也用旧闭包建 | 已修 | 宿主代码跑过之后一律按标识重新取 `Exhibit`；浮动标题是同类，一并修。回归测试：`changedValuesWhileMakingCards`、`changedValuesWhileMakingFloatingHeader`、`changedValuesWhileCollapsing` | 2026-12-22 |
| EG-R1-3 | 同上 | 内容高度未知时，`.centeredIfNeeded` 在第一趟就定成不居中，动画也不启动 | 已修 | 每趟从布局开始时的位置重新算，布局结束才定案；回归测试：`centeredIfNeededInContentOfUnknownHeight`、`animatedScrollIntoContentOfUnknownHeight` | 2026-12-22 |
| EG-R1-4 | `Sources/IDEKit/Gallery/ExhibitGalleryDocumentView.swift` | 末尾的卡片比估计的高时，End 键停在离页尾还差一截的地方 | 已修 | End 改设滚动目标，指向最后一张卡片下的页尾；回归测试：`scrollingToEndOfUnknownHeights` | 2026-12-22 |
| EG-R1-5 | `Sources/IDEKit/Gallery/ExhibitGalleryViewController.swift` | 画廊离开窗口再回来，同一段内容重新得到焦点时不选中它的卡片 | 已修 | 离开窗口时清空记录；回归测试：`focusInContentAfterReturning`。宿主自己调 `makeFirstResponder(nil)` 的情形**不修**：它与「换输入框途中焦点先落到窗口」分不开，改了会丢多选 | 2026-12-22 |
| EG-R1-6 | 同上 | `scrollToVisible` 收到含 NaN 的矩形时进程崩溃（与 R1-1 同类） | 已修 | 位置或高度不是有限值的矩形直接忽略；`estimatedContentHeight` 与上报的高度原本就有防护。回归测试：`scrollingToRectThatIsNowhere` | 2026-12-22 |
| EG-R1-7 | `Documentations/Evolutions/draft-exhibit-gallery.md` | 架构图仍写最多两趟布局 | 已修 | 改成现状 | 2026-12-22 |
| EG-R1-8 | `Examples/IDEKitExample/IDEKitExample/Demos/SnippetViewController.swift` | 按字数乘字宽判断折行，对制表符与中日韩字符不成立 | 已修 | 含这些字符的行一律真排。探针对比系统整篇真排：760 pt 宽时旧写法少 1200 pt，改后一致。示例加了一张含制表符与中日韩字符的卡片，指南写明 | 2026-12-22 |

## 2026-12-22 — `draft-exhibit-gallery` 第 2 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| EG-R2-1 | `Sources/IDEKit/Gallery/ExhibitGalleryDocumentView.swift` | 焦点在内容里时，内容没处理的命令与 ⌘A 仍作用于页面（按 Return 会打开卡片） | 已修 | 命令、Select All 与菜单校验都先看焦点是否在页面自己身上，不在就继续往上传；回归测试：`commandsFromContent` | 2026-12-22 |
| EG-R2-2 | `Sources/IDEKit/Gallery/ExhibitGalleryViewController.swift` | Page Down 没有为浮动标题留重叠，每翻一页漏 26 pt | 已修 | 反汇编确认翻页距离是可见高度减 `verticalPageScroll`（默认 10），改为再加标题栏高度；回归测试：`pageOverlap` | 2026-12-22 |
| EG-R2-3 | `Sources/IDEKit/Gallery/ExhibitGalleryDocumentView.swift` | 内容自己发起的「滚到可见」不避开浮动标题 | **不修** | 问题属实（探针：目标行正好贴着视口顶），但 AppKit 经私有的 `_scrollRectToVisible:fromView:` 逐级传到 clip view，没有公开的拦截点。指南第 5 节写明改调画廊的 `scrollToVisible(_:inExhibit:)` 与剩下的限制，记入提案后续项 | 2026-12-22 |
| EG-R2-4 | 同上 | 输入框拒绝结束编辑时焦点交不出去，标题栏仍被隐藏 | 已修 | 被拒绝时用 `endEditing(for: nil)` 强制结束再接管；回归测试：`focusInTextFieldThatRefuses` | 2026-12-22 |
| EG-R2-5 | 同上 | 无障碍列表只含已建视图的卡片，听不出后面还有 | **不修** | 缺 VoiceOver 实测，读不出实际影响；并入检查点 C1，记入提案后续项 | 2026-12-22 |

## 2026-12-22 — `draft-exhibit-gallery` 第 3 轮（终轮）独立审查

> 注：本轮为最后一轮，以下修复带回归测试并在双构型下全量通过，但没有再审过。

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| EG-R3-1 | `Sources/IDEKit/Gallery/ExhibitGalleryViewController.swift` | 内容在画廊布局途中自己滚动页面时，新露出的位置没有卡片，或被下一趟滚回原处 | 已修（未复审） | 每趟比较滚动前后的视口位置，变了就从新位置接着排；有滚动目标时以目标为准。回归测试：`contentThatScrollsWhileLaidOut` | 2026-12-22 |
| EG-R3-2 | `Sources/IDEKit/Gallery/Exhibit.swift`、`Documentations/Guides/ExhibitGallery.md` | 卡片与浮动标题的两份控件不会自动同步，文档没有说明 | 已修（未复审） | 写进文档注释与指南第 7 节：显示状态的控件要自己跟着模型变。不加刷新接口：控件由宿主建，宿主可以自己观察模型 | 2026-12-22 |
| EG-R3-3 | `Sources/IDEKit/Gallery/ExhibitGalleryViewController.swift` | 输入框不肯交出焦点时，点别的卡片仍会选中、双击仍会打开 | 已修（未复审） | 焦点交不出来就不处理这次点击；回归测试：`clickWhileTextFieldRefuses` | 2026-12-22 |
| EG-R3-4 | `Documentations/Evolutions/draft-exhibit-gallery.md` | 步骤 6 的证据停在审查修复之前 | 已修 | 注明以「实测结果」为准，并填写最终数字 | 2026-12-22 |
| EG-R3-5 | 同上 | 改动地图漏列示例 App 与索引的几个文件 | 已修 | 补齐 | 2026-12-22 |
| EG-R3-6 | 同上 | 推给检查点 C1 的项目没有写进它的验收清单 | 已修 | 补上触控板滚动、前台选中环、VoiceOver 与触控屏 | 2026-12-22 |
## 2026-12-23 — 宿主应用接入 `0.1.1` 时的独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| H1-1 | `Sources/IDEKit/Adapters/NavigatorTextFilterFieldAdapter.swift` | `controlTextDidChange(_:)`（R3-1 加的）每次按键读 `encodedState`，使过滤框失去 0.2 秒的键入停顿，每个字符都上报一次过滤 | 已修 | 删掉这个方法；R3-1 守住的行为由菜单动作时的比较保证。回归测试：`navigatorTextFilterFieldAdapterReportsTypingAfterAPause`（修前红、修后绿）、`navigatorTextFilterFieldAdapterTypingSiblingKeepsClearedRecents` | 2026-12-23 |
| H1-2 | `Sources/IDEKit/Adapters/FindQueryFieldMenuAdapter.swift` | 最近查询的菜单项只带下标，菜单开着时 `recentQueries` 变了，选中的是新列表同一下标的那条 | 已修 | 菜单项改为携带查询本身。回归测试：`findQueryFieldMenuAdapterChoosesTheShownQuery`（修前红、修后绿） | 2026-12-23 |

## 2026-12-23 — `draft-editor-bottom-bar` 第 1 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| EB-R1-1 | `Documentations/Evolutions/draft-editor-bottom-bar.md` | 第 5 步标了完成，证据与实测结果却空着 | 已修 | 补上最终代码的验证结果 | 2026-12-23 |
| EB-R1-2 | 同上 | 第 3 步证据里失败测试的数目与说法对不上 | 已修 | 当时去掉的还有背景位置与指针，其中一个失败是测试辅助自己的错；改成 6 个并写全去掉了什么 | 2026-12-23 |
| EB-R1-3 | `Sources/IDEKit/BottomBar/EditorBottomBar.swift` | 栏的无障碍角色与名字没有测试 | 已修 | `accessibilityOfBar`；行为清单补上这一条 | 2026-12-23 |
| EB-R1-4 | `Documentations/Evolutions/draft-editor-bottom-bar.md` | 提案说一个条目同时在两条栏里会断言，回归契约说发布版不报错 | 已修 | 以实测为准，提案照改 | 2026-12-23 |
| EB-R1-5 | `README.md`、`Package.swift` | `AppleInternal` trait 的说明漏了底栏背景 | 已修 | 补上 | 2026-12-23 |
| EB-R1-6 | `EditorBottomBar.swift`、`Guides/EditorBottomBar.md` | 「前侧不隐藏」只对固定宽度的条目成立 | 已修 | 注释与指南第 5 节写明贴合内容、占满宽度的条目不分前后侧都会让位 | 2026-12-23 |
| EB-R1-7 | `Sources/IDEKit/BottomBar/EditorBottomBarContainerView.swift` | 容器自己有底部安全区时，栏被盖住，内容却让出两份高度 | 已修 | 栏的底边改钉在安全区上；`safeAreaOfContainer` | 2026-12-23 |
| EB-R1-8 | `Examples/IDEKitExample/IDEKitExample/Demos/EditorBottomBarDemoViewController.swift` | 连同行尾换行选中一整行，显示「2 lines」 | 已修 | 不数末尾的空行；Xcode 对同一选区显示什么没有查，注释不再说「与 Xcode 相同」 | 2026-12-23 |

## 2026-12-23 — `draft-editor-bottom-bar` 第 2 轮独立审查

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| EB-R2-1 | `Sources/IDEKit/BottomBar/EditorStatusTextItem.swift` | 文字带换行符时条目长到几行高，被栏裁掉 | 已修 | 实测 `usesSingleLineMode` 不管换行，改为换成空格（`String.onOneLine`）；`textWithLineBreaks`。同类的画廊标题栏一并修，`lineBreaks`；工具栏标题与弹出列表记进提案后续项 | 2026-12-23 |
| EB-R2-2 | `Sources/IDEKit/BottomBar/EditorBottomBarContainerView.swift` | 容器比栏还矮时，栏从上边伸出去 | 已修 | 容器设 `clipsToBounds`；`containerLowerThanBar` | 2026-12-23 |
| EB-R2-3 | `Sources/IDEKit/BottomBar/EditorStatusTextItem.swift` | `isHidden` 读到的含「文字为空」，写入的只是宿主那一份，取反会丢掉用户的选择 | **不修** | 控制条靠读它决定要不要排这个条目，读值必须含「文字为空」；注释与指南写明用户的选择要记在宿主自己那里 | 2026-12-23 |
| EB-R2-4 | `Sources/IDEKit/BottomBar/EditorBottomBar.swift` | 条目在两份内容的同一侧之间分两步挪动，中间会被列两次 | **不修** | 第二步之后结果正确，发布版不报错；指南写明先去掉再加入 | 2026-12-23 |
| EB-R2-5 | 同上 | 「`areaContent` 不能当 `editorContent`」没有测试 | 已修 | `areaContentAsEditorContent`（退出测试），去掉检查后变红 | 2026-12-23 |
| EB-R2-6 | `Documentations/Evolutions/draft-editor-bottom-bar.md` | 改动地图漏列两个文件 | 已修 | 补齐 | 2026-12-23 |

## 2026-12-23 — `draft-editor-bottom-bar` 第 3 轮（终轮）独立审查

> 注：本轮为最后一轮，以下修复带回归测试并在双构型下全量通过，但没有再审过。

| 编号 | 位置 | 发现摘要 | 裁决 | 理由 / 修复与回归测试 | 日期 |
|------|------|----------|------|------------------------|------|
| EB-R3-1 | `Sources/IDEKit/BottomBar/EditorStatusTextItem.swift` | 只含换行符的文字显示为空，条目却不隐藏 | 已修 | 改按标签实际显示的文字判断；`textWithLineBreaks` | 2026-12-23 |
| EB-R3-2 | `Documentations/Evolutions/draft-editor-bottom-bar.md` | 第 2、3 步的证据早于审查后补的测试 | 已修 | 注明以「实测结果」为准 | 2026-12-23 |

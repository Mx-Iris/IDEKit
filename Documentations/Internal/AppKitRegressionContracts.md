# AppKit 与 macOS 15–27 回归契约说明

本文档记录 `IDEKit` 中承载的所有关键 AppKit / `AppKitPlus` 系统行为红线。修改下列任意类型前须先核对对应契约与回归测试，避免无意破坏边界行为。

## 1. `TitleToolbarItem` 布局优先级与 `compressedMinSize`

- `NSToolbarItem._itemViewMinSize:maxSize:stretchesContent:` 在内部布局引擎里以优先级 **200** 分别拉向 0 宽和 10,000 宽求解最小/最大宽度：
  - `labelCompressionResistance = 199`（`< 200`）：允许最小宽度求解压扁标题与副标题，防止长标题把后续项挤入溢出菜单。
  - `textStackHuggingPriority = 198`（`< 199`）：防止垂直 `NSStackView` 用默认 250 把较宽标签拉窄到较窄标签的宽度。
  - `containerFillPriority = 150`（`< 200`）：让容器撑满 `itemView` 直至 `maximumWidthConstraint`（250），同时避免 `itemView` 产生有限最大宽度推偏居中项。
  - `wholeTextPriority = 300`（`200 < 300 < 997`）：开启 `prefersWholeText` 时先挤走可溢出项，又低于 `NSToolbar` 布局锁定约束（997），使 `compressedMinSize` 生效。
- `minimumWidthConstraint.constant` **严禁为 0**（否则 NSToolbar 报 `"ambiguous height or width"` 并退回 0 宽 frame）。
- `@objc compressedMinSize` 必须包含 `NSToolbarItemViewer` 两侧各 4 pt 内边距（`+ 8 pt`）且 `height = 0`。
- 悬停展示活动副标题时，最大宽度按 20 pt 向上取整且在同一 `reportIdentifier` 内单调不减，防止每秒跳动的文本晃动鼠标下的容器边缘。

## 2. `TitleActivityIndicatorView` 混合层级与进度计数契约

- 视图根 layer 与 `ringContainerLayer` 必须保持 `allowsGroupOpacity = false`：非 key 窗口半透明时需逐层淡化，避免轨道与空 group backdrop 混合变黑。
- `trackLayer` 必须直接挂在 `view.layer` 下，禁止移入 `ringContainerLayer`。
- 开启 `AppleInternal` 时使用 `NSAppearance.box.vibrancyCompositingFilter`（`"plusL"` / `"plusD"`）；关闭时置 `nil`。
- 计数徽标遵循 Xcode 27 `IDEActivityWindowTitleView`（`countBadge`）行为：仅在 `activityCount >= 2` 且进度为确定值 `< 1` 时显示，不确定进度与完成态均隐藏。
- 不确定旋转计时链使用 `rotationGeneration` 代际校验，回退旋转重置使用独立 `rollbackGeneration`（不与 `playRetraction` / `playCompletion` 的 `sequenceGeneration` 混用），保证无动画切入/切出、0.25 s 往返与起止回退均不会冻结、倍速叠加或锁死 `isRollingBack`。

## 3. `ToolbarActivityView` 低版本背景与选择器防抖

- `< macOS 26` 的 `legacyBackgroundButton` 水平 hugging 必须保持 `1`（`< 200`），否则会把胶囊锁死在 160 pt 最小宽度。
- 同一个 `reportIdentifier` 期间，`clampedLeadingPickerWidth` 只收窄不回弹，直到活动切换、胶囊改宽或选择器标题变化。
- Glass 模式下计算选择器可用宽度 `room` 时须同时扣除 `textInset` 与 `leadingPickerLeadingInset`；系统增强对比度变化回调须直接标脏子视图 `indicatorView.progressRing.needsDisplay = true`。

## 4. `EditorSplitView` macOS 27 分割线残影与安全区裁剪

- `drawDivider(in:)` 裁剪掉 `safeAreaInsets.top`，防止分割线贯穿透明工具栏口袋；`layout()` 监听 `safeAreaInsets.top` 变化并重绘。
- `didAddSubview` 与 `willRemoveSubview` 必须调用 `needsDisplay = true`：macOS 27.2 上带约束代理的 `NSSplitView` 移除窗格时不会自动重绘自身 divider layer。

## 5. `NavigatorTabViewController` 与 `IDENavigationController`

- `tabView` 必须在存储属性初始化期配置 `.noTabsNoBorder` / `.none` / `.none`，因为 `setTabItems` 常在 `viewDidLoad` 之前调用。
- `preferredFirstResponder` 若拿到 `acceptsFirstResponder == false` 的视图必须返回 `nil`，防止焦点停在容器上导致右键菜单失效与 macOS 27 表格灰选。
- `underSegmentedControl` 模式通过 `FloatingBarSafeAreaLayout` 监听悬浮栏 frame 同帧同步 `additionalSafeAreaInsets.top`。
- `IDENavigationController.viewDidLoad` 必须显式设置 `navigationBar.isHidden = true`（仅设 `isNavigationBarHidden = true` 在 macOS 14+ 仍会在视图边界外绘制返回按钮栏）。
- `AreaSegmentedControl` 在 `.selectOne` 重复点击已选中分段后须复原 `sender.state = .on`，在 `.momentary` 点击后复原 `sender.state = .off`，避免 `NSButtonCell.setNextState` 翻转视觉态。

## 6. 脱 Rx 适配器关键防护

- **`EditorTabBarAdapter`**：`didClose` 置 `isHandlingClose = true` 屏蔽同一 runloop turn 内 `NSTabBar` 自动触发的 `didSelect`（防关闭非焦点窗格标签抢焦点）；下个 runloop turn 复位并在快照仍包含该标签时恢复原快照。
- **`EditorJumpBarAdapter` / `FindModePathControlAdapter`**：`didSelect` 先复原 `pathControl.selectedItem` 再上报回调；读取修饰键用 `NSApp?.currentEvent?.modifierFlags ?? []` 防无 `NSApp` 的测试进程崩溃。
- **`NavigatorTextFilter` / `NavigationPopoverAdapter`**：一律用显式 `String.CompareOptions` 匹配，严禁调用 `localizedStandardContains`（土耳其语 `tr_TR` 下 `uiview` 无法匹配 `UIView`）。
- **`NavigationPopoverAdapter`**：记录 `lastCloseEventTimestamp`，拦截点击选择器关闭弹出层瞬间被同一事件再次打开；推入空 `sections` 子菜单时 `activeGroups(for:)` 返回空数组，绝不回退根级分组。
- **`NavigatorTextFilterFieldAdapter`**：分离 `lastStoreState` 与 `lastFieldEncodedState`，保证共享同一最近过滤分组的多个适配器在收到 `NSMenu.didSendActionNotification` 时仅由实际变化的字段写回 store，避免兄弟适配器用旧状态覆写 Clear Recents。
- **`NavigatorTextFilterFieldAdapter` 不得实现 `controlTextDidChange(_:)` 去读 `encodedState`**：`NSFilterTokenField` 在键入停顿 0.2 秒后才上报文字；编辑中读它的整个值（`encodedState`、`objectValue`）会立刻触发 `filterTokenFieldDidChangeFilter(_:)`，变成每个字符过滤一次。
- **`CommonLoadingView`**：初始 `isHidden = true` 防吞点击；`updateLayer()` 仅在目标值变化时写 `backgroundEffectView.isHidden` 与 `progressIndicator.appearance` 防 display pass 死循环。
- **`NSView+Skeleton` 与 `SkeletonPlaceholderView`**：`NSView+Skeleton` 仅在无已保存状态时快照 `NSTextView` 的编辑/选择/文字色，且将遮罩圆角钳位在 `min(barRect.width / 2, barRect.height / 2)` 并守卫 `lineHeight > 0`；`SkeletonPlaceholderView` 用显式行高 `max(iconLength ?? 0, barsHeight)` 与垂直居中的 `barsContainerView` 避免高图标配矮条纹的 Auto Layout 冲突。

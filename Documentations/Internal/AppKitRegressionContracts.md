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

## 7. 浮层窗口（`NavigationOverlay/`）

下面几条看着能简化，其实不能：

- **`NavigationOverlayWindow` 必须显式写 `ignoresMouseEvents = false`**，虽然它就是默认值：不写时系统按像素判断，点在透明处的事件会落到下面的窗口。
- **`NavigationOverlayHighlightView` 必须自己覆写 `mouseDown` / `mouseDragged` / `mouseUp` / `mouseCancelled`**，虽然只是转给窗口：触控屏上，系统只在覆写了这些方法的视图上把手指转成鼠标事件。
- **结束时先让父窗口成为 key，再移除子窗口**（`dismiss(returningKeyStatus:)`）：顺序反过来，AppKit 会自己另选一个窗口当 key。浮层已经不是 key 时不还，免得从用户刚切去的窗口抢回来。
- **`keyDown(with:)` 不调 `super`**：否则每个用不上的键都会响一声。`performKeyEquivalent(with:)` 对所有按键返回 `true`，主菜单的快捷键才不会越过浮层触发。
- **浮层里还没有新按下过键时，重复事件（`isARepeat`）一律不理**（`hasSeenKeyPress`）：它们来自唤出浮层、还没松开的那次按键，例如按住 ⌘J 不放，J 又恰好是「向下」。不要改成只挡带 ⌘ 的重复：⌘ 可能比字母先松开。
- **对比描边画成垫在后面、大 1 pt 的同形状图层**，不给插入条和圆点加 `borderWidth`：直接描边会有线横穿圆点与插入条相接处。
- **父窗口被 `orderOut` 靠观察 `isVisible`（KVO）得知**，它没有自己的通知；子窗口会跟着消失，漏掉它，调用方就永远等不到结果。不要换成 `didChangeOcclusionStateNotification`：窗口原本就被完全遮住时遮挡状态没有变化，通知不来（macOS 27.2 实测）。
- **`selectTarget(in:)` 先查窗口在不在屏幕上**：窗口已经关闭或最小化时，浮层不会出现，也不会再有任何通知来结束它。测试窗口从不上屏，用 `NavigationOverlayRequirements.needsWindowOnScreen` 关掉这项检查。
- **整组的边选中后，标识要换成一个还在的分栏**（`selectEditorPaneTarget`）：它原本用组内最后一个分栏命名，那个分栏中途关掉后，`EditorArea.open(_:at:)` 就不认识这个目标了。「还在」按可见区域非空判断，与会话一致：宿主也可能用隐藏视图来关分栏。
- **所有结束路径都走 `NavigationOverlaySession.finish(with:)`，只有第一次有效**：continuation 恢复两次会崩溃，一次都不恢复则调用方永远挂起。
- **`hasOverlayBeenKey` 不能去掉**：App 在后台时浮层拿不到 key，激活时父窗口会先成为 key。没有这个标志，这一下会被当成「用户切走了」而取消。
- **区域每次重算，不缓存**：分栏视图离开窗口、被隐藏或重新布局，唯一的信号是父窗口的 `didUpdateNotification`。
- **列插入位置时必须设 `targetIdentifierForMove`**（`selectEditorPaneTarget` 已设）：几何规则下，相邻分栏的命中区比当前分栏自己的边近，方向键会越过每一个插入位置。只列分栏时不设，用几何最近，与 Xcode 的 ⌘J 一致。
- **会话只会拒绝去处已空的移动，不会继续往前找**，所以 `selectEditorPaneTarget` 的规则自己沿同一方向跳过已关掉的分栏；去掉这段，中途关掉的分栏会挡住它后面的所有目标。
- **测试不得投递鼠标键盘事件或调 `performClick`**：macOS 27.2 上 `swift test` 进程处理窗口事件后会被系统以退出码 0 结束，后面的测试悄悄不跑。把构造的事件直接交给浮层窗口的方法，并检查输出以 `Test run with … tests` 汇总行结尾。

回归测试：`Tests/IDEKitTests/NavigationOverlayTests.swift`。

## 8. 画廊布局（`Gallery/`）

下面几条看着能简化，其实不能。括号里是守着它的测试，都在 `Tests/IDEKitTests/` 的 `ExhibitGalleryTests.swift` 与 `ExhibitGalleryInteractionTests.swift`。

**滚动与布局**

- **不要恢复响应式滚动**（`ExhibitGalleryDocumentView.isCompatibleWithResponsiveScrolling` 保持 `false`）：响应式滚动由另一个线程先移动内容，主线程之后才布局，浮动标题会比卡片晚一帧以上；布局途中修正滚动位置也只有在主线程滚动时才安全。（`scrollingOnMainThread`）
- **一次布局要排到没有新高度为止，上限 20 趟**（`maximumPassCount`）：文本拿到宽度才知道高度，比估计矮的卡片又会让出位置给更多卡片。只排一两趟，首屏要好几帧才填满，用户看到卡片跳位。上限用来收住许多卡片轮流变化的情况。（`fillingTheViewportAtOnce`、`widthDependentHeight`）
- **循环保护必须跨越连续几次布局**（`heightsTaken` 只在外部变化时清空，`isContinuingLayout` 标出接续的布局）：只在单次布局里去重，来回报两个高度的内容会让布局一轮接一轮，停不下来。每轮最多接受 8 个高度，挡的是每次都多要一点的内容。（`alternatingHeight`、`growingHeight`、`endlessHeightsFromVisibleRect`）
- **布局途中要再排一次，得等下一轮 run loop**（`setNeedsPageLayout()`）：视图在自己的 `layout()` 里设 `needsLayout = true` 会被 AppKit 忽略，看上去设了，其实不会再排。（`alternatingHeight`、`changingExhibitsFromVisibleRect`）
- **不能只靠 `preferredContentSizeDidChange(for:)` 收高度**：它晚一轮 run loop 才来，还会替子控制器的子控制器再来一次。布局期间直接读 `preferredContentSize`；等通知来了再收，就会被当成外部变化，循环保护随之失效。（`widthDependentHeight`、`heightFromVisibleRect`）
- **刚滚进来的卡片不当锚点**（`anchorIndex(in:)`）：它的高度还是估计的，拿它当锚点，它一变高，用户已经在看的内容就会被推走。改用之前已在屏上的第一张。（`scrollingUpIntoUnknownHeights`）
- **滚动目标在一次布局结束时才定案**（`ScrollTarget.outcome`、`scrollTargetDidReachLayout()`）：每一趟都从布局开始时的位置重新算。第一趟里内容的高度还是估计的，那时就定下「要不要居中、要不要动画」，等真实高度到位就错了。（`centeredIfNeededInContentOfUnknownHeight`、`animatedScrollIntoContentOfUnknownHeight`）
- **End 键设滚动目标，不直接滚到底**：末尾的卡片上屏之后才报出真实高度，直接滚会停在离页尾还差一截的地方。（`scrollingToEndOfUnknownHeights`）
- **宿主的代码跑过之后，要按标识重新取一次 `Exhibit`**（`makeCard(for:)`、`addContent(to:)`、`updateCard(_:)`、`showFloatingHeader()`）：建控件、建内容、输入框失去焦点时，宿主都可能重设 `exhibits`。沿用事先取出的值，会把新标题写回旧的，或留下一张已经移除的卡片。（`removalWhileMakingHeaderControls`、`changedValuesWhileMakingCards`、`changedValuesWhileMakingFloatingHeader`、`changedValuesWhileCollapsing`）
- **布局途中要留意内容自己滚动了页面**（`layoutPage()` 里对 `viewportTop` 的比较）：文本视图会滚到选区，而布局途中的滚动通知是被忽略的。不比较这一下，新露出的位置就没有卡片，或者下一趟又滚回原处。有滚动目标时以目标为准。（`contentThatScrollsWhileLaidOut`）
- **卡片没动时不要设滚动位置**（`scrollPosition(from:in:)` 返回 `nil`）：否则用户把页面拉过头时，回弹会被打断、直接跳回。这一条没有测试，要用触控板试。

**卡片**

- **`ExhibitCardView` 自己不设圆角**，圆角只在 `platterView` 与 `contentContainerView` 上：macOS 27.2 上设 `cornerRadius` 会同时打开 `clipsToBounds`，画在卡片外 2 pt 的选中环会被切掉。（`selectionRing`）

**点击、键盘与焦点**

- **`mouseDown(with:)` 收到事件不代表没有别的视图处理过它**：macOS 27 上系统控件改用手势识别器跟踪鼠标，同时把事件继续往上传。所以 `pageWasClicked(with:)` 必须按位置排除折叠按钮、控件和内容，否则点一下按钮还会顺带选中卡片。（`clicksOnControls`、`clicksInsideCard`）
- **选中用 `mouseDown(with:)`，不换成手势识别器**：识别器要到松手才认定点击；浮动标题不是文档视图的子视图，挂在文档视图上的识别器也看不到它。触控由 AppKit 把轻点转成鼠标事件，前提是命中的视图或它的上级视图覆写了 `mouseDown(with:)`，所以 `FloatingExhibitHeaderView` 里那个只调 `super` 的覆写不能删。触控这一半没有测试，要用触控屏试。
- **标题栏隐藏、内容拆掉之前先调 `takeFocus(from:)`**：AppKit 在有焦点的视图被隐藏或移除后把焦点留给窗口，画廊的方向键随即失灵。（`focusInHeaderThatStartsToFloat`、`focusInFloatingHeader`、`focusInRemovedContent`）
- **窗口暂时持有焦点时不当作「离开了内容」**（`focusDidChange()` 里对 `focusedView` 的检查）：离开输入框的途中，焦点会先落到窗口上一瞬间。不挡住它，在同一段内容里换个输入框就会丢掉多选。（`focusInContent`）
- **没用上的按键要交给 `super.keyDown(with:)`，`doCommand(by:)` 与 `insertText(_:)` 不调 `super`**：后两个的默认实现找不到接手的人就直接响提示音，上级视图没有机会处理。反过来，方向键没有引起变化也算处理过，否则在页面尽头按 ↓ 会响。（`otherKeys`）
- **页面命令先看焦点是不是在页面自己身上**（`keyDown(with:)`、`doCommand(by:)`、`selectAll(_:)` 与菜单校验四处都要）：内容没处理的按键、命令和菜单动作都会沿响应链传到文档视图，少拦一处，在内容里按 Return 就会打开卡片。（`keysInContent`、`commandsFromContent`）
- **`takeFocus(from:)` 被拒绝时用 `endEditing(for: nil)` 强制结束**：输入框的值不合法时会拒绝交出焦点，而它所在的标题栏照样要隐藏。（`focusInTextFieldThatRefuses`）
- **`verticalPageScroll` 要加上标题栏的高度**：AppKit 翻一页的距离是可见高度减去它，默认只留 10 pt；浮动标题盖住 36 pt，不加就每翻一页漏读一两行。（`pageOverlap`）
- **Page Up 与 Page Down 要自己转给滚动视图**：这两个键送来的是 `scrollPageUp(_:)` 与 `scrollPageDown(_:)`，`NSScrollView` 只认 `pageUp(_:)` 与 `pageDown(_:)`。（`scrollingKeys`）

## 9. 编辑器底栏（`BottomBar/`）

下面几条看着能简化，其实不能。括号里是守着它的测试，都在 `Tests/IDEKitTests/EditorBottomBarTests.swift`。

- **一份内容只能在一条栏里，先离开再进入**（`EditorBottomBar.editorContent` 的 `didSet`）：先让原来那条栏的 `editorContent` 变成 `nil`，再登记到这条。次序反过来，同一个 `NSControlBarItem` 会有一刻同时在两条栏上，`NSControlBar` 的说明把这列为使用错误。发布版对此不报错，所以测试只守着「离开原来那条栏」，守不住次序。（`contentInAnotherBar`）
- **每次都把两端的完整数组重设一遍**（`updateItemGroups()`）：宿主分两步把条目从一端挪到另一端时，中间会有一刻两端都列着它，`NSControlBar` 只留在后设的那端。只设有变化的一端，它从那端去掉之后就两端都没有了。（`moveToTheOtherEnd`）
- **文字条目用固定宽度，不用「贴合内容」**（`EditorStatusTextItem`）：贴合内容的条目放不下时先变窄，`Line: 12345` 会被切成 `Line: 12`，读起来是另一个数。（`textInNarrowBar`）
- **宿主设的 `isHidden` 要单独记着**：只按「文字是否为空」设，用户关掉的行列号会在光标下一次移动时回来。（`textHiddenByHost`）
- **栏高设在 `contentSafeAreaView` 上，不设在宿主的 `contentView` 上**：后者会盖掉宿主自己设的 `additionalSafeAreaInsets`。（`safeAreaOfHost`）
- **`captureView` 必须在内容后面、与栏同一位置**（`EditorBottomBarContainerView`）：边缘效果那层近乎不透明的底色是从它截的。不放进视图层级，或放到内容前面，栏的背景就没有底色。（`backgroundOfBar`）
- **背景按 `captureView` 有没有来选，不按系统版本**：系统里没有 `NSScrollPocket` 时，`ScrollPocketView` 是一个空视图，栏会变成透明的。（`backgroundOfBar`）
- **容器要裁掉自己以外的部分**（`clipsToBounds`）：栏只钉左右和底边，编辑区被拖得比栏还矮时，它会从上边伸出去，盖住上面的邻居。（`containerLowerThanBar`）
- **栏上要有自己的指针**（`NSCursorInteraction`）：文本视图的跟踪区域不知道自己被盖住了，不设的话指针在栏上可能仍是文本光标。测试只查它在不在，效果要用鼠标试。（`pointerOverBar`）

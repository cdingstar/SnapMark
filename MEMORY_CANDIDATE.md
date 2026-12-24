# SnapMark 项目记忆候选

## 2026-09-02 用户操作日志

- 用户明确要求 SnapMark 记录应用内用户操作：每次正常启动创建独立日志，单文件达到约 8–10 MB 时滚动新文件。
- 已实现每启动独立 JSON Lines 会话日志，目录为 `~/Library/Logs/SnapMark/`，固定采用 `8 MiB` 分段上限；状态栏菜单提供“打开日志文件夹”。
- 隐私边界：记录功能动作、状态和成功/失败/取消结果，不记录 OCR/文字正文、剪贴板内容、截图像素、完整文件路径或原始键盘输入。
- 新增 `SMK-P0-LOG-001` 及 `--user-action-log-smoke-test`，验证日志 JSON、会话与分段一致性、生命周期和滚动；同时修复 OCR smoke 未传临时保存路径导致 Downloads 泄漏纯蓝测试图的问题。
- 发布版本 `1.132.0902`：`swift build`、日志专用 smoke、`71/71` 开发回归、Release 构建签名和 `73/73` 安装包回归通过；已安装并重启 `/Applications/SnapMark.app`，实际启动日志创建成功。

## 2026-09-02 Downloads 测试图片污染诊断

- 2026-08-27 至 2026-08-28 生成的 24 个 `5328 bytes`、`256×168`、纯蓝色 `SnapMark-*.png` 文件 SHA-256 完全一致，属于自动化测试产物，不是人工截图。
- 根因：`EditorActionsSmokeTestRunner.testOCRResultLifecycle` 每次创建两个未传入 `originalSaveURL` 的 `EditorWindowController`；控制器初始化会调用 `AutoSaveStore.newCaptureURL()` 并立即保存原图，而默认保存目录是 Downloads，因此每次 `SMK-P0-ACTION-001` runtime smoke 会泄漏两张测试图。
- 后续修复方向：OCR 生命周期 smoke 中为两个控制器显式传入测试临时目录下的 `originalSaveURL`，并增加运行后 Downloads 无新增文件的回归约束；历史同哈希文件可在用户确认后清理。

- 日期：2026-07-21
- 项目路径：`/Users/cding/iCloud云盘（归档）/Documents/Cding的文档/SnapMark`
- 更新来源：`/Users/cding/iCloud云盘（归档）/Documents/Cding的文档/snapsmark-dxw0721`
- 当前状态：已同步源目录中的代码、测试、构建脚本、Website 与配套资源；本地发布构建版本为 `1.75.0721`。
- Git 提交：`48430f5`（新增屏幕录制、长页面截图、录制覆盖层、Esc 停止录制等功能）。
- 构建命令：`./Scripts/build_app.sh --no-launch`
- 安装命令：`./Scripts/install_app.sh --skip-build`
- 验证结果：49 项功能测试全部通过；安装位置为 `/Applications/SnapMark.app`；App 已成功启动。
- 构建环境注意事项：`iconutil` 在受限沙箱内可能把有效 iconset 报为 `Invalid Iconset`，需要在允许访问 macOS 系统图标服务的环境中执行发布构建。
- 签名说明：本地开发签名可通过 `codesign --verify --deep --strict`；未做 Developer ID 公证，因此不属于可直接对外分发的 Gatekeeper 认可产物。

## 2026-07-22 二次合并

- 更新来源：`/Users/cding/iCloud云盘（归档）/Documents/Cding的文档/snapsmark成品722`
- 新增能力：截图历史、延时截图、OCR、编辑器补充工具、全屏/音频录制支持，以及滚动截图与音频录制 smoke 测试入口。
- 构建版本：`1.85.0722`
- 验证结果：56 项功能测试全部通过；产物为 `dist/SnapMark.app`。
- 安全决策：本次仅为编译验证，使用 ad-hoc 签名，未创建自签名证书、未修改钥匙串信任，也未安装到 `/Applications`。

## 2026-07-22 本地发布

- 发布版本：`1.86.0722`
- 安装位置：`/Applications/SnapMark.app`
- 验证结果：56 项功能测试通过；App 签名结构有效；安装后进程成功启动。
- 签名方式：ad-hoc，本次未创建证书或修改钥匙串信任。

## 2026-07-22 固定签名重新发布

- 发布版本：`1.87.0722`
- Bundle ID：`dev.snapmark.recorder`
- 签名：`Apple Development: cdingstar@gmail.com (56CN6FY9NG)`
- Team ID：`6G7JPJ6AC3`
- 验证结果：56 项功能测试通过；签名满足 Designated Requirement；已安装到 `/Applications/SnapMark.app` 并成功启动。
- 后续构建约定：继续显式复用同一 Apple Development 身份与 Bundle ID，以便 macOS 屏幕录制权限稳定继承。

## 2026-07-22 截图权限启动修复

- 根因：正常截图入口仅执行 `CGPreflightScreenCaptureAccess()`，失败后没有调用系统原生 `CGRequestScreenCaptureAccess()`，导致签名切换后一直显示自定义权限提示。
- 修复：`ensureScreenAccess()` 在预检查失败时主动调用原生授权请求；新增 `SMK-P0-SHOT-015` 回归测试。
- 发布版本：`1.88.0722`，使用固定 Apple Development 签名，57 项功能测试通过。
- 真实验证：滚动截图 smoke 测试成功，生成 `/Users/cding/Downloads/SnapMark-20260722-153624.png`（824×1265）；后台 App 已重新启动。

### 权限归因复核

- 直接从终端启动 smoke 测试会继承终端/Codex 的权限，不能证明 Finder/LaunchServices 启动的 App 已获授权。
- 2026-07-22 通过 LaunchServices 启动同一 smoke 测试，复现 `screen-access-missing`，确认 TCC 中仍绑定旧代码身份。
- 已执行 `tccutil reset ScreenCapture dev.snapmark.recorder`，重新注册并启动固定签名 App；需用户在 macOS 原生弹窗中完成一次“允许”确认。

## 2026-07-23 快捷键与悬浮按钮

- 快捷键启动冲突统一进入自动回退链：`Command+Control+A/S/D/F/G/H/J/K/Q`，选择首个可注册组合，持久化并向用户明确显示新快捷键。
- 顶部半透明 SnapMark 按钮支持从状态栏菜单隐藏/显示，并在设置中提供持久化复选框。
- 发布版本：`1.89.0723`，固定 Apple Development 签名，57 项功能测试通过。
- 界面验证：菜单隐藏操作成功写入 `topControl.visible=0`；验证后已恢复为 `1` 并重启 App。当前快捷键仍为 A，说明本机启动时未检测到 A 冲突。

## 2026-07-23 截图/录屏结束资源清理

- 用户截图中 SnapMark 图标旁带指针的胶囊是 macOS 26 生成的屏幕访问隐私活动提示，并非 SnapMark 的第二个悬浮窗口；应用不能隐藏系统隐私提示。
- 顶部半透明 SnapMark 按钮默认改为隐藏，当前偏好为 `topControl.visible=0`，仍可从状态栏菜单或设置中重新显示。
- 截图成功打开编辑器后立即执行统一 idle 清理，释放选区窗口、放大镜截图、倒计时窗口、录制覆盖层、临时弹窗和停止录制快捷键；编辑器关闭时继续释放原图、标注、拖拽状态与 undo/redo 历史。
- 录屏会话停止或启动失败时显式移除 `SCStream` 的屏幕/系统音频输出，并释放麦克风会话，避免流输出与代理互相持有。
- 发布版本：`1.90.0723`；固定 Apple Development 签名（Team ID `6G7JPJ6AC3`），57 项功能测试通过，已安装到 `/Applications/SnapMark.app` 并运行。

## 2026-07-23 录屏异常路径完整收口

- 移除全屏、区域、窗口三种录屏启动后的“已开始录制”状态气泡，避免覆盖进录屏画面。
- `SCStream` 使用真实 delegate；系统异常中断时会自动移除屏幕/音频输出、停止麦克风、取消 writer、删除不完整 MP4、关闭覆盖层并注销 Esc 快捷键。
- 录屏初始化、流挂接、启动失败、无首帧、正常停止、重复/系统停止、writer 失败、App 退出等路径均有对应清理；停止完成前继续保留会话占用，防止新任务误入。
- App 在录屏期间退出时使用 `terminateLater` 等待 MP4 封装完成；历史窗口关闭会释放缩略图、回调和内容视图；状态提示延迟任务与长页面截图任务均支持取消。
- 发布版本：`1.91.0723`；57 项功能测试通过。真实 smoke 测试完成区域、窗口和全屏三种录制，三个 MP4 均成功停止并校验。
- 空闲进程 PID `91083` 的 `leaks` 扫描结果为 `0 leaks`，物理内存约 `14.9 MB`；固定 Apple Development 签名验证通过，App 已恢复正常后台运行。

## 2026-07-23 录屏窗口尺寸与黑边修复

- 根因一：独立窗口录制默认包含 macOS 窗口阴影，阴影集中在右侧和底部，看起来像编码画布超过选择窗口。
- 根因二：帧写入采用等比缩放并用黑底补齐，点/像素取整产生的细微比例差会形成黑边。
- 根因三：H.264 会把 `1470×865` 这类奇数尺寸静默缩成 `1470×864`；现改为编码画布向上补偶数、clean aperture 保持原选择尺寸，补出的像素继续填充画面而非黑色。
- 窗口录制现在以选择时的 `WindowTarget.appKitBounds` 为唯一显示尺寸，使用 `ignoreShadowsSingleWindow` 排除阴影、关闭纵横比留黑，并让帧精确填满编码画布。
- 真实验证：区域 `320×180 → 320×180`、窗口 `1470×865 → 1470×865`、全屏 `1470×956 → 1470×956`；ScreenCaptureKit 元数据同时确认窗口 `contentRect=1470×865`、buffer `2940×1730`、scaleFactor `2.0`。
- 发布版本：`1.94.0723`，57 项功能测试通过，固定 Apple Development 签名验证通过，已安装到 `/Applications/SnapMark.app` 并恢复后台运行。

## 2026-07-24 常驻内存诊断

- 对已安装并运行约 7 小时 53 分的 `1.94.0723` 实例实测：physical footprint `91.9 MB`，峰值 `284.2 MB`；活动监视器截图约 `105.2 MB`，两种口径与采样时点不同但量级一致。
- 对同一源码新启动的临时调试实例实测：physical footprint `15.1 MB`，峰值 `15.2 MB`。
- 长时间实例中最大的单项是 Core Animation 保留的一块 `2940×1912`、`43.0 MB` 的 `CA Whippet Drawable` IOSurface；堆扫描未发现仍存活的选区控制器、编辑器窗口或录屏会话，因此当前证据更符合系统图形栈高水位缓存，而非业务对象强引用泄漏。
- 长时间实例的 malloc 实际分配约 `12.4 MB`，但 dirty+swap/碎片约 `30.7 MB`；系统分配器不会保证任务结束后 RSS 回到刚启动值。
- `leaks` 报告为 8 处、合计 `544 bytes`，与约 `92–105 MB` 的常驻量无数量级关联。
- 代码审查确认：选区结束会释放屏幕快照和窗口内容；编辑器关闭会清空原图、标注、拖拽状态及 undo/redo；录屏停止会移除 ScreenCaptureKit 输出并置空麦克风会话。
- 后续若做内存优化，优先验证全屏透明选区窗口的色彩空间/像素格式及关闭后的 CA drawable 回收；其次为滚动截图的 18 帧全量缓存、编辑器 512 层撤销历史和 image patch 持有。应以连续多轮操作后的平台值是否持续单调增长作为泄漏判据，而不是要求每轮都精确回到启动值。
- macOS“打开的文件”列表中绝大多数是 AppKit、CoreUI、字体、输入法和 dyld 的系统只读资源；SnapMark 专属 Metal 磁盘缓存合计约 `405 KB`，不能解释 `43 MB` IOSurface 或 `92–105 MB` 常驻内存。该列表可证明应用启用了 AppKit/QuartzCore/Metal 图形路径，但不能用于判断对象泄漏或按文件大小推算私有内存。

## 2026-07-24 长页面截图诊断

- 当前内置 scrolling smoke 只覆盖 SnapMark 自身前台窗口中的连续 `NSScrollView`；实测通过并生成 `824×1265` 图片，但不能证明浏览器、Preview/PDF、Word 或分页模式可用。
- 选区控制器会先激活 SnapMark，滚动服务随后才读取 `NSWorkspace.shared.frontmostApplication`，因此浏览器/PDF/Word 类型识别在真实选区流程中会退化为 `generic`。
- 当前滚动实现只投递一次数百像素的 Quartz 滚轮事件。Apple 文档说明滚轮值通常是约 `-10...10` 的小整数，大值由目标应用解释，可能产生不可预期结果；这是网页偶发、PDF/Word 不响应的重要风险。
- PDF/Word 的离散分页、单页显示和演示式翻页没有专门实现；现有代码只有连续滚轮事件，没有 Page Down、下一页动作或可访问性滚动条策略。
- 现有停止条件用整张 TIFF 完全相等判断“到底”，光标、滚动条、网页动画、粘性栏或插入光标变化都会导致失效；拼接也未设置匹配可信度阈值，可能接受错误重叠。
- 现有功能测试主要检查源码 token，smoke 只断言输出高度大于可视区域，没有验证行序、重复、缺失、错位，也未覆盖外部目标应用。

## 2026-07-24 浏览器窗口长截图优先修复

- 产品流程改为只允许点击浏览器窗口，不再让用户框选区域；候选窗口会预先过滤 Safari、Chrome、Edge、Firefox、Brave、Opera、Vivaldi、Arc，避免重叠的非浏览器窗口抢占命中。
- 选中后按目标 PID 恢复浏览器焦点，优先通过 `AXWebArea` 定位网页内容区，定位失败时按浏览器类型使用安全内边距回退。
- 滚动改为多次小步行滚动事件；连续两次画面基本未移动判定到底，最多 120 帧、输出最高 80,000 像素；拼接扩大重叠搜索范围并增加可信度阈值。
- 缺少事件投递权限时同时触发 macOS 原生辅助功能授权请求，并在错误提示中提供辅助功能系统设置入口。
- 内置真实滚动 smoke 已从文档顶部运行到末尾，生成 `/Users/cding/Downloads/SnapMark-20260724-121949.png`（824×4384），人工核对 16 个彩色段顺序连续。
- macOS 辅助功能中出现两个同名 SnapMark 条目时，已确认安装包与构建包的 Bundle ID、开发证书、Designated Requirement 和代码哈希一致；重置 `PostEvent`/`Accessibility` 后重新开启新生成条目，滚轮事件权限生效。
- Chrome 真实端到端验证完成：窗口模式正确识别 Chrome，页面从 `scrollY=0` 自动滚到 `5522.5/5523`，拼接后自动打开编辑器。
- Chrome 对单行 Quartz 滚轮事件的实测步幅约 40pt；浏览器滚动比例统一为 60%，保证相邻帧保留可靠重叠。低纹理/纯色页面的同分匹配优先选择接近期望重叠的位置，内容区底部内缩 12pt 避开窗口圆角接缝。
- 最终测试图 `/Users/cding/Downloads/.SnapMarkHistory/867C36E6-3D54-4BE9-BB15-663E180A572E.png` 为 `2048×9886`，人工核对 `SECTION 01` 到 `END 12` 顺序完整、无重复文字、无圆角黑边。
- 发布版本 `1.103.0724` 已完成 release 构建、固定 Apple Development 签名、57 项测试并安装到 `/Applications/SnapMark.app`；一次性诊断开关和临时帧已清理，悬浮按钮偏好恢复为隐藏。

## 2026-07-24 浏览器长截图鼠标停放策略

- 用户明确要求浏览器长截图开始时记录鼠标原位置，将鼠标移动到浏览器窗口之外的屏幕侧边；整个自动滚动和拼接期间锁定并隐藏鼠标，成功、失败或取消后都恢复原位置。不得依赖逐帧移动鼠标或反复等待链接悬停提示消失。
- `ScrollingCaptureService` 现在从与目标窗口相交的活动显示器中选择一个确实不在浏览器窗口矩形内的屏幕边缘点；使用 `CGWarpMouseCursorPosition` 移动、`CGAssociateMouseAndMouseCursorPosition` 锁定/解锁，并对活动显示器成对调用 `CGDisplayHideCursor` / `CGDisplayShowCursor`。
- 浏览器滚动不再把鼠标移回网页；Chrome 激活后通过系统 HID 投递 Down Arrow。真实新浪财经页面在鼠标停放于窗口外时已从页首滚到页尾，失败路径也执行了鼠标解锁与恢复。
- 超链接回归页继续让 12 个整段区域均为链接，用于捕捉 Chrome 左下角链接预览条混入长图的问题。
- 发布版本 `1.111.0724` 已完成 release 构建、固定 Apple Development 签名、57 项测试并安装到 `/Applications/SnapMark.app`；测试用本地服务器和 Chrome 测试标签已关闭，悬浮按钮偏好恢复为隐藏（`topControl.visible=0`）。
- 当前真实新浪财经页能够完成自动滚动，但因页面动态内容导致本轮拼接未打开编辑器；固定超链接页的最终拼接视觉验收仍需后续稳定复测，不能把“已滚到底”误记为“最终长图已通过”。

## 2026-07-27 编辑器选择、缩放与状态栏交互

- 手工具处于“选择”模式时，点击自由画笔路径需要按真实折线命中并激活该笔迹；选中笔迹支持移动和 Delete/Backspace 删除，不再只能选择规则形状或截图补丁。
- 编辑器 ZoomBar 改为紧凑的“百分比 + 下拉三角”按钮；点击后弹出垂直 slider，并在弹层显示当前比例与截图像素尺寸（例如 `100% (948 x 640)`），避免横向常驻 slider 挤压 toolbar。
- 点击 macOS 状态栏 SnapMark 图标时，如果存在截图编辑窗口且它不在最前端，优先恢复并激活该窗口；仅当截图窗口已经是当前前台 key window 时，再次点击才显示状态菜单。
- 验证结果：Swift debug 构建通过，55 项当前功能测试全部通过；本次未执行 release 发布或安装。

## 2026-07-27 窗口找回、分享与复制交互

- 独立 Blur 工具与马赛克隐私处理功能重复，已从标注枚举、toolbar、渲染器、本地化和测试中移除；隐私遮挡统一使用马赛克。
- [已替代 2026-07-27] SnapMark 普通启动曾固定使用 regular activation policy，`LSUIElement=false`，使截图编辑窗口能出现在 Command+Tab 应用切换列表中。
- 系统分享应直接传入渲染后的 `NSImage`，而不是临时文件 URL；这样系统可列出本机已安装并启用、且接受图片对象的 AirDrop、微信、豆包等分享扩展。
- 主菜单新增“编辑 → 复制（Command+C）”。普通状态复制整张渲染图；Hand 工具处于选择模式且当前选中区域贴片时，只复制该部分区域；完成后用短暂窗口提示明确复制范围。
- 验证结果：Swift debug 构建通过，55 项当前功能测试全部通过；本次未执行 release 发布或安装。

### 复制/粘贴自动化约定

- [已替代 2026-07-27] Command+C 是导出操作：普通状态复制整张渲染图，Hand 选择模式复制当前选区；Command+V 当时不负责把剪贴板图片重新导入或叠加到编辑画布。
- [已替代 2026-07-27] 初版 `--editor-copy-paste-smoke-test` 要求 Command+V 后画布完全不变。
- [已替代 2026-07-27] 自动化最初补充了包括“粘贴不变性”在内的 5 项回归测试；测试数从 55 项增加到 60 项。
- smoke 测试同时发现并修复 Retina 环境下 `lockFocus()` 可能导致 Hand 选区按 2× backing scale 输出的问题；裁剪现在使用明确像素尺寸的 `NSBitmapImageRep`。

### 2026-07-27 粘贴规则与统一动作提示

- 用户明确将 Command+V 调整为允许粘贴：若剪贴板图片与画布同尺寸，则为避免整图覆盖而跳过；若图片小于画布，则作为可撤销的图片贴片放到画布左上角并自动选中；大于画布或无图片时不粘贴并提示原因。
- “编辑”菜单同时提供 Command+C 和 Command+V；画布直接收到 Command+V 键盘事件时也走同一粘贴路径。
- 撤销、重做、取色、复制、粘贴、保存和打开分享等操作统一显示轻量提示，2.4 秒后自动消失；OCR 继续使用已有结果弹窗反馈。
- 更新后的 runtime smoke 验证：`120×80` 整图粘贴被跳过，`42×26` 小图粘贴到左上角 `(0,54)`；Swift 构建和 60 项功能测试全部通过。
- 发布版本 `1.112.0727` 已完成 release 构建、Apple Development 签名和 62 项功能测试，并自动安装、启动到 `/Applications/SnapMark.app`；安装包与 `dist` 可执行文件 SHA-256 一致。

### 2026-07-27 Dock 动态显示规则

- 用户明确要求 SnapMark 仅菜单栏空闲驻留、没有实际窗口时不显示 Dock 大图标；编辑器、设置、历史等实际窗口出现或最小化时才显示在 Dock/Command+Tab，最后一个实际窗口关闭后自动隐藏。
- `LSUIElement=false` 保留运行时切换能力；正常启动改为 `.accessory`，展示受管理窗口前动态切换 `.regular`，回到空闲状态时再切回 `.accessory`。
- 发布版本 `1.113.0727` 已完成 release 构建、Apple Development 签名和 62 项功能测试并安装到 `/Applications/SnapMark.app`；应用空闲运行时通过系统 Dock 可见项目列表确认不再出现 SnapMark 图标。

## 2026-07-29 快捷键截图保留展开菜单

- 用户要求在微信等前台应用已经展开菜单时，按区域截图快捷键 `Command+Control+A` 后，菜单仍需出现在可选画面和最终截图中。
- 区域截图采用触发瞬间冻结各显示器画面的策略：Carbon 热键在主线程同步进入截图准备，选区遮罩显示冻结画面，完成框选后直接按 Retina 像素比例从冻结快照裁剪，不再依赖菜单失焦后的实时屏幕。
- Swift debug 构建通过，包含新增菜单保留回归项在内的 61 项功能测试全部通过。
- [已替代 2026-07-29] 发布版本 `1.114.0729` 已完成 release 构建、Apple Development 签名和 63 项功能测试，并覆盖安装到 `/Applications/SnapMark.app`。
- 为消除“菜单先消失再由冻结图出现”的视觉闪动，选区窗口现在会先将冻结帧置顶、同步绘制并提交给 WindowServer，然后才激活 SnapMark 接管键盘与鼠标。
- 发布版本 `1.115.0729` 已完成 release 构建、Apple Development 签名和 63 项功能测试，并覆盖安装到 `/Applications/SnapMark.app`；已确认新进程从该路径自动重启，安装包与 release 可执行文件 SHA-256 一致。

## 2026-07-30 截图窗口 Command+W

- 截图编辑窗口支持标准 macOS `Command+W` 关闭当前 key window；主菜单新增本地化的“文件 → 关闭窗口”，通过 responder chain 调用 `NSWindow.performClose`。
- 关闭仍走编辑器原有 `windowWillClose` 生命周期，保留修改自动保存、资源释放及关闭最后一个实际窗口后恢复菜单栏常驻的行为。
- 发布版本 `1.116.0730` 已完成 release 构建、Apple Development 签名和 64 项功能测试，并覆盖安装到 `/Applications/SnapMark.app`；已确认新进程自动重启，安装包与 release 可执行文件 SHA-256 一致。

## 2026-08-01 编辑窗口标题恢复

- 用户明确要求截图编辑窗口顶部继续显示 `SnapMark` 标题；不得为了给 toolbar 腾空间而设置 `titleVisibility = .hidden`。
- 编辑窗口改为可见标题和 `.expanded` toolbar，让标题使用独立标题栏；在 `760px` 紧凑宽度下仍保留 Zoom、Tools、Color，右侧 Actions 继续进入系统 `>>` 溢出菜单。
- 自动化覆盖源码断言及真实编辑窗口运行时属性，确认标题为 `SnapMark`、可见且 toolbar 为 expanded；测试计划保留发布后人工目视确认。
- 发布版本 `1.124.0801` 已通过 Swift debug 构建、聚焦 editor-actions smoke、67 项全量回归和 69 项带 app bundle 回归，并覆盖安装到 `/Applications/SnapMark.app`；已确认新进程从安装路径自动重启，安装包与 release 可执行文件 SHA-256 一致。

## 2026-08-01 Pin 截图贴图

- 用户将 Pin 贴图定义为 SnapMark 相对 Snipaste 的核心竞品缺口：截图后应能把图片置顶浮动在屏幕上持续参考。
- 编辑器操作栏新增 Pin 按钮；点击后使用包含当前标注的最终渲染图创建独立 `NSPanel`，然后关闭编辑器并保留既有自动保存/资源释放链路。
- 贴图窗口使用 `.floating` level，切换 App 不隐藏，可跨 Space 和全屏窗口显示；支持拖动、等比缩放、多张并存、悬浮关闭按钮，以及右键复制/关闭。
- Pin 浮窗不计入 SnapMark 的 Dock 可见窗口；编辑器关闭后应继续保持菜单栏 accessory 常驻，不因贴图而常驻 Dock。
- 验证：Swift debug 构建通过；包含 `SMK-P0-PIN-001` 的 63 项功能回归测试全部通过。本次未执行 release 发布或安装。

## 2026-08-01 功能开发完成门禁

- 用户明确要求：SnapMark 每次功能开发完成后，必须自动化测试，并把该功能增加到 testcase。
- 项目级 `AGENTS.md` 已将完成标准固定为：新增/更新自动 testcase，在 `Tests/run_functional_tests.py` 注册，产品行为变更时同步 `Docs/TestPlan.MD`，开发中运行定向测试，完成后运行 `swift build` 和 `./Scripts/test.sh --skip-build`，并在交付时报告结果。
- 必要行为无法合理自动化时，至少提供最强可行的源码级或 smoke test，把剩余手工验证写入测试计划，并在交付中明确说明。
- 用户进一步确认：每次 release 编译与完整回归测试成功后，必须自动发布到 `/Applications/SnapMark.app`，停止旧进程并重启新 App，再验证运行进程来自安装路径。标准入口为不带 `--no-launch` 的 `./Scripts/build_app.sh`。
- 本次已按新规则完成首次发布：版本 `1.117.0801`，Apple Development 签名，65 项完整功能测试全部通过；已安装到 `/Applications/SnapMark.app`，运行进程路径确认为 `/Applications/SnapMark.app/Contents/MacOS/SnapMark`，安装包签名完整并满足 Designated Requirement。

## 2026-08-01 Pin 入口位置与提示

- 用户明确要求 Pin 使用独立 `pin.fill` icon，放在编辑器最右侧 Share 按钮的正左侧。
- Pin icon 的 mouseover 中文提示固定为“保持本窗口一直在桌面最前端”或语义完全等价的文案。
- 已发布版本 `1.118.0801`：定向 Pin testcase 、Debug 构建和 63 项开发回归通过；release 构建、Apple Development 签名和 65 项发布回归通过；已安装至 `/Applications/SnapMark.app` 并重启，运行路径与安装版本均已核对。

## 2026-08-01 编辑器 toolbar 自适应布局

- 用户明确要求：缩放、标注工具、颜色等非最后操作组必须全部靠左，并用适当的分隔条/空间分组；只有最后的操作组靠右。
- 屏幕空间允许时，编辑器默认使用 `1360px` 宽度完整显示全部 toolbar 操作；最小可缩到 `760px`。
- 宽度不足时，左侧缩放、标注工具和颜色组必须继续完整显示；最右操作组折叠到 macOS 原生 `>>` 溢出入口，下拉子菜单保留撤销、重做、OCR、取色、删除、复制、保存、拖拽复制、Pin 和共享全部操作。
- 已发布版本 `1.120.0801`：新增 `SMK-P0-EDITOR-007`，定向源码测试和实际 `1360px/760px` toolbar 运行时 smoke 通过；66 项开发回归和 68 项发布回归全部通过。已安装到 `/Applications/SnapMark.app` 并重启，运行路径、安装版本和代码签名均已验证。

## 2026-08-01 编辑器“操作”组溢出缺陷

- Git 历史确认编辑器右侧“操作”不是下拉菜单，而是一个自定义横向 toolbar item：2026-06-26 初版包含撤销、复制、保存、共享；2026-07-24 扩展为撤销、重做、OCR、取色、复制、保存、共享；当前工作区另有 Pin 入口。编辑器操作组历史上没有整图删除按钮。
- 当窗口可用宽度不足时，macOS 会把整个 `SnapMark.Actions` 自定义 item 放入 toolbar 溢出菜单；现有实现只设置了 `label = 操作`，没有提供 `menuFormRepresentation`，因此溢出菜单可能只显示“操作”标题，无法访问内部按钮。这是“代码仍有 share/copy，但界面看不到”的入口缺陷，不是功能实现被删除。
- 当前自动测试只做源码结构断言，未覆盖 AppKit 真实窄窗口/溢出菜单行为，因而无法拦截此回归。后续修复应至少覆盖操作组正常展开与溢出两种可达路径；Delete 需要先区分“删除选中标注”和“删除已自动保存的整张截图”语义。

### 2026-08-01 已修复：Delete 与完整历史操作矩阵

- 用户确认编辑器操作组需要恢复并持续支持全部历史动作：撤销、重做、OCR、取色、删除、复制、保存、拖拽复制、Pin、共享。
- Delete 的产品语义确定为：确认后把当前截图及其编辑自动保存文件移到废纸篓，同步删除该编辑器对应的历史缓存，然后关闭编辑器；不得在 `windowWillClose` 中重新自动保存已删除内容。选中标注的 Delete/Backspace 保持原语义。
- `SnapMark.Actions` 现在提供完整 `menuFormRepresentation`；工具条空间不足时，“操作”溢出子菜单仍包含全部 10 项动作。拖拽复制在子菜单中使用可拖动的自定义 `DragExportButton`，不会退化成普通复制。
- 新增 `SMK-P0-ACTION-001` 和 `SMK-P0-DELETE-001`；`--editor-actions-smoke-test` 实际验证 10 项动作、toolbar/overflow 可达性和删除文件生命周期。
- 发布版本 `1.119.0801` 已完成 debug/release 构建、Apple Development 签名、65 项源码/运行时完整回归及 67 项 app bundle 回归，安装到 `/Applications/SnapMark.app` 并重启；运行路径、安装包哈希、签名和安装版操作 smoke 均验证通过。

## 2026-08-01 编辑器 toolbar 外层背景移除

- 用户确认 toolbar 的布局占位视图不应绘制或显示；若不能避免影响视觉，则应直接移除。
- 原 `ToolbarGroupContainerView` 仅用于高度和左右间距，却在 Zoom、Tools、Color、Actions 的原生控件下方额外绘制圆角底色与描边，造成双层控件背景。
- 已删除该自绘容器类，改用普通透明 `NSView` 仅承载约束；保留原生按钮外观、工具组间距和竖向分隔线。
- `SMK-P0-EDITOR-005` 已更新为源码回归并记录发布后的人工视觉检查；发布版本 `1.121.0801` 完成 Debug/Release 构建和 68 项发布回归，安装到 `/Applications/SnapMark.app` 并重启。

## 2026-08-01 Pin 保持窗口 frame 与 Command+W

- 用户确认点击 Pin 时，贴图窗口必须完整继承编辑器点击前的屏幕位置和窗口大小，不得再根据鼠标位置重新计算 frame。
- Pin panel 必须可成为 key window，并支持标准 `Command+W` 关闭；由于 borderless panel 的系统默认 `performClose` 不会可靠关闭，`PinnedImagePanel` 覆写该动作并统一进入 `close()` / `windowWillClose` 生命周期。
- Pin 仍不单独触发 Dock 图标；存在贴图时应用保持 accessory 激活以接收窗口快捷键，最后一张贴图关闭后才 deactivate。
- 新增 `SMK-P0-PIN-002`，runtime smoke 实际验证固定 frame 显示前后不变、模拟 `Command+W` 后关闭回调执行。Debug 构建、67 项开发回归、release 构建及 69 项发布回归全部通过。
- 发布版本 `1.122.0801` 已签名并覆盖安装到 `/Applications/SnapMark.app` 后重启；安装版 smoke、运行路径、版本号和代码签名均验证通过。

## 2026-08-01 SnapMark 自身菜单无法进入截图冻结帧（待修复）

- 已确认问题不是截图权限或 CoreGraphics 主动排除自身窗口，而是原生 `NSMenu.popUp` 的菜单跟踪时序：点击“区域截图”时菜单会先结束跟踪并关闭，随后才调用 `captureRegion()`；截图控制器此时抓到的冻结帧已经没有菜单。
- 菜单打开期间按区域截图快捷键也会被 `regionMenuItem` 上相同的 `keyEquivalent` 优先作为当前菜单动作处理，因而绕过了为外部应用菜单设计的 Carbon 热键同步冻结路径。
- 现有 `SMK-P0-HOT-006` 只覆盖外部应用菜单的源码契约，没有覆盖 SnapMark 自身状态菜单和顶部浮动按钮复用菜单的真实事件时序。
- 推荐修复方向：在自身菜单仍可见且已经合成到 WindowServer 时按显示器缓存冻结帧，菜单动作启动选区时注入并消费该快照；缓存必须有菜单会话标识、短时有效期和明确失效规则，避免普通关闭菜单后复用陈旧画面。若要求完全消除菜单关闭与冻结遮罩接管之间的闪动，应改用可控生命周期的自定义 `NSPanel`/popover 菜单，在遮罩提交后再关闭菜单。

## 2026-08-10 编辑画布分辨率与整体位移

- 用户确认：不改动现有 toolbar/菜单布局，在画布四边和四角提供 8 个拖拽点直接修改像素分辨率；向外拖动时新增区域填充纯白，向内拖动时裁掉对应一侧内容。
- 用户确认：`Cmd+A` 选中当前全画面（底图与全部标注），鼠标拖放后保持画布分辨率不变，超出边界的内容被裁掉，新露出区域填充纯白；原有单标注独立移动能力继续保留。
- 新增 `SMK-P0-EDITOR-008/009`；Debug/Release 构建通过，69 项开发回归和 71 项安装包回归全部通过。发布版本 `1.125.0810` 已签名、安装到 `/Applications/SnapMark.app` 并重启，已确认运行路径来自安装版。
- [2026-08-10][角点反馈][有效] 四个角必须根据对角方向显示双向斜拉光标，不得使用普通十字光标；角点要比边点更醒目且命中范围更大。当前角点为 `14pt`，命中范围为 `34pt`；发布版本 `1.126.0810` 完成 69/69 开发回归和 71/71 安装包回归并已重启。

## 2026-08-14 可分享安装包发布

- 从当前工作区构建发布版本 `1.127.0814`；`swift build`、69 项开发回归和 71 项带 App bundle 发布回归全部通过。
- 发布 App 使用 `Apple Development: cdingstar@gmail.com (56CN6FY9NG)` 签名，已安装到 `/Applications/SnapMark.app` 并重启；运行进程路径确认为 `/Applications/SnapMark.app/Contents/MacOS/SnapMark`。
- 已生成 Apple Silicon 安装镜像 `dist/SnapMark-1.127.0814-arm64.dmg`，镜像挂载、内部 App 版本、arm64 架构与 codesign 校验均通过；SHA-256 为 `ee75a027fe49fd9e5be6324808edbbe2a61ef0f18a172ab1cc49512953fcfa61`。
- 当前包不是 Developer ID + Apple notarization 分发包，外部接收者首次打开可能需要在 macOS 系统设置中手动允许。
- GitHub CLI 凭据和 Chrome 会话均未登录；GitHub 应用对 Git blob 二进制写入返回 403，互联网下载链接待用户完成 GitHub 登录后创建 Release。

## 2026-08-27 OCR 结果弹窗模态锁死修复

- 用户现场确认 OCR 结果弹窗后 SnapMark 截图入口会整体失效、点击蜂鸣且菜单大面积置灰；代码确认 OCR 使用应用级 `NSAlert.runModal()`，而 Esc 重置路径只关闭 modal window、未结束 modal event loop，可能留下不可见模态状态。
- OCR 结果现改为附着编辑器窗口的 sheet，显示 5 秒倒计时并自动关闭；点击“复制”会写入识别文字并立即关闭，不再阻塞整个 SnapMark。
- 全局 modal 退出兜底先调用 `NSApp.abortModal()` 再关闭窗口，避免其他旧式对话框重复留下不可退出的 modal loop。
- 新增 `SMK-P0-OCR-002`；runtime smoke 使用独立 pasteboard 验证倒计时自动关闭和复制后立即关闭。`swift build`、70/70 开发回归和 72/72 安装包回归通过。
- 发布版本 `1.128.0827` 已签名、安装到 `/Applications/SnapMark.app` 并重启；运行进程确认来自 `/Applications/SnapMark.app/Contents/MacOS/SnapMark`。

## 2026-08-28 功能与 Bugfix 全量核对发布

- 已按 Git 历史、当前源码、测试注册表和发布记录交叉核对全部已实现功能与已修复问题，结果写入 `Docs/ProjectFeaturesSummary.md`。
- 清单显式保留了已知边界：PDF/Word 全场景长截图、SnapMark 自身原生状态菜单冻结、系统分享扩展人工验收与 Developer ID 公证仍未完成，避免将规划误记为已实现。
- 发布版本 `1.129.0828`；`swift build` 通过，编辑器 actions 与 copy/paste 聚焦 smoke 通过，70/70 开发回归和 72/72 带 App bundle 回归通过。
- 已使用 Apple Development 签名并安装到 `/Applications/SnapMark.app`；进程 PID `40911` 确认来自安装路径，`codesign --verify --deep --strict` 通过，Team ID 为 `6G7JPJ6AC3`。
- 网站下载包已用当前 `dist/SnapMark.app` 重新打包，网站与需求/总结文档版本已同步为 `1.129.0828`。

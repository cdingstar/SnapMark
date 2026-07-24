# SnapMark 项目记忆候选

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

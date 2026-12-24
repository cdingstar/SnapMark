# SnapMark Test Plan

本测试计划按功能模块维护。每个功能需求必须至少有一个 testcase；新增功能时需要同步新增 testcase，并让 `Scripts/test.sh` 或对应测试实现覆盖它。

## 执行入口

```bash
# 全量构建并运行全部自动化测试（含静态检查与 15 项运行时 smoke）
Scripts/test.sh

# 仅列出全部用例及其类型（[static] / [smoke]）
Scripts/test.sh --list

# 开发期聚焦测试：按用例 ID 或关键字过滤（避免重复跑全套 GUI smoke）
Scripts/test.sh --skip-build --case SMK-P0-ANN-010
Scripts/test.sh --skip-build --filter COPY

# 快速全量静态回归（<1s，不弹窗口、不切全屏、不修改剪贴板）
Scripts/test.sh --static-only

# 仅执行带运行时 smoke 的用例（可与 --filter / --case 组合）
Scripts/test.sh --skip-build --smoke-only
```

构建 app 时会自动执行：

```bash
Scripts/build_app.sh
```

`build_app.sh` 会在 release build、资源复制、签名完成后调用：

```bash
Scripts/test.sh --skip-build --app dist/SnapMark.app
```

测试通过后会安装到稳定 app 路径并重启 SnapMark，确保运行中的进程来自最新编译产物。开发期使用 `--case` / `--filter` / `--static-only` 定向验证，发布时直接通过 `Scripts/build_app.sh` 对最终签名产物执行一次完整回归即可，避免在 debug 与 release 上连续重复执行整套 GUI smoke。

## P0 截图

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-SHOT-001 | 自动 | 区域截图 | 菜单/快捷键入口进入 `ScreenSelectionResult.region`，拖拽后按区域截图。 |
| SMK-P0-SHOT-002 | 自动 | 全屏截图 | `captureFullScreen()` 聚合所有屏幕 frame 并调用截图服务；区域截图激活后若 mouseover 未命中任何窗口，单击空白处也进入全屏截图。 |
| SMK-P0-SHOT-003 | 自动 | 窗口截图 | mouse move 命中 app window，单击走 window id 截图。 |
| SMK-P0-SHOT-004 | 自动 | 状态退出 | 激活截图、编辑窗口、设置窗口或弹窗状态下 `Esc` / `Command+Q` 可退出当前窗口或模式。 |
| SMK-P0-SHOT-005 | 自动 | 浏览器长截图 | 长页面截图只允许选择受支持的浏览器窗口；自动恢复浏览器焦点、定位网页内容区、小步连续滚动、连续两次未移动后停止、匹配重叠区域并打开原编辑流程；开始前记录鼠标位置，将鼠标移动并锁定到浏览器窗口之外的屏幕侧边，期间隐藏鼠标并通过系统 HID 向已激活浏览器投递 Down Arrow，结束、失败或取消后恢复鼠标原位置。 |
| SMK-P0-SHOT-006 | 自动 | 截图遮罩 | 截图遮罩使用可成为 key/main 的非激活 panel，在不激活 SnapMark 的情况下接收 `Esc` / `Command+Q`，避免切走全屏页面。 |
| SMK-P0-SHOT-007 | 自动 | 坐标映射 | 区域选择的 AppKit point 坐标按屏幕和 backing scale 转换为 CoreGraphics 截图坐标，避免截图内容偏移或尺寸错误。 |
| SMK-P0-SHOT-008 | 自动 | 截图内容 | 实际截图输出尺寸必须与选择区域换算后的像素尺寸一致，避免选区和结果尺寸不一致。 |
| SMK-P0-SHOT-009 | 自动 | 选区提示 | 选择框尺寸提示显示实际像素 `px`，不是 AppKit point。 |
| SMK-P0-SHOT-010 | 自动 | 坐标面板 | 选区时只显示一行简要信息：屏幕起点、屏幕终点和最终 `width x height px`，不显示调试坐标链路。 |
| SMK-P0-SHOT-011 | 自动 | 四方向坐标 | 从左上到右下、右下到左上、右上到左下、左下到右上拖拽时，最终截图像素区域一致，且起点不会向左上多扩 1～2px。 |
| SMK-P0-SHOT-012 | 自动 | 半像素边界 | CoreGraphics 对半 point 截图会在垂直方向少 1px；区域截图必须先取整数 point 外包，再按像素 crop 回目标尺寸。 |
| SMK-P0-SHOT-013 | 自动 | 延时截图 | 支持 3、5、10 秒和自定义倒计时截图。 |
| SMK-P0-SHOT-014 | 自动/Smoke | 长截图拼接 | 使用真实 `NSScrollView` 从顶部连续滚动到底，输出高度大于可视区域且人工核对内容顺序连续。 |
| SMK-P0-SHOT-015 | 自动 | 截图权限 | 截图权限缺失时主动调用系统原生授权请求。 |
| SMK-P0-SHOT-016 | 手动 | 辅助功能权限 | 浏览器长截图缺少事件投递权限时触发 macOS 原生辅助功能授权，并提供“打开系统设置”；授权后不再提示。 |
| SMK-P0-SHOT-017 | 自动 smoke / 手动 | 全屏页面与屏幕保持 | 区域、窗口和空白处全屏截图记录所选屏幕，区域截图和长截图将其传入编辑器；遮罩和编辑器使用非激活 panel 接收输入。`--fullscreen-space-smoke-test` 先保留一个普通桌面窗口，再启动独立进程进入原生全屏，通过真实 `ScreenSelectionController` 和应用窗口展示入口完成选区、打开编辑器、Command+W 关闭及取消再次截图；宿主每 30ms 检查自身是否仍在当前 Space，捕捉延迟发生的桌面切换，同时确认新编辑器可见而原桌面窗口未被带入全屏页面。`--editor-actions-smoke-test` 另在每个已连接屏幕验证编辑器居中、屏幕位置、画布键盘焦点和再次显示后位置不变。传入 `--app` 时运行打包后的可执行文件。 |
| SMK-P0-SHOT-018 | 自动 smoke / 手动 | 普通桌面截图自动前置 | `--desktop-capture-smoke-test` 在独立进程创建覆盖编辑器区域的普通桌面窗口，经过真实选区和编辑器展示流程后，在 0.15 秒与 1.2 秒检查 WindowServer 从前到后的窗口顺序，确认新编辑器位于宿主窗口之前，同时成为 key window 且画布获得 first responder。分别覆盖无旧窗口的 accessory → regular 首次截图，以及传入 `--with-existing-window` 保留旧普通窗口的再次截图；两种情况均验证关闭和取消流程，使用临时数据并在 `--app` 模式运行实际打包产物。手动确认普通桌面截图后无需点击 Dock 或切换应用即可立即编辑。 |

`SMK-P0-SHOT-017` 的跨进程测试只使用临时窗口、合成图片和临时保存目录，不修改用户剪贴板、截图历史或设置。Command+W 自动化经过实际 panel 的快捷键和应用菜单分发；真实系统键盘投递及输入法仍需人工验证：进入第三方 App 的全屏页面，完成区域、窗口和全屏截图，核对编辑器及关闭后仍留在原页面，并验证 Esc / Command+Q 取消、Command+C/V、撤销/重做、文字输入与中文输入法，以及保存和 OCR 弹窗。保留另一个桌面的 SnapMark 设置或编辑窗口后重复；连接第二块屏幕时从该屏幕的全屏 App 再次验证。

## P0 放大镜

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-MAG-001 | 自动 | 截图放大镜 | 激活截图时 mouse move 显示 5x 像素化放大，使用更大的 41px source window，并在放大镜内显示当前倍率。放大镜十字线和实际截图坐标一致。 |
| SMK-P0-MAG-002 | 手动 | 截图放大镜 | 右下角放不下时自动换到其他可完整显示位置。 |

## P0 标注与编辑

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-ANN-001 | 自动 | 标注工具 | 箭头、形状、文字、马赛克、放大镜、Pen、手形工具和 renderer 都存在；形状支持矩形/圆形/椭圆循环，箭头支持实心/Notched/直线循环，马赛克支持无外框/有外框循环，手形支持虚框区域搬运和纯拖拉画布两种模式，文字工具使用自绘 `T` 图标。 |
| SMK-P0-ANN-002 | 手动 | 编辑窗口 | 截图后可添加每类标注，撤销、复制、保存可用。 |
| SMK-P0-ANN-003 | 自动 | Pen | Pen 以自由路径写字/画线，并支持 `S/M/L` 三种笔触大小；默认 `M`，大小合并到 Pen 工具按钮内，用不同粗细横线显示当前笔触。 |
| SMK-P0-ANN-004 | 自动 | Pen | Pen 拖拽路径包含 mouse down、drag、mouse up 终点；预览和导出都按轨迹使用当前颜色绘制，不再沿用旧白底填充逻辑。 |
| SMK-P0-ANN-005 | 自动 | 文字弹窗 | 文字标注使用自定义弹窗，支持多行输入、颜色、字号和实时预览，替代旧的简单 alert。 |
| SMK-P0-ANN-010 | 自动 smoke / 手动 | 文字输入与粘贴 | `--text-annotation-dialog-smoke-test` 从应用非激活状态打开真实 AppKit 模态窗口，验证应用激活、弹窗成为 key window、文本框获得键盘焦点；继续验证预填文字具有可见的字形布局、输入多行文字同步预览、实际编辑菜单的 Command+C 复制文字、Command+V 替换选区并同步预览，以及长文本仅纵向滚动；测试结束恢复原剪贴板。传入 `--app` 时测试打包后的可执行文件。发布后手动确认文字、光标与中文输入法组合文字正常显示，并验证右键粘贴及浅色/深色外观。 |
| SMK-P0-ANN-006 | 自动 | 标注变换 | 箭头、矩形、文字、马赛克、放大镜、Pen 手绘线条、当前激活的手形贴片可点击选中和拖动；规则元素与贴片支持拖拽手柄缩放；Pen 使用真实折线路径命中并显示选中边界；拖拽越过图片边界时继续响应方向并 clamp 到图片范围；箭头水平拖拽不被最小尺寸逻辑改向；选中可删除元素后可按 Delete/Backspace 删除；虚框手模式可框选任意图片区域生成贴片，拖动贴片覆盖到其他位置，Option 拖动当前贴片会复制一份再移动；点击空白、画布失焦、平移或切换其他编辑工具时会自动 apply 当前激活标注；多个标注重叠命中时优先选择更小或被覆盖更多的目标；toolbar 色板只影响新建标注，非文字标注创建后不改色，右侧颜色箭头打开单页轻量 popover，常用色选中后自动关闭，文字可双击编辑内容和颜色。 |
| SMK-P0-ANN-007 | 自动 | 进阶工具与色板 | 编辑器覆盖 Redo、离线中英文 Vision OCR、屏幕取色（`NSColorSampler`）、递增序号标注、橡皮擦局部恢复、最近 10 条截图历史窗口，以及顶部 4 色快捷预设（红/白/蓝/黑）与 8×8 单页轻量色板 popover。 |
| SMK-P0-ANN-009 | 自动 smoke | Hand 多次选区与坐标 | 手形贴片的鼠标 view 坐标先按 zoom 反算为截图文档坐标，再吸附为覆盖选区的整数像素矩形；同一整数矩形同时用于贴片 Annotation、位图采样、绘制、命中和合并。第一块贴片移动、失焦合并后不产生约 1px 漂移；Command+Z 可恢复，Command+Shift+Z 可重新应用；第二块区域可以重新选择并复制；Cmd+A 的整画布选择可以正常 apply 清除。 |
| SMK-P0-ANN-008 | 自动 | Blur 移除 | 标注枚举、toolbar、tooltip、本地化和渲染器中均不存在独立 Blur 工具或 `CIGaussianBlur` 路径；马赛克工具继续可用。 |
| SMK-P0-EDITOR-001 | 自动/手动 | 编辑窗口 | 自动创建真实编辑窗口并确认标题文本为 `SnapMark`、标题可见且使用独立标题栏；同时验证 Photoshop 风格棋盘底、toolbar、缩放和平移。发布后人工打开一次截图窗口，目视确认窗口顶部确实显示 `SnapMark` 且不遮挡 Zoom、Tools、Color、Actions。 |
| SMK-P0-EDITOR-002 | 自动 | 导出一致性 | 编辑器缩放只影响显示，不影响保存/复制/共享导出的原始像素尺寸。 |
| SMK-P0-EDITOR-003 | 自动 | 标注坐标 | 编辑器在任意缩放比例下，将鼠标位置反算到图片像素坐标，标注保存位置不漂移。 |
| SMK-P0-EDITOR-004 | 自动 | 缩放范围 | 编辑器 Best Fit、Fit In 和 slider 覆盖 `1:32` 到 `8:1`；Best Fit 会给截图边框预留安全余量，Fit In 会最大化显示完整内容并让宽或高至少一边贴近窗口边界，高缩放下保持可滚动查看。 |
| SMK-P0-EDITOR-005 | 自动/手动 | toolbar | 源码回归确认工具组外层只使用普通透明 `NSView` 布局，不存在自绘背景容器；左侧显示紧凑的 `100% + 三角形` 按钮，点击后弹出垂直缩放 slider 和 `100% (width x height)`。发布后人工打开编辑窗口，确认 Zoom、Fit、Tools、Color、Actions 外层没有重复底色或描边，原生按钮和分隔线仍正常显示与响应。 |
| SMK-P0-EDITOR-006 | 自动 | 文字移动 | 文字标注默认尺寸按内容长度和字号估算；文字工具命中已有文字时可选择并拖动，移动范围限制在图片内。 |
| SMK-P0-EDITOR-007 | 自动/smoke | toolbar 溢出 | 缩放、标注工具和颜色组依次靠左，组间保留分隔条；只有最后的操作组放在 flexible space 右侧。屏幕空间允许时，默认 `1360px` 窗口完整显示全部工具；窗口缩小时操作组优先折叠到 macOS 最右侧 `>>` 溢出入口，下拉子菜单包含全部操作。 |
| SMK-P0-EDITOR-008 | 自动/手动 | 画布分辨率拖拽 | 编辑画布的四边与四角显示 8 个可拖拽点，不新增或改动 toolbar 菜单布局。四角控制点使用对应方向的双向斜拉光标，显示直径为 `14pt`、鼠标命中范围为 `34pt`；四边保持水平/垂直缩放光标。向外拖动会增大导出像素尺寸，新区域为纯白；向内拖动会裁掉对应一侧内容；从左侧或下侧改变原点时，已有标注与原图保持相对位置。Zoom 弹层同步显示新分辨率。手动覆盖 8 个拖拽点各一次，并分别导出验证补白和裁剪结果。 |
| SMK-P0-EDITOR-009 | 自动/手动 | 全画面整体移动 | 在编辑画布按 `Cmd+A` 后，底图和全部标注以整体选中框显示；用鼠标拖放时实时预览位移。松手后画布分辨率不变，超出画布边界的底图和标注被裁掉，新露出区域填充纯白。手动分别向四个方向拖动后导出，验证尺寸不变、标注和底图相对位置不变、边界外内容被裁剪且空白区为白色。 |

## P0 保存与导出

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-SAVE-001 | 自动 | 自动保存 | 保存目录来自设置，默认 Downloads，文件名按时间生成 PNG。 |
| SMK-P0-SAVE-002 | 自动 | 退出保存 | 编辑窗口退出时若有标注改动，会为编辑结果另存新的 PNG 文件名；关闭后释放截图遮罩、编辑画布、toolbar 和设置窗口等不必要引用。 |
| SMK-P0-SAVE-003 | 自动 | 空闲资源回收 | 截图、录屏、长截图或编辑流程结束后通过统一 `returnToIdleState()` 回收大图像快照、窗口目标缓存、popover、录屏音视频流与麦克风会话，回到最小资源常驻状态。 |
| SMK-P0-SHARE-001 | 自动 | 共享与复制 | 共享按钮把渲染后的 `NSImage` 直接交给系统 `NSSharingServicePicker`，让 AirDrop、微信、豆包等已安装且启用的图片分享扩展进入候选；“编辑 → 复制”提供 Command+C，普通状态复制整图，Hand 选择模式复制当前选区，并显示复制范围提示。 |
| SMK-P0-SHARE-003 | 手动 | 共享 | 从编辑窗口点击共享按钮，系统面板应列出本机已安装并启用的图片分享扩展；验证 AirDrop 以及本机可用的微信、豆包入口。 |
| SMK-P0-SHARE-002 | 自动 | 分享载荷 | 源码回归确认系统分享输入为渲染后的 `NSImage`，不再使用只会匹配文件接收方的临时 URL。 |
| SMK-P0-COPY-001 | 自动 | 复制与提示 | “编辑 → 复制”注册 Command+C；普通状态输出整张 PNG，Hand 选择模式输出当前区域的精确像素 PNG。撤销、重做、取色、复制、粘贴、保存、打开分享等操作统一显示短提示，并在 2.4 秒后自动消失。 |
| SMK-P0-COPY-002 | 自动 smoke | 粘贴规则 | “编辑 → 粘贴”注册 Command+V；`--editor-copy-paste-smoke-test` 写入独立系统 pasteboard，验证与画布同尺寸的整图不会覆盖现有内容，`42×26` 小图会作为可撤销图片贴片放到 `120×80` 画布左上角 `(0,54)` 并被选中。 |
| SMK-P0-COPY-003 | 自动 smoke / 手动 | 最新截图与跨应用粘贴 | 截图自动复制、编辑器整图/选区复制、历史复制和 Pin 复制统一使用 `EditorClipboard`，将当前同一像素快照的 PNG/TIFF 放入单个 pasteboard item 后一起发布。`--clipboard-smoke-test` 使用独立系统 pasteboard，先种旧文字/文件 URL，再连续复制同尺寸不同颜色、不同尺寸及 2x Retina 半透明图片；在源图片释放后分别读取 PNG、TIFF 和原生 `NSImage`，验证像素均为最新图、changeCount 更新、旧文字/文件 URL 被清除且仅有一个 item。自动测试不操作真实微信；手动连续截两张明显不同的图，分别用自动复制、编辑器复制、选区复制、历史复制和 Pin 复制，在微信输入框及其他图片应用粘贴，核对预览为刚复制的图（无需发送消息）。 |
| SMK-P0-COPY-004 | 自动 smoke / 手动 | 关闭窗口后的系统剪贴板 | `--capture-clipboard-smoke-test` 使用真实 `AppDelegate.openEditor` 完成自动复制，四张纯色合成图覆盖非激活窗口、约 0.8 秒后 Command+W/Esc 关闭、保留旧编辑器后关闭旧窗口；独立常驻 reader 进程先缓存旧图，再从真实 `.general` 逐像素验证 PNG/TIFF/原生图片与版本号，确认关闭后仍为最新图。控制场景验证自动复制关闭时保留原剪贴板、关闭前另复制文字后不会被截图覆盖；独立 writer smoke 验证无效图片复制失败时不清空原内容。测试使用临时存储和进程内设置，退出时仅在未发生用户外部复制的情况下恢复原剪贴板。写入成功必须立即回读 PNG/TIFF 一致；日志区分设置关闭、图片转换/编码、写入及回读失败，并在窗口关闭后记录最后图片版本号、当前版本号和是否已发生其他复制，不记录图片或正文。当前未稳定复现用户报告的旧图；发布后手动连续区域截图并 Command+W/Esc 关闭，在微信和另一应用中粘贴；出现旧图时记录操作时间，并在不重新复制的前提下切换应用再试，结合 `image_clipboard_verified`、`capture_auto_copy_skipped/failed` 和 `clipboard_after_editor_close` 判断是复制失败、后续覆盖还是接收方状态。不得以无条件关闭时重新复制或延迟重试覆盖用户后续主动复制的内容。 |
| SMK-P0-COPY-005 | 自动 smoke / 手动 | 截图与粘贴图片身份日志 | `ClipboardImageTrace` 为每次真实抓拍生成 `capture_id` 和递增 `generation`，记录编码后 PNG/TIFF 的 SHA-256；图片写入记录 `copy_id`、`capture_id`、来源（capture/editor/history/pin）和剪贴板版本，编辑整图/选区继续关联原截图 ID，历史打开不冒充新抓拍。关闭窗口、SnapMark 自身粘贴、观察到本地/全局 Command+V 时记录 expected/actual capture ID、图片摘要、尺寸、版本及分类。`current_capture` 为最新截图，`older_capture` 为本次会话较早截图，`representation_mismatch` 表示 PNG/TIFF 对应不同截图，`partially_recognized_image` 表示仅部分格式身份可确认，`unrecognized_image` 为未识别图，`no_image` 为未读到图片，`unavailable` 为图片无法读取/解码，读取期间版本改变为 `clipboard_changed_during_read`；近期指纹映射上限 64 项。分别记录 `png_capture_id` / `tiff_capture_id`，不能用最新 PNG 掩盖较早 TIFF。相同尺寸不同图必须区分，同字节再次抓拍视为最新内容，旧窗口复制同字节时单独记录 `origin_capture_id`，不误报内容过期；相同画面被其他软件重新编码后可能只报未识别，不据此认定旧图。`--clipboard-image-trace-smoke-test` 使用命名 pasteboard 与临时真实 JSON 日志验证“最新 Y / 实际 X”、编辑图、TIFF-only、未知图、文字及失败分支，确保不保存图片字节、正文或路径。真实日志路径 `~/Library/Logs/SnapMark/`，可从状态栏“打开日志文件夹”进入；按时间检索 `capture_image_identified` → `clipboard_image_written` → `clipboard_after_editor_close` → `paste_shortcut_observed`，用 ID/摘要追踪。`older_capture` 也可能来自用户主动历史/旧编辑器复制，须结合 `source`/`copy_id` 判断。启动事件 `clipboard_paste_monitor_status` 标明跨应用观察是否可用：系统辅助功能权限未授权时为 limited，不弹出权限申请；缺少粘贴事件不代表未粘贴。全局快捷键观察异步、仅反映系统剪贴板在观察时的快照，不能证明目标应用实际插入的内容；微信菜单/右键粘贴也不在快捷键监测范围。发布后手动验证权限可用时微信 Command+V 的目标 bundle ID 与 current/older 记录，以及未授权时仍记录截图、复制、关闭链路。 |
| SMK-P0-COPY-006 | 自动 smoke / 手动 | 剪贴板误还原自动恢复 | 针对第三方全局划词工具（如豆包 `SelectionService`、PopClip）在截图框选松开鼠标后备份旧剪贴板并在约 25–300ms 内误将旧图/旧文本还原覆盖刚截取新图的问题，`EditorClipboard.write` 在 `source == "capture"` 写入前记录原剪贴板指纹（PNG/TIFF/FileURL/String SHA-256），写入后在短窗口（40/90/160/260/400ms）内检查 `changeCount`。仅当剪贴板被回滚为写入前完全一致的旧快照或会话内已知较早截图时，自动补写一次当前新截图并记录 `clipboard_rollback_recovered`（最多补写 1 次，避免与外部应用循环争抢）；若外部写入了全新文本或全新图片，则立即取消监测且绝不覆盖。`--clipboard-rollback-recovery-smoke-test` 使用独立系统 pasteboard 验证旧图回滚恢复、旧文本回滚恢复、单次恢复上限、全新外部文本/图片保留、新写入取消旧守卫以及无干扰场景零额外写入。发布后可在开启豆包划词工具的情况下连续区域截图并在微信中粘贴，核对贴出最新截图并确认日志中出现 `clipboard_rollback_recovered`（如发生过误还原）。 |
| SMK-P0-OCR-001 | 自动 smoke / 手动 | 中英文 OCR 识别 | `--ocr-smoke-test` 通过工具栏 OCR 按钮识别模拟 Retina 截图，验证渲染图中的中英文文字出现在编辑器结果 sheet 中；同时验证识别期间主线程可响应、空白图返回空结果、模拟识别错误时展示错误而非“没有识别到文字”。手动验证真实截图识别结果与错误提示。 |
| SMK-P0-OCR-002 | 自动 smoke / 手动 | OCR 结果弹窗 | OCR 结果使用附着编辑器的 sheet，不进入应用级 `runModal`；弹窗显示 5 秒倒计时并自动关闭，点击“复制”会把识别文本写入剪贴板并立即关闭。`--editor-actions-smoke-test` 使用独立 pasteboard，运行验证短倒计时自动关闭和复制后立即关闭。手动验证真实 OCR 结果显示完整倒计时、复制内容正确，并确认弹窗存在或关闭后截图快捷键不会被锁死。 |
| SMK-P0-OCR-003 | 自动 smoke / 手动 | OCR 中英文翻译 | OCR 结果含中文（包括中英混合）时提供“翻译成英文”，纯英文时提供“翻译成中文”；空白、数字及不支持的语言不提供翻译。按钮说明点击后将文字发送到 MyMemory 免费在线服务。`--translation-smoke-test` 使用独立 pasteboard、临时图片和 URLProtocol 响应验证双向翻译、短英文、URL 特殊字符、500 UTF-8 字节限制、多段长文本及换行保留、额度/HTTP/无效响应、失败保留原文和重试、翻译期间按钮防重复及主线程响应、暂停自动关闭、复制译文，以及关闭后取消请求和忽略迟到结果。翻译成功后保留弹窗，等待复制或手动关闭；复制仍立即关闭。自动回归不依赖外网；发布前使用合成中英文短句验证真实 MyMemory 返回，发布后手动验证真实截图、翻译质量、长句衔接、断网/额度提示、Command+T、VoiceOver 和浅色/深色布局。匿名免费额度以 MyMemory 官方规则为准（当前约 5,000 字符/天），需联网，服务可用性及翻译质量不能由本地回归保证。 |
| SMK-P0-PIN-001 | 自动 | Pin 贴图 | Pin 使用 `pin.fill` icon，位于最右侧 Share 按钮的正左侧，mouseover 提示“保持本窗口一直在桌面最前端”；点击后将包含当前标注的渲染图生成独立置顶浮窗，支持拖动、等比缩放、跨 Space/全屏显示、多张并存和右键复制/关闭。 |
| SMK-P0-PIN-002 | 自动 smoke | Pin 窗口契约 | 点击 Pin 前记录编辑器完整 window frame，贴图创建并显示后保持相同位置和大小；贴图可成为 key window，`Command+W` 通过 `performClose` 关闭并触发完整窗口清理生命周期，同时继续保持菜单栏 accessory 模式、不让 Pin 单独显示 Dock 图标。 |
| SMK-P0-ACTION-001 | 自动 smoke | 操作组 | `--editor-actions-smoke-test` 运行验证撤销、重做、OCR、取色 API、删除、复制、保存、拖拽复制 PNG、Pin 和共享载荷；同时检查 10 个 toolbar 按钮、左/右组布局顺序、溢出优先级，以及窄窗口“操作”溢出子菜单的完整性，其中拖拽复制在子菜单中保留可拖控件。取色面板的实际用户选色和系统分享目标列表仍由对应手工项验证。 |
| SMK-P0-DELETE-001 | 自动 smoke | 删除当前截图 | Delete 使用 `trash` icon，确认后把当前截图和编辑自动保存文件移到废纸篓、同步删除对应历史缓存并关闭编辑器；关闭生命周期不得重新自动保存已删除文件。Smoke 使用临时文件和永久删除模式验证相同生命周期，避免污染用户废纸篓。 |
| SMK-P0-LOG-001 | 自动 smoke / 手动 | 用户操作日志 | 每次正常启动在 `~/Library/Logs/SnapMark/` 创建独立 JSON Lines 会话日志；记录应用生命周期、菜单导航、截图/录屏、选区、编辑、保存、剪贴板、分享、历史和设置操作，但不记录 OCR/文字正文、剪贴板内容、图片内容、完整文件路径或原始键盘输入。单文件达到 `8 MiB` 前滚动到同会话下一分段。`--user-action-log-smoke-test` 使用 900-byte 临时阈值验证 JSON 可解析、会话 ID 一致、文件名唯一、生命周期事件完整和至少一次滚动；发布后手动执行代表性操作并从“打开日志文件夹”核对记录。 |

## P0 快捷键

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-APP-001 | 自动 | Dock / Command+Tab | 菜单栏空闲驻留时使用 accessory activation policy，不显示 Dock 图标；编辑器、设置、历史等实际窗口出现时动态切换为 regular，使窗口可从 Dock/Command+Tab 找回；最后一个实际窗口关闭后再次隐藏 Dock 图标。 |
| SMK-P0-APP-002 | 自动 | 窗口关闭 | 文件菜单注册 `Command+W` 走 `NSWindow.performClose(_:)` 关闭当前激活的截图编辑窗口，并保留编辑退出自动保存与资源清理生命周期。 |
| SMK-P0-HOT-001 | 自动 | 快捷键 | 默认 fallback 链为 `Command+Control+A/S/Q`。 |
| SMK-P0-HOT-002 | 自动/手动 | 快捷键 | 区域截图键使用 Carbon `kEventHotKeyExclusive` 独占注册，录屏停止 `Esc` 保持非独占。状态栏或顶部控件弹出菜单前检查当前按键是否仍有独占注册；观察到按键未触发或独占注册丢失时，提供“是，修复”、“否，本次不改”和“本次运行不再提示”。修复必须重新取得当前键的独占注册才能报成功；失败时明确提示冲突。“不再提示”只对当前运行周期有效。手动使用微信默认 `Control+Command+A` 截图键验证只有 SnapMark 进入截图。 |
| SMK-P0-HOT-003 | 自动 | 菜单 UI | tooltip 和设置菜单短名称显示实际使用的快捷键。 |
| SMK-P0-HOT-004 | 自动 | 快捷键设置 | 设置窗口录制新快捷键时先暂停当前热键；冲突时提示并恢复旧热键；Esc、关闭或未完成选择时恢复设置前热键；成功注册后才保存。 |
| SMK-P0-HOT-005 | 自动 | 顶部悬浮控件 | 顶部 SnapMark 悬浮控件使用静态背景非激活面板，默认隐藏且可在菜单/设置切换显隐，支持区分点击与拖拽、屏幕边界钳制并持久化保存位置。 |
| SMK-P0-HOT-006 | 自动 | 保留已展开菜单 | 快捷键触发区域截图时在主线程先冻结屏幕快照并提交给 WindowServer 后再聚焦遮罩窗口，截区从冻结快照裁剪，避免前台应用已展开的下拉菜单消失。 |

## P0 录屏

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-REC-001 | 自动 | 录制覆盖层 | 录屏白框窗口点击穿透（`ignoresMouseEvents = true`），独立悬浮栏紧贴录制区域边缘或全屏右上角，左侧声音按钮与右侧红色计时停止按钮均可点击。 |
| SMK-P0-REC-002 | 自动/Smoke | 录屏输出与完成提示 | 区域/窗口录屏保持原始像素比例、方像素与 clean aperture，无黑边填充；停止后弹窗提示播放与在访达中显示且 3 秒自动关闭；同时校验 `--recording-smoke-test` 交互式 smoke 入口与尺寸核对逻辑。 |
| SMK-P0-REC-003 | 自动 | Esc 停止录屏 | 录屏开始时注册独立的非独占 `Esc` 停止热键，结束或重置时及时注销，不破坏区域截图热键。 |
| SMK-P0-REC-004 | 自动/手动 | 三种模式的默认录音 | 全屏、区域和窗口录制在未设置时默认开启系统音和麦克风，用户分别关闭后重启仍生效。麦克风未勾选时不申请权限，系统音仍可单独录制。授权后无输入设备时提示麦克风不可用并继续录系统音。手动验证只录人声、只录系统音及两项关闭时的无声视频。 |
| SMK-P0-REC-005 | 自动/交互式 Smoke | 真实录屏声音 | 静态校验交互式入口。开启系统音且已有屏幕录制权限时，用 `open -n -W /Applications/SnapMark.app --args --audio-recording-smoke-test` 依次录制区域、测试窗口、全屏。显示器模式用 afplay，窗口模式由目标应用播放测试音。逐个核对画面尺寸并解码 MP4 检查非静音采样，结果见 `/tmp/SnapMark-audio-recording-smoke.log`。默认关闭测试进程的麦克风。经同意并开启麦克风设置后，可追加 `--microphone-only` 关闭系统音直录，只做一次约 2 秒区域录屏，在此期间说话，验证真实麦克风输入。两种测试都不写回音频设置，退出时清理临时视频。 |
| SMK-P0-REC-006 | 自动 smoke | 同步混音 | `--audio-mix-smoke-test` 将合成视频、500 Hz 立体声和 1000 Hz 单声道模拟输入写入临时 MP4。按视频时间戳解码唯一的 AAC 音轨，检查左右声道依次为静音、系统音、两路叠加、仅麦克风、全部静音、恢复双路。检查两路延迟送达的静音期样本被丢弃，恢复后的声音不会提前到静音段。无需屏幕或麦克风权限。手动用真实设备录制长视频，试听音量、回声及音画同步。 |
| SMK-P0-REC-007 | 自动/手动 | 录屏中授权与开关麦克风 | 三种模式均先开始录屏。勾选麦克风但等待授权、拒绝或受限制时屏蔽两路声音，允许后沿用原文件，丢弃授权前延迟送达的声音。主动取消麦克风时保留已勾选的系统音，再勾选后可加入人声。静态检查非阻塞请求和停止清理，REC-006 用模拟权限验证静音及中途加入的时间点。手动在首次授权的 Mac 上检查弹窗未处理时计时和停止可用、一直未响应也保存完整视频、停止后授权不会打开麦克风。再验证录制期间允许、拒绝后在系统设置重新授权（系统未要求重启时）和在 SnapMark 设置中反复开关麦克风。 |
| SMK-P0-REC-008 | 自动 smoke/手动 | 录制悬浮栏声音按钮 | `--recording-controls-smoke-test` 检查按钮尺寸、四种状态提示、单击只切换麦克风、双击独立触发（任一路开启时全关，两路关闭时全开）及停止时取消待处理的点击。模拟默认输出设备，检查静音、恢复、手动修改、切换设备与不支持静音的情况。手动在全屏、区域、窗口三种模式中检查图标、录制不中断、实际扬声器与录像声音同步开关、权限提示和外接设备不支持静音时的提示。检查停止、Esc、异常结束后恢复原静音状态，保留手动修改，下一次录制沿用设置中的默认值。 |

## P0 设置

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-SET-001 | 自动 | 设置窗口 | 设置窗口包含快捷键、存储目录、语言和开机启动。 |
| SMK-P0-SET-002 | 手动 | 设置窗口 | 修改保存目录后，新截图保存到新目录。 |
| SMK-P0-SET-003 | 手动 | 开机启动 | 从 `.app` 包运行时可开启/关闭登录项。 |
| SMK-P0-SET-004 | 自动 | 语言设置 | 默认跟随系统语言，至少支持简体中文和 English；菜单、设置、编辑器 toolbar、截图遮罩、文字弹窗和颜色选择器等可见文案统一走本地化入口。 |

## P0 打包与资源

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-ICON-001 | 自动 | 图标 | app icon、status icon 存在且尺寸正确。 |
| SMK-P0-BUNDLE-001 | 自动 | Info.plist | bundle id、icon 配置正确；`LSUIElement=false` 允许运行时在 accessory/regular 间动态切换，实现空闲时隐藏 Dock、实际窗口打开时出现在 Dock/Command+Tab。 |
| SMK-P0-BUNDLE-002 | 自动 | 构建脚本 | 构建脚本生成图标、release build、复制资源并签名。 |
| SMK-P0-BUNDLE-003 | 自动 | app bundle | app 内含可执行文件、Info.plist、图标资源。 |
| SMK-P0-BUNDLE-004 | 自动 | codesign | app bundle 通过 `codesign --verify --deep --strict`。 |
| SMK-P0-BUNDLE-005 | 自动 | 版本规则 | 每次成功编译 app 自动递增 `1.<auto-minor>.MMDD`，并写入 bundle version。 |
| SMK-P0-BUNDLE-006 | 自动 | 启动确认 | 编译完成并测试通过后，自动停止旧进程、安装到稳定路径并启动新的 SnapMark app。 |
| SMK-P0-BUNDLE-007 | 自动 | 关于菜单 | 菜单显示 `关于 V<version> <HHMMSS>`，并且构建脚本写入 bundle build time。 |

## 架构与资源

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P0-ARCH-001 | 自动 | 模块拆分 | 截图选择、放大镜、窗口探测和 Editor 相关代码按模块拆分且文件大小受控；任意 `Editor*.swift` 不超过 500 行。 |
| SMK-P0-PERF-001 | 手动 | 资源 | 进入截图前后观察 Activity Monitor，截图 overlay 关闭后无长期 CPU 占用。 |

## QA 文档

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-QA-001 | 自动 | 测试计划 | 测试计划文档覆盖 P0 自动化功能点。 |
| SMK-QA-002 | 自动 | UI 总览 | `Docs/UIOverview.MD` 和 `Docs/FinalRequirements.MD` 覆盖状态栏菜单、截图选择、编辑窗口、设置窗口、文字弹窗、关于窗口和共享说明，并保存总览截图 `Docs/Images/snapmark-ui-overview.png` 及 `Docs/Images/final-ui/` 标注图。 |

## P1 规划

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-P1-PLAN-001 | 自动 | 产品规划 | Ask ChatGPT、Mail、Codex/ClaudeCode、Copy、隐私处理规划已记录。 |

## P* 规划

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-PSTAR-PLAN-001 | 自动 | 产品规划 | 无限滚动截图、录屏、GIF、OCR、Pin、Color Picker 等规划已记录。 |

## QA Guard

| ID | 类型 | 模块 | 测试点 |
| --- | --- | --- | --- |
| SMK-QA-003 | 自动 | QA Guard | 测试计划覆盖当前 P0 核心功能 testcase，且测试 ID 保持唯一。 |

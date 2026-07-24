# SnapMark User Story 逐条验收报告

验收时间：2026-07-22 11:26
验收版本：1.84.0722
验收对象：当前源码目录、debug 构建产物与 `/Applications/SnapMark.app`

## 本次执行的测试

- `swift build`：通过。
- `python3 Tests/run_functional_tests.py`：54/54 通过。
- `Scripts/build_app.sh`：完成 release 构建、签名、安装并重启，打包验收 56/56 通过。
- `swift build -c release`：通过，无编译警告。
- 危险标记扫描 `window!|try!|as!|fatalError|TODO|FIXME`：源码无命中。
- 并发状态复核：`AppDelegate` 已显式 `@MainActor` 隔离，不再使用 `@unchecked Sendable` 兜底；保留的 `ScreenRecordingSession @unchecked Sendable` 限定在 ScreenCaptureKit/AVFoundation 跨队列回调对象。
- `.build/debug/SnapMark --scrolling-smoke-test`：通过，生成 `/Users/cding/Downloads/SnapMark-20260722-111846.png`，输出 `824 x 1265`，可视选区 `824 x 704`。
- `.build/debug/SnapMark --audio-recording-smoke-test`：通过，生成 `/Users/cding/Downloads/SnapMark-Recording-20260722-111847.mp4`，检测到 `1` 条视频轨、`2` 条音频轨。
- `.build/debug/SnapMark --recording-smoke-test`：通过。
- `/Applications/SnapMark.app/Contents/MacOS/SnapMark --scrolling-smoke-test`：通过，生成 `/Users/cding/Downloads/SnapMark-20260722-112613.png`，输出 `824 x 1826`，可视选区 `824 x 704`。
- `/Applications/SnapMark.app/Contents/MacOS/SnapMark --audio-recording-smoke-test`：通过，生成 `/Users/cding/Downloads/SnapMark-Recording-20260722-112614.mp4`，检测到 `1` 条视频轨、`2` 条音频轨。
- `/Applications/SnapMark.app/Contents/MacOS/SnapMark --recording-smoke-test`：通过。
- 三模式录屏 smoke 生成文件：
  - 区域录制：`/Users/cding/Downloads/SnapMark-Recording-20260722-112619.mp4`。
  - 窗口录制：`/Users/cding/Downloads/SnapMark-Recording-20260722-112622.mp4`。
  - 全屏录制：`/Users/cding/Downloads/SnapMark-Recording-20260722-112625.mp4`。

## 逐条验收结果

| User Story | 结果 | 验收说明 |
| --- | --- | --- |
| US001 窗口截屏 | 通过 | 支持窗口识别、点击窗口截屏、按窗口 ID 截取，并进入编辑器；自动测试覆盖窗口探测和窗口截屏路径。 |
| US002 自定义区域截屏 | 通过 | 支持自由框选、可视化选区、Esc/取消、像素级坐标映射；自动测试覆盖四方向拖拽、半像素边界和真实像素尺寸。 |
| US003 基础图片编辑 | 通过 | 已支持画笔、形状、箭头、文字、马赛克、保存、复制，并新增 Redo；撤销/重做走历史快照。 |
| US004 全屏/区域视频录制 | 通过 | 已新增独立全屏录制入口，区域录制和全屏录制均通过 smoke test；录制文件保持实际尺寸。 |
| US005 窗口追踪录制 | 通过 | 窗口录制使用 `SCContentFilter(desktopIndependentWindow:)`，边框用窗口 ID 追踪位置；窗口录制 smoke test 通过。停止录制路径已加固，能容忍系统流提前停止和首帧延迟。 |
| US006 基础长页面截屏 | 通过 | 支持选区后自动滚动、多帧采集和拼接；已从固定裁剪升级为重叠匹配拼接，并通过真实滚动窗口 smoke test。 |
| US007 浏览器/PDF/Word 全场景长截图 | 通过 | 已加入前台应用识别，分别识别浏览器、Preview/PDF、Word，并按场景调整滚动比例和重叠匹配；新增真实滚动拼接 smoke test，且修复 Retina 下拼接图宽高被放大的问题。 |
| US008 延时自定义截屏 | 通过 | 支持 3/5/10 秒和自定义延时，倒计时浮窗可取消，结束后自动全屏截图。 |
| US009 离线中英文 OCR | 通过 | 编辑器新增 OCR 按钮，使用 macOS Vision `VNRecognizeTextRequest`，配置 `zh-Hans` 和 `en-US`，结果可一键复制。 |
| US010 双音轨音频录制 | 通过 | 设置中新增系统音和麦克风独立开关；系统音走 ScreenCaptureKit audio output，麦克风走 AVFoundation audio capture，并写入同一个 mp4。音频 smoke test 已开启两个开关、播放系统声音并验证输出 mp4 含 `2` 条音频轨。 |
| US011 截图历史记录 10 条 | 通过 | 已新增本地历史存储，固定最近 10 条；菜单栏有历史入口；历史面板支持预览、重新编辑、复制、另存为、单条删除。 |
| US012 绘图标注全面升级 | 通过 | 已补 Redo、橡皮擦、序号标记、取色器、高斯模糊；已有画笔粗细/颜色/透明度、箭头、矩形/圆/椭圆、文字、马赛克。 |
| US013 基础体验适配优化 | 通过 | 明暗模式颜色、全分辨率截图/录屏、截图自动复制开关、编辑/选区资源释放均已覆盖；自动测试和 smoke test 通过。 |
| US014 顶部 SnapMark 浮窗可拖动 | 通过 | 顶部控件支持点击菜单、拖动、记忆位置、可见范围限制；自动测试覆盖。 |

## 剩余建议人工复核的点

- US007：自动 smoke 已验证真实滚动窗口拼接；浏览器、PDF、Word 的识别和滚动参数已实现。不同第三方应用滚动行为仍可能有差异，建议发布前用目标 Office/浏览器样本文档各跑一次人工视觉复核。
- US010：自动 smoke 已验证双音轨写入；建议发布前人工试听一次系统音和麦克风混录的音量比例。

# SnapMark V1 Full Feature 0626 视频制作方案

目标：制作一条 30-90 秒短视频，用于视频号和 YouTube 发布，展示 SnapMark 从开发到 V1 Full Feature 发布的完整过程。

推荐主版本：60 秒  
备选版本：30 秒快速版、90 秒完整版  
推荐画幅：YouTube 横版 `16:9 1920x1080`；视频号可用同内容裁切为 `9:16 1080x1920`

## 1. 核心叙事

一句话主题：

> 从一个状态栏里的截图入口，到完整的截图、标注、保存、共享工具。

视频气质：

- 开发过程 + 产品发布结合
- 干净、克制、偏工程感
- 蓝色 SnapMark 品牌色作为主视觉
- 节奏轻快，不讲太多代码细节，重点讲“问题、迭代、结果”

## 2. 60 秒主版本结构

| 时间 | 画面 | 旁白 / 字幕 | IMAGE2 输入图 | IMAGE2 动态提示 |
| --- | --- | --- | --- | --- |
| 0-5s | SnapMark 图标、最终发布标题 | “这是 SnapMark V1，一个 macOS 截图标注工具。” | `Docs/Images/final-ui/09-final-ui-map.png` | Slow cinematic push-in on a clean macOS product UI map, blue accent, crisp interface, subtle parallax, no hand, no extra text. |
| 5-11s | 状态栏菜单 | “入口放在状态栏：区域截图、全屏截图、设置和 About。” | `Docs/Images/final-ui/01-status-menu-annotated.png` | Smooth zoom toward the blue S menu bar icon, then pan down across the menu items, UI remains sharp and readable. |
| 11-18s | 截图选择 | “截图选择支持拖拽区域、点击窗口，也支持空白处单击全屏。” | `Docs/Images/final-ui/02-capture-selection-annotated.png` | Cursor-like camera path from selection rectangle to magnifier to info bubble, light motion lines, no new UI elements. |
| 18-29s | 编辑窗口主工具栏 | “真正花时间的是编辑器：箭头、形状、文字、马赛克、放大镜、画笔和手形。” | `Docs/Images/final-ui/03-editor-window-annotated.png` | Slow horizontal pan across toolbar icons, highlight multi-mode buttons with gentle glow, crisp macOS window style. |
| 29-38s | 多模式工具细节 | “一个按钮不只一种功能：箭头 3 模式，形状 3 模式，马赛克 2 模式，Pen 支持 S/M/L。” | `Docs/Images/final-ui/03-editor-window-annotated.png` | Animated callout focus on arrow, shape, mosaic, pen, hand buttons, gentle zoom between numbered labels. |
| 38-45s | 颜色面板与 zoom | “颜色改成轻量色盘；缩放支持 1:1、Best Fit 和 Fit In，并自动去重。” | `Docs/Images/final-ui/04-color-picker-annotated.png` | Push in to 8x8 color palette and Hex field, then quick crossfade to zoom info area, minimal motion. |
| 45-52s | 设置、文字、About | “设置支持快捷键、目录和语言；About 也加入了介绍和联系作者。” | `Docs/Images/final-ui/05-settings-window-annotated.png`, `06-text-dialog-annotated.png`, `07-about-dialog-annotated.png` | Clean three-panel montage, each panel slides in gently, no distortion, keep labels readable. |
| 52-57s | 共享与发布包 | “最后，打包成 DMG，支持 AirDrop、Mail 和第三方下载。” | `Docs/Images/final-ui/08-share-panel-annotated.png` | Camera push from share panel icons to a floating DMG package card, modern product-launch feel. |
| 57-60s | 结尾 CTA | “SnapMark V1 Full Feature 0626，已经可以下载。” | `Docs/Images/final-ui/09-final-ui-map.png` | Fade to product title and download call-to-action, clean blue-white background, no extra logos. |

## 3. 30 秒快速版

| 时间 | 内容 |
| --- | --- |
| 0-3s | SnapMark V1 标题和图标 |
| 3-8s | 状态栏菜单和截图选择 |
| 8-18s | 编辑器工具栏和多模式按钮 |
| 18-23s | 色盘、缩放、文字弹窗 |
| 23-27s | 共享、DMG、GitHub tag |
| 27-30s | 下载 CTA |

一句话脚本：

> SnapMark V1：从状态栏快速截图，到多模式标注、Best Fit/Fit In 缩放、轻量色盘、自动保存和系统共享。V1 Full Feature 0626 已发布。

## 4. 90 秒完整版

60 秒主线基础上增加：

- 5 秒：开发迭代过程，展示“工具栏全 icon 化、tooltip 详细化、代码拆分”。
- 8 秒：编辑器边界问题修复，如箭头水平拖拽、越界 clamp、Delete 删除。
- 7 秒：构建和测试，展示 `45 functional tests passed`、DMG、SHA256。
- 10 秒：未来规划，AI 隐私打码、OCR、长截图、录屏等。

## 5. 中文旁白稿（60 秒）

```text
这是 SnapMark V1，一个 macOS 状态栏截图标注工具。

入口很轻：点一下蓝色 S，或者用全局快捷键，就能开始截图。

截图选择支持三种方式：拖拽区域、点击窗口，或者空白处单击全屏。放大镜和像素提示会帮你对齐边界。

真正复杂的是编辑器。我们把工具栏全部改成 icon，并让一个按钮承载多个模式：箭头有三种，形状有三种，马赛克有无边框两种，Pen 支持 S、M、L。

缩放也重新做了：1:1、Best Fit、Fit In 会自动去掉重复比例；颜色面板变成轻量 8x8 色盘。

设置支持快捷键、保存目录、语言和开机启动。About 里加入了应用介绍和联系作者。

最后，截图可以复制、保存，也可以用系统共享发送到 AirDrop 或 Mail。

SnapMark V1 Full Feature 0626，已经打包成 DMG，可以下载试用。
```

## 6. 英文字幕稿（60 秒）

```text
This is SnapMark V1, a macOS screenshot annotation tool that lives in the menu bar.

Click the blue S icon, or use a global shortcut, to start capturing.

Capture a region, click a window, or click empty space for full screen. A pixel lens and size hint help align the shot.

The editor is the core: every toolbar item is icon-based, and several buttons carry multiple modes.

Arrows have three styles. Shapes support rectangle, circle, and ellipse. Mosaic has border and no-border modes. Pen supports S, M, and L widths.

Zoom now cycles through non-duplicate 1:1, Best Fit, and Fit In. Color picking uses a compact 8x8 palette.

Settings cover shortcuts, save folder, language, and launch at login. About includes the app description and contact email.

Copy, save, or share through macOS Share to AirDrop and Mail.

SnapMark V1 Full Feature 0626 is packaged as a DMG and ready to download.
```

## 7. IMAGE2 通用提示词模板

横版 16:9：

```text
Create a clean macOS product-demo motion shot from the provided UI image.
Keep all UI text sharp and readable. Use subtle camera push-in, gentle parallax, and blue accent highlights.
No hands, no people, no extra UI, no invented buttons, no distorted text.
Style: polished indie macOS utility launch video, crisp, minimal, professional.
Duration: 4-8 seconds. Aspect ratio: 16:9.
```

竖版 9:16：

```text
Create a vertical social-video motion shot from the provided UI image.
Focus on the central UI element, crop safely, keep text readable, add subtle blue highlight motion.
No hands, no people, no extra UI, no distorted text.
Style: clean macOS product launch, minimal, crisp, professional.
Duration: 4-8 seconds. Aspect ratio: 9:16.
```

负向提示：

```text
blurry text, fake app UI, extra windows, hands, people, distorted icons, warped screenshots, overexposed glow, heavy camera shake, busy background, random logos
```

## 8. 发布标题与简介

YouTube 标题：

```text
SnapMark V1 Full Feature 0626 - macOS Screenshot Annotation Tool
```

视频号标题：

```text
SnapMark V1：一个状态栏里的 macOS 截图标注工具
```

简介：

```text
SnapMark V1 Full Feature 0626 已完成：区域截图、窗口截图、全屏截图、箭头/形状/文字/马赛克/放大镜/Pen/手形标注、Best Fit/Fit In 缩放、轻量色盘、自动保存、系统共享和 DMG 分发。
```

标签：

```text
SnapMark, macOS, screenshot, annotation, Swift, AppKit, indie app, productivity tool, screen capture
```

## 9. 交付建议

- 先用本文档的 60 秒结构生成 IMAGE2 动态镜头。
- 每个镜头导出 4-8 秒视频片段。
- 用剪辑软件按时间线拼接，加入中文旁白和英文字幕。
- 视频号建议同时导出竖版；YouTube 主频道使用横版，Shorts 可使用竖版。
- 如使用平台音乐，音量保持在旁白下方，避免影响功能说明。

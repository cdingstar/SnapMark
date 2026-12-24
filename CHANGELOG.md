# SnapMark 版本记录 / Release history

## [1.154.1224](https://github.com/cdingstar/SnapMark/releases/tag/v1.154.1224) · 2026-12-24

### 中文

从上一个 GitHub 版本 `1.45.0626` 升级后，可以在菜单栏录屏、截取滚动网页、置顶截图，还能从截图中提取文字并按需翻译。

- **截图与编辑**　支持延时截图，可从历史记录中重新打开最近 10 张截图。在全屏应用中截图时，编辑器留在所选屏幕和当前空间。在普通桌面截图后，编辑器直接获得键盘焦点。改进了快捷键冲突提示、文字粘贴和手形选区的像素对齐。
- **长截图与贴图**　选择浏览器窗口后自动滚动、匹配重叠区域并拼成长图。用 Pin 把带标注的截图置顶，跨桌面拖动和缩放。画布可以从四边或四角裁剪、扩展。
- **录屏声音**　区域、窗口和全屏录制默认开启系统音和麦克风，沿用已保存的设置。两路声音混为一条 AAC 音轨。单击悬浮栏的声音按钮切换麦克风，双击同时切换两路录音和支持静音的扬声器。若已开启麦克风但尚未获准，视频继续录制，两路声音均静音。
- **文字识别与翻译**　macOS Vision 在本机识别中英文。只有点击翻译或按 `⌘T` 时，才会把识别出的文字发给 MyMemory。翻译失败会保留原文，可以重试。
- **剪贴板**　从同一张图生成并核对 PNG 和 TIFF。自动复制截图后，如果剪贴板在约 400 毫秒内回到原内容或已知旧截图，SnapMark 最多恢复一次最新截图。新复制的其他文字或图片会保留。
- **本地日志**　在菜单栏选择「打开日志文件夹」可查看每次启动的操作记录。排查粘贴问题时，日志包含图片摘要和可观测到的 `⌘V` 操作对应的前台应用标识，不保存截图像素、剪贴板正文或 OCR 原文。

### English

Since the previous GitHub version, `1.45.0626`, SnapMark has added screen recording, scrolling web captures, pinned screenshots and text recognition with optional translation.

- **Capture and editing** — Set a capture timer or reopen any of the last 10 screenshots. The editor stays on the selected display and in the current full-screen Space. On a regular desktop, it opens with keyboard focus. Shortcut conflict prompts, text pasting and pixel alignment for Hand selections have also improved.
- **Scrolling and pinning** — Select a browser window to scroll and stitch overlapping frames. Pin an annotated screenshot above other windows, move it across Spaces or resize it. Drag any canvas edge or corner to crop or expand the image.
- **Recording audio** — Region, window and full-screen recordings default to system audio and microphone input and respect saved preferences. Both sources mix into one AAC track. Click the audio button to toggle the mic. Double-click to toggle both sources and speaker mute on supported devices. With the mic enabled but permission unavailable, video continues with both sources muted.
- **OCR and translation** — Apple Vision recognizes Chinese and English on your Mac. Only clicking Translate or pressing `⌘T` sends the recognized text to MyMemory. If translation fails, the original text stays available for retry.
- **Clipboard** — SnapMark writes and verifies PNG and TIFF from the same image. If the clipboard reverts to its prior contents or a known older capture within about 400 ms of an automatic copy, SnapMark restores the latest capture once at most. It leaves unrelated new text and images in place.
- **Local logs** — Open the logs folder from the menu bar to inspect each session. Clipboard diagnostics include image hashes and the foreground app identifier for observed `⌘V` shortcuts. The logs omit screenshot pixels, clipboard text and OCR text.

## 历次构建 / Build milestones

下表按构建日期列出主要版本，包括两次 GitHub 发布之间的本地构建。

Dates refer to builds. The table includes local milestones between GitHub releases.

| 版本 / Version | 构建日期 / Built | 中文 | English |
| --- | --- | --- | --- |
| [1.154.1224](https://github.com/cdingstar/SnapMark/releases/tag/v1.154.1224) | 2026-12-24 | 使用 1.153.1221 的应用代码重新构建并签名，同步下载包和双语版本记录。 | Rebuilt and signed the 1.153.1221 app code, refreshed the download and published bilingual release notes. |
| [1.153.1221](https://github.com/cdingstar/SnapMark/commit/3707bff3b275e9fa9c38166857e39ddb670bf32a) | 2026-12-21 | 增加中英互译、录屏混音和悬浮栏声音控制，改进全屏截图、选区、快捷键与剪贴板恢复。 | Added Chinese–English translation, audio mixing and live recording controls. Improved full-screen capture, selections, shortcuts and clipboard recovery. |
| 1.132.0902 | 2026-09-02 | 新增按启动会话分段的本地操作日志，修复测试图片写入下载目录的问题。 | Added rotating session logs and kept OCR test images out of Downloads. |
| [1.129.0828](https://github.com/cdingstar/SnapMark/commit/ac1a075ca690179196f2125a5e48d3ad20a522dd) | 2026-08-28 | 增加 Pin 贴图、画布裁剪与扩展、整图移动和选区复制。修复 OCR 弹窗阻塞和窄窗口工具栏问题。 | Added pins, canvas cropping and expansion, whole-image movement and selection copying. Fixed blocking OCR dialogs and toolbar overflow. |
| [1.104.0724](https://github.com/cdingstar/SnapMark/commit/40db7d577d9f088685a0b6d38869c31cb7535e31) | 2026-07-24 | 增加延时截图、截图历史、离线 OCR、全屏录制和双音源采集，改进网页拼接。 | Added timed capture, history, on-device OCR, full-screen recording and two audio sources. Improved web page stitching. |
| [1.75.0721](https://github.com/cdingstar/SnapMark/commit/48430f5cd7b4021d8edcdfb88121f20cc710a4ef) | 2026-07-21 | 首次支持区域和窗口录制、录制边框、Esc 停止及滚动截图。 | Introduced region and window recording, a recording outline, Esc to stop and scrolling captures. |
| [1.45.0626](https://github.com/cdingstar/SnapMark/tree/v1-full-feature-0626) | 2026-06-26 | 首个 GitHub 标签，包含窗口截图、标注变换、画笔、缩放、PNG 导出和系统分享。 | First GitHub tag with window capture, annotation transforms, pen tools, zoom, PNG export and system sharing. |
| [1.1.0625](https://github.com/cdingstar/SnapMark/commit/3a7ada0ae8df45b8c1f3384073423cdab22eeec8) | 2026-06-25 | 初版支持区域和全屏截图、基础标注、自动保存及拖拽导出。 | Initial build with region and full-screen captures, basic markup, automatic saving and drag export. |

[查看完整代码变更 / Compare all changes](https://github.com/cdingstar/SnapMark/compare/v1-full-feature-0626...v1.154.1224)

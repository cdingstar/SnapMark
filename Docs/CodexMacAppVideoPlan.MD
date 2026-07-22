# 用 Codex 生成 macOS App：短视频结构

目标：把 SnapMark 的开发过程做成一条 60-90 秒参考视频，让别人看到“如何把一个想法，通过和 Codex 对话，逐步生成一个可发布的 macOS 应用程序”。

推荐标题：

```text
我用 Codex 从 0 到 1 做了一个 macOS 截图标注工具
```

推荐时长：75 秒  
横版：YouTube `1920x1080`  
竖版：视频号 / Shorts `1080x1920`

## 核心叙事

这不是单纯的产品功能宣传，而是一个开发过程复盘：

1. 先提出清晰想法。
2. 让 Codex 读项目、拆任务、改代码。
3. 通过持续对话补功能、修 bug、优化体验。
4. 每轮都编译、测试、截图、生成文档。
5. 最后打包 DMG、打 tag、生成下载链接。

## 75 秒分镜

| 时间 | 画面 | 核心字幕 |
| --- | --- | --- |
| 0-6s | 标题 + SnapMark 最终 UI Map | “一个想法，如何变成一个 macOS App？” |
| 6-14s | 对话卡片：提出初始目标 | “先说清楚目标：我要一个截图后可标注的 macOS 工具。” |
| 14-23s | Codex 工作流卡片：读代码、找入口、列任务 | “不要直接让 AI 瞎写；先让它读代码、理解结构。” |
| 23-34s | 截图选择 + 编辑器 | “功能按轮次推进：截图、窗口捕获、编辑器、工具栏。” |
| 34-45s | 多模式按钮和 bug 修复 | “每一轮反馈越具体，结果越接近真实产品。” |
| 45-55s | 测试通过画面 | “关键是验证：编译、功能测试、截图检查。” |
| 55-65s | 文档和标注图 | “让 Codex 同步整理需求文档和 UI 标注图。” |
| 65-73s | DMG、Git tag、下载链接 | “最后打包、check-in、打 tag，变成别人能下载的版本。” |
| 73-75s | 结尾 CTA | “这就是用 Codex 生成 macOS App 的一条可复用路径。” |

## 对话方法总结

视频里要强调的不是“让 Codex 一次性生成整个 app”，而是：

- 用自然语言描述产品目标和当前问题。
- 每次只推进一组相关功能。
- 要求 Codex 编译、运行测试、截图验证。
- UI 问题用具体反馈描述，例如按钮状态、模式循环、tooltip、缩放逻辑。
- bug 要描述触发路径和预期行为。
- 最后让 Codex 生成需求文档、截图标注、安装包、tag 和下载链接。

## 60 秒中文旁白稿

```text
这是 SnapMark，一个 macOS 状态栏截图标注工具。

它不是一开始就完整存在的，而是通过一轮轮和 Codex 对话做出来的。

第一步不是让 AI 直接写代码，而是先把目标说清楚：我要一个截图后能标注、保存、共享的 Mac 应用。

接下来，让 Codex 读代码、找入口、拆任务，然后一轮一轮实现：截图选择、窗口捕获、编辑器、工具栏、颜色、缩放和系统共享。

每一轮反馈都要具体。比如：这个按钮需要三种模式；Fit In 必须让宽或高至少一边贴近窗口；拖拽超过边界也要继续响应。

Codex 的价值不只是写代码，还包括编译、测试、查 bug、重构、生成文档和标注截图。

最后，它把 app 打成 DMG，check-in 到 GitHub，打上 V1 Full Feature 0626 的 tag，生成第三方可以下载的链接。

这就是用 Codex 生成一个 macOS App 的实际路径：清楚表达、持续反馈、每轮验证、最后发布。
```

## IMAGE2 版本提示词

通用风格：

```text
Create a polished tutorial-style product development video shot from the provided UI image.
The story is about building a macOS app with Codex through iterative conversation.
Use subtle camera movement, clean blue-white palette, crisp text cards, macOS UI aesthetics, and gentle parallax.
Keep all UI text readable. Do not invent unrelated UI. No people, no hands, no fake logos.
```

对话卡片镜头：

```text
Animate a clean chat-style development conversation card.
Show a user request card and a Codex action card as abstract UI panels.
Use smooth slide-in motion, blue highlight accents, and minimal code snippets in the background.
Keep text readable and professional.
```

构建发布镜头：

```text
Animate a macOS app release moment: passing tests, DMG package, GitHub tag, and download link.
Use clean product-launch motion, subtle glow around the DMG, and a calm technical style.
No excessive effects.
```

负向提示：

```text
blurry text, random code, fake app names, distorted macOS windows, hands, people, neon overload, shaky camera, unreadable subtitles
```

## 发布文案

视频号标题：

```text
我用 Codex 做了一个 macOS 截图标注工具
```

YouTube 标题：

```text
Building a macOS App with Codex: From Idea to DMG
```

简介：

```text
这个视频记录了 SnapMark 从想法到 V1 Full Feature 发布的过程：如何和 Codex 对话、实现功能、修 bug、做测试、生成文档、打包 DMG，并发布到 GitHub。
```

标签：

```text
Codex, macOS, Swift, AppKit, AI coding, indie app, screenshot tool, developer workflow, build in public
```

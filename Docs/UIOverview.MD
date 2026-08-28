# SnapMark UI Overview

![SnapMark UI Overview](Images/snapmark-ui-overview.png)

本页是 SnapMark 当前 UI 的标注截图索引。完整需求说明见 [FinalRequirements.MD](FinalRequirements.MD)。

## 状态栏菜单

![状态栏菜单](Images/final-ui/01-status-menu-annotated.png)

- 状态栏蓝色 `S` 图标打开菜单。
- 菜单提供区域截图、全屏截图、打开自动保存文件夹、设置、关于和退出。
- About 入口显示版本信息，并在弹窗中提供 Mailto 和“联系作者”按钮。

## 截图选择

![截图选择](Images/final-ui/02-capture-selection-annotated.png)

- 支持拖拽区域截图、窗口悬停单击截图、空白单击全屏截图。
- 支持 5x 像素放大镜。
- 支持 Esc 或 Command+Q 退出截图模式。

## 编辑窗口

![编辑窗口](Images/final-ui/03-editor-window-annotated.png)

- `ZoomInfoSliderView` 在同一行左侧显示缩放和模式，右侧显示 pixel 尺寸。
- Fit 按钮循环 `1:1`、`Best Fit`、`Fit In`，并排除重复实际比例。
- 工具栏使用 icon：箭头、形状、文字、马赛克、放大镜、Pen、手形、颜色，以及撤销、重做、OCR、取色、删除、复制、保存、拖拽复制、Pin 贴图、共享。
- 缩放、标注工具、颜色组全部靠左排列并用分隔条分组；只有最后的“操作”组靠右。
- 默认窗口完整显示全部工具；当窗口缩小到无法展示右侧操作组时，macOS 工具栏最右侧显示 `>>` 溢出入口，其下拉子菜单保留全部操作。
- 多模式按钮会在 tooltip 中显示当前模式和可切换模式。

## Pin 贴图

- 点击编辑器操作栏的 Pin 按钮，会把带当前标注的最终图片置顶贴在屏幕上。
- Pin 后贴图保持编辑器窗口原来的位置和大小；贴图成为当前窗口后可用 `Command+W` 关闭。
- 贴图可拖动、从边缘等比缩放，可同时保留多张，并可跨 Space/全屏显示。
- 鼠标移入时显示关闭按钮；右键菜单可复制图片或关闭贴图。

## 颜色选择面板

![颜色选择面板](Images/final-ui/04-color-picker-annotated.png)

- 左侧循环红、白、蓝、黑。
- 右侧箭头打开轻量单页色盘。
- 支持 8x8 标准色盘、Hex 和透明度。

## 设置窗口

![设置窗口](Images/final-ui/05-settings-window-annotated.png)

- 支持快捷键、保存目录、语言、开机启动。
- 语言默认跟随系统，支持简体中文和 English。
- 快捷键录制使用事务逻辑，冲突或取消会恢复旧快捷键。

## 文字标注弹窗

![文字标注弹窗](Images/final-ui/06-text-dialog-annotated.png)

- 支持多行文字、颜色、字号和实时预览。
- 双击已有文字可重新编辑。
- 文字可选中后移动、缩放和删除。

## 关于窗口

![关于窗口](Images/final-ui/07-about-dialog-annotated.png)

- 显示版本、构建时间、一句话 app 介绍和 `Mailto: cdingstar@gmail.com`。
- “联系作者”按钮会打开系统默认邮件客户端。

## 共享

![系统共享](Images/final-ui/08-share-panel-annotated.png)

- 共享按钮把渲染后的图片直接交给 macOS `NSSharingServicePicker`，可发送到 AirDrop、Mail，以及本机已安装并启用的微信、豆包等图片分享扩展。
- “编辑 → 复制”支持 Command+C；普通状态复制整张截图，Hand 选择模式复制当前选区。
- “编辑 → 粘贴”支持 Command+V；整图尺寸与画布相同时不会覆盖，小图片会作为可撤销贴片放到画布左上角并自动选中。
- 撤销、重做、取色、复制、粘贴、保存和打开分享等操作会显示约 2.4 秒的轻量提示。
- Delete 会先确认，再将当前截图及其编辑自动保存文件移到废纸篓、同步移除对应历史缓存并关闭编辑器；它不替代选中标注时的 Delete/Backspace。

## 文档截图

- 总览图：`Docs/Images/snapmark-ui-overview.png`
- 独立标注截图目录：`Docs/Images/final-ui/`

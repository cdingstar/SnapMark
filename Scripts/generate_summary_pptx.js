// SnapMark 项目总结 PPT 生成脚本（基于 Docs/ProjectPresentationOutline-项目总结版.md，18 页）
// 运行: NODE_PATH=/Users/cding/.workbuddy/binaries/node/workspace/node_modules node Scripts/generate_summary_pptx.js
const path = require("path");
const pptxgen = require("pptxgenjs");

const ROOT = path.resolve(__dirname, "..");
const IMG = path.join(ROOT, "Docs", "Images");
const ICON = path.join(ROOT, "Resources", "SnapMarkIcon-1024.png");
const OUT = path.join(ROOT, "Docs", "SnapMark_项目总结.pptx");

// ---- Palette: SnapMark Blue ----
const NAVY = "0B2447";      // dark bg (cover/closing)
const BLUE = "0A84FF";      // brand accent
const ICE = "D6E8FF";       // light blue text on dark
const BG = "F5F8FC";        // light slide bg
const CARD = "FFFFFF";
const BORDER = "D9E4F2";
const TEXT = "1B2A41";
const MUTED = "5A6B85";
const FONT = "PingFang SC";

const PW = 13.333, PH = 7.5;

const p = new pptxgen();
p.layout = "LAYOUT_WIDE";
p.author = "CD";
p.title = "SnapMark 项目总结";

const mkShadow = () => ({ type: "outer", color: "0B2447", blur: 8, offset: 2, angle: 90, opacity: 0.10 });

let pageNo = 0;
const TOTAL = 19;

function baseSlide(bg = BG) {
  const s = p.addSlide();
  s.background = { color: bg };
  pageNo += 1;
  return s;
}

function footer(s, dark = false) {
  s.addText(`SnapMark 项目总结 · ${pageNo} / ${TOTAL}`, {
    x: PW - 3.4, y: PH - 0.38, w: 3.0, h: 0.28, margin: 0,
    fontFace: FONT, fontSize: 9, color: dark ? "6E86AD" : "9AA9BF", align: "right",
  });
}

// section title with small blue square marker (no underline accent)
function title(s, zh, sub) {
  s.addShape(p.shapes.RECTANGLE, { x: 0.6, y: 0.46, w: 0.16, h: 0.42, fill: { color: BLUE } });
  s.addText(zh, { x: 0.92, y: 0.34, w: 11.6, h: 0.62, margin: 0, fontFace: FONT, fontSize: 28, bold: true, color: TEXT, valign: "middle" });
  if (sub) s.addText(sub, { x: 0.92, y: 0.98, w: 11.6, h: 0.34, margin: 0, fontFace: FONT, fontSize: 12.5, color: MUTED });
}

function card(s, x, y, w, h) {
  s.addShape(p.shapes.RECTANGLE, { x, y, w, h, fill: { color: CARD }, line: { color: BORDER, width: 1 }, shadow: mkShadow() });
}

// image inside white framed card, contain fit. ratio = w/h of source
function imgCard(s, file, x, y, w, h, ratio, caption) {
  card(s, x, y, w, h);
  const pad = 0.09;
  const capH = caption ? 0.30 : 0;
  const aw = w - pad * 2, ah = h - pad * 2 - capH;
  let iw = aw, ih = iw / ratio;
  if (ih > ah) { ih = ah; iw = ih * ratio; }
  const ix = x + (w - iw) / 2, iy = y + pad + (ah - ih) / 2;
  s.addImage({ path: file, x: ix, y: iy, w: iw, h: ih });
  if (caption) {
    s.addText(caption, { x: x + 0.1, y: y + h - capH - 0.02, w: w - 0.2, h: capH, margin: 0, fontFace: FONT, fontSize: 10.5, color: MUTED, align: "center", valign: "middle" });
  }
}

function circleBadge(s, x, y, d, label, bg = BLUE, fg = "FFFFFF", fs = 13) {
  s.addShape(p.shapes.OVAL, { x, y, w: d, h: d, fill: { color: bg } });
  s.addText(label, { x, y: y - 0.01, w: d, h: d, margin: 0, fontFace: FONT, fontSize: fs, bold: true, color: fg, align: "center", valign: "middle" });
}

function bullets(s, items, x, y, w, h, fs = 12.5) {
  s.addText(
    items.map((t, i) => ({ text: t, options: { bullet: { code: "2022", indent: 12 }, breakLine: i < items.length - 1, paraSpaceAfter: 7 } })),
    { x, y, w, h, margin: 0, fontFace: FONT, fontSize: fs, color: TEXT, valign: "top" }
  );
}

const R = { wide: 1.6, editor: 1700 / 1220, map: 1.5 }; // image ratios

// ============ S1 封面 ============
{
  const s = baseSlide(NAVY);
  s.addShape(p.shapes.RECTANGLE, { x: 0, y: PH - 0.14, w: PW, h: 0.14, fill: { color: BLUE } });
  s.addImage({ path: ICON, x: (PW - 1.15) / 2, y: 1.0, w: 1.15, h: 1.15 });
  s.addText("SnapMark", { x: 0, y: 2.35, w: PW, h: 1.0, margin: 0, fontFace: FONT, fontSize: 54, bold: true, color: "FFFFFF", align: "center" });
  s.addText("原生、轻量、隐私优先的 macOS 截图与录屏效率工具", { x: 0, y: 3.5, w: PW, h: 0.5, margin: 0, fontFace: FONT, fontSize: 20, color: ICE, align: "center" });
  s.addText("Swift + AppKit  ·  版本 1.124.0801  ·  67+ 项自动化测试全部通过", { x: 0, y: 4.25, w: PW, h: 0.4, margin: 0, fontFace: FONT, fontSize: 13, color: "8FB3E8", align: "center" });
  s.addText("项目总结汇报  ·  汇报人：CD  ·  2026-08", { x: 0, y: 6.3, w: PW, h: 0.4, margin: 0, fontFace: FONT, fontSize: 12, color: "6E86AD", align: "center" });
}

// ============ S2 项目背景 ============
{
  const s = baseSlide();
  title(s, "项目背景：一个截图任务，往往需要多个工具", "为什么要做 SnapMark");
  const pains = [
    ["工具割裂", "系统截图只能捕获画面，标注、OCR、贴图、分享都要切换应用"],
    ["长内容难截", "长网页、PDF、Word 文档难以一次完整截取"],
    ["录屏复杂", "教程与演示录制需要同时处理画面、系统音和麦克风"],
    ["隐私与重量", "云端 OCR 需上传图片；重型截图软件启动慢、路径长"],
  ];
  const cw = 2.98, gap = 0.22, x0 = (PW - cw * 4 - gap * 3) / 2, y0 = 1.7, ch = 2.75;
  pains.forEach(([h, d], i) => {
    const x = x0 + i * (cw + gap);
    card(s, x, y0, cw, ch);
    circleBadge(s, x + 0.28, y0 + 0.3, 0.52, String(i + 1));
    s.addText(h, { x: x + 0.28, y: y0 + 0.98, w: cw - 0.56, h: 0.4, margin: 0, fontFace: FONT, fontSize: 16, bold: true, color: TEXT });
    s.addText(d, { x: x + 0.28, y: y0 + 1.42, w: cw - 0.56, h: 1.2, margin: 0, fontFace: FONT, fontSize: 11.5, color: MUTED, valign: "top" });
  });
  s.addShape(p.shapes.RECTANGLE, { x: x0, y: 5.0, w: cw * 4 + gap * 3, h: 0.85, fill: { color: BLUE } });
  s.addText("结论：用户需要的不是一个截图按钮，而是一条从捕获到交付的完整工作流。", {
    x: x0 + 0.3, y: 5.0, w: cw * 4 + gap * 3 - 0.6, h: 0.85, margin: 0, fontFace: FONT, fontSize: 15, bold: true, color: "FFFFFF", valign: "middle",
  });
  footer(s);
}

// ============ S3 项目整体说明 ============
{
  const s = baseSlide();
  title(s, "项目整体说明：SnapMark 是什么", "macOS 原生状态栏截图、长截图、录屏与图片标注效率工具");
  const steps = [
    ["快速启动", "菜单栏蓝色 S 图标 / 全局快捷键 ⌃⌘A"],
    ["捕获内容", "区域、窗口、全屏、延时、长截图、录屏"],
    ["编辑加工", "标注、马赛克、取色、OCR、贴片"],
    ["保存复用", "自动保存、历史记录、Pin 贴图"],
    ["对外交付", "复制、拖拽、保存、系统分享"],
  ];
  s.addText("完整工作流：五步闭环", { x: 0.6, y: 1.5, w: 5.6, h: 0.4, margin: 0, fontFace: FONT, fontSize: 15, bold: true, color: TEXT });
  steps.forEach(([h, d], i) => {
    const y = 2.0 + i * 1.02;
    circleBadge(s, 0.62, y, 0.44, String(i + 1));
    if (i < steps.length - 1) s.addShape(p.shapes.LINE, { x: 0.84, y: y + 0.44, w: 0, h: 0.58, line: { color: BORDER, width: 2 } });
    s.addText([
      { text: h + "  ", options: { bold: true, color: TEXT, fontSize: 14 } },
      { text: d, options: { color: MUTED, fontSize: 12 } },
    ], { x: 1.25, y: y - 0.04, w: 5.1, h: 0.9, margin: 0, fontFace: FONT, valign: "top" });
  });
  imgCard(s, path.join(IMG, "final-ui", "09-final-ui-map.png"), 6.7, 1.55, 6.05, 5.35, R.map, "SnapMark 主要界面总览");
  footer(s);
}

// ============ S4 核心能力① 截图 ============
{
  const s = baseSlide();
  title(s, "核心能力 ① 多场景截图", "兼顾速度与像素精度");
  bullets(s, [
    "区域截图：四方向拖拽结果一致，半像素修正，Retina 坐标校正",
    "窗口截图：悬停识别窗口边框，单击截取整窗",
    "全屏截图 / 延时截图（3s / 5s / 10s / 自定义，可取消）",
    "浏览器长截图：自动滚动拼接，适配 PDF / Word，自动判断到底",
    "5× 像素放大镜 + 真实像素尺寸提示",
    "快捷键冲突自动降级（A→S→Q）；缺权限时主动触发系统授权",
  ], 0.65, 1.75, 5.9, 4.6, 13);
  imgCard(s, path.join(IMG, "final-ui", "02-capture-selection-annotated.png"), 6.85, 1.6, 5.85, 5.3, R.wide, "截图选择层：拖拽框选 + 5× 放大镜 + 像素提示");
  footer(s);
}

// ============ S5 核心能力② 编辑器 ============
{
  const s = baseSlide();
  title(s, "核心能力 ② 标注编辑器", "截图后即可完成专业标注");
  imgCard(s, path.join(IMG, "final-ui", "03-editor-window-annotated.png"), 0.6, 1.6, 6.3, 5.3, R.editor, "标注编辑器：棋盘底画布 + 全图标工具栏");
  bullets(s, [
    "箭头（实心 / 凹口 / 直线）、形状（矩形 / 圆 / 椭圆）",
    "多行文字：字号、颜色、实时预览、双击二次编辑",
    "马赛克隐私遮挡、局部放大镜、Pen 画笔（S/M/L）",
    "Hand 手形：区域搬运贴片、Option 复制贴片",
    "颜色：快速色 + 8×8 色盘 + Hex + 透明度",
    "撤销 / 重做、取色器；缩放 1:1 / Best Fit / Fit In",
    "缩放只影响显示，不影响导出像素尺寸",
  ], 7.25, 1.75, 5.5, 4.9, 12.5);
  footer(s);
}

// ============ S6 核心能力③ OCR/Pin/历史/录屏 ============
{
  const s = baseSlide();
  title(s, "核心能力 ③ OCR、Pin、历史与录屏", "让截图继续发挥价值");
  const feats = [
    ["离线 OCR", "macOS Vision 框架，中英文混排识别，一键复制，图片不出本机"],
    ["Pin 贴图", "截图置顶悬浮，等比缩放、多张并存，跨 Space 保持可见"],
    ["截图历史", "本地持久化最近 10 条，支持预览、重新编辑、复制、另存"],
    ["录屏", "全屏 / 区域 / 窗口追踪三模式；系统音 + 麦克风双音轨封装同一 MP4"],
  ];
  const cw = 6.1, ch = 2.35, gx = 0.35, gy = 0.35, x0 = (PW - cw * 2 - gx) / 2, y0 = 1.7;
  feats.forEach(([h, d], i) => {
    const x = x0 + (i % 2) * (cw + gx), y = y0 + Math.floor(i / 2) * (ch + gy);
    card(s, x, y, cw, ch);
    circleBadge(s, x + 0.3, y + 0.3, 0.54, h[0], BLUE, "FFFFFF", 15);
    s.addText(h, { x: x + 1.02, y: y + 0.3, w: cw - 1.3, h: 0.54, margin: 0, fontFace: FONT, fontSize: 16.5, bold: true, color: TEXT, valign: "middle" });
    s.addText(d, { x: x + 0.32, y: y + 1.05, w: cw - 0.64, h: 1.15, margin: 0, fontFace: FONT, fontSize: 12, color: MUTED, valign: "top" });
  });
  footer(s);
}

// ============ S7 核心能力④ 保存与交付 ============
{
  const s = baseSlide();
  title(s, "核心能力 ④ 保存与交付", "终点不是生成文件，而是让内容进入下一步工作");
  bullets(s, [
    "原图自动保存（目录可配，默认 Downloads），编辑另存不覆盖原图",
    "⌘C 复制整图 / Hand 模式复制选区；⌘V 粘贴小图为可撤销贴片",
    "拖拽 PNG 直接拖到 Finder 或其他应用",
    "macOS 原生分享面板：AirDrop / Mail / Messages / 微信 / 豆包",
    "Delete 确认后移到废纸篓，并同步清理历史缓存",
  ], 0.65, 1.8, 5.9, 4.2, 13);
  imgCard(s, path.join(IMG, "final-ui", "08-share-panel-annotated.png"), 6.85, 1.6, 5.85, 5.3, R.wide, "macOS 系统分享面板");
  footer(s);
}

// ============ S8 产品截图① 捕获流程 ============
{
  const s = baseSlide();
  title(s, "产品截图 ① 捕获流程实拍", "从唤起到出图只需两次操作，每一步都有像素级反馈");
  imgCard(s, path.join(IMG, "final-ui", "01-status-menu-annotated.png"), 0.7, 1.65, 5.9, 4.5, R.wide, "状态栏入口：蓝色 S 图标与功能菜单");
  imgCard(s, path.join(IMG, "final-ui", "02-capture-selection-annotated.png"), 6.75, 1.65, 5.9, 4.5, R.wide, "截图选择层：框选、放大镜、像素尺寸提示");
  s.addShape(p.shapes.RECTANGLE, { x: 0.7, y: 6.35, w: 11.95, h: 0.62, fill: { color: "EAF3FF" } });
  s.addText("全局快捷键 ⌃⌘A 唤起 → 拖拽框选 → 自动保存并进入编辑器", { x: 1.0, y: 6.35, w: 11.4, h: 0.62, margin: 0, fontFace: FONT, fontSize: 13, bold: true, color: NAVY, valign: "middle" });
  footer(s);
}

// ============ S9 产品截图② 编辑与交付 ============
{
  const s = baseSlide();
  title(s, "产品截图 ② 编辑与交付实拍", "截图之后不用离开 SnapMark，标注、保存、分享一站完成");
  const imgs = [
    ["03-editor-window-annotated.png", "标注编辑器全景"],
    ["04-color-picker-annotated.png", "轻量色盘：8×8 + Hex + 透明度"],
    ["05-settings-window-annotated.png", "设置：快捷键 / 目录 / 语言"],
    ["08-share-panel-annotated.png", "系统分享面板"],
  ];
  const cw = 5.9, ch = 2.62, gx = 0.3, gy = 0.28, x0 = (PW - cw * 2 - gx) / 2, y0 = 1.6;
  imgs.forEach(([f, cap], i) => {
    const ratio = f.startsWith("03") ? R.editor : R.wide;
    imgCard(s, path.join(IMG, "final-ui", f), x0 + (i % 2) * (cw + gx), y0 + Math.floor(i / 2) * (ch + gy), cw, ch, ratio, cap);
  });
  footer(s);
}

// ============ S10 技术实现① 技术栈 ============
{
  const s = baseSlide();
  title(s, "技术实现 ① 技术栈与架构", "全原生技术选型，零云端依赖");
  const rows = [
    [{ text: "层面", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }, { text: "技术选型", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }, { text: "选择理由", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }],
    ["语言 / UI", "Swift + AppKit", "原生性能与交互，非 Electron 套壳"],
    ["屏幕捕获", "ScreenCaptureKit + CoreGraphics", "官方框架，窗口级过滤，Retina 支持"],
    ["音视频", "AVFoundation", "双音轨采集与 MP4 封装"],
    ["OCR", "macOS Vision", "系统级离线识别，零网络依赖"],
    ["分享 / 剪贴板", "NSSharingServicePicker / NSPasteboard", "原生面板，自动获得第三方扩展"],
    ["签名分发", "Apple Development + 固定 Bundle ID", "权限授权稳定，避免重复授权"],
  ];
  s.addTable(rows, { x: 0.6, y: 1.6, w: 7.3, colW: [1.5, 2.9, 2.9], fontFace: FONT, fontSize: 10.5, color: TEXT, border: { pt: 0.75, color: BORDER }, fill: { color: CARD }, rowH: 0.52, valign: "middle", margin: [3, 6, 3, 6] });
  card(s, 8.2, 1.6, 4.55, 5.3);
  s.addText("架构要点", { x: 8.5, y: 1.82, w: 4.0, h: 0.4, margin: 0, fontFace: FONT, fontSize: 15, bold: true, color: TEXT });
  bullets(s, [
    "59 个 Swift 源文件按模块拆分，Editor 单文件不超 500 行",
    "accessory / regular 动态切换：空闲不占 Dock，有窗口可 ⌘Tab 找回",
    "版本规则 1.<auto-minor>.<MMDD>，构建脚本自动递增",
    "固定安装路径 /Applications/SnapMark.app",
  ], 8.5, 2.35, 3.95, 4.3, 11.5);
  footer(s);
}

// ============ S11 技术实现② 难点与保障 ============
{
  const s = baseSlide();
  title(s, "技术实现 ② 关键难点与工程保障", "体验的稳定不是靠运气，而是靠测试和发布流程兜底");
  const hard = [
    ["像素可靠性", "Retina backing scale 坐标换算、半像素先取整再按像素 crop、四方向拖拽结果一致"],
    ["长截图拼接", "浏览器 / PDF / Word 分别调参，小步滚动 + 重叠匹配，自动判到底，鼠标移出隐藏"],
    ["录屏稳定性", "窗口追踪排除阴影、H.264 奇数尺寸补偶、首帧延迟 / 流中断 / writer 失败全部收口"],
    ["快捷键健壮性", "A→S→Q 冲突自动降级；注册成功但不触发时自动恢复 fallback"],
  ];
  const cw = 6.1, ch = 1.72, gx = 0.35, gy = 0.3, x0 = (PW - cw * 2 - gx) / 2, y0 = 1.62;
  hard.forEach(([h, d], i) => {
    const x = x0 + (i % 2) * (cw + gx), y = y0 + Math.floor(i / 2) * (ch + gy);
    card(s, x, y, cw, ch);
    s.addShape(p.shapes.RECTANGLE, { x, y, w: 0.09, h: ch, fill: { color: BLUE } });
    s.addText(h, { x: x + 0.3, y: y + 0.18, w: cw - 0.6, h: 0.4, margin: 0, fontFace: FONT, fontSize: 14.5, bold: true, color: TEXT });
    s.addText(d, { x: x + 0.3, y: y + 0.62, w: cw - 0.6, h: 1.0, margin: 0, fontFace: FONT, fontSize: 11, color: MUTED, valign: "top" });
  });
  const y2 = y0 + ch * 2 + gy + 0.25;
  s.addShape(p.shapes.RECTANGLE, { x: x0, y: y2, w: cw * 2 + gx, h: 1.05, fill: { color: NAVY } });
  s.addText([
    { text: "工程保障  ", options: { bold: true, fontSize: 14, color: "FFFFFF" } },
    { text: "67+ 项自动化功能测试 + AppKit smoke test ｜ build_app.sh 一键完成构建→签名→测试→安装→重启 ｜ 新功能必须补测试并全量回归通过才算完成", options: { fontSize: 12, color: ICE } },
  ], { x: x0 + 0.3, y: y2, w: cw * 2 + gx - 0.6, h: 1.05, margin: 0, fontFace: FONT, valign: "middle" });
  footer(s);
}

// ============ S12 成员介绍与分工 ============
{
  const s = baseSlide();
  title(s, "成员介绍与分工", "Vibe Coding：人定需求与验收，AI 协作实现");
  const rows = [
    [{ text: "成员", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }, { text: "角色", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }, { text: "分工", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }],
    ["CD（cding）", "产品负责人 / 架构决策", "需求定义、功能规划（P0/P1/P*）、验收标准、真实场景验证与视觉复核、发布决策"],
    ["AI 编程助手（CodeBuddy / Codex）", "主力开发", "Swift 代码实现、自动化测试编写、构建/签名/发布脚本维护、Bug 修复、文档整理"],
  ];
  s.addTable(rows, { x: 0.6, y: 1.65, w: 12.1, colW: [3.1, 2.6, 6.4], fontFace: FONT, fontSize: 11.5, color: TEXT, border: { pt: 0.75, color: BORDER }, fill: { color: CARD }, rowH: 0.85, valign: "middle", margin: [4, 8, 4, 8] });
  card(s, 0.6, 4.55, 12.1, 2.25);
  s.addText("协作模式亮点", { x: 0.9, y: 4.75, w: 4.0, h: 0.4, margin: 0, fontFace: FONT, fontSize: 15, bold: true, color: TEXT });
  bullets(s, [
    "需求文档先行：FinalRequirements / FeaturePlan / UserStories 多文档驱动",
    "按版本节奏持续迭代：0721 → 0801，共 124 个版本号段",
    "完成门禁：每个功能必须补测试、注册测试清单、全量回归、发布重启后才算完成",
  ], 0.9, 5.2, 11.5, 1.5, 12);
  footer(s);
}

// ============ S13 产品优点 ============
{
  const s = baseSlide();
  title(s, "产品优点", "四个核心卖点形成产品差异");
  const pros = [
    ["原生轻量", "Swift + AppKit 原生开发，菜单栏常驻，空闲物理内存约 15 MB，不占 Dock"],
    ["隐私优先", "截图、OCR、编辑、历史全部本机完成，零云端依赖，图片不上传"],
    ["完整闭环", "截图 → 标注 → OCR → Pin → 分享，一个应用覆盖全流程，无需切换工具"],
    ["像素可靠", "Retina / 半像素 / 坐标校正专门处理，67+ 项自动化测试持续保障"],
  ];
  const cw = 6.1, ch = 2.35, gx = 0.35, gy = 0.35, x0 = (PW - cw * 2 - gx) / 2, y0 = 1.7;
  pros.forEach(([h, d], i) => {
    const x = x0 + (i % 2) * (cw + gx), y = y0 + Math.floor(i / 2) * (ch + gy);
    card(s, x, y, cw, ch);
    circleBadge(s, x + 0.3, y + 0.3, 0.54, "✓", BLUE, "FFFFFF", 16);
    s.addText(h, { x: x + 1.02, y: y + 0.3, w: cw - 1.3, h: 0.54, margin: 0, fontFace: FONT, fontSize: 17, bold: true, color: TEXT, valign: "middle" });
    s.addText(d, { x: x + 0.32, y: y + 1.05, w: cw - 0.64, h: 1.15, margin: 0, fontFace: FONT, fontSize: 12, color: MUTED, valign: "top" });
  });
  footer(s);
}

// ============ S14 产品不足 ============
{
  const s = baseSlide();
  title(s, "产品不足与待改进点", "不足集中在跨平台、兼容性长尾、智能化三个方向");
  const cons = [
    ["平台与分发", ["仅支持 macOS，无 Windows / Linux / 移动端", "依赖屏幕录制等系统授权，首次使用有授权门槛"]],
    ["功能边界", ["长截图对第三方应用滚动行为存在兼容性差异", "不支持 GIF 导出；暂无云同步、图床上传、协作能力"]],
    ["智能化程度", ["隐私内容（邮箱 / 电话 / API Key / 人脸）仍需手动打码", "AI 能力（Ask ChatGPT 等）仍在规划阶段"]],
  ];
  const cw = 3.95, gap = 0.25, x0 = (PW - cw * 3 - gap * 2) / 2, y0 = 1.75, ch = 3.6;
  cons.forEach(([h, items], i) => {
    const x = x0 + i * (cw + gap);
    card(s, x, y0, cw, ch);
    s.addShape(p.shapes.RECTANGLE, { x, y: y0, w: cw, h: 0.14, fill: { color: "F59E0B" } });
    s.addText(h, { x: x + 0.28, y: y0 + 0.32, w: cw - 0.56, h: 0.45, margin: 0, fontFace: FONT, fontSize: 16, bold: true, color: TEXT });
    bullets(s, items, x + 0.28, y0 + 0.9, cw - 0.56, ch - 1.1, 11.5);
  });
  s.addShape(p.shapes.RECTANGLE, { x: x0, y: 5.75, w: cw * 3 + gap * 2, h: 0.7, fill: { color: "EAF3FF" } });
  s.addText("上述不足已全部列入后续规划（见下页路线）", { x: x0 + 0.3, y: 5.75, w: cw * 3 + gap * 2 - 0.6, h: 0.7, margin: 0, fontFace: FONT, fontSize: 13, bold: true, color: NAVY, valign: "middle" });
  footer(s);
}

// ============ S15 后续规划 ============
{
  const s = baseSlide();
  title(s, "后续规划", "优先打磨高频核心体验，再逐步扩展智能化与专业工具能力");
  const plans = [
    ["近期", "0EA5E9", ["长截图兼容性提升", "录屏音量比例与异常恢复优化", "工具栏、小窗口布局与多屏体验"]],
    ["P1：AI 与隐私", BLUE, ["Ask ChatGPT 集成", "Codex / Claude Code 集成", "邮箱 / 电话 / API Key / Token / 人脸自动识别打码"]],
    ["P*：长期扩展", "7C3AED", ["GIF 导出", "取色器 / 像素尺 / 屏幕测量", "QR 扫描 / 图片压缩 / Markdown 图床"]],
  ];
  const cw = 3.95, gap = 0.25, x0 = (PW - cw * 3 - gap * 2) / 2, y0 = 1.75, ch = 3.9;
  plans.forEach(([h, c, items], i) => {
    const x = x0 + i * (cw + gap);
    card(s, x, y0, cw, ch);
    s.addShape(p.shapes.RECTANGLE, { x, y: y0, w: cw, h: 0.62, fill: { color: c } });
    s.addText(h, { x: x + 0.28, y: y0, w: cw - 0.56, h: 0.62, margin: 0, fontFace: FONT, fontSize: 15, bold: true, color: "FFFFFF", valign: "middle" });
    bullets(s, items, x + 0.28, y0 + 0.85, cw - 0.56, ch - 1.05, 11.5);
  });
  s.addText("路线原则：优先打磨高频核心体验，再逐步扩展智能化与专业工具能力。", { x: x0, y: 6.0, w: cw * 3 + gap * 2, h: 0.45, margin: 0, fontFace: FONT, fontSize: 13, italic: true, color: MUTED, align: "center" });
  footer(s);
}

// ============ S16 演示模块① Demo 流程 ============
{
  const s = baseSlide();
  title(s, "演示模块 ① 现场 Demo 流程", "建议时长约 3 分钟");
  const rows = [
    [{ text: "步骤", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }, { text: "操作", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }, { text: "演示看点", options: { bold: true, color: "FFFFFF", fill: { color: NAVY } } }],
    ["1", "⌃⌘A 唤起 → 拖拽区域截图", "5× 放大镜、真实像素尺寸提示"],
    ["2", "编辑器标注：箭头 + 文字 + 马赛克", "多模式按钮循环、色盘、二次编辑"],
    ["3", "点击 OCR → 复制识别结果", "离线识别、中英文混排、一键复制"],
    ["4", "点击 Pin → 贴图置顶", "跨 Space 可见、等比缩放、多张并存"],
    ["5", "区域录屏（系统音 + 麦克风）", "双音轨、录制控制与停止"],
  ];
  s.addTable(rows, { x: 0.6, y: 1.65, w: 8.1, colW: [0.7, 3.9, 3.5], fontFace: FONT, fontSize: 11.5, color: TEXT, border: { pt: 0.75, color: BORDER }, fill: { color: CARD }, rowH: 0.62, valign: "middle", margin: [3, 8, 3, 8] });
  card(s, 9.0, 1.65, 3.75, 5.25);
  s.addText("演示前检查清单", { x: 9.25, y: 1.85, w: 3.3, h: 0.4, margin: 0, fontFace: FONT, fontSize: 14.5, bold: true, color: TEXT });
  bullets(s, [
    "使用 /Applications 正式安装版",
    "关闭隐私窗口与通知，清理桌面",
    "准备中英文混排页面用于 OCR",
    "提前授权屏幕录制 / 辅助功能 / 麦克风",
  ], 9.25, 2.4, 3.25, 4.2, 11.5);
  footer(s);
}

// ============ S17 演示模块② 亮点与备用 ============
{
  const s = baseSlide();
  title(s, "演示模块 ② 演示亮点与备用方案", "每个步骤都有要「说」出来的点，并准备好翻车兜底");
  card(s, 0.6, 1.65, 6.0, 5.25);
  s.addText("演示话术亮点", { x: 0.9, y: 1.85, w: 5.4, h: 0.4, margin: 0, fontFace: FONT, fontSize: 15, bold: true, color: TEXT });
  bullets(s, [
    "截图：现场从右下往左上拖拽，证明四方向结果一致",
    "编辑器：缩放只影响显示，导出 PNG 始终是原始像素",
    "OCR：断网也能识别 —— 隐私优先的直接证据",
    "Pin：对照场景（填表 / UI 对照 / 代码参考）一句话带过",
  ], 0.9, 2.4, 5.4, 4.2, 12);
  card(s, 6.85, 1.65, 5.9, 5.25);
  s.addText("备用方案（现场翻车兜底）", { x: 7.15, y: 1.85, w: 5.3, h: 0.4, margin: 0, fontFace: FONT, fontSize: 15, bold: true, color: TEXT });
  bullets(s, [
    "播放预录演示视频：Docs/ 与 Website/ 下的 mp4 素材",
    "静态兜底图：09-final-ui-map.png 主要界面总览",
    "录屏环节如现场无声，展示已生成的双音轨 MP4 文件信息",
  ], 7.15, 2.4, 5.3, 4.2, 12);
  footer(s);
}

// ============ S18 团队项目作业汇总 ============
{
  const s = baseSlide();
  title(s, "团队项目作业汇总：项目成员分配列表", "8 个项目小组 · 成员分工一览");
  const teams = [
    ["文件捕手", "朱宸泽、王彦皓、高翌诚"],
    ["华夏漫游", "于筱苒、王艺颖"],
    ["深海信号", "张竞择、应尧政、陆思宇"],
    ["球球大作战", "王书阳"],
    ["Diddo Sprint", "李欣圜、李欣桥"],
    ["PF", "陈碧橙、汪敏尧、邱鹏涛"],
    ["Global Opportunity Finder", "Vivian、Angelina"],
    ["疯趣潮玩集", "周允上、王诗蕾、应溟亦"],
  ];
  const cw = 2.98, ch = 2.35, gx = 0.22, gy = 0.3, x0 = (PW - cw * 4 - gx * 3) / 2, y0 = 1.7;
  teams.forEach(([name, members], i) => {
    const x = x0 + (i % 4) * (cw + gx), y = y0 + Math.floor(i / 4) * (ch + gy);
    card(s, x, y, cw, ch);
    s.addShape(p.shapes.RECTANGLE, { x, y, w: cw, h: 0.56, fill: { color: NAVY } });
    s.addText(name, { x: x + 0.2, y, w: cw - 0.4, h: 0.56, margin: 0, fontFace: FONT, fontSize: name.length > 12 ? 11.5 : 13.5, bold: true, color: "FFFFFF", valign: "middle" });
    s.addText(members, { x: x + 0.22, y: y + 0.72, w: cw - 0.44, h: ch - 0.9, margin: 0, fontFace: FONT, fontSize: 12.5, color: TEXT, valign: "top" });
  });
  footer(s);
}

// ============ S19 结束页 ============
{
  const s = baseSlide(NAVY);
  s.addShape(p.shapes.RECTANGLE, { x: 0, y: 0, w: PW, h: 0.14, fill: { color: BLUE } });
  s.addImage({ path: ICON, x: (PW - 0.95) / 2, y: 0.95, w: 0.95, h: 0.95 });
  s.addText("让每一次屏幕内容捕获，更快变成可理解、可复用、可分享的结果", {
    x: 1.2, y: 2.15, w: PW - 2.4, h: 0.9, margin: 0, fontFace: FONT, fontSize: 24, bold: true, color: "FFFFFF", align: "center", valign: "middle",
  });
  const kws = ["原生轻量", "隐私可靠", "完整高效"];
  const kw = 2.2, kg = 0.4, kx0 = (PW - kw * 3 - kg * 2) / 2;
  kws.forEach((k, i) => {
    const x = kx0 + i * (kw + kg);
    s.addShape(p.shapes.ROUNDED_RECTANGLE, { x, y: 3.35, w: kw, h: 0.62, fill: { color: BLUE }, rectRadius: 0.3 });
    s.addText(k, { x, y: 3.35, w: kw, h: 0.62, margin: 0, fontFace: FONT, fontSize: 15, bold: true, color: "FFFFFF", align: "center", valign: "middle" });
  });
  s.addText("感谢聆听，欢迎体验 SnapMark 并提出反馈与建议", { x: 0, y: 4.55, w: PW, h: 0.5, margin: 0, fontFace: FONT, fontSize: 16, color: ICE, align: "center" });
  s.addText("安装路径：/Applications/SnapMark.app  ·  联系作者：cdingstar@gmail.com", { x: 0, y: 5.25, w: PW, h: 0.4, margin: 0, fontFace: FONT, fontSize: 12, color: "8FB3E8", align: "center" });
  s.addText("SnapMark 项目总结 · 19 / 19", { x: 0, y: PH - 0.5, w: PW, h: 0.3, margin: 0, fontFace: FONT, fontSize: 9, color: "6E86AD", align: "center" });
}

p.writeFile({ fileName: OUT }).then(() => console.log("OK ->", OUT));

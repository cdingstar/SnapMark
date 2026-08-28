const pptxgen = require("pptxgenjs");
const fs = require("fs");
const path = require("path");

// ============================================================
// SnapMark Project Introduction PPT
// ============================================================

const pres = new pptxgen();
pres.layout = "LAYOUT_16x9";
pres.author = "SnapMark Team";
pres.title = "SnapMark 项目整体介绍";
pres.subject = "原生、轻量、隐私优先的 macOS 截图与录屏效率工具";

// ---- Color Palette (SnapMark Brand) ----
const C = {
  primary: "0A6EC4",      // SnapMark Blue
  primaryDark: "085A9E",  // Darker blue
  navy: "0D2137",         // Dark navy (title/thanks bg)
  navyLight: "162D44",    // Slightly lighter navy
  offWhite: "F5F7FA",     // Light content bg
  white: "FFFFFF",
  textDark: "1A1A2E",
  textMuted: "6B7280",
  accent: "FF6B35",       // Orange accent
  success: "10B981",      // Green
  cardBg: "FFFFFF",
  border: "E5E7EB",
};

// Base directory for images
const IMG_DIR = path.join(__dirname, "..", "Docs", "Images");
const FINAL_UI_DIR = path.join(IMG_DIR, "final-ui");

// Helper: create shadow object (fresh each time to avoid mutation bugs)
const makeShadow = () => ({
  type: "outer", color: "000000", blur: 6, offset: 2, angle: 135, opacity: 0.12,
});

// Helper: add a colored left-border card
function addCard(slide, x, y, w, h, options = {}) {
  const { title, bullets, icon, bgColor = C.cardBg, borderColor = C.primary } = options;
  slide.addShape(pres.shapes.RECTANGLE, {
    x, y, w, h,
    fill: { color: bgColor },
    shadow: makeShadow(),
    rectRadius: 0.06,
  });
  // Left border accent
  slide.addShape(pres.shapes.RECTANGLE, {
    x, y, w: 0.05, h,
    fill: { color: borderColor },
  });
  if (title) {
    slide.addText(title, {
      x: x + 0.2, y: y + 0.15, w: w - 0.4, h: 0.4,
      fontSize: 14, bold: true, color: C.textDark, fontFace: "PingFang SC",
    });
  }
  if (bullets && bullets.length > 0) {
    const bulletY = title ? y + 0.55 : y + 0.15;
    slide.addText(bullets.map(b => ({
      text: b, options: { bullet: true, breakLine: true, fontSize: 11, color: C.textMuted }
    })), {
      x: x + 0.2, y: bulletY, w: w - 0.4, h: h - bulletY + y - 0.1,
      fontFace: "PingFang SC", paraSpaceAfter: 4, valign: "top",
    });
  }
}

// ============================================================
// SLIDE 1: Cover / 封面
// ============================================================
let slide1 = pres.addSlide();
slide1.background = { color: C.navy };

// Decorative top-right shape
slide1.addShape(pres.shapes.RECTANGLE, {
  x: 7.5, y: 0, w: 2.5, h: 5.625,
  fill: { color: C.navyLight, transparency: 50 },
});

// Main title
slide1.addText("SnapMark", {
  x: 0.8, y: 1.8, w: 8, h: 1.2,
  fontSize: 60, bold: true, color: C.white, fontFace: "Arial",
});
// Subtitle
slide1.addText("原生、轻量、隐私优先的 macOS 截图与录屏效率工具", {
  x: 0.8, y: 3.1, w: 8, h: 0.6,
  fontSize: 20, color: "A0C4E8", fontFace: "PingFang SC",
});
// Divider line
slide1.addShape(pres.shapes.RECTANGLE, {
  x: 0.8, y: 3.85, w: 1.5, h: 0.04,
  fill: { color: C.primary },
});
// Meta info
slide1.addText([
  { text: "Swift + AppKit   |   项目整体介绍\n", options: { fontSize: 13, color: "889CB3" } },
  { text: "汇报人：SnapMark Team   |   2026年8月", options: { fontSize: 11, color: "5A7091" } },
], {
  x: 0.8, y: 4.15, w: 6, h: 0.8,
  fontFace: "PingFang SC",
});

// ============================================================
// SLIDE 2: Why - 为什么要做
// ============================================================
let slide2 = pres.addSlide();
slide2.background = { color: C.offWhite };

// Section label
slide2.addShape(pres.shapes.RECTANGLE, {
  x: 0, y: 0, w: 10, h: 0.9,
  fill: { color: C.navy },
});
slide2.addText("为什么要做 SnapMark？", {
  x: 0.6, y: 0.18, w: 8, h: 0.55,
  fontSize: 24, bold: true, color: C.white, fontFace: "PingFang SC",
});

// Pain points column
addCard(slide2, 0.5, 1.2, 4.3, 3.8, {
  title: "用户痛点",
  bullets: [
    "系统截图只能捕获画面，标注/OCR/分享仍需切换应用",
    "长网页、PDF/Word 难以一次完整截取",
    "教程录制需要同时处理画面+系统音+麦克风",
    "云端 OCR 或图片处理带来隐私顾虑",
    "功能复杂的截图软件启动重、操作路径长",
  ],
  borderColor: C.accent,
});

// Solution column
addCard(slide2, 5.2, 1.2, 4.3, 3.8, {
  title: "我们的方案",
  bullets: [
    "高频截图入口放在菜单栏和全局快捷键中",
    "截图后立即完成标注、隐私遮挡和内容提取",
    "使用 macOS 原生框架，本机完成主要处理",
    "一个轻量工具覆盖截图→编辑→分享全过程",
    "Swift + AppKit 原生开发，启动快、占用低",
  ],
  borderColor: C.success,
});

// Bottom conclusion bar
slide2.addShape(pres.shapes.RECTANGLE, {
  x: 0.5, y: 5.15, w: 9, h: 0.38,
  fill: { color: C.primary }, rectRadius: 0.04,
});
slide2.addText("用户真正需要的不是一个截图按钮，而是一条从捕获到交付的完整工作流。", {
  x: 0.7, y: 5.17, w: 8.6, h: 0.34,
  fontSize: 12, color: C.white, fontFace: "PingFang SC", align: "center", valign: "middle",
});

// ============================================================
// SLIDE 3: Main Features - 截图 & 录屏
// ============================================================
let slide3 = pres.addSlide();
slide3.background = { color: C.offWhite };

// Header bar
slide3.addShape(pres.shapes.RECTANGLE, {
  x: 0, y: 0, w: 10, h: 0.9,
  fill: { color: C.navy },
});
slide3.addText("主要功能（一）：多场景截图 & 录屏", {
  x: 0.6, y: 0.18, w: 8, h: 0.55,
  fontSize: 24, bold: true, color: C.white, fontFace: "PingFang SC",
});

// Screenshot features card
addCard(slide3, 0.4, 1.15, 4.5, 2.3, {
  title: "截图捕获",
  bullets: [
    "区域截图 — 拖拽框选，四方向拖拽，Retina 半像素校正",
    "窗口截图 — 悬停识别，单击整窗截取",
    "全屏截图 — 多显示器完整画面",
    "延时截图 — 3/5/10秒或自定义倒计时",
    "浏览器长截图 — 自动滚动拼接，鼠标隐藏",
  ],
});

// Recording features card
addCard(slide3, 5.1, 1.15, 4.5, 2.3, {
  title: "录屏能力",
  bullets: [
    "全屏录制 — 完整屏幕画面",
    "区域录制 — 自定义固定区域",
    "窗口追踪录制 — 跟随目标窗口移动/缩放",
    "双音轨录制 — 系统音 + 麦克风独立开关",
    "异常路径处理 — 首帧延迟/提前停止等清理",
  ],
  borderColor: C.accent,
});

// Precision callout
slide3.addShape(pres.shapes.RECTANGLE, {
  x: 0.4, y: 3.6, w: 9.2, h: 0.75,
  fill: { color: "EBF5FF" }, rectRadius: 0.04,
});
slide3.addShape(pres.shapes.RECTANGLE, {
  x: 0.4, y: 3.6, w: 0.05, h: 0.75,
  fill: { color: C.primary },
});
slide3.addText([
  { text: "像素级精度  ", options: { bold: true, fontSize: 13, color: C.primary } },
  { text: "5× 截图放大镜 · 真实像素尺寸提示 · Retina backing scale 精确转换 · 半像素边界修正 · 四方向坐标一致", options: { fontSize: 11, color: C.textMuted } },
], {
  x: 0.58, y: 3.65, w: 8.9, h: 0.65,
  fontFace: "PingFang SC", valign: "middle",
});

// Add screenshot image
const captureImgPath = path.join(FINAL_UI_DIR, "02-capture-selection-annotated.png");
if (fs.existsSync(captureImgPath)) {
  slide3.addImage({
    path: captureImgPath,
    x: 4.45, y: 4.48, w: 5.1, h: 1.02,
    rounding: true,
  });
}
slide3.addText("截图选择界面示意", {
  x: 4.45, y: 4.46, w: 5.1, h: 0.28,
  fontSize: 9, color: C.textMuted, fontFace: "PingFang SC", align: "center",
});

// ============================================================
// SLIDE 4: Main Features - 标注编辑器 & OCR
// ============================================================
let slide4 = pres.addSlide();
slide4.background = { color: C.offWhite };

slide4.addShape(pres.shapes.RECTANGLE, {
  x: 0, y: 0, w: 10, h: 0.9,
  fill: { color: C.navy },
});
slide4.addText("主要功能（二）：专业标注编辑器 & OCR", {
  x: 0.6, y: 0.18, w: 8, h: 0.55,
  fontSize: 24, bold: true, color: C.white, fontFace: "PingFang SC",
});

// Annotation tools grid - Row 1
const toolsRow1 = [
  { name: "箭头", desc: "实心 / 凹口 / 直线 三种模式" },
  { name: "形状", desc: "矩形 / 圆形 / 椭圆 循环切换" },
  { name: "文字", desc: "多行输入 · 字号颜色 · 双击重编" },
  { name: "马赛克", desc: "隐私遮挡 · 有无外框模式" },
];
toolsRow1.forEach((t, i) => {
  const cx = 0.4 + i * 2.38;
  slide4.addShape(pres.shapes.RECTANGLE, {
    x: cx, y: 1.15, w: 2.22, h: 1.0,
    fill: { color: C.cardBg }, shadow: makeShadow(), rectRadius: 0.05,
  });
  slide4.addText(t.name, {
    x: cx, y: 1.2, w: 2.22, h: 0.38,
    fontSize: 14, bold: true, color: C.primary, fontFace: "PingFang SC", align: "center",
  });
  slide4.addText(t.desc, {
    x: cx + 0.1, y: 1.56, w: 2.02, h: 0.52,
    fontSize: 9.5, color: C.textMuted, fontFace: "PingFang SC", align: "center", valign: "top",
  });
});

// Row 2
const toolsRow2 = [
  { name: "放大镜", desc: "局部放大 · 可选移动缩放删除" },
  { name: "Pen 画笔", desc: "自由画线 · S / M / L 三档粗细" },
  { name: "手形工具", desc: "区域搬运贴片 · 拖拉画布" },
  { name: "取色 & 颜色", desc: "快速色 · 8×8 色盘 · Hex · 透明度" },
];
toolsRow2.forEach((t, i) => {
  const cx = 0.4 + i * 2.38;
  slide4.addShape(pres.shapes.RECTANGLE, {
    x: cx, y: 2.28, w: 2.22, h: 1.0,
    fill: { color: C.cardBg }, shadow: makeShadow(), rectRadius: 0.05,
  });
  slide4.addText(t.name, {
    x: cx, y: 2.33, w: 2.22, h: 0.38,
    fontSize: 14, bold: true, color: C.primary, fontFace: "PingFang SC", align: "center",
  });
  slide4.addText(t.desc, {
    x: cx + 0.1, y: 2.69, w: 2.02, h: 0.52,
    fontSize: 9.5, color: C.textMuted, fontFace: "PingFang SC", align: "center", valign: "top",
  });
});

// Zoom system
slide4.addShape(pres.shapes.RECTANGLE, {
  x: 0.4, y: 3.42, w: 4.5, h: 0.95,
  fill: { color: "FEF3E2" }, rectRadius: 0.04,
});
slide4.addShape(pres.shapes.RECTANGLE, {
  x: 0.4, y: 3.42, w: 0.05, h: 0.95,
  fill: { color: C.accent },
});
slide4.addText([
  { text: "缩放系统  ", options: { bold: true, fontSize: 12, color: C.accent } },
  { text: "1:1 / Best Fit / Fit In 三模式循环 · 范围 1:32～8:1 · 自动去重 · 显示真实像素尺寸 · 缩放不影响导出", options: { fontSize: 10, color: C.textMuted } },
], {
  x: 0.55, y: 3.47, w: 4.25, h: 0.85,
  fontFace: "PingFang SC", valign: "middle",
});

// OCR section
slide4.addShape(pres.shapes.RECTANGLE, {
  x: 5.1, y: 3.42, w: 4.5, h: 0.95,
  fill: { color: "E8F5EE" }, rectRadius: 0.04,
});
slide4.addShape(pres.shapes.RECTANGLE, {
  x: 5.1, y: 3.42, w: 0.05, h: 0.95,
  fill: { color: C.success },
});
slide4.addText([
  { text: "离线 OCR  ", options: { bold: true, fontSize: 12, color: C.success } },
  { text: "macOS Vision 框架 · 中英文混排识别 · 纯离线运行无需联网 · 结果一键复制", options: { fontSize: 10, color: C.textMuted } },
], {
  x: 5.25, y: 3.47, w: 4.25, h: 0.85,
  fontFace: "PingFang SC", valign: "middle",
});

// Editor screenshot
const editorImgPath = path.join(FINAL_UI_DIR, "03-editor-window-annotated.png");
if (fs.existsSync(editorImgPath)) {
  slide4.addImage({
    path: editorImgPath,
    x: 2.5, y: 4.5, w: 5.0, h: 1.03,
    rounding: true,
  });
}
slide4.addText("编辑器界面示意", {
  x: 2.5, y: 4.48, w: 5.0, h: 0.26,
  fontSize: 9, color: C.textMuted, fontFace: "PingFang SC", align: "center",
});

// ============================================================
// SLIDE 5: Main Features - Pin / History / Share
// ============================================================
let slide5 = pres.addSlide();
slide5.background = { color: C.offWhite };

slide5.addShape(pres.shapes.RECTANGLE, {
  x: 0, y: 0, w: 10, h: 0.9,
  fill: { color: C.navy },
});
slide5.addText("主要功能（三）：Pin 贴图 / 历史 / 分享交付", {
  x: 0.6, y: 0.18, w: 8, h: 0.55,
  fontSize: 24, bold: true, color: C.white, fontFace: "PingFang SC",
});

// Pin card
addCard(slide5, 0.4, 1.15, 3.0, 2.0, {
  title: "Pin 贴图",
  bullets: [
    "截图一键置顶浮动桌面",
    "继承编辑器位置大小",
    "拖动缩放 · 多张并存",
    "跨 Space / 全屏可见",
    "Command+W 关闭",
  ],
  borderColor: "8B5CF6",
});

// History card
addCard(slide5, 3.55, 1.15, 3.0, 2.0, {
  title: "截图历史",
  bullets: [
    "本地持久化最近 10 条",
    "支持预览缩略图",
    "重新编辑 / 复制 / 另存为",
    "单条删除",
    "重启不丢失",
  ],
  borderColor: C.success,
});

// Share card
addCard(slide5, 6.7, 1.15, 3.0, 2.0, {
  title: "保存与交付",
  bullets: [
    "自动保存 + 编辑另存",
    "Command+C/V 复制粘贴",
    "拖拽导出 PNG",
    "系统分享 AirDrop/微信等",
    "Delete 移到废纸篓",
  ],
  borderColor: C.accent,
});

// System integration row
const sysFeatures = [
  { icon: "菜单栏常驻", desc: "蓝色S图标 · 空闲~15MB · 不占Dock" },
  { icon: "全局快捷键", desc: "Cmd+Ctrl+A · 冲突自动降级" },
  { icon: "Dock动态显示", desc: "有窗口时出现 · 无窗口时隐藏" },
  { icon: "国际化", desc: "跟随系统 · 中英双语 · 明暗模式" },
];
sysFeatures.forEach((f, i) => {
  const cx = 0.4 + i * 2.38;
  slide5.addShape(pres.shapes.RECTANGLE, {
    x: cx, y: 3.32, w: 2.22, h: 0.92,
    fill: { color: C.navyLight }, rectRadius: 0.05,
  });
  slide5.addText(f.icon, {
    x: cx, y: 3.37, w: 2.22, h: 0.36,
    fontSize: 12, bold: true, color: "7DB3EB", fontFace: "PingFang SC", align: "center",
  });
  slide5.addText(f.desc, {
    x: cx + 0.08, y: 3.72, w: 2.06, h: 0.46,
    fontSize: 9, color: "B0CCE3", fontFace: "PingFang SC", align: "center", valign: "top",
  });
});

// Settings/about/share images row
const settingsImgPath = path.join(FINAL_UI_DIR, "05-settings-window-annotated.png");
const shareImgPath = path.join(FINAL_UI_DIR, "08-share-panel-annotated.png");
if (fs.existsSync(settingsImgPath)) {
  slide5.addImage({ path: settingsImgPath, x: 0.6, y: 4.40, w: 2.8, h: 1.1, rounding: true });
  slide5.addText("设置", { x: 0.6, y: 4.37, w: 2.8, h: 0.24, fontSize: 9, color: C.textMuted, fontFace: "PingFang SC", align: "center" });
}
if (fs.existsSync(shareImgPath)) {
  slide5.addImage({ path: shareImgPath, x: 3.6, y: 4.40, w: 2.8, h: 1.1, rounding: true });
  slide5.addText("系统分享", { x: 3.6, y: 4.37, w: 2.8, h: 0.24, fontSize: 9, color: C.textMuted, fontFace: "PingFang SC", align: "center" });
}

// ============================================================
// SLIDE 6: Demo Page - UI Overview
// ============================================================
let slide6 = pres.addSlide();
slide6.background = { color: C.offWhite };

slide6.addShape(pres.shapes.RECTANGLE, {
  x: 0, y: 0, w: 10, h: 0.9,
  fill: { color: C.navy },
});
slide6.addText("产品 Demo — UI 总览", {
  x: 0.6, y: 0.18, w: 8, h: 0.55,
  fontSize: 24, bold: true, color: C.white, fontFace: "PingFang SC",
});

// Main overview image
const overviewImgPath = path.join(IMG_DIR, "snapmark-ui-overview.png");
if (fs.existsSync(overviewImgPath)) {
  slide6.addImage({
    path: overviewImgPath,
    x: 0.6, y: 1.1, w: 8.8, h: 4.3,
    shadow: { type: "outer", color: "000000", blur: 12, offset: 3, angle: 135, opacity: 0.15 },
    rounding: true,
  });
} else {
  // Fallback placeholder
  slide6.addShape(pres.shapes.RECTANGLE, {
    x: 0.6, y: 1.1, w: 8.8, h: 4.3,
    fill: { color: "E5E7EB" }, rectRadius: 0.08,
  });
  slide6.addText("SnapMark UI 总览截图\n(Docs/Images/snapmark-ui-overview.png)", {
    x: 0.6, y: 2.8, w: 8.8, h: 1.0,
    fontSize: 16, color: C.textMuted, fontFace: "PingFang SC", align: "center", valign: "middle",
  });
}

// ============================================================
// SLIDE 7: Core Selling Points - 核心卖点
// ============================================================
let slide7 = pres.addSlide();
slide7.background = { color: C.offWhite };

slide7.addShape(pres.shapes.RECTANGLE, {
  x: 0, y: 0, w: 10, h: 0.9,
  fill: { color: C.navy },
});
slide7.addText("四大核心卖点", {
  x: 0.6, y: 0.18, w: 8, h: 0.55,
  fontSize: 24, bold: true, color: C.white, fontFace: "PingFang SC",
});

// Four selling point cards in 2x2 grid
const sellingPoints = [
  {
    num: "01", title: "原生轻量", color: C.primary,
    desc: "Swift + AppKit 原生开发，非 Electron/Web 套壳。菜单栏常驻，空闲物理内存约 15 MB，不占 Dock 图标。启动快、占用低，贴合 macOS 原生交互习惯。",
  },
  {
    num: "02", title: "隐私优先", color: C.success,
    desc: "截图、OCR、编辑和历史记录全部在本机完成。OCR 基于 macOS Vision 框架，纯离线运行，图片不上传网络，无云端依赖。",
  },
  {
    num: "03", title: "完整闭环", color: C.accent,
    desc: "一个应用覆盖完整工作流：快速启动 → 捕获内容 → 编辑加工 → 保存复用 → 对外交付。用户不必在多个工具间切换。",
  },
  {
    num: "04", title: "像素可靠", color: "8B5CF6",
    desc: "针对 Retina、半像素边界、四方向拖拽建立专门处理。缩放只影响显示不影响导出尺寸。67+ 项自动化测试持续保障质量。",
  },
];

sellingPoints.forEach((sp, i) => {
  const col = i % 2;
  const row = Math.floor(i / 2);
  const cx = 0.4 + col * 4.8;
  const cy = 1.1 + row * 2.2;

  // Card background
  slide7.addShape(pres.shapes.RECTANGLE, {
    x: cx, y: cy, w: 4.55, h: 2.05,
    fill: { color: C.cardBg },
    shadow: makeShadow(),
    rectRadius: 0.06,
  });

  // Number badge
  slide7.addShape(pres.shapes.OVAL, {
    x: cx + 0.15, y: cy + 0.15, w: 0.5, h: 0.5,
    fill: { color: sp.color },
  });
  slide7.addText(sp.num, {
    x: cx + 0.15, y: cy + 0.15, w: 0.5, h: 0.5,
    fontSize: 13, bold: true, color: C.white, fontFace: "Arial", align: "center", valign: "middle",
  });

  // Title
  slide7.addText(sp.title, {
    x: cx + 0.78, y: cy + 0.2, w: 3.5, h: 0.42,
    fontSize: 17, bold: true, color: sp.color, fontFace: "PingFang SC",
  });

  // Description
  slide7.addText(sp.desc, {
    x: cx + 0.18, y: cy + 0.68, w: 4.2, h: 1.25,
    fontSize: 11, color: C.textMuted, fontFace: "PingFang SC", valign: "top",
  });
});

// Bottom tagline
slide7.addShape(pres.shapes.RECTANGLE, {
  x: 0.4, y: 5.15, w: 9.2, h: 0.38,
  fill: { color: C.primary }, rectRadius: 0.04,
});
slide7.addText("SnapMark 不靠堆砌入口取胜，而是把每个高频步骤连接成流畅、可靠的工作流。", {
  x: 0.6, y: 5.17, w: 8.8, h: 0.34,
  fontSize: 12, color: C.white, fontFace: "PingFang SC", align: "center", valign: "middle",
});

// ============================================================
// SLIDE 8: Future Plans - 后续计划
// ============================================================
let slide8 = pres.addSlide();
slide8.background = { color: C.offWhite };

slide8.addShape(pres.shapes.RECTANGLE, {
  x: 0, y: 0, w: 10, h: 0.9,
  fill: { color: C.navy },
});
slide8.addText("后续计划", {
  x: 0.6, y: 0.18, w: 8, h: 0.55,
  fontSize: 24, bold: true, color: C.white, fontFace: "PingFang SC",
});

// Near-term stability
addCard(slide8, 0.4, 1.1, 4.5, 1.6, {
  title: "近期：稳定性与体验完善",
  bullets: [
    "修复自身菜单无法进入截图冻结帧问题",
    "持续提升浏览器/PDF/Word 长截图兼容性",
    "完善录屏音量比例与异常恢复",
    "优化工具栏布局和多屏体验",
  ],
  borderColor: C.primary,
});

// P1 AI features
addCard(slide8, 5.1, 1.1, 4.5, 1.6, {
  title: "P1：AI 与隐私处理",
  bullets: [
    "Ask ChatGPT 集成",
    "Codex / Claude Code 工具集成",
    "自动识别邮箱/电话/API Key/Token/人脸",
    "自动生成并确认隐私打码结果",
  ],
  borderColor: C.accent,
});

// Long-term expansion
addCard(slide8, 0.4, 2.85, 4.5, 1.6, {
  title: "长期扩展",
  bullets: [
    "GIF 导出",
    "Color Picker / Pixel Ruler / Screen Measure",
    "QR Scanner 二维码扫描",
    "图片压缩 / Markdown 图片上传",
  ],
  borderColor: "8B5CF6",
});

// Tech stack card
addCard(slide8, 5.1, 2.85, 4.5, 1.6, {
  title: "技术栈与工程保障",
  bullets: [
    "Swift + AppKit / ScreenCaptureKit / AVFoundation",
    "Vision OCR / macOS 原生分享体系",
    "67+ 项自动化功能测试覆盖核心行为",
    "Release 构建 → 签名 → 测试 → 安装 → 重启 全自动",
  ],
  borderColor: C.success,
});

// Principle bar
slide8.addShape(pres.shapes.RECTANGLE, {
  x: 0.4, y: 4.62, w: 9.2, h: 0.9,
  fill: { color: C.navyLight }, rectRadius: 0.05,
});
slide8.addText([
  { text: "路线原则\n", options: { bold: true, fontSize: 13, color: "7DB3EB" } },
  { text: "优先打磨高频核心体验，再逐步扩展智能化与专业工具能力。每轮开发均通过自动化测试验证后发布。", options: { fontSize: 11, color: "B0CCE3" } },
], {
  x: 0.6, y: 4.7, w: 8.8, h: 0.75,
  fontFace: "PingFang SC", valign: "middle",
});

// ============================================================
// SLIDE 9: Thank You - 感谢页
// ============================================================
let slide9 = pres.addSlide();
slide9.background = { color: C.navy };

// Decorative element
slide9.addShape(pres.shapes.RECTANGLE, {
  x: 0, y: 0, w: 3, h: 5.625,
  fill: { color: C.navyLight, transparency: 40 },
});

// Thank you text
slide9.addText("感谢聆听", {
  x: 0.8, y: 1.6, w: 8, h: 1.0,
  fontSize: 44, bold: true, color: C.white, fontFace: "PingFang SC",
});

// Summary sentence
slide9.addText("SnapMark 希望让每一次屏幕内容捕获，都能更快地变成可理解、可复用、可分享的结果。", {
  x: 0.8, y: 2.7, w: 8, h: 0.7,
  fontSize: 15, color: "A0C4E8", fontFace: "PingFang SC",
});

// Three keywords
const keywords = ["原生轻量", "隐私可靠", "完整高效"];
keywords.forEach((kw, i) => {
  const cx = 0.8 + i * 2.6;
  slide9.addShape(pres.shapes.ROUNDED_RECTANGLE, {
    x: cx, y: 3.55, w: 2.3, h: 0.5,
    fill: { color: C.primary }, rectRadius: 0.08,
  });
  slide9.addText(kw, {
    x: cx, y: 3.55, w: 2.3, h: 0.5,
    fontSize: 14, bold: true, color: C.white, fontFace: "PingFang SC", align: "center", valign: "middle",
  });
});

// Contact info
slide9.addText([
  { text: "欢迎体验 SnapMark，并提出反馈与建议\n\n", options: { fontSize: 13, color: "889CB3" } },
  { text: "Mailto: cdingstar@gmail.com", options: { fontSize: 11, color: "5A7091" } },
], {
  x: 0.8, y: 4.25, w: 6, h: 0.9,
  fontFace: "PingFang SC",
});

// Version info
slide9.addText("v1.124.0801  |  Swift + AppKit", {
  x: 0.8, y: 5.2, w: 4, h: 0.3,
  fontSize: 10, color: "3D5A80", fontFace: "PingFang SC",
});

// ============================================================
// Write output
// ============================================================
const outputPath = path.join(__dirname, "..", "Docs", "SnapMark_Project_Introduction.pptx");
pres.writeFile({ fileName: outputPath })
  .then(() => console.log("PPT created:", outputPath))
  .catch(err => console.error("Error:", err));

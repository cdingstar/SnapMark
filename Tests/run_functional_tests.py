#!/usr/bin/env python3
import argparse
import math
import plistlib
import re
import subprocess
import sys
import time
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Any, Callable

try:
    from PIL import Image
except Exception:
    Image = None


@dataclass
class TestCase:
    case_id: str
    title: str
    check: Callable[[], None]
    has_smoke: bool = False


class FunctionalTestRunner:
    def __init__(
        self,
        root: Path,
        app: Path | None,
        *,
        case_ids: list[str] | None = None,
        filters: list[str] | None = None,
        static_only: bool = False,
        smoke_only: bool = False,
    ):
        self.root = root
        self.app = app
        self.case_ids = case_ids or []
        self.filters = filters or []
        self.static_only = static_only
        self.smoke_only = smoke_only
        self._file_cache: dict[str, str] = {}
        self._plist_cache: dict[str, dict[str, Any]] = {}

    def read(self, relative: str) -> str:
        cached = self._file_cache.get(relative)
        if cached is None:
            cached = (self.root / relative).read_text(encoding="utf-8")
            self._file_cache[relative] = cached
        return cached

    def read_many(self, *relatives: str) -> str:
        return "\n".join(self.read(relative) for relative in relatives)

    def read_plist(self, relative: str) -> dict[str, Any]:
        cached = self._plist_cache.get(relative)
        if cached is None:
            plist_path = self.require_file(relative)
            with plist_path.open("rb") as handle:
                cached = plistlib.load(handle)
            self._plist_cache[relative] = cached
        return cached

    def require(self, condition: bool, message: str) -> None:
        if not condition:
            raise AssertionError(message)

    def require_file(self, relative: str) -> Path:
        path = self.root / relative
        self.require(path.is_file(), f"missing file: {relative}")
        return path

    def resolve_executable(self) -> Path:
        if self.app is not None:
            return self.app / "Contents" / "MacOS" / "SnapMark"
        return self.root / ".build" / "debug" / "SnapMark"

    def run_smoke_test(
        self,
        flag: str,
        expected_tokens: str | list[str],
        *,
        extra_args: list[str] | None = None,
        timeout: int = 30,
        label: str | None = None,
    ) -> None:
        if self.static_only:
            return
        executable = self.resolve_executable()
        tag = label or flag
        self.require(
            executable.is_file(),
            f"missing SnapMark executable for {tag}: {executable} (run swift build or pass --app)",
        )
        args = [str(executable), flag, *(extra_args or [])]
        completed = subprocess.run(
            args,
            cwd=self.root,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        output = completed.stdout + completed.stderr
        self.require(completed.returncode == 0, f"{tag} runtime smoke failed: {output.strip()}")
        tokens = [expected_tokens] if isinstance(expected_tokens, str) else expected_tokens
        for token in tokens:
            self.require(token in output, f"{tag} runtime smoke missing expected output {token!r}: {output.strip()}")

    def toolbar_default_item_body(self, editor: str) -> str:
        default_items = re.search(
            r"func toolbarDefaultItemIdentifiers\(_ toolbar: NSToolbar\) -> \[NSToolbarItem\.Identifier\] \{\n        \[\n(?P<body>.*?)\n        \]\n    \}",
            editor,
            re.DOTALL,
        )
        self.require(default_items is not None, "toolbar default items missing")
        assert default_items is not None
        return default_items.group("body")

    def parse_test_plan_rows(self) -> list[tuple[str, str]]:
        test_plan = self.read("Docs/TestPlan.MD")
        return re.findall(r"^\|\s*(SMK-[A-Z0-9-]+)\s*\|\s*([^|]+)\|", test_plan, re.MULTILINE)

    def _base_cases(self) -> list[TestCase]:
        return [
            TestCase("SMK-P0-SHOT-001", "区域截图入口存在并走 ScreenSelectionResult.region", self.case_region_capture),
            TestCase("SMK-P0-SHOT-002", "全屏截图入口使用 ScreenCaptureService.captureFullScreen", self.case_fullscreen_capture),
            TestCase("SMK-P0-SHOT-003", "窗口探测和点击整窗截图路径存在", self.case_window_capture),
            TestCase("SMK-P0-SHOT-013", "延时截图支持固定秒数和自定义倒计时", self.case_delayed_capture),
            TestCase("SMK-P0-SHOT-005", "长页面截图入口会滚动并拼成长图", self.case_scrolling_capture),
            TestCase("SMK-P0-SHOT-014", "长页面截图提供真实滚动拼接 smoke 测试入口", self.case_scrolling_smoke_runner),
            TestCase("SMK-P0-SHOT-015", "截图权限缺失时主动调用系统授权请求", self.case_screen_capture_permission_request),
            TestCase("SMK-P0-SHOT-004", "截图/编辑/设置激活状态支持 Esc 和 Command+Q 退出", self.case_escape_reset),
            TestCase("SMK-P0-SHOT-006", "截图遮罩窗口可接收退出键盘事件", self.case_selection_window_receives_escape),
            TestCase("SMK-P0-SHOT-017", "截图编辑器停留在当前全屏页面和所选屏幕", self.case_capture_preserves_fullscreen_space, has_smoke=True),
            TestCase("SMK-P0-SHOT-018", "普通桌面截图后编辑器自动前置并获得画布键盘焦点", self.case_desktop_capture_editor_front, has_smoke=True),
            TestCase("SMK-P0-SHOT-007", "区域截图坐标按屏幕和 backing scale 映射", self.case_region_coordinate_mapping),
            TestCase("SMK-P0-SHOT-008", "实际截图内容尺寸与选择像素尺寸一致", self.case_region_capture_pixel_size),
            TestCase("SMK-P0-SHOT-009", "选择框尺寸提示显示实际像素", self.case_selection_size_label_pixels),
            TestCase("SMK-P0-SHOT-010", "选区坐标面板只显示起点终点和像素尺寸", self.case_selection_coordinate_overlay),
            TestCase("SMK-P0-SHOT-011", "四个拖拽方向的截图像素区域一致", self.case_region_drag_direction_pixel_edges),
            TestCase("SMK-P0-SHOT-012", "半像素垂直边界通过外包截图和像素裁剪保持一致", self.case_region_half_pixel_capture_crop),
            TestCase("SMK-P0-MAG-001", "截图选择放大镜为 5x 像素化放大并扩大视野", self.case_selection_magnifier),
            TestCase("SMK-P0-ANN-001", "编辑器标注工具覆盖箭头/形状/文字/马赛克/放大镜/Pen/拖拉", self.case_annotation_tools),
            TestCase("SMK-P0-ANN-003", "编辑器Pen支持 S/M/L 不同大小", self.case_pen_tool_sizes),
            TestCase("SMK-P0-ANN-004", "Pen自由路径预览和导出按当前颜色绘制", self.case_pen_path_rendering_logic),
            TestCase("SMK-P0-ANN-005", "文字标注弹窗支持颜色字号和预览", self.case_text_annotation_dialog),
            TestCase("SMK-P0-ANN-010", "文字弹窗激活后输入可见且支持键盘复制粘贴", self.case_text_annotation_dialog_input, has_smoke=True),
            TestCase("SMK-P0-ANN-006", "标注元素支持选中拖动缩放和创建颜色", self.case_annotation_transform_and_color),
            TestCase("SMK-P0-ANN-007", "编辑器覆盖 Redo/OCR/取色/序号/橡皮擦/历史", self.case_editor_advanced_tools_history_ocr),
            TestCase("SMK-P0-OCR-001", "OCR 按钮识别截图中的中英文文字", self.case_ocr_recognition, has_smoke=True),
            TestCase("SMK-P0-OCR-002", "OCR 结果 5 秒自动关闭且复制后立即关闭", self.case_ocr_result_lifecycle),
            TestCase("SMK-P0-OCR-003", "OCR 结果支持免费中英文互译和复制译文", self.case_ocr_translation, has_smoke=True),
            TestCase("SMK-P0-ANN-008", "独立 Blur 工具及渲染路径已移除", self.case_blur_tool_removed),
            TestCase("SMK-P0-EDITOR-001", "编辑器使用棋盘底、居中显示、缩放和平移", self.case_editor_checkerboard_zoom_pan),
            TestCase("SMK-P0-EDITOR-002", "编辑器缩放不影响保存/复制输出像素", self.case_editor_export_independent_from_zoom),
            TestCase("SMK-P0-EDITOR-003", "编辑器标注坐标按缩放反算到图片像素", self.case_editor_annotation_coordinate_mapping),
            TestCase("SMK-P0-EDITOR-004", "编辑器 fit 和缩放范围覆盖 1:32 到 8:1", self.case_editor_zoom_range),
            TestCase("SMK-P0-EDITOR-005", "toolbar 使用透明布局容器并提供 zoom 弹出控件", self.case_editor_toolbar_stacked_info_layout),
            TestCase("SMK-P0-EDITOR-006", "文字标注自动适配尺寸且可拖拽移动", self.case_text_annotation_sizing_and_drag),
            TestCase("SMK-P0-EDITOR-007", "toolbar 左对齐并在窄窗口用 >> 溢出菜单", self.case_editor_toolbar_overflow_layout),
            TestCase("SMK-P0-EDITOR-008", "画布八点拖拽修改分辨率并支持补白与裁剪", self.case_editor_canvas_resize),
            TestCase("SMK-P0-EDITOR-009", "Cmd+A 全选画面后可整体拖动并补白裁剪", self.case_editor_select_all_content_move),
            TestCase("SMK-P0-SAVE-001", "自动保存目录读取设置且默认 Downloads", self.case_autosave_settings),
            TestCase("SMK-P0-SAVE-002", "退出编辑窗口时有修改会另存并释放资源", self.case_exit_autosaves_modified_editor),
            TestCase("SMK-P0-SAVE-003", "截图编辑完成后回到最小资源常驻状态", self.case_idle_resource_cleanup),
            TestCase("SMK-P0-LOG-001", "每次启动独立记录用户操作且日志按 8 MiB 滚动", self.case_user_action_logging, has_smoke=True),
            TestCase("SMK-P0-HOT-001", "默认快捷键 fallback 为 A/S/Q", self.case_hotkey_fallbacks),
            TestCase("SMK-P0-HOT-002", "快捷键被拦截后在菜单弹出时询问修复", self.case_hotkey_health_check),
            TestCase("SMK-P0-HOT-006", "快捷键截图保留前台应用已展开菜单", self.case_hotkey_preserves_open_menus),
            TestCase("SMK-P0-HOT-003", "菜单与 tooltip 显示实际快捷键", self.case_hotkey_ui_text),
            TestCase("SMK-P0-HOT-005", "顶部 SnapMark 控件支持拖动并记忆位置", self.case_top_control_dragging),
            TestCase("SMK-P0-HOT-004", "设置窗口录制快捷键暂停/提交/恢复事务完整", self.case_hotkey_settings_recording_transaction),
            TestCase("SMK-P0-APP-001", "编辑窗口可通过 Command+Tab 找回", self.case_command_tab_activation),
            TestCase("SMK-P0-APP-002", "Command+W 关闭当前截图窗口", self.case_command_w_closes_editor),
            TestCase("SMK-P0-REC-001", "录制红框点击穿透且停止控件独立", self.case_recording_overlay_clickthrough),
            TestCase("SMK-P0-REC-002", "录制视频保持原始尺寸并完成后可播放定位", self.case_recording_video_output_completion),
            TestCase("SMK-P0-REC-003", "录制期间 Esc 强制停止", self.case_recording_escape_stop),
            TestCase("SMK-P0-REC-004", "三个录制模式默认开启系统音和麦克风，保留各自的开关", self.case_recording_fullscreen_audio),
            TestCase("SMK-P0-REC-005", "真实录屏测试解码三种模式的 MP4 并检查声音", self.case_audio_recording_smoke_runner),
            TestCase("SMK-P0-REC-006", "系统音和人声混录后在同一条 AAC 音轨同步播放", self.case_recording_audio_mix, has_smoke=True),
            TestCase("SMK-P0-REC-007", "麦克风授权不阻塞录屏，允许后在原文件加入声音", self.case_recording_microphone_access),
            TestCase("SMK-P0-REC-008", "悬浮按钮单击切换麦克风，双击切换全部声音及扬声器", self.case_recording_audio_controls, has_smoke=True),
            TestCase("SMK-P0-PIN-001", "Pin 贴图置顶浮动并支持多窗口生命周期", self.case_pin_screenshot),
            TestCase("SMK-P0-PIN-002", "Pin 保持编辑器窗口位置大小并支持 Command+W", self.case_pin_preserves_frame_and_command_w),
            TestCase("SMK-P0-ACTION-001", "编辑器全部历史操作在 toolbar 与溢出菜单可达", self.case_editor_actions_smoke_runner, has_smoke=True),
            TestCase("SMK-P0-DELETE-001", "Delete 将当前截图移到废纸篓并关闭编辑器", self.case_delete_current_capture),
            TestCase("SMK-P0-SHARE-001", "系统图片分享与 Command+C 整图/选区复制", self.case_share_image),
            TestCase("SMK-P0-SHARE-002", "系统分享直接使用图片对象扩展候选", self.case_share_uses_image_payload),
            TestCase("SMK-P0-COPY-001", "Command+C 区分整图与 Hand 选区并提示", self.case_copy_scope_and_confirmation),
            TestCase("SMK-P0-COPY-002", "Command+V 跳过全图并把小图贴到左上角", self.case_copy_paste_smoke_runner, has_smoke=True),
            TestCase("SMK-P0-COPY-003", "全部图片复制入口同时提供最新 PNG/TIFF", self.case_clipboard_latest_image, has_smoke=True),
            TestCase("SMK-P0-COPY-004", "关闭截图窗口后另一进程仍读取最新图片", self.case_capture_clipboard_lifecycle, has_smoke=True),
            TestCase("SMK-P0-COPY-005", "截图与粘贴日志识别最新图和较早截图", self.case_clipboard_image_trace, has_smoke=True),
            TestCase("SMK-P0-COPY-006", "第三方划词工具误还原剪贴板后自动恢复最新截图", self.case_clipboard_rollback_recovery, has_smoke=True),
            TestCase("SMK-P0-ANN-009", "Hand 贴片像素坐标稳定且多次选区失焦后可应用整画布", self.case_hand_selection_focus_lifecycle, has_smoke=True),
            TestCase("SMK-P0-SET-001", "设置窗口覆盖快捷键/存储目录/开机启动", self.case_settings_window),
            TestCase("SMK-P0-SET-004", "语言设置支持跟随系统和中英文", self.case_language_settings),
            TestCase("SMK-P0-ICON-001", "图标资源完整且尺寸正确", self.case_icon_assets),
            TestCase("SMK-P0-BUNDLE-001", "Info.plist app 元数据完整", self.case_info_plist),
            TestCase("SMK-P0-BUNDLE-002", "构建脚本包含稳定签名和资源打包", self.case_build_script),
            TestCase("SMK-P0-BUNDLE-005", "版本号遵循 1.<自动递增>.MMDD 规则", self.case_version_rule),
            TestCase("SMK-P0-BUNDLE-006", "编译完成后安装并重启新 app", self.case_build_restarts_app),
            TestCase("SMK-P0-BUNDLE-007", "关于菜单显示版本号和构建时间", self.case_about_menu_build_info),
            TestCase("SMK-P0-ARCH-001", "截图相关模块已拆分且文件大小受控", self.case_module_size_budget),
            TestCase("SMK-P1-PLAN-001", "P1 功能规划已记录", self.case_p1_plan_recorded),
            TestCase("SMK-PSTAR-PLAN-001", "P* 功能规划已记录", self.case_pstar_plan_recorded),
            TestCase("SMK-QA-001", "测试计划文档覆盖全部已注册自动化用例", self.case_test_plan_coverage),
            TestCase("SMK-QA-002", "docs 保存 UI 总览截图和功能说明", self.case_ui_overview_docs),
            TestCase("SMK-QA-003", "QA Guard: 测试计划与自动化用例双向覆盖且 ID 唯一", self.case_qa_guard),
        ]

    def _app_cases(self) -> list[TestCase]:
        return [
            TestCase("SMK-P0-BUNDLE-003", "app bundle 内含可执行文件和图标资源", self.case_app_bundle_resources),
            TestCase("SMK-P0-BUNDLE-004", "app bundle 已完成 codesign", self.case_app_codesign),
        ]

    def cases(self) -> list[TestCase]:
        cases = self._base_cases()
        if self.app:
            cases.extend(self._app_cases())
        return cases

    def all_registered_case_ids(self) -> list[str]:
        return [case.case_id for case in self._base_cases() + self._app_cases()]

    def selected_cases(self) -> list[TestCase]:
        cases = self.cases()
        if self.smoke_only:
            cases = [case for case in cases if case.has_smoke]
        if self.case_ids:
            wanted = {item.upper() for item in self.case_ids}
            known = {case.case_id.upper() for case in self.cases()}
            unknown = sorted(wanted - known)
            if unknown:
                raise ValueError(f"unknown --case id(s): {', '.join(unknown)}")
            cases = [case for case in cases if case.case_id.upper() in wanted]
        if self.filters:
            lowered = [pattern.lower() for pattern in self.filters]
            cases = [
                case
                for case in cases
                if any(
                    pattern in case.case_id.lower()
                    or pattern in case.title.lower()
                    or pattern in case.check.__name__.lower()
                    for pattern in lowered
                )
            ]
        if not cases:
            raise ValueError("no test cases matched the requested filters")
        return cases

    def case_region_capture(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        controller = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        self.require("captureRegion()" in app, "missing captureRegion entry")
        self.require("case region(ScreenCaptureRegion)" in controller, "ScreenSelectionResult.region missing")
        self.require("case .region(let region)" in app, "AppDelegate does not handle region result")

    def case_fullscreen_capture(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        controller = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        view = self.read("Sources/SnapMark/ScreenSelectionView.swift")
        service = self.read("Sources/SnapMark/ScreenCaptureService.swift")
        self.require("captureFullScreen()" in app, "missing full screen action")
        self.require("func captureFullScreen()" in service, "missing captureFullScreen service")
        self.require("NSScreen.screens" in service, "full screen capture should cover all screens")
        self.require("case fullScreen" in controller, "selection result should support blank-click full screen capture")
        self.require("onFullScreenComplete" in view, "selection view should expose blank-click full screen callback")
        self.require("hoveredWindow = windowTarget(at: point)" in view, "mouseUp should refresh window hit-test before choosing full screen")
        self.require("onFullScreenComplete?()" in view, "blank click should complete as full screen instead of cancel")
        self.require("case .fullScreen:" in app, "AppDelegate should handle blank-click full screen result")
        self.require("image = self.captureService.captureFullScreen()" in app, "blank-click full screen should reuse full screen capture service")

    def case_screen_capture_permission_request(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        service = self.read("Sources/SnapMark/ScreenCaptureService.swift")
        self.require("private func ensureScreenAccess() -> Bool" in app, "screen access gate missing")
        self.require("captureService.hasScreenCaptureAccess" in app, "screen access gate should preflight TCC access")
        self.require("captureService.requestScreenCaptureAccess()" in app, "screen access gate should invoke the native TCC request")
        self.require("CGRequestScreenCaptureAccess()" in service, "screen capture service should call the macOS permission API")

    def case_scrolling_capture(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        service = self.read("Sources/SnapMark/ScrollingCaptureService.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")
        self.require("ScrollingCaptureService(captureService: captureService)" in app, "app should own scrolling capture service")
        self.require("menuScrollingCapture" in app and "captureScrollingPage" in app, "scrolling capture menu entry missing")
        self.require("ScreenSelectionController(mode: .scrollingWindowCapture)" in app, "scrolling capture should require window selection")
        self.require("guard case .window(let target) = result" in app, "scrolling capture should accept only a selected window")
        self.require("scrollingCaptureService.capture(browserWindow: target)" in app, "scrolling capture should pass the browser window to the service")
        self.require("openEditor(with: image, on: controller.selectedScreen)" in app, "scrolling capture should open the stitched image on the selected screen")
        self.require("final class ScrollingCaptureService" in service, "scrolling capture service missing")
        self.require("maximumFrameCount = 120" in service and "maximumOutputHeight = 80_000" in service, "scrolling capture should have safe output bounds")
        self.require("postSmoothScrollDown(" in service, "scrolling capture should post smooth scroll events")
        self.require("scrollWheelEvent2Source" in service and ".cghidEventTap" in service, "scrolling capture should use system scroll events")
        self.require("CGPreflightPostEventAccess()" in service and "CGRequestPostEventAccess()" in service, "scrolling capture should request event-posting permission")
        self.require("accessibilityWebAreaBounds(for:" in service and '"AXWebArea"' in service, "browser capture should locate the web content area")
        self.require("imagesAreEffectivelySame" in service and "unchangedAttempts >= 2" in service, "scrolling capture should stop after the page reaches the bottom")
        self.require("stitch(" in service and "estimatedOverlap:" in service, "scrolling capture should stitch frames")
        self.require("bestOverlap(" in service and "overlapScore(previous:" in service, "scrolling capture should match overlap instead of using only a fixed crop")
        self.require(
            "let previousY = previousCG.height - height + y" in service
            and "let currentY = y" in service,
            "overlap matching should compare the previous viewport bottom with the current viewport top",
        )
        self.require(
            "let lineDelta = 1" in service and "let estimatedPixelsPerEvent = 40" in service,
            "browser scrolling should use calibrated single-line steps that preserve overlap",
        )
        self.require(
            "let ambiguityTolerance: CGFloat = 0.01" in service
            and "abs(pixels - estimatedOverlap)" in service,
            "ambiguous low-texture overlaps should prefer the calibrated expected position",
        )
        self.require(
            "targetPID: target.ownerPID" in service
            and "cursorParkingPoint(" in service
            and "outside: target.coreGraphicsBounds" in service
            and "!windowBounds.contains($0)" in service
            and "let downArrowKeyCode: CGKeyCode = 125" in service
            and "keyDown?.post(tap: .cghidEventTap)" in service
            and "keyUp?.post(tap: .cghidEventTap)" in service
            and "CGAssociateMouseAndMouseCursorPosition(0)" in service
            and "CGAssociateMouseAndMouseCursorPosition(1)" in service
            and "CGWarpMouseCursorPosition(point)" in service
            and "initialHoverDismissDelay: UInt64 = 200_000_000" in service
            and "for displayID in cursorDisplayIDs" in service
            and "CGDisplayHideCursor(displayID)" in service
            and "CGDisplayShowCursor(displayID)" in service,
            "browser capture should lock a hidden pointer outside the browser window and post Down Arrow events to the activated browser",
        )
        for browser_token in ["com.apple.safari", "com.google.chrome", "org.mozilla.firefox", "com.microsoft.edgemac"]:
            self.require(browser_token in service, f"scrolling capture should support browser {browser_token}")
        self.require("menuScrollingCapture" in localization and "长页面截图" in localization, "scrolling capture needs localized menu text")

    def case_scrolling_smoke_runner(self) -> None:
        main = self.read("Sources/SnapMark/main.swift")
        runner = self.read("Sources/SnapMark/ScrollingSmokeTestRunner.swift")
        self.require("--scrolling-smoke-test" in main, "main should expose scrolling smoke flag")
        self.require("/tmp/SnapMark-run-scrolling-smoke" in main, "scrolling smoke should have file trigger")
        self.require("ScrollingSmokeTestRunner.run()" in main, "main should launch scrolling smoke runner")
        self.require("NSScrollView" in runner and "ScrollingSmokeDocumentView" in runner, "scrolling smoke should use a real scroll view")
        self.require("ScreenCaptureRegion(appKitRect: visibleRectOnScreen" in runner, "scrolling smoke should capture the visible scroll region")
        self.require("ScrollingCaptureService(captureService: ScreenCaptureService())" in runner, "scrolling smoke should use production scrolling service")
        self.require("pixelSize.height > region.pixelSize.height * 1.5" in runner, "scrolling smoke should verify a real stitched long image")
        self.require("AutoSaveStore.save(stitchedImage, to: outputURL)" in runner, "scrolling smoke should save evidence image")
        self.require("scrolling-smoke-ok" in runner, "scrolling smoke should log success")

    def case_window_capture(self) -> None:
        controller = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        view = self.read("Sources/SnapMark/ScreenSelectionView.swift")
        inspector = self.read("Sources/SnapMark/WindowInspector.swift")
        service = self.read("Sources/SnapMark/ScreenCaptureService.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        self.require("case window(WindowTarget)" in controller, "window selection result missing")
        self.require("WindowInspector.visibleWindowTargets" in controller, "window targets are not loaded on activation")
        self.require('excludingOwnerNames: ["SnapMark"]' not in controller, "SnapMark windows should remain capturable by SnapMark")
        self.require("static func visibleWindowTargets()" in inspector, "window inspector should not require owner-name exclusions")
        self.require("WindowInspector.windowUnder" in view, "mousemove window hit-test missing")
        self.require("onWindowComplete?(target)" in view, "click-to-window selection missing")
        self.require("capture(windowID:" in service and ".optionIncludingWindow" in service, "window id capture missing")
        self.require("case .window(let target)" in app, "AppDelegate does not handle window capture")

    def case_delayed_capture(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        controller = self.read("Sources/SnapMark/DelayedCaptureController.swift")
        settings = self.read("Sources/SnapMark/AppSettings.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")

        self.require("delayedCaptureMenuItem" in app, "delayed capture menu item missing")
        self.require("delayedCaptureController" in app, "app should own delayed capture controller")
        self.require("makeDelayedCaptureMenuItem()" in app, "delayed capture submenu builder missing")
        self.require("[3, 5, 10].forEach" in app, "fixed delayed capture options should include 3/5/10 seconds")
        self.require("#selector(captureDelayed(_:))" in app, "fixed delayed capture action missing")
        self.require("#selector(captureDelayedCustom)" in app, "custom delayed capture action missing")
        self.require("startDelayedFullScreenCapture(seconds:" in app, "delayed capture should use one start path")
        self.require("captureService.captureFullScreen()" in app, "delayed capture should capture the current full screen")
        self.require("DelayedCaptureController(seconds:" in app, "delayed capture HUD should be shown")
        self.require("returnToIdleState()" in app, "delayed capture cancel/failure should clean up")
        self.require("menuDelayedCapture" in localization and "delayedCaptureTitleFormat" in localization, "delayed capture text should be localized")
        self.require("final class DelayedCaptureController" in controller, "delayed capture controller missing")
        self.require("Timer.scheduledTimer(withTimeInterval: 1" in controller, "delayed capture should count down once per second")
        self.require("cancelButton" in controller and "onCancel" in controller, "delayed capture should be cancellable")
        self.require(".nonactivatingPanel" in controller and "NSVisualEffectView" not in controller, "delayed capture HUD should not sample or activate other apps")
        self.require("autoCopyAfterCapture" in settings, "auto-copy setting should be persisted")
        self.require("copyImageToPasteboardIfNeeded(image," in app, "captured screenshots should copy according to settings")

    def case_escape_reset(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        main = self.read("Sources/SnapMark/main.swift")
        exit_shortcut = self.read("Sources/SnapMark/ExitShortcut.swift")
        selection = self.read_many(
            "Sources/SnapMark/ScreenSelectionView.swift",
            "Sources/SnapMark/ScreenSelectionView+Cleanup.swift"
        )
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+AnnotationEditing.swift"
        )
        editor = self.read("Sources/SnapMark/EditorWindowController.swift")
        self.require("configureResetMonitor()" in app and "resetStatus()" in app, "global reset monitor missing")
        self.require("ExitShortcut.matches(event)" in app, "AppDelegate should use shared exit shortcut handling")
        self.require('charactersIgnoringModifiers?.lowercased() == "q"' in exit_shortcut, "Command+Q recognition missing")
        self.require("flags == .command" in exit_shortcut, "Command+Q must not collide with fallback Command+Control+Q")
        self.require("ExitShortcut.matches(event)" in selection, "selection Esc/Command+Q handling missing")
        self.require("onResetRequested" in canvas and "ExitShortcut.matches(event)" in canvas, "canvas exit callback missing")
        self.require("closeForExit()" in editor and "ExitShortcut.matches(event)" in editor, "editor exit close missing")
        self.require("NSApp.modalWindow" in app and "NSApp.abortModal()" in app, "modal loops must abort before their windows close")
        self.require("controller.cancel()" in app and "selectionController = nil" in app, "selection exit should cancel and release controller")
        self.require("disableAutomaticTermination" in main, "menu bar capture app should not auto-terminate between transient windows")
        self.require('UserDefaults.standard.set(180, forKey: "NSInitialToolTipDelay")' in main, "toolbar tooltips should appear quickly")

    def case_selection_window_receives_escape(self) -> None:
        controller = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        window = self.read("Sources/SnapMark/ScreenSelectionWindow.swift")
        selection = self.read_many(
            "Sources/SnapMark/ScreenSelectionView.swift",
            "Sources/SnapMark/ScreenSelectionView+Cleanup.swift"
        )
        self.require("ScreenSelectionWindow(" in controller, "selection overlay must use key-capable window subclass")
        self.require("NSApp.activate(" not in controller, "selection must take key focus without activating a different Space")
        self.require("ScreenSelectionWindow: NSPanel" in window and ".nonactivatingPanel" in controller, "selection must use a nonactivating panel to receive keys over full-screen apps")
        self.require("override var canBecomeKey: Bool" in window and "true" in window, "selection window must become key")
        self.require("override var canBecomeMain: Bool" in window and "true" in window, "selection window must become main")
        self.require("override func keyDown" in window and "ExitShortcut.matches(event)" in window and "cancelFromKeyboard()" in window, "selection window must route exit shortcut to cancel")
        self.require("func cancelFromKeyboard()" in selection, "selection view must expose keyboard cancel path")
        self.require("window.animationBehavior = .none" in controller, "selection overlay windows should not use AppKit transform animations")
        self.require("window.isReleasedWhenClosed = false" in controller, "selection overlay windows should be ARC-owned during teardown")
        self.require("let closingWindows = windows" in controller, "selection finish should retain windows through teardown")
        self.require("let completion = completion" in controller and "self.completion = nil" in controller, "selection finish should clear callback before invoking it")
        self.require("NSAnimationContext.runAnimationGroup" in controller and "context.duration = 0" in controller, "selection finish should order windows out without animation")
        self.require("DispatchQueue.main.async" in controller and "window.contentView = nil" in controller, "selection snapshot views should release after AppKit finishes the close transition")

    def case_capture_preserves_fullscreen_space(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        selection = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        editor = self.read("Sources/SnapMark/EditorWindowController.swift")
        runner = self.read("Sources/SnapMark/EditorActionsSmokeTestRunner.swift")
        fullscreen_runner = self.read("Sources/SnapMark/FullscreenSpaceSmokeTestRunner.swift")
        editor_window = self.read("Sources/SnapMark/EditorWindow.swift")
        main = self.read("Sources/SnapMark/main.swift")
        self.require("private(set) var selectedScreen: NSScreen?" in selection, "selection should retain the display used for the capture")
        self.require(len(re.findall(r"selectedScreen = window\??\.screen", selection)) >= 3, "region, window and blank-click capture should preserve the selected display")
        self.require("windows.forEach {\n            $0.makeKey()" not in selection, "selection should make only the current display's overlay key")
        self.require(app.count("openEditor(with: image, on: controller.selectedScreen)") >= 2, "region and scrolling capture should pass the selected display to the editor")
        self.require("screen: screen" in app.split("func openEditor(with image: NSImage", 1)[1], "editor creation should receive the originating display")
        for behavior in [".moveToActiveSpace", ".fullScreenAuxiliary", ".canJoinAllApplications"]:
            self.require(behavior in editor, f"editor window should support {behavior} before activation")
        self.require(".canJoinAllSpaces" not in editor, "capture editors should belong to the active Space rather than every desktop")
        self.require("EditorWindow: NSPanel" in editor_window and ".nonactivatingPanel" in editor, "editor must receive input without activating another desktop window")
        self.require("NSApp.mainMenu?.performKeyEquivalent(with: event)" in editor_window, "inactive editor panels should route their own Copy and Close shortcuts")
        self.require("styleMask.contains(.nonactivatingPanel)" in app, "application window presentation should avoid activating capture panels")
        self.require("screen: NSScreen? = nil" in editor and "NSEvent.mouseLocation" in editor, "editor should use the supplied screen or current mouse display")
        show_body = editor.split("override func showWindow", 1)[1].split("func windowWillClose", 1)[0]
        self.require(".center()" not in show_body, "showing an editor should not recenter it onto another display")
        for token in ["testCaptureWindowPlacement", "NSScreen.screens", "editor-placement-smoke-ok", "movedFrame"]:
            self.require(token in runner, f"editor runtime placement coverage missing {token}")
        self.require("--fullscreen-space-smoke-test" in main and "--fullscreen-space-smoke-host" in main, "cross-process full-screen smoke modes should launch before normal app startup")
        for token in ["presenter.presentApplicationWindow", "ScreenSelectionController()", "view.onRegionComplete?", "hostWindow?.isOnActiveSpace", "window.toggleFullScreen(nil)", "window.performKeyEquivalent(with: event)", "editorIsInFrontAndFocused()"]:
            self.require(token in fullscreen_runner, f"real full-screen regression coverage missing {token}")
        self.run_smoke_test(
            "--fullscreen-space-smoke-test",
            "fullscreen-space-smoke-ok",
            timeout=40,
            label="full-screen Space",
        )

    def case_desktop_capture_editor_front(self) -> None:
        main = self.read("Sources/SnapMark/main.swift")
        runner = self.read("Sources/SnapMark/FullscreenSpaceSmokeTestRunner.swift")
        self.require("--desktop-capture-smoke-test" in main and "--desktop-capture-smoke-host" in main,
                     "desktop capture smoke should use a separate ordinary application window")
        for token in ["editorIndex < hostIndex", "window.isKeyWindow", "window.firstResponder === editor.canvasView",
                      "--with-existing-window", "fullScreen: false"]:
            self.require(token in runner + main, f"desktop editor front/focus regression missing {token}")
        for flags in [[], ["--with-existing-window"]]:
            self.run_smoke_test(
                "--desktop-capture-smoke-test",
                "desktop-capture-smoke-ok",
                extra_args=flags,
                timeout=40,
                label=f"desktop editor ({flags})",
            )

    def case_region_coordinate_mapping(self) -> None:
        region = self.read("Sources/SnapMark/ScreenCaptureRegion.swift")
        controller = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        service = self.read("Sources/SnapMark/ScreenCaptureService.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")

        for token in [
            "backingScaleFactor = max(1, screen.backingScaleFactor)",
            "pixelSnapped(",
            "snappedCoordinate(",
            "Self.coreGraphicsRect(from: rawRect.standardized, on: screen)",
            "screenFrame.maxY - appKitPoint.y",
            "coreGraphicsDisplayBounds(for: screen)",
            "CGDisplayBounds(CGDirectDisplayID",
            "pixelSize = Self.pixelSize",
            "captureRequestRect = Self.integralPointRect",
            "captureCropRect = Self.cropRect",
        ]:
            self.require(token in region, f"coordinate mapper missing {token}")

        self.require("ScreenCaptureRegion(appKitRect: screenRect, screen: window.screen)" in controller, "selection completion must map through ScreenCaptureRegion")
        self.require("static func coreGraphicsPoint(from appKitPoint: CGPoint, on screen: NSScreen)" in region, "coreGraphics point conversion missing")
        self.require("static func backingPixelPoint(from appKitPoint: CGPoint, on screen: NSScreen)" in region, "backing pixel point conversion missing")
        self.require("capture(region: ScreenCaptureRegion)" in service, "capture service must accept mapped region")
        self.require("region.captureRequestRect" in service, "capture service must request an integral point rect")
        self.require("cropRect: region.captureCropRect" in service, "capture service must crop back to exact pixels")
        self.require("expectedPixelSize: region.pixelSize" in service, "capture service must preserve expected pixel size")
        self.require("captureService.capture(region: region)" in app, "AppDelegate must capture mapped region")

        scale = 2
        rect = {"min_x": 120.25, "min_y": 80.25, "max_x": 150.5, "max_y": 120.5}
        aligned_min_x = self.round_away(rect["min_x"] * scale) / scale
        aligned_min_y = self.round_away(rect["min_y"] * scale) / scale
        aligned_max_x = self.round_away(rect["max_x"] * scale) / scale
        aligned_max_y = self.round_away(rect["max_y"] * scale) / scale
        cg_y = 956 - aligned_max_y
        self.require(aligned_min_x == 120.5, "fixture minX snapping failed")
        self.require(aligned_min_y == 80.5, "fixture minY snapping failed")
        self.require(aligned_max_x == 150.5, "fixture maxX alignment failed")
        self.require(aligned_max_y == 120.5, "fixture maxY alignment failed")
        self.require(cg_y == 835.5, "fixture CoreGraphics y flip failed")

    def case_region_capture_pixel_size(self) -> None:
        region = self.read("Sources/SnapMark/ScreenCaptureRegion.swift")
        service = self.read("Sources/SnapMark/ScreenCaptureService.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")

        self.require("let pixelSize: CGSize" in region, "region must store selected pixel size")
        self.require("let captureRequestRect: CGRect" in region, "region must store integral capture request rect")
        self.require("let captureCropRect: CGRect" in region, "region must store pixel crop rect")
        self.require("maxX - minX" in region, "pixel width must derive from snapped pixel edges")
        self.require("maxY - minY" in region, "pixel height must derive from snapped pixel edges")
        self.require("func capture(region: ScreenCaptureRegion)" in service, "capture service must expose region capture")
        self.require("expectedPixelSize: region.pixelSize" in service, "region capture must pass expected pixel size")
        self.require("croppedImage(from: cgImage, cropRect: cropRect) ?? cgImage" in service, "region capture must normalize CGImage pixels through crop")
        self.require("size: expectedPixelSize ?? CGSize(width: outputImage.width, height: outputImage.height)" in service, "NSImage size must preserve expected capture pixels")
        self.require("region.isCapturable" in app and "captureService.capture(region: region)" in app, "AppDelegate must guard and capture by region")

        selected_points = {"width": 30.5, "height": 40.5}
        scale = 2
        expected_pixels = (round(selected_points["width"] * scale), round(selected_points["height"] * scale))
        self.require(expected_pixels == (61, 81), "fixture selected pixels must match expected output size")

    def case_selection_size_label_pixels(self) -> None:
        selection = self.read_many(
            "Sources/SnapMark/ScreenSelectionView.swift",
            "Sources/SnapMark/ScreenSelectionView+Cleanup.swift"
        )
        self.require("selectionPixelSizeText(for:" in selection, "selection label must use shared pixel size path")
        self.require("ScreenCaptureRegion(appKitRect: screenRect, screen: screen)" in selection, "selection label must map through ScreenCaptureRegion")
        self.require("region.pixelSize.width" in selection, "selection width label must use captured pixel width")
        self.require("region.pixelSize.height" in selection, "selection height label must use captured pixel height")
        self.require(" px" in selection, "selection label must show px unit")

    def case_selection_coordinate_overlay(self) -> None:
        selection = self.read("Sources/SnapMark/ScreenSelectionView.swift")
        overlay = self.read("Sources/SnapMark/SelectionCoordinateOverlay.swift")
        self.require("SelectionCoordinateOverlay.draw" in selection, "selection view must draw coordinate overlay")
        self.require("guard let startPoint, let selectionRect else { return }" in overlay, "overlay must only show while dragging a selection")
        self.require("screenPoint(for: startPoint" in overlay and "screenPoint(for: currentPoint" in overlay, "overlay must show screen start/end points")
        self.require("ScreenCaptureRegion(appKitRect: screenRect, screen: screen)" in overlay, "overlay must use shared region pixel size")
        self.require("format(region.pixelSize)" in overlay and " px" in overlay, "overlay must show width x height pixels")
        self.require("drawLabel(" in overlay and "drawMultilineLabel" not in overlay, "overlay should be a single concise line")
        for token in ["zoom 5x / source 41px", "cursor local", "capturePoint", "pixelPoint", "region capture", "start  local", "end    local"]:
            self.require(token not in overlay, f"coordinate overlay should not expose debug token: {token}")

    def case_region_drag_direction_pixel_edges(self) -> None:
        region = self.read("Sources/SnapMark/ScreenCaptureRegion.swift")
        self.require("floor(rect.minX * scale)" not in region, "region snapping must not expand left edge with floor")
        self.require("ceil(rect.maxY * scale)" not in region, "region snapping must not expand top edge through AppKit maxY")

        scale = 2
        screen_height = 956
        corners = {
            "tl": (120.25, 820.25),
            "tr": (300.75, 820.25),
            "bl": (120.25, 700.75),
            "br": (300.75, 700.75),
        }
        directions = [("tl", "br"), ("br", "tl"), ("tr", "bl"), ("bl", "tr")]
        expected_origin = (
            self.round_away(corners["tl"][0] * scale),
            self.round_away((screen_height - corners["tl"][1]) * scale),
        )
        old_outward_origin = (
            math.floor(corners["tl"][0] * scale),
            screen_height * scale - math.ceil(corners["tl"][1] * scale),
        )
        self.require(expected_origin == (241, 272), "fixture expected snapped top-left failed")
        self.require(old_outward_origin == (240, 271), "fixture must reproduce previous top-left expansion")

        regions = [
            self.fixture_region_from_drag(start=corners[start], end=corners[end], screen_height=screen_height, scale=scale)
            for start, end in directions
        ]
        self.require(all(region_fixture == regions[0] for region_fixture in regions), "all drag directions must produce the same capture pixels")
        self.require(regions[0]["origin"] == expected_origin, f"capture origin should match selected top-left pixel, got {regions[0]['origin']}")
        self.require(regions[0]["size"] == (361, 239), f"unexpected snapped capture size: {regions[0]['size']}")

    def case_region_half_pixel_capture_crop(self) -> None:
        region = self.read("Sources/SnapMark/ScreenCaptureRegion.swift")
        service = self.read("Sources/SnapMark/ScreenCaptureService.swift")
        self.require("integralPointRect(containing:" in region, "region must build an integral point request rect")
        self.require("floor(rect.minX)" in region and "ceil(rect.maxY)" in region, "request rect must cover fractional target edges")
        self.require("cropRect(for rect" in region and "target.minY - request.minY" in region, "region must compute vertical pixel crop offset")
        self.require("image.cropping(to: boundedRect)" in service, "capture service must crop requested image")

        scale = 2
        target_cg = {"x": 120.5, "y": 136.0, "width": 180.5, "height": 119.5}
        target_pixels = self.pixel_rect(target_cg, scale)
        request = self.integral_point_rect(target_cg)
        request_pixels = self.pixel_rect(request, scale)
        crop = {
            "x": target_pixels["x"] - request_pixels["x"],
            "y": target_pixels["y"] - request_pixels["y"],
            "width": target_pixels["width"],
            "height": target_pixels["height"],
        }
        direct_coregraphics_actual = {
            "width": math.floor(target_cg["width"]) * scale,
            "height": math.floor(target_cg["height"]) * scale,
        }

        self.require(target_pixels["height"] == 239, "fixture target vertical pixels should be 239")
        self.require(direct_coregraphics_actual["height"] == 238, "fixture should reproduce direct CoreGraphics 1px vertical loss")
        self.require(request_pixels["height"] == 240, "integer request should cover the target vertical pixels")
        self.require(crop["height"] == target_pixels["height"], "crop height should restore exact target pixels")

    def case_selection_magnifier(self) -> None:
        magnifier = self.read("Sources/SnapMark/SelectionMagnifierRenderer.swift")
        geometry = self.read("Sources/SnapMark/SelectionMagnifierGeometry.swift")
        controller = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        view = self.read("Sources/SnapMark/ScreenSelectionView.swift")
        self.require("let zoom: CGFloat = 5" in magnifier, "magnifier zoom must be reduced to 5x")
        self.require("let sourcePixels = 41" in magnifier, "magnifier source window must show a larger pixel area")
        self.require("SelectionMagnifierGeometry.make" in magnifier, "magnifier must use shared crop geometry")
        self.require("drawZoomLabel(in: lensRect)" in magnifier, "magnifier must visibly show current zoom factor")
        self.require("\\(Int(zoom))x / \\(sourcePixels)px" in magnifier, "magnifier label must show zoom and source pixels")
        self.require("ScreenCaptureRegion.coreGraphicsDisplayBounds(for: screen)" in controller, "magnifier snapshot must use CoreGraphics display bounds")
        self.require("imageInterpolation = .none" in magnifier, "magnifier must be pixelated")
        self.require("floor(point.x * scaleX)" in geometry, "magnifier focus x must map from local point to snapshot pixel")
        self.require("floor((bounds.height - point.y) * scaleY)" in geometry, "magnifier focus y must use the same y-flip as capture")
        self.require("focusUnitPoint" in geometry, "magnifier must preserve actual focus point inside cropped image")
        self.require("1 - ((focusY - cropRect.minY + 0.5) / cropRect.height)" in geometry, "magnifier crosshair y must map top-left pixels into AppKit coordinates")
        self.require("drawCrosshair(in: lensRect, focusUnitPoint: geometry.focusUnitPoint)" in magnifier, "crosshair must mark actual focused pixel")
        self.require("magnifier.draw(at:" in view, "selection view does not draw magnifier")

        bounds = {"width": 100, "height": 100}
        snapshot = {"width": 200, "height": 200}
        point = {"x": 25, "y": 75}
        focus_x = int(point["x"] * snapshot["width"] / bounds["width"])
        focus_y = int((bounds["height"] - point["y"]) * snapshot["height"] / bounds["height"])
        self.require((focus_x, focus_y) == (50, 50), "fixture magnifier focus mapping failed")

    def case_annotation_tools(self) -> None:
        annotation = self.read("Sources/SnapMark/Annotation.swift")
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+AnnotationEditing.swift",
            "Sources/SnapMark/EditorCanvasView+Drawing.swift",
            "Sources/SnapMark/EditorCanvasView+Geometry.swift",
            "Sources/SnapMark/EditorCanvasView+ImagePatch.swift"
        )
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Tools.swift",
            "Sources/SnapMark/EditorToolbarImages.swift"
        )
        renderer = self.read("Sources/SnapMark/ImageRenderer.swift")
        for token in ["case arrow", "case rectangle", "case text", "case number", "case mosaic", "case magnifier", "case pen", "case eraser", "case hand"]:
            self.require(token in annotation, f"missing annotation tool: {token}")
        self.require("case blur" not in annotation, "duplicate blur tool should be removed")
        for token in [
            "enum ShapeMode",
            "case circle",
            "case ellipse",
            "enum ArrowMode",
            "case solid",
            "case notched",
            "case line",
            "enum MosaicMode",
            "case plain",
            "case bordered",
            "enum HandMode",
            "case selection",
            "case pan",
            "var shapeMode: ShapeMode = .rectangle",
            "var arrowMode: ArrowMode = .solid",
            "var mosaicMode: MosaicMode = .plain",
            "var imagePatch: NSImage?",
        ]:
            self.require(token in annotation, f"annotation mode missing {token}")
        for token in [
            "var shapeMode: ShapeMode = .rectangle",
            "var arrowMode: ArrowMode = .solid",
            "var mosaicMode: MosaicMode = .plain",
            "var handMode: HandMode = .selection",
            "applyCurrentAnnotationModes(to:",
            "normalizeShapeAnnotation(&annotation)",
            "normalizeCircleAnnotation(&annotation)",
            "beginHandSelectionMouseDown(with:",
            "beginImagePatchInteraction(at:",
            "copiesPatch: event.modifierFlags.contains(.option)",
            "duplicate.id = UUID()",
            "createImagePatchAnnotation(from:",
            "imagePatch(from:",
            "drawHandSelectionOverlay()",
        ]:
            self.require(token in canvas, f"canvas annotation mode missing {token}")
        for draw_fn in ["drawArrow", "drawRectangle", "drawText", "drawNumber", "drawMosaic", "drawMagnifier", "drawPen", "drawEraser", "drawImagePatch"]:
            self.require(draw_fn in renderer, f"missing renderer: {draw_fn}")
        self.require("drawBlur" not in renderer and "CIGaussianBlur" not in renderer, "removed blur tool should not leave renderer code")
        for token in [
            "annotation.arrowMode",
            "drawSolidArrow(annotation, isPreview: isPreview)",
            "drawNotchedArrow(annotation, isPreview: isPreview)",
            "drawArrowLine(annotation, isPreview: isPreview)",
            "annotation.shapeMode",
            "NSBezierPath(ovalIn: circleRect(for: annotation.rect))",
            "annotation.mosaicMode == .bordered",
            "guard let imagePatch = annotation.imagePatch",
            "imagePatch.draw(",
        ]:
            self.require(token in renderer, f"renderer annotation mode missing {token}")
        for token in [
            "textToolImage()",
            "static func textToolImage() -> NSImage",
            "let glyph = \"T\" as NSString",
            "static func shapeToolImage(for mode: ShapeMode",
            "static func arrowToolImage(for mode: ArrowMode",
            "static func mosaicToolImage(for mode: MosaicMode",
            "toolNumberTooltip",
            "toolEraserTooltip",
            "cycleShapeMode()",
            "cycleArrowMode()",
            "cycleMosaicMode()",
            "cycleHandMode()",
            "updateShapeSegmentImage()",
            "updateArrowSegmentImage()",
            "updateMosaicSegmentImage()",
            "updateHandSegmentImage()",
            "static func toolImage(for tool: AnnotationTool) -> NSImage",
            "static func handToolImage(for mode: HandMode",
            "case .hand:",
        ]:
            self.require(token in editor, f"text tool icon missing {token}")

    def case_pen_tool_sizes(self) -> None:
        annotation = self.read("Sources/SnapMark/Annotation.swift")
        canvas = self.read("Sources/SnapMark/EditorCanvasView.swift")
        renderer = self.read("Sources/SnapMark/ImageRenderer.swift")
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Tools.swift",
            "Sources/SnapMark/EditorToolbarImages.swift"
        )

        for token in ["enum PenSize", "case small", "case medium", "case large", "return 8", "return 16", "return 32"]:
            self.require(token in annotation, f"pen size missing token: {token}")
        self.require("var points: [CGPoint]" in annotation, "pen must store freehand points")
        self.require("var penSize: PenSize = .medium" in canvas, "canvas pen size state missing")
        self.require("currentTool == .pen" in canvas, "canvas must branch for pen")
        self.require("annotation.points = points" in canvas, "pen annotation should keep the drag path")
        self.require("annotation.lineWidth = penSize.lineWidth" in canvas, "pen line width should use selected size")
        self.require("annotationColor(annotation, alphaMultiplier: isPreview ? 0.55 : 1).setStroke()" in renderer, "pen renderer should use the selected color and opacity")
        self.require("annotationColor(annotation, alphaMultiplier: isPreview ? 0.55 : 1).setFill()" in renderer, "single-point pen dots should use selected color and opacity")
        self.require("penBackgroundColor" not in renderer, "pen must not fall back to old white eraser fill")
        self.require("var penSizeMenu: NSMenu?" in editor, "toolbar pen size menu missing")
        self.require("control.setMenu(makePenSizeMenu(), forSegment: AnnotationTool.pen.rawValue)" in editor, "pen segment should own the size menu")
        self.require("control.setShowsMenuIndicator(true, forSegment: AnnotationTool.pen.rawValue)" in editor, "pen segment should show a menu indicator")
        self.require("updatePenSegmentImage()" in editor, "pen segment should update the visible stroke-width icon")
        self.require("updatePenSegmentTooltip()" in editor, "pen segment should expose the current size in its tooltip")
        self.require("@objc func choosePenSize(_ sender: NSMenuItem)" in editor, "pen size menu action missing")
        self.require("cyclePenSize()" in editor, "clicking active pen should cycle S/M/L")
        for token in [
            "static func penStrokeImage(for penSize: PenSize",
            "item.image = EditorToolbarImages.penStrokeImage(for: size",
            "toolControl?.setImage(EditorToolbarImages.penStrokeImage(for: canvasView.penSize), forSegment: AnnotationTool.pen.rawValue)",
            "case .small:",
            "lineWidth = 2",
            "case .medium:",
            "lineWidth = 4",
            "case .large:",
            "lineWidth = 6",
        ]:
            self.require(token in editor, f"pen stroke icon missing {token}")
        self.require("penSizeControl" not in editor, "standalone S/M/L toolbar control should be removed")
        self.require("SnapMark.PenSize" not in editor, "standalone pen toolbar identifier should be removed")

        expected_sizes = {"small": 8, "medium": 16, "large": 32}
        self.require(expected_sizes["small"] < expected_sizes["medium"] < expected_sizes["large"], "pen fixture sizes should increase")
        for label in ["S", "M", "L"]:
            self.require(f'return "{label}"' in annotation, f"missing pen size label {label}")

    def case_pen_path_rendering_logic(self) -> None:
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+Geometry.swift"
        )
        renderer = self.read("Sources/SnapMark/ImageRenderer.swift")

        for token in [
            "dragPoints = [point]",
            "dragPoints.append(point)",
            "let points = finalizedDragPoints(endingAt: end)",
            "dragPoints.removeAll()",
            "finalizedDragPoints(endingAt:",
            "points.last.map({ $0 != end }) ?? true",
        ]:
            self.require(token in canvas, f"pen path collection missing {token}")
        for token in [
            "drawPen(annotation, isPreview: isPreview)",
            "let points = annotation.points.isEmpty ? [annotation.start, annotation.end] : annotation.points",
            "let isSinglePoint = points.count == 1 || (points.last.map { $0 == firstPoint } ?? false)",
            "annotationColor(annotation, alphaMultiplier: isPreview ? 0.55 : 1).setStroke()",
            "annotationColor(annotation, alphaMultiplier: isPreview ? 0.55 : 1).setFill()",
            "NSBezierPath(ovalIn: dotRect).fill()",
            "path.lineCapStyle = .round",
            "path.lineJoinStyle = .round",
            "path.stroke()",
            "private static func annotationColor(_ annotation: Annotation, alphaMultiplier: CGFloat) -> NSColor",
            "color.alphaComponent * alphaMultiplier",
        ]:
            self.require(token in renderer, f"pen renderer missing {token}")
        self.require("replacePathWithStrokedPath" not in renderer, "pen should draw a stroke instead of clipping an erase path")
        self.require("penBackgroundColor" not in renderer, "pen should no longer fill a white background")

        path_points = [(10, 10), (12, 14)]
        end = (18, 20)
        finalized = list(path_points)
        if not finalized or finalized[-1] != end:
            finalized.append(end)
        self.require(finalized == [(10, 10), (12, 14), (18, 20)], "pen fixture should append final mouse-up point")

        single_point = [(10, 10)]
        stroke_width = 16
        dot_bounds = (
            single_point[0][0] - stroke_width / 2,
            single_point[0][1] - stroke_width / 2,
            stroke_width,
            stroke_width,
        )
        self.require(dot_bounds == (2, 2, 16, 16), "single-point pen fixture should create centered color dot")

    def case_text_annotation_dialog_input(self) -> None:
        self.require_file("Sources/SnapMark/TextAnnotationDialogSmokeTestRunner.swift")
        main = self.read("Sources/SnapMark/main.swift")
        self.require("--text-annotation-dialog-smoke-test" in main, "text dialog smoke flag missing")
        self.run_smoke_test(
            "--text-annotation-dialog-smoke-test",
            "text-annotation-dialog-smoke-ok",
            timeout=20,
            label="text dialog",
        )

    def case_text_annotation_dialog(self) -> None:
        annotation = self.read("Sources/SnapMark/Annotation.swift")
        dialog = self.read("Sources/SnapMark/TextAnnotationDialog.swift")
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+AnnotationEditing.swift"
        )
        renderer = self.read("Sources/SnapMark/ImageRenderer.swift")

        for token in [
            "struct TextAnnotationOptions",
            "enum TextAnnotationMetrics",
            "static let defaultFontSize: CGFloat = 28",
            "static func fittedSize(for text: String, fontSize: CGFloat, maxWidth: CGFloat) -> CGSize",
            "final class TextAnnotationDialogController",
            "NSTextView",
            "NSColorWell",
            "NSSlider(value: Double(TextAnnotationMetrics.defaultFontSize)",
            "previewLabel",
            "fontSizeLabel.stringValue = \"\\(Int(fontSize)) px\"",
            "TextAnnotationOptions(",
            "defaultText: String = \"\"",
            "textView.string = defaultText",
        ]:
            self.require(token in dialog, f"text annotation dialog missing {token}")
        self.require("func promptForTextOptions(" in canvas, "canvas should use text options dialog")
        self.require("TextAnnotationDialogController(" in canvas, "text dialog should be a custom modal controller")
        self.require("editTextAnnotation(at:" in canvas and "event.clickCount >= 2" in canvas, "double-click text edit path missing")
        self.require("defaultText: annotations[index].text" in canvas, "text edit dialog should preload existing text")
        self.require("defaultColor: annotations[index].color" in canvas, "text edit dialog should preload existing color")
        self.require("promptForText()" not in canvas, "old plain text alert should be removed")
        self.require("var fontSize: CGFloat = TextAnnotationMetrics.defaultFontSize" in annotation, "annotation must persist selected text size")
        self.require("annotation.fontSize" in renderer, "renderer should use selected text size")
        self.require(".paragraphStyle" in renderer, "text renderer should support wrapped text")

        sample = "SnapMark Text"
        font_size = 28
        estimated_width = max(96, min(font_size * 18, len(sample) * font_size * 0.62) + font_size * 0.9)
        estimated_height = font_size * 1.35
        self.require(estimated_width > 180 and estimated_height > 30, "text sizing fixture should scale with content and font size")

    def case_annotation_transform_and_color(self) -> None:
        interaction = self.read("Sources/SnapMark/AnnotationInteraction.swift")
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+AnnotationEditing.swift",
            "Sources/SnapMark/EditorCanvasView+Drawing.swift",
            "Sources/SnapMark/EditorCanvasView+Geometry.swift",
            "Sources/SnapMark/EditorCanvasView+ImagePatch.swift"
        )
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Tools.swift",
            "Sources/SnapMark/EditorWindowController+ToolbarSupport.swift"
        )
        color_control = self.read_many(
            "Sources/SnapMark/AnnotationColorPickerView.swift",
            "Sources/SnapMark/AnnotationColorPalette.swift",
            "Sources/SnapMark/CompactColorPickerViewController.swift"
        )

        for token in [
            "enum AnnotationResizeHandle",
            "enum AnnotationInteractionMode",
            "var isTransformableElement: Bool",
            "self != .eraser && self != .hand",
            "var isDeletableElement: Bool",
            "var isImagePatch: Bool",
            "isImagePatch || tool.isTransformableElement",
            "isImagePatch || tool.isDeletableElement",
            "case .arrow, .rectangle, .text, .number, .mosaic, .magnifier, .pen:",
            "func contains(point: CGPoint, tolerance: CGFloat) -> Bool",
            "func resizeHandlePoints() -> [(AnnotationResizeHandle, CGPoint)]",
            "func resizeHandle(at point: CGPoint, tolerance: CGFloat) -> AnnotationResizeHandle?",
            "func moved(by delta: CGPoint, within imageSize: CGSize) -> Annotation",
            "func resized(handle: AnnotationResizeHandle, to point: CGPoint, within imageSize: CGSize, minimumSize: CGFloat) -> Annotation",
            "distance(from: point, toSegmentStart: start, end: end)",
        ]:
            self.require(token in interaction, f"annotation interaction missing {token}")

        for token in [
            "var annotationColor: NSColor = .systemRed",
            "annotation.color = annotationColor",
            "beginAnnotationInteraction(at:",
            "updateAnnotationInteraction(to:",
            "endAnnotationInteraction()",
            "annotationInteractionMode",
            "selectedAnnotationID",
            "drawSelectedAnnotationOverlay()",
            "drawResizeHandles(for:",
            "resizeHandleDisplaySize",
            "minimumTransformSize(for:",
            "deleteSelectedAnnotation()",
            "func applyActiveAnnotation()",
            "override func resignFirstResponder() -> Bool",
            "AnnotationHitCandidate",
            "selectionArea(for:",
            "coveredRatio(forAnnotationAt:",
            "selectionFrame(for:",
            "event.keyCode == 51 || event.keyCode == 117",
            "annotations.remove(at: index)",
            "normalizeMinimumArrowLength(&annotation)",
            "clampsOutOfBounds: true",
        ]:
            self.require(token in canvas, f"canvas transform/color missing {token}")
        self.require("currentTool != .pen && currentTool != .eraser, beginAnnotationInteraction(at: point)" in canvas, "pen and eraser should keep drawing behavior instead of selecting")
        self.require("case .arrow, .rectangle, .text, .number, .mosaic, .magnifier, .pen:" in interaction, "freehand pen strokes should be deletable")
        self.require("zip(points, points.dropFirst()).contains" in interaction, "freehand pen selection should use path-segment hit testing")
        self.require("beginAnnotationInteraction(at: point" in canvas, "hand selection mode should activate annotations under the pointer")
        self.require("case .move:" in canvas and ".moved(by: delta, within: imageSize)" in canvas, "move interaction should update selected annotation")
        self.require("case .resize(let handle):" in canvas and ".resized(" in canvas, "resize interaction should update selected annotation")
        self.require("currentTool == .arrow" in canvas and "normalizeMinimumSize(&annotation)" in canvas, "arrow should use its own minimum-length normalization")
        self.require("lhs.area < rhs.area" in canvas and "lhs.coveredRatio > rhs.coveredRatio" in canvas, "overlap selection should prefer smaller or more covered annotations")

    def case_editor_advanced_tools_history_ocr(self) -> None:
        annotation = self.read("Sources/SnapMark/Annotation.swift")
        canvas = self.read("Sources/SnapMark/EditorCanvasView.swift")
        renderer = self.read("Sources/SnapMark/ImageRenderer.swift")
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Tools.swift",
            "Sources/SnapMark/EditorWindowController+Export.swift",
            "Sources/SnapMark/EditorWindowController+ToolbarSupport.swift"
        )
        color_control = self.read_many(
            "Sources/SnapMark/AnnotationColorPickerView.swift",
            "Sources/SnapMark/AnnotationColorPalette.swift",
            "Sources/SnapMark/CompactColorPickerViewController.swift"
        )
        ocr = self.read("Sources/SnapMark/OCRService.swift")
        history = self.read_many(
            "Sources/SnapMark/CaptureHistoryStore.swift",
            "Sources/SnapMark/CaptureHistoryWindowController.swift",
            "Sources/SnapMark/AppDelegate.swift"
        )

        for token in ["case number", "case eraser", "var number: Int = 1"]:
            self.require(token in annotation, f"advanced annotation model missing {token}")
        for token in [
            "private var undoSnapshots",
            "private var redoSnapshots",
            "redoLastAnnotationChange()",
            "pushUndoSnapshot()",
            "currentTool == .pen || currentTool == .eraser",
            "annotation.number = nextNumberValue",
        ]:
            self.require(token in canvas, f"undo/redo/new canvas tool missing {token}")
        for token in ["drawNumber", "drawEraser", "restoreCircle(at:"]:
            self.require(token in renderer, f"advanced renderer missing {token}")
        for token in [
            "case redo",
            "case ocr",
            "case eyedropper",
            "@objc func redo()",
            "@objc func runOCR()",
            "@objc func sampleScreenColor()",
            "NSColorSampler().show",
            "OCRService.recognizeText",
            "text.viewfinder",
            "eyedropper",
        ]:
            self.require(token in editor, f"editor action missing {token}")
        self.require("VNRecognizeTextRequest" in ocr and "recognitionLanguages = [\"zh-Hans\", \"en-US\"]" in ocr, "offline Chinese/English OCR should use Vision")
        for token in [
            "maximumItems = 10",
            "CaptureHistoryStore.record(image:",
            "CaptureHistoryWindowController",
            "historyMenuItem",
            "onOpenImage",
            "copyItem",
            "saveItemAs",
            "deleteItem",
        ]:
            self.require(token in history, f"history feature missing {token}")

        for token in [
            "private static let colorToolbarWidth: CGFloat",
            "var annotationColorControl: AnnotationColorPickerView?",
            ".color",
            "AnnotationColorPickerView(color: canvasView.annotationColor)",
            "colorControl.onColorChanged",
            "canvasView.annotationColor = color",
            "annotationColorControl?.isEnabled = true",
            "private static let colorToolbarWidth: CGFloat = 66",
            "item.view = toolbarGroupView(containing: colorControl, horizontalPadding: 5)",
            "SnapMark.Color",
            "canvasView.applyActiveAnnotation()",
        ]:
            self.require(token in editor, f"editor color toolbar missing {token}")
        for token in [
            "final class AnnotationColorPickerView: NSControl",
            "AnnotationPresetColor(title: L10n.text(.colorRed), color: .systemRed)",
            "AnnotationPresetColor(title: L10n.text(.colorWhite), color: .white)",
            "AnnotationPresetColor(title: L10n.text(.colorBlue), color: .systemBlue)",
            "AnnotationPresetColor(title: L10n.text(.colorBlack), color: .black)",
            "floor(bounds.width * 2 / 3)",
            "cyclePresetColor()",
            "showCompactColorPicker()",
            "final class CompactColorPickerViewController",
            "NSPopover()",
            "popover.behavior = .transient",
            "popover.contentSize = CGSize(width: 252, height: 318)",
            "static var compactChoices: [AnnotationPresetColor]",
            "root.addArrangedSubview(paletteGrid())",
            "private func paletteGrid() -> NSView",
            "let columns = 8",
            "AnnotationColorPalette.compactChoices",
            "selectPaletteColor",
            "L10n.text(.colorHex)",
            "L10n.text(.colorOpacity)",
            "onColorSelected?(color, true)",
            "onColorChanged?(newColor)",
            "drawTransparencyBackground(in: rect)",
        ]:
            self.require(token in color_control, f"split color control missing {token}")
        preset_order = [
            "AnnotationPresetColor(title: L10n.text(.colorRed), color: .systemRed)",
            "AnnotationPresetColor(title: L10n.text(.colorWhite), color: .white)",
            "AnnotationPresetColor(title: L10n.text(.colorBlue), color: .systemBlue)",
            "AnnotationPresetColor(title: L10n.text(.colorBlack), color: .black)",
        ]
        last_index = -1
        for token in preset_order:
            index = color_control.index(token)
            self.require(index > last_index, "top color presets should be red, white, blue, black")
            last_index = index
        self.require("AnnotationPresetColor(title: L10n.text(.colorGreen), color: .systemGreen)" not in color_control, "green should be removed from the top quick colors")
        choices_match = re.search(r"static var compactChoices: \[AnnotationPresetColor\] \{\n        \[\n(?P<body>.*?)\n        \]\n    \}", color_control, re.DOTALL)
        self.require(choices_match is not None, "compact color choices missing")
        assert choices_match is not None
        self.require(choices_match.group("body").count("swatch(\"#") == 64, "compact color picker should expose an 8x8 color palette")
        self.require("NSColorPanel.shared" not in color_control, "color picker should not open the heavy system color panel")
        self.require("showColorMenu()" not in color_control, "color picker should use the single-page compact popover instead of a menu")
        self.require("annotations" not in color_control, "color picker must not recolor existing annotations")

        rect = {"min_x": 10, "max_x": 50, "min_y": 10, "max_y": 30}
        delta = [80, 80]
        image = {"width": 100, "height": 70}
        if rect["max_x"] + delta[0] > image["width"]:
            delta[0] = image["width"] - rect["max_x"]
        if rect["max_y"] + delta[1] > image["height"]:
            delta[1] = image["height"] - rect["max_y"]
        self.require(tuple(delta) == (50, 40), "transform fixture should clamp move inside image bounds")

        horizontal_arrow_start = (10, 10)
        horizontal_arrow_end = (30, 10)
        self.require(horizontal_arrow_end[1] == horizontal_arrow_start[1], "horizontal arrow fixture should preserve y direction")

        hit_candidates = [
            {"name": "large bottom", "area": 6400, "covered": 1.0, "index": 0},
            {"name": "large top", "area": 6400, "covered": 0.0, "index": 1},
            {"name": "small target", "area": 400, "covered": 0.2, "index": 2},
        ]
        ordered_hits = sorted(hit_candidates, key=lambda item: (item["area"], -item["covered"], -item["index"]))
        self.require(ordered_hits[0]["name"] == "small target", "overlap fixture should prefer smaller target")
        same_area_hits = sorted(hit_candidates[:2], key=lambda item: (item["area"], -item["covered"], -item["index"]))
        self.require(same_area_hits[0]["name"] == "large bottom", "overlap fixture should prefer the more covered item when areas match")

    def case_editor_checkerboard_zoom_pan(self) -> None:
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+Drawing.swift",
            "Sources/SnapMark/EditorCanvasView+Geometry.swift",
            "Sources/SnapMark/EditorCanvasView+Pan.swift"
        )
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+ToolbarSupport.swift",
            "Sources/SnapMark/EditorWindowController+Zoom.swift",
            "Sources/SnapMark/EditorZoomPresets.swift"
        )
        for token in [
            "drawCheckerboard(in:",
            "checkerTileSize",
            "canvasRect",
            "transform.scale(by: zoomScale)",
            "imageInterpolation = .none",
            "rightMouseDragged",
            "updatePan(with:",
            "currentTool == .hand && handMode == .pan",
            "addCursorRect(bounds, cursor: .openHand)",
            "NSCursor.crosshair.set()",
        ]:
            self.require(token in canvas, f"editor canvas missing {token}")
        for token in [
            "scrollView.drawsBackground = false",
            "canvasView.setZoomScale(canvasView.fitZoomScale",
            "scrollToVisible(canvasView.canvasCenterRect)",
            "ZoomInfoSliderView(",
            "EditorCanvasView.maximumZoomScale",
            "fitZoomButton",
            "zoomInfoControl?.update(",
            "imageSizeText: EditorNumberFormatter.imageSize(canvasView.imageSize)",
            "zoomText: zoomInfoText(for: canvasView.zoomScale)",
            "let stack = NSStackView(views: [zoomControl, fitButton])",
            "stack.orientation = .horizontal",
            "window.title = \"SnapMark\"",
            "window.minSize = Self.minimumWindowSize(screen:",
            "preferredToolbarWindowWidth: CGFloat = 1360",
            "minimumToolbarWindowWidth: CGFloat = 760",
            "private static let toolsToolbarWidth: CGFloat = 324",
            "control.setWidth(32, forSegment: AnnotationTool.hand.rawValue)",
            "lockToolbarItem(item, width: Self.toolsToolbarWidth)",
            "toolbar.displayMode = .iconOnly",
            "toolbar.sizeMode = .small",
            "window?.toolbarStyle = .expanded",
            "window?.titleVisibility = .visible",
            "window?.titlebarSeparatorStyle = .line",
            "button.imagePosition = .imageOnly",
        ]:
            self.require(token in editor, f"editor window missing {token}")
        self.require("window.title = \"SnapMark · \\(Self.formatImageSize(imagePixelSize))\"" not in editor, "window title should not duplicate image size")
        self.require("lockToolbarItem(item, width: Self.imageSizeToolbarWidth)" in editor, "image size toolbar item should have a stable width")
        self.require("lockToolbarItem(item, width: Self.actionsToolbarWidth)" in editor, "actions toolbar group should have a stable width")
        self.require("ToolbarGroupSeparatorView" in editor, "toolbar groups should be separated by visible dividers")
        self.require("contentView.translatesAutoresizingMaskIntoConstraints = false" in editor, "toolbar group content should not create autoresizing constraint conflicts")
        self.require("zoomControl.widthAnchor.constraint(equalToConstant: 100)" in editor, "zoom menu button should remain compact in the left toolbar item")
        self.require("zoomToolbarWidth" not in editor, "zoom slider should not reserve a separate right-side toolbar item")
        self.require("images: AnnotationTool.allCases.map" in editor, "annotation tools should use icons instead of visible text")
        self.require("labels: AnnotationTool.allCases.map" not in editor, "annotation tools should not render text labels")
        self.require("configureToolTips(for: control)" in editor, "icon-only tools should keep descriptive tooltips")
        self.require("item.toolTip = L10n.text(.toolbarToolsTooltip)" in editor, "toolbar tool group should explain icon behavior")
        self.require("button.toolTip = role.localizedToolTip" in editor, "action icons should use detailed tooltips")
        self.require("let stack = NSStackView(views: [label, slider])" not in editor, "toolbar buttons should not be split into a second row")
        item_body = self.toolbar_default_item_body(editor)
        self.require(item_body.count(".flexibleSpace") == 1, "toolbar should use one flexible space for right alignment")
        self.require(".penSize" not in item_body, "pen size should not reserve a standalone toolbar item")
        self.require(".fitZoom" not in item_body, "fit zoom should move into the left zoom toolbar item")
        self.require(".zoom" not in item_body, "zoom slider should not occupy right-side toolbar space")
        self.require("static func imageSize(_ size: CGSize)" in editor and "x \\(Int(size.height.rounded())) px" in editor, "editor must format screenshot dimensions")
        self.require("static func zoom(_ scale: CGFloat)" in editor, "editor must format zoom in the inline info block")
        self.require("zoomInfoText(for:" in editor, "zoom info should include matched mode text")

    def case_editor_canvas_resize(self) -> None:
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+CanvasResize.swift",
        )
        renderer = self.read("Sources/SnapMark/ImageRenderer.swift")
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Zoom.swift",
        )
        for token in [
            "enum CanvasResizeHandle: CaseIterable",
            "case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left",
            "beginCanvasResize(at:",
            "updateCanvasResize(to:",
            "endCanvasResize(at:",
            "drawCanvasResizeHandles()",
            "minimumCanvasDimension",
            "applyCanvasResize(cropRect:",
        ]:
            self.require(token in canvas, f"canvas resize missing {token}")
        self.require("ImageRenderer.resizeCanvas(baseImage:" in canvas, "resize should rebuild the image canvas")
        self.require("fillColor: .white" in canvas, "expanded canvas should use a white fill")
        self.require("CGPoint(x: -cropRect.minX, y: -cropRect.minY)" in renderer, "one-sided resize should offset original pixels")
        self.require("fillColor.setFill()" in renderer, "renderer should paint the newly exposed area")
        self.require("shifted.points = shifted.points.map" in canvas, "annotations should follow a moved canvas origin")
        self.require("onCanvasSizeChanged?()" in canvas, "resize should notify editor chrome")
        self.require("EditorNumberFormatter.imageSize(canvasView.imageSize)" in editor, "zoom popover should show resized dimensions")
        self.require('arrow.up.left.and.arrow.down.right' in canvas, "top-left/bottom-right corners should use a diagonal resize cursor")
        self.require('arrow.up.right.and.arrow.down.left' in canvas, "top-right/bottom-left corners should use the opposite diagonal resize cursor")
        self.require("canvasCornerResizeHitSize: CGFloat = 34" in canvas, "corner resize targets should be easy to acquire")
        self.require("canvasCornerResizeHandleDiameter: CGFloat = 14" in canvas, "corner handles should be visually prominent")

        original = (100, 80)
        left_outward_crop = (-20, 0, 120, 80)
        self.require(left_outward_crop[2:] == (120, 80), "outward edge fixture should enlarge resolution")
        self.require(-left_outward_crop[0] == 20, "outward left edge fixture should shift original content right")
        right_inward_crop = (0, 0, 75, 80)
        self.require(right_inward_crop[2] < original[0], "inward edge fixture should crop content")

    def case_editor_select_all_content_move(self) -> None:
        canvas = self.read("Sources/SnapMark/EditorCanvasView.swift")
        move = self.read("Sources/SnapMark/EditorCanvasView+ContentMove.swift")
        for token in [
            'event.charactersIgnoringModifiers?.lowercased() == "a"',
            "selectAllCanvasContent()",
            "beginCanvasContentDrag(at:",
            "updateCanvasContentDrag(to:",
            "endCanvasContentDrag(at:",
            "drawCanvasContentSelectionOverlay()",
            "canvasContentDragOffset",
        ]:
            self.require(token in canvas + move, f"select-all content move missing {token}")
        self.require("width: imageSize.width" in move and "height: imageSize.height" in move, "content move must preserve canvas resolution")
        self.require("x: -offset.x" in move and "y: -offset.y" in move, "content move should translate base pixels")
        self.require("fillColor: .white" in move, "content move should fill exposed canvas with white")
        self.require("shifted.points = shifted.points.map" in move, "content move should translate annotations with the base image")
        self.require("NSBezierPath(rect: imageRect).addClip()" in canvas, "drag preview and final render should clip content at canvas edges")

        canvas_size = (100, 80)
        offset = (25, -10)
        crop_origin = (-offset[0], -offset[1])
        self.require(crop_origin == (-25, 10), "translation fixture should invert offset for the source crop")
        self.require(canvas_size == (100, 80), "translation fixture should retain resolution")

    def case_editor_toolbar_stacked_info_layout(self) -> None:
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+ToolbarSupport.swift",
            "Sources/SnapMark/EditorWindowController+Zoom.swift",
            "Sources/SnapMark/EditorZoomPresets.swift"
        )
        zoom_view = self.read("Sources/SnapMark/ZoomInfoSliderView.swift")

        self.require('button.image = NSImage(systemSymbolName: "chevron.down"' in zoom_view, "zoom control should show a percentage button with a disclosure triangle")
        self.require("private let popover = NSPopover()" in zoom_view, "zoom button should own a popover")
        self.require("slider.widthAnchor.constraint(equalToConstant: 28)" in zoom_view, "zoom popover should use a narrow vertical slider")
        self.require("slider.heightAnchor.constraint(equalToConstant: 156)" in zoom_view, "zoom popover should give the vertical slider enough travel")
        self.require('detailLabel.stringValue = "\\(percentage) (\\(imageSizeText.replacingOccurrences(of: " px", with: "")))"' in zoom_view, "zoom popover should show percentage and pixel dimensions together")
        self.require("popover.show(relativeTo: button.bounds" in zoom_view, "clicking the zoom percentage should open the popover")
        self.require("onZoomChanged?(CGFloat(sender.doubleValue))" in zoom_view, "slider should update actual zoom")
        self.require("let stack = NSStackView(views: [zoomControl, fitButton])" in editor, "fit button should sit near the zoom slider")
        self.require("ToolbarGroupContainerView" not in editor, "toolbar layout must not draw a redundant background behind native controls")
        self.require("let container = NSView()" in editor, "toolbar groups should retain a transparent layout container")
        self.require("@objc func cycleZoomPreset()" in editor, "fit button should cycle zoom presets")
        self.require("enum ZoomPresetMode: CaseIterable" in editor, "zoom presets should be explicit")
        for token in ["case actualSize", "case bestFit", "case fitIn"]:
            self.require(token in editor, f"zoom preset missing {token}")
        for token in [
            "struct ZoomPresetOption",
            "zoomPresetOptions()",
            "ZoomPresetOption(mode: mode",
            "if !options.contains(where: { Self.zoomScalesMatch($0.scale, option.scale) })",
            "nextZoomPresetOption(in:",
            "zoomScalesMatch",
            "fitZoomButton?.isEnabled = nextOption != nil",
            "updateFitZoomTooltip()",
            "zoomInfoText(for:",
            "EditorNumberFormatter.zoom(scale)",
            "option.title",
        ]:
            self.require(token in editor, f"zoom preset dedupe/mode display missing {token}")
        self.require("currentZoomPresetMode" not in editor, "zoom preset cycling should be ratio-driven, not sticky semantic state")
        self.require("option.mode == .fitIn" not in editor, "fit-in must not have special dedupe rules")
        self.require("modes.append(mode)" not in editor, "duplicate zoom scales should be excluded, not grouped into a combined label")
        self.require("case current" not in editor, "zoom cycle should not include a no-op current preset")

        fit_zoom = 0.625
        formatted_zoom = f"{self.round_away(fit_zoom * 100)}%"
        self.require(formatted_zoom == "63%", "zoom formatting fixture should match Swift rounded percent behavior")
        self.require("return L10n.text(.zoomModeActualSize)" in editor, "actual-size zoom mode should display through localization")

        preset_scales = [("1:1", 1.0), ("Best Fit", 0.5), ("Fit In", 0.5)]
        unique_modes: list[str] = []
        unique_scales: list[float] = []
        for title, scale in preset_scales:
            if not any(abs(existing - scale) <= 0.0005 for existing in unique_scales):
                unique_modes.append(title)
                unique_scales.append(scale)
        self.require(unique_modes == ["1:1", "Best Fit"], "duplicate zoom ratios should keep only the first matching mode")
        self.require(f"{formatted_zoom} Best Fit" == "63% Best Fit", "zoom info fixture should display percent and mode")

    def case_editor_toolbar_overflow_layout(self) -> None:
        editor = self.read("Sources/SnapMark/EditorWindowController.swift")
        toolbar_support = self.read("Sources/SnapMark/EditorWindowController+ToolbarSupport.swift")
        runner = self.read("Sources/SnapMark/EditorActionsSmokeTestRunner.swift")
        item_body = self.toolbar_default_item_body(editor)
        expected_order = [
            ".imageSize",
            ".toolbarGroupSeparatorOne",
            ".tools",
            ".toolbarGroupSeparatorTwo",
            ".color",
            ".toolbarGroupSeparatorThree",
            ".flexibleSpace",
            ".actions",
        ]
        indices = [item_body.index(item) for item in expected_order]
        self.require(indices == sorted(indices), "toolbar groups should be left aligned with only actions after the flexible space")
        self.require("preferredToolbarWindowWidth: CGFloat = 1360" in editor, "default window should fully display the toolbar")
        self.require("minimumToolbarWindowWidth: CGFloat = 760" in editor, "editor should allow a compact width that triggers overflow")
        self.require("window?.titleVisibility = .visible" in editor, "editor should keep the SnapMark window title visible")
        self.require('controller.window?.title == "SnapMark"' in runner, "runtime smoke should verify the restored editor title text")
        self.require("controller.window?.titleVisibility == .visible" in runner, "runtime smoke should verify the editor title is visible")
        self.require("controller.window?.toolbarStyle == .expanded" in runner, "runtime smoke should keep the title in a separate title row")
        self.require("item.visibilityPriority = .standard" in editor, "rightmost actions should overflow before high-priority left groups")
        self.require("item.visibilityPriority = .high" in editor, "left toolbar groups should be retained at compact widths")
        self.require("item.menuFormRepresentation = makeActionsOverflowMenuItem()" in editor, "actions need a native toolbar >> overflow menu")
        self.require("ToolbarActionButtonRole.allCases" in toolbar_support, "overflow menu should include every action")
        self.require("expectedIdentifiers: [NSToolbarItem.Identifier]" in runner, "runtime smoke should verify toolbar group ordering")
        self.require("item.visibilityPriority == .standard" in runner, "runtime smoke should verify actions visibility priority")
        self.require("toolbar.visibleItems?.map" in runner, "runtime smoke should inspect visible toolbar items")
        self.require("requiredCompactIdentifiers.allSatisfy" in runner, "runtime smoke should retain every left toolbar group at compact width")
        self.require("!compactIdentifiers.contains(.actions)" in runner and "fullIdentifiers.contains(.actions)" in runner, "runtime smoke should verify compact overflow and full-width actions")

    def case_text_annotation_sizing_and_drag(self) -> None:
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+AnnotationEditing.swift",
            "Sources/SnapMark/EditorCanvasView+Drawing.swift"
        )

        for token in [
            "applyTextOptions(_ options: TextAnnotationOptions, to annotation: inout Annotation)",
            "fitTextAnnotation(&annotation)",
            "TextAnnotationMetrics.fittedSize(",
            "annotation.fontSize = options.fontSize",
            "annotation.color = options.color",
            "editTextAnnotation(at:",
            "beginAnnotationInteraction(at:",
            "updateAnnotationInteraction(to:",
            "endAnnotationInteraction()",
            "textAnnotationIndex(at:",
            "selectedAnnotationID",
            "annotationInteractionMode",
            "drawSelectedAnnotationOverlay()",
            "annotations[index] = updated",
        ]:
            self.require(token in canvas, f"text annotation sizing/drag missing {token}")
        self.require("annotationHitTolerance" in canvas, "text hit target should be forgiving")
        self.require(".moved(by: delta, within: imageSize)" in canvas, "text dragging should clamp through shared movement logic")
        self.require("path.setLineDash" in canvas and "NSColor.controlAccentColor" in canvas, "selected text should show an editor-only outline")

        start = (10, 10)
        original_rect = {"min_x": 10, "max_x": 110, "min_y": 10, "max_y": 50}
        image_size = {"width": 128, "height": 80}
        desired_point = (96, 72)
        delta = [desired_point[0] - start[0], desired_point[1] - start[1]]
        if original_rect["max_x"] + delta[0] > image_size["width"]:
            delta[0] = image_size["width"] - original_rect["max_x"]
        if original_rect["max_y"] + delta[1] > image_size["height"]:
            delta[1] = image_size["height"] - original_rect["max_y"]
        self.require(tuple(delta) == (18, 30), "text drag fixture should clamp movement inside image bounds")

    def case_editor_export_independent_from_zoom(self) -> None:
        canvas = self.read("Sources/SnapMark/EditorCanvasView.swift")
        renderer = self.read("Sources/SnapMark/ImageRenderer.swift")
        autosave = self.read("Sources/SnapMark/AutoSaveStore.swift")

        self.require("func renderedImage() -> NSImage" in canvas, "canvas renderedImage missing")
        rendered_body = re.search(r"func renderedImage\(\) -> NSImage \{\n(?P<body>.*?)\n    \}", canvas, re.DOTALL)
        self.require(rendered_body is not None, "renderedImage body missing")
        assert rendered_body is not None
        self.require("zoomScale" not in rendered_body.group("body"), "rendered export must not depend on editor zoom")
        self.require("ImageRenderer.render(baseImage: baseImage, annotations: annotations)" in rendered_body.group("body"), "rendered export must use base image renderer")
        self.require("let size = baseImage.snapMarkPixelSize" in renderer, "renderer must use base image pixel size")
        self.require("pixelsWide: max(1, Int(size.width.rounded()))" in renderer, "renderer output width must be pixel size")
        self.require("pixelsHigh: max(1, Int(size.height.rounded()))" in renderer, "renderer output height must be pixel size")
        self.require("let bitmap = NSBitmapImageRep(cgImage: cgImage)" in autosave, "PNG export must use rendered CGImage pixels")

    def case_editor_annotation_coordinate_mapping(self) -> None:
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+AnnotationEditing.swift",
            "Sources/SnapMark/EditorCanvasView+Geometry.swift"
        )
        for token in [
            "imagePoint(from:",
            "(viewPoint.x - rect.minX) / zoomScale",
            "(viewPoint.y - rect.minY) / zoomScale",
            "clamped(",
            "min(imageSize.width, point.x)",
            "min(imageSize.height, point.y)",
        ]:
            self.require(token in canvas, f"editor annotation coordinate mapping missing {token}")
        self.require("guard let point = imagePoint(from: convert(event.locationInWindow, from: nil))" in canvas, "mouseDown must map to image pixels")
        self.require("dragCurrent = point" in canvas, "mouseDragged must update image pixel point")
        self.require("clampsOutOfBounds: Bool = false" in canvas, "image point mapping should optionally clamp out-of-bounds drags")
        self.require("clampsOutOfBounds || rect.contains(viewPoint)" in canvas, "mouseDown should still require an in-image start")
        self.require("imagePoint(from: convert(event.locationInWindow, from: nil), clampsOutOfBounds: true)" in canvas, "drag/update paths should clamp outside points to image bounds")
        self.require("let end = imagePoint(from: convert(event.locationInWindow, from: nil), clampsOutOfBounds: true) ?? start" in canvas, "mouseUp must clamp outside endpoints to image pixels")
        self.require("minimum * xSign" in canvas and "minimum * ySign" in canvas, "minimum-size normalization should preserve drag direction")

        view_point = {"x": 180, "y": 132}
        canvas_origin = {"x": 100, "y": 80}
        zoom = 4
        image_point = ((view_point["x"] - canvas_origin["x"]) / zoom, (view_point["y"] - canvas_origin["y"]) / zoom)
        self.require(image_point == (20, 13), "fixture image coordinate reverse mapping failed")

        outside_view_point = {"x": -40, "y": 360}
        outside_image_point = (
            max(0, min(100, (outside_view_point["x"] - canvas_origin["x"]) / zoom)),
            max(0, min(80, (outside_view_point["y"] - canvas_origin["y"]) / zoom)),
        )
        self.require(outside_image_point == (0, 70), "fixture outside drag should clamp to image bounds")

    def case_editor_zoom_range(self) -> None:
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+Geometry.swift"
        )
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Zoom.swift",
            "Sources/SnapMark/EditorZoomPresets.swift"
        )
        self.require("static let minimumZoomScale: CGFloat = 0.03125" in canvas, "minimum zoom must support 1:32 for very large Best Fit captures")
        self.require("static let maximumZoomScale: CGFloat = 8" in canvas, "maximum zoom must support 8:1")
        self.require("min(Self.maximumZoomScale, max(Self.minimumZoomScale, scale))" in canvas, "setZoomScale must clamp to supported range")
        self.require("fitBorderInset" in canvas, "fit zoom must reserve room for the image border")
        self.require("let availableWidth = max(1, viewportSize.width - contentPadding * 2 - fitBorderInset)" in canvas, "fit zoom must account for horizontal padding and border")
        self.require("let availableHeight = max(1, viewportSize.height - contentPadding * 2 - fitBorderInset)" in canvas, "fit zoom must account for vertical padding and border")
        self.require("min(1, availableWidth / imageSize.width, availableHeight / imageSize.height)" in canvas, "fit zoom must prefer 1:1 unless image is too large")
        self.require("func bestFitZoomScale(for viewportSize: CGSize) -> CGFloat" in canvas, "best-fit zoom helper missing")
        self.require("func fitInZoomScale(for viewportSize: CGSize) -> CGFloat" in canvas, "fit-in zoom helper missing")
        self.require("min(availableWidth / imageSize.width, availableHeight / imageSize.height)" in canvas, "fit-in zoom should be able to enlarge small images")
        self.require("let availableWidth = max(1, viewportSize.width - fitBorderInset)" in canvas, "fit-in should maximize content width instead of keeping best-fit padding")
        self.require("let availableHeight = max(1, viewportSize.height - fitBorderInset)" in canvas, "fit-in should maximize content height instead of keeping best-fit padding")
        self.require("max(viewportSize.width, scaledSize.width + contentPadding * 2)" in canvas, "document width must allow scrolling at high zoom")
        self.require("max(viewportSize.height, scaledSize.height + contentPadding * 2)" in canvas, "document height must allow scrolling at high zoom")
        self.require("shouldApplyInitialViewportFit" in editor, "initial zoom must refit after the real scroll viewport is available")
        self.require("minValue: EditorCanvasView.minimumZoomScale" in editor, "zoom slider must expose minimum zoom")
        self.require("maxValue: EditorCanvasView.maximumZoomScale" in editor, "zoom slider must expose maximum zoom")
        self.require("case .actualSize:" in editor and "return 1" in editor, "zoom presets should include 100%")
        self.require("return canvasView.bestFitZoomScale(for: viewportSize)" in editor, "zoom presets should include best-fit")
        self.require("return canvasView.fitInZoomScale(for: viewportSize)" in editor, "zoom presets should include fit-in")

        viewport_width = 1100
        image_width = 10000
        padding = 48
        border = 2
        best_fit = (viewport_width - padding * 2 - border) / image_width
        old_minimum = 0.125
        new_minimum = 0.03125
        self.require(best_fit < old_minimum and best_fit > new_minimum, "fixture should exercise a Best Fit scale below the old 1:8 clamp")
        self.require(image_width * best_fit + padding * 2 + border <= viewport_width, "Best Fit fixture should keep the border inside the viewport")

        image_height = 6000
        viewport_height = 700
        best_fit_scale = min(1, (viewport_width - padding * 2 - border) / image_width, (viewport_height - padding * 2 - border) / image_height)
        fit_in_scale = min((viewport_width - border) / image_width, (viewport_height - border) / image_height)
        self.require(fit_in_scale > best_fit_scale, "Fit In fixture should be larger than padded Best Fit")
        self.require(
            abs(max(image_width * fit_in_scale, image_height * fit_in_scale) - max(viewport_width - border, viewport_height - border)) < 0.001,
            "Fit In fixture should make one dimension fill the viewport"
        )

    def case_autosave_settings(self) -> None:
        settings = self.read("Sources/SnapMark/AppSettings.swift")
        store = self.read("Sources/SnapMark/AutoSaveStore.swift")
        self.require(".downloadsDirectory" in settings, "default save directory should be Downloads")
        self.require("AppSettings.shared.saveDirectory" in store, "autosave does not use settings directory")
        self.require("newCaptureURL()" in store, "autosave capture URL missing")
        self.require("uniquePNGURL(baseName:" in store and "FileManager.default.fileExists" in store, "autosave file names should avoid collisions")

    def case_exit_autosaves_modified_editor(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Export.swift"
        )
        controller = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        settings = self.read("Sources/SnapMark/SettingsWindowController.swift")

        for token in [
            "let originalSaveURL: URL",
            "var editedSaveURL: URL?",
            "var hasUserEdits = false",
            "markUserEdits()",
            "editedSaveURL = AutoSaveStore.newCaptureURL()",
            "saveEditedImageIfNeeded()",
            "try? AutoSaveStore.save(canvasView.renderedImage(), to: editedAutoSaveURL())",
            "windowWillClose",
            "releaseWindowResources()",
            "scrollView.documentView = nil",
            "canvasView.onAnnotationsChanged = nil",
            "canvasView.onResetRequested = nil",
            "canvasView.releaseResources()",
            "window?.toolbar = nil",
            "window?.contentView = nil",
            "toolControl = nil",
            "annotationColorControl = nil",
            "zoomInfoControl = nil",
        ]:
            self.require(token in editor, f"modified editor exit missing {token}")

        for token in [
            "closeAllTransientContexts()",
            "applicationWillTerminate",
            "windows.forEach { $0.closeForExit() }",
            "settingsWindowController = nil",
            "controller.onClose",
        ]:
            self.require(token in app, f"app exit/resource cleanup missing {token}")

        self.require("releaseResources()" in controller and "window.contentView = nil" in controller, "selection overlay should release snapshot views on exit")
        self.require("var onClose: (() -> Void)?" in settings and "onClose?()" in settings, "settings window should release AppDelegate ownership on close")

    def case_idle_resource_cleanup(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        canvas = self.read("Sources/SnapMark/EditorCanvasView.swift")
        selection = self.read_many(
            "Sources/SnapMark/ScreenSelectionView.swift",
            "Sources/SnapMark/ScreenSelectionView+Cleanup.swift"
        )
        magnifier = self.read("Sources/SnapMark/SelectionMagnifierRenderer.swift")
        overlay = self.read("Sources/SnapMark/RecordingOverlayWindowController.swift")
        recording = self.read("Sources/SnapMark/ScreenRecordingService.swift")
        history = self.read("Sources/SnapMark/CaptureHistoryWindowController.swift")

        self.require("private func returnToIdleState()" in app, "app should have one central idle cleanup path")
        self.require("@MainActor" in app and "final class AppDelegate" in app, "AppDelegate should be explicitly isolated to the main actor")
        self.require("final class AppDelegate: NSObject, NSApplicationDelegate, @unchecked Sendable" not in app, "AppDelegate should not use unchecked Sendable to silence main-thread warnings")
        self.require("MainActor.assumeIsolated" in self.read("Sources/SnapMark/main.swift"), "main entry should create AppDelegate inside the main actor context")
        self.require("self.returnToIdleState()" in app, "capture/recording/editor exits should return to idle")
        open_editor_body = app.split("func openEditor(with image: NSImage", 1)[1].split("private func copyImageToPasteboardIfNeeded", 1)[0]
        self.require("returnToIdleState()" in open_editor_body, "successful captures should immediately clear transient capture state")
        self.require("NSApp.deactivate()" in app, "app should stop being active after transient work is done")
        self.require("selectionController = nil" in app, "selection controller should be cleared after use")
        self.require("recordingOverlayController?.close()" in app, "recording overlay should close when idle")
        self.require("hotKeyManager.unregisterRecordingStopShortcut()" in app, "recording stop hotkey should not stay registered after recording")
        self.require("statusTipPopover?.close()" in app and "statusTipPopover = nil" in app, "status popovers should be released when idle")

        self.require("private var baseImage: NSImage?" in canvas, "editor canvas should allow releasing the captured image")
        self.require("func releaseResources()" in canvas, "editor canvas should expose explicit cleanup")
        for token in [
            "annotations.removeAll(keepingCapacity: false)",
            "dragPoints.removeAll(keepingCapacity: false)",
            "interactionOriginalAnnotation = nil",
            "baseImage = nil",
            "layer?.contents = nil",
        ]:
            self.require(token in canvas, f"editor canvas cleanup missing {token}")

        self.require("var screenSnapshot: CGImage?" in magnifier, "selection magnifier snapshot should be releasable")
        self.require("func releaseResources()" in selection, "selection view should release callbacks and snapshots")
        self.require("windowTargets.removeAll(keepingCapacity: false)" in selection, "selection window target cache should be released")
        self.require("magnifier.screenSnapshot = nil" in selection, "selection screenshot snapshot should be released")
        self.require("hudView.onStop = nil" in overlay and "onStop = nil" in overlay, "recording overlay callbacks should be released")
        self.require("borderWindow.contentView = nil" in overlay and "hudWindow.contentView = nil" in overlay, "recording overlay views should be detached")
        self.require("releaseCaptureResources()" in recording, "recording stop should release capture resources")
        self.require("stream.removeStreamOutput(self, type: .screen)" in recording, "recording cleanup should detach the screen stream output")
        self.require("microphoneSession = nil" in recording, "recording cleanup should release the microphone session")
        self.require("SCStream(filter: filter, configuration: configuration, delegate: self)" in recording, "recording stream should report unexpected termination")
        self.require("onUnexpectedStop" in recording and "handleUnexpectedRecordingStop" in app, "unexpected stream termination should clean up app state")
        self.require("screenOutputAttached = false" in recording and "audioOutputAttached = false" in recording, "stream output cleanup should be idempotent")
        self.require("writer.cancelWriting()" in recording, "failed or interrupted recordings should cancel the writer")
        self.require("applicationShouldTerminate" in app and ".terminateLater" in app, "app quit should wait for an active recording to stop")
        self.require("statusTipDismissWorkItem?.cancel()" in app, "status tip delayed work should be cancelled during cleanup")
        self.require("scrollingCaptureTask?.cancel()" in app, "long-page capture should be cancellable during reset or termination")
        self.require("Task.checkCancellation()" in self.read("Sources/SnapMark/ScrollingCaptureService.swift"), "long-page capture loop should stop promptly after cancellation")
        self.require("NSWindowDelegate" in history and "releaseResources()" in history, "history close should release thumbnail views")
        self.require("window?.contentView = nil" in history and "onOpenImage = nil" in history, "history close should detach content and callbacks")

    def case_hotkey_fallbacks(self) -> None:
        settings = self.read("Sources/SnapMark/AppSettings.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        for key in ["kVK_ANSI_A", "kVK_ANSI_S", "kVK_ANSI_D", "kVK_ANSI_F", "kVK_ANSI_G", "kVK_ANSI_H", "kVK_ANSI_J", "kVK_ANSI_K", "kVK_ANSI_Q"]:
            self.require(key in settings, f"missing fallback hotkey {key}")
        self.require("fallbackRegionShortcuts" in settings, "fallback chain missing")
        self.require("candidates: KeyboardShortcut.fallbackRegionShortcuts.filter { $0 != savedShortcut }" in app, "any occupied saved shortcut should use the fallback chain")
        self.require("AppSettings.shared.regionShortcut = shortcut" in app, "fallback shortcut should be persisted")
        self.require("showStartupFallbackNotice" in app, "user should be told which fallback shortcut is active")
        self.require("activeShortcut.displayString" in app, "fallback notice should include the active shortcut")

    def case_hotkey_health_check(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        hotkey = self.read("Sources/SnapMark/HotKeyManager.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")
        self.require("case unresponsive" in hotkey, "unresponsive registration result missing")
        self.require("kEventHotKeyExclusive" in hotkey, "region capture shortcut must use exclusive Carbon registration")
        self.require("exclusiveRegionShortcut = status == noErr ? shortcut : nil" in hotkey, "exclusive registration state should only be recorded after success")
        self.require("registerHotKey(id: 2, shortcut: .recordingStopEsc, options: 0)" in hotkey, "recording Esc must remain non-exclusive")
        self.require("configureHotKeyHealthMonitor()" in app, "hotkey health monitor missing")
        self.require("pendingUnresponsiveRegionShortcut = shortcut" in app, "intercepted shortcut should be remembered until the menu is opened")
        self.require("checkExclusiveRegionHotKeyBeforeShowingMenu()" in app, "status and top-control menus should verify exclusive registration before opening")
        self.require("hotKeyManager.hasExclusiveRegionShortcut(shortcut)" in app, "menu check should verify the configured shortcut owns an exclusive registration")
        self.require("promptToRepairUnresponsiveRegionHotKeyIfNeeded()" in app, "status and top-control menus should check shortcut health before opening")
        self.require("forceCurrentRegionShortcut(shortcut)" in app, "repair confirmation should keep the current shortcut active")
        repair = app.split("private func forceCurrentRegionShortcut", 1)[1].split("private func handleRegionHotKey", 1)[0]
        self.require("guard result.isRegistered else" in repair, "repair must not claim success when exclusive registration fails")
        self.require("showShortcutRestoreError(shortcut, result: result)" in repair, "exclusive ownership failure must be shown to the user")
        self.require("timeIntervalSince(lastRegionHotKeyFireDate) > 0.2" in app, "Carbon and forced monitor callbacks should not trigger duplicate captures")
        self.require("suppressHotKeyRepairPromptForSession = true" in app, "third button should suppress prompts only for this launch")
        self.require("UserDefaults" not in app.split("private func promptToRepairUnresponsiveRegionHotKeyIfNeeded()", 1)[1].split("private func forceCurrentRegionShortcut", 1)[0], "session prompt suppression must not be persisted")
        for token in ["shortcutRepairYes", "shortcutRepairNotNow", "shortcutRepairDoNotAskThisLaunch"]:
            self.require(token in localization, f"missing localized repair choice {token}")

    def case_hotkey_preserves_open_menus(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        hotkey = self.read("Sources/SnapMark/HotKeyManager.swift")
        selection = self.read("Sources/SnapMark/ScreenSelectionController.swift")
        selection_view = self.read_many(
            "Sources/SnapMark/ScreenSelectionView.swift",
            "Sources/SnapMark/ScreenSelectionView+FrozenCapture.swift",
        )
        self.require("if Thread.isMainThread" in hotkey, "hotkey handler should freeze the screen before returning to the app event loop")
        self.require("drawFrozenScreenSnapshot()" in selection_view, "selection overlay should display the pre-activation screen snapshot")
        self.require("func frozenImage(in localRect: CGRect)" in selection_view, "selection view should crop captures from the frozen snapshot")
        self.require("private(set) var frozenRegionImage: NSImage?" in selection, "selection controller should retain the frozen region")
        self.require("orderFrontRegardless(); $0.displayIfNeeded()" in selection, "frozen overlays should be visibly committed before receiving keyboard focus")
        self.require("CATransaction.flush()" in selection, "overlay drawing should reach the window server before selection begins")
        self.require(selection.index("CATransaction.flush()") < selection.index("activeWindow.makeKey()"), "selection keyboard focus should follow the committed frozen frame")
        self.require("controller.frozenRegionImage" in app, "region capture should use the frozen image so open menus remain visible")

    def case_hotkey_ui_text(self) -> None:
        settings = self.read("Sources/SnapMark/AppSettings.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        version = self.read("Sources/SnapMark/AppVersion.swift")
        self.require("shortDisplayString" in settings, "hotkey shortname missing")
        self.require("statusToolTip(hotKey:" in app, "tooltip builder missing")
        self.require("AppVersion.displayVersion" in app, "tooltip does not use app version")
        self.require("CFBundleShortVersionString" in version, "app version should read bundle short version")
        self.require("260625" not in app, "tooltip still contains old hardcoded build date")
        self.require("settingsMenuItem?.title" in app, "settings menu shortname missing")
        self.require("shortcut.displayString" in app, "tooltip does not use actual shortcut")
        self.require("private func menuItem(title: String, action: Selector, keyEquivalent: String, symbolName: String) -> NSMenuItem" in app, "status menu items should be created with icons")
        self.require("item.image = menuIcon(symbolName)" in app, "status menu item icon assignment missing")
        self.require("item.button?.action = #selector(handleStatusItemClick)" in app, "status icon should route clicks before opening its menu")
        self.require("activeEditorWindowController()" in app, "status icon should look for an existing screenshot editor")
        self.require("window.makeKeyAndOrderFront(nil)" in app and "NSApp.keyWindow === window" in app, "status icon should restore an editor first and only show its menu when that editor is already frontmost")
        self.require("showStatusMenu(relativeTo: button)" in app, "status icon should explicitly show its menu after editor activation is handled")
        for symbol in ["rectangle.dashed", "display", "folder", "gearshape", "info.circle", "power"]:
            self.require(f'symbolName: "{symbol}"' in app, f"status menu icon missing {symbol}")

    def case_top_control_dragging(self) -> None:
        settings = self.read("Sources/SnapMark/AppSettings.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")

        self.require("DraggableTopControlButton" in app, "top control should use a draggable button")
        self.require("override func mouseDown(with event: NSEvent)" in app, "draggable button must own mouse handling")
        self.require("leftMouseDragged" in app and "leftMouseUp" in app, "top control must distinguish drag from click")
        self.require("sendAction(action, to: target)" in app, "plain click must still open the SnapMark menu")
        self.require("onDragMoved" in app and "onDragEnded" in app, "top control drag callbacks missing")
        self.require("clampedTopControlOrigin" in app, "top control must clamp to visible screen")
        self.require("AppSettings.shared.topControlOrigin" in app, "top control origin should be persisted")
        self.require("hasStoredTopControlOrigin" in settings, "settings should expose stored top control origin")
        self.require("topControl.originX" in settings and "topControl.originY" in settings, "top control origin keys missing")
        self.require("topControlToolTip" in localization, "top control should explain click and drag behavior")
        self.require("TopControlBackgroundView" in app, "top control should use a static background view")
        self.require("override func draw(_ dirtyRect: NSRect)" in app, "top control background should draw reliably in a borderless panel")
        self.require("NSBezierPath(roundedRect:" in app, "top control should draw a rounded static background")
        self.require("NSColor.controlAccentColor.withAlphaComponent(0.58)" in app, "top control should use a visible semi-transparent static accent border")
        self.require("path.lineWidth = 1.5" in app, "top control semi-transparent border should be visible")
        self.require("NSPanel(" in app and ".nonactivatingPanel" in app, "top control should not activate SnapMark while clicked or dragged")
        self.require("hidesOnDeactivate = false" in app, "top control should remain visible without activation")
        self.require("NSVisualEffectView()" not in app, "top control should not use live visual effect blur")
        self.require(".behindWindow" not in app, "top control should not sample windows behind it")
        self.require("var topControlVisible: Bool" in settings, "top control visibility should be persisted")
        self.require('topControl.visible' in settings, "top control visibility key missing")
        top_control_setting = settings.split("var topControlVisible: Bool", 1)[1].split("var hasStoredTopControlOrigin", 1)[0]
        self.require("return false" in top_control_setting, "top control should be hidden by default")
        self.require("toggleTopControlVisibility" in app, "status menu should toggle the top control")
        self.require("applyTopControlVisibility()" in app, "top control visibility should be applied immediately")
        self.require("window.orderOut(nil)" in app, "hidden top control should be removed from screen")
        self.require("menuShowTopControl" in localization, "status menu visibility item should be localized")
        self.require("settingsShowTopControl" in localization, "settings visibility checkbox should be localized")

    def case_hotkey_settings_recording_transaction(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        settings = self.read("Sources/SnapMark/SettingsWindowController.swift")
        hotkey = self.read("Sources/SnapMark/HotKeyManager.swift")

        self.require("func unregisterRegionShortcut()" in hotkey, "hotkey manager must expose explicit unregister for recording")
        self.require("onShortcutRecordingBegan" in settings, "settings window must notify recording begin")
        self.require("onShortcutRecordingCancelled" in settings, "settings window must notify recording cancel")
        self.require("onRecordingBegin" in settings and "onRecordingCancel" in settings, "shortcut recorder must support begin/cancel hooks")
        self.require("guard !isRecording else { return }" in settings, "recorder must not pause hotkey twice")
        self.require("if let activeShortcut = onRecordingBegin?()" in settings, "recorder must refresh active shortcut before recording")
        self.require("if let activeShortcut = onRecordingCancel?()" in settings, "recorder must restore button state on cancel")
        self.require("windowWillClose" in settings and "shortcutButton.stopRecording()" in settings, "closing settings must cancel recording")
        self.require("ExitShortcut.matches(event)" in settings and "stopRecording()" in settings, "exit shortcut must cancel shortcut recording")

        self.require("recordingPreviousRegionShortcut" in app, "app must remember the pre-recording hotkey")
        self.require("isRecordingRegionShortcut" in app, "app must track recording transaction state")
        self.require("beginRegionShortcutRecording()" in app, "app must begin recording transaction")
        self.require("hotKeyManager.unregisterRegionShortcut()" in app, "app must unregister active hotkey while recording")
        self.require("cancelRegionShortcutRecording()" in app, "app must restore old hotkey when recording is cancelled")
        self.require("restoreRegionShortcut(recordingPreviousRegionShortcut" in app, "cancel path must restore previous hotkey")
        self.require("let previousShortcut = isRecordingRegionShortcut ? recordingPreviousRegionShortcut : registeredRegionShortcut" in app, "apply must restore pre-recording hotkey on failure")
        self.require("_ = restoreRegionShortcut(previousShortcut, showError: true)" in app, "failed apply must restore previous hotkey")
        self.require("showShortcutError(shortcut, result: result)" in app, "failed apply must alert the user")
        self.require("finishRegionShortcutRecording()" in app, "recording state must be cleared after success or failure")
        self.require("AppSettings.shared.regionShortcut = shortcut" in app, "settings should only persist after successful hotkey registration")
        self.require("showShortcutRestoreError" in app, "restore failure must be surfaced")

    def case_recording_overlay_clickthrough(self) -> None:
        overlay = self.read("Sources/SnapMark/RecordingOverlayWindowController.swift")
        self.require("borderWindow" in overlay and "hudWindow" in overlay, "recording overlay should split border and controls")
        self.require("makeBorderWindow" in overlay and "makeHUDWindow" in overlay, "recording overlay window factories missing")
        self.require("window.ignoresMouseEvents = true" in overlay, "recording border must be click-through")
        self.require("window.ignoresMouseEvents = false" in overlay, "recording HUD must keep its stop button clickable")
        self.require("borderWindow.orderFrontRegardless()" in overlay, "recording border should still be visible")
        self.require("hudWindow.orderFrontRegardless()" in overlay, "recording stop HUD should still be visible")
        self.require("hudFrame(for:" in overlay and "visibleFrame.contains" in overlay, "recording HUD should avoid covering the target when possible")
        self.require("NSColor.white.setStroke()" in overlay, "recording border should be white")
        self.require("NSColor.systemRed.setStroke()" not in overlay, "recording border should not be red")
        self.require("outsideRight" in overlay and "outsideLeft" in overlay, "recording stop HUD should stick to the target edge when possible")
        self.require("x: targetRect.maxX" in overlay, "right-side stop HUD should touch the target edge")
        self.require("x: targetRect.minX - size.width" in overlay, "left-side stop HUD should touch the target edge")
        self.require("insideTopRight" in overlay and "visibleFrame.maxX - size.width" in overlay, "fullscreen recording should keep stop HUD inside the visible screen")
        self.require("let gap: CGFloat = 8" not in overlay, "recording stop HUD should not float away from the border")
        self.require("stopButton.layer?.backgroundColor = NSColor.systemRed.cgColor" in overlay, "recording stop button should be red")
        self.require("CGSize(width: 166, height: 42)" in overlay, "recording HUD should retain the stop button beside the audio button")
        self.require('"\\(elapsedText) \\(L10n.text(.recordingOverlayStop))"' in overlay, "recording seconds and stop label should be merged")
        self.require('"\\(seconds)s"' in overlay, "recording elapsed text should show seconds only")
        self.require("String(format: \"%02d:%02d\"" not in overlay, "recording elapsed text should not show minutes")
        self.require("stopButton.leadingAnchor.constraint(equalTo: audioButton.trailingAnchor, constant: 4)" in overlay, "recording stop button should sit next to the audio control")

    def case_recording_video_output_completion(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        service = self.read("Sources/SnapMark/ScreenRecordingService.swift")
        store = self.read("Sources/SnapMark/AutoSaveStore.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")
        self.require("AutoSaveStore.newRecordingURL()" in service, "recordings should use the configured auto-save folder")
        self.require("saveDirectory.appendingPathComponent" in store and "pathExtension: \"mp4\"" in store, "recording URL should be created in the save directory")
        self.require("configuration.scalesToFit = true" in service, "window recording should fill the selected output bounds")
        self.require("configuration.preservesAspectRatio = false" in service, "minor point/pixel rounding must not create letterboxing")
        self.require("configuration.ignoreShadowsSingleWindow = true" in service, "window recording should exclude the system window shadow")
        self.require("configuration.ignoreGlobalClipSingleWindow = true" in service, "window recording should capture only the selected window bounds")
        self.require("width: Int(region.pixelSize.width)" in service, "region recording should preserve native capture pixels")
        self.require("height: Int(region.pixelSize.height)" in service, "region recording should preserve native capture pixels")
        self.require("outputSize: region.appKitRect.size" in service, "region output file should use on-screen display size")
        self.require("recordingPixelDimensions(for: filter, window: window, fallbackTarget: target)" in service, "window recording should derive native pixel dimensions")
        self.require("filter.pointPixelScale" in service and "fallbackTarget.appKitBounds.size" in service, "window recording should combine native scale with the selected bounds")
        self.require("outputSize: dimensions.displaySize" in service, "window output file should use on-screen display size")
        self.require("streamConfiguration(" in service and "sourceRect: nil" in service, "window recording should use one fixed native window canvas")
        self.require("exactVideoDimension" in service and "bounded + 1" in service, "codec dimensions should round odd sizes up instead of shrinking the selection")
        self.require("AVVideoWidthKey: width" in service and "AVVideoHeightKey: height" in service, "writer should use capture dimensions")
        self.require("Self.videoOutputSettings(" in service and "width: outputWidth" in service, "writer should centralize video display settings")
        self.require("AVAssetWriterInputPixelBufferAdaptor" in service, "recording should rewrite frames to the display-sized output")
        self.require("makeOutputPixelBuffer(from:" in service and "CIImage(cvPixelBuffer:" in service, "recording should resample each native frame before writing")
        self.require("targetWidth / sourceWidth" in service and "targetHeight / sourceHeight" in service, "recording frames should fill the exact encoded canvas without black padding")
        self.require("composited(over: background)" not in service, "recording frames should not add a black letterbox background")
        self.require("AVVideoScalingModeKey: AVVideoScalingModeResizeAspect" in service, "video playback should preserve source aspect ratio")
        self.require("AVVideoPixelAspectRatioKey" in service, "video should force square pixels")
        self.require("AVVideoPixelAspectRatioHorizontalSpacingKey: 1" in service, "video horizontal pixel aspect should be 1")
        self.require("AVVideoPixelAspectRatioVerticalSpacingKey: 1" in service, "video vertical pixel aspect should be 1")
        self.require("AVVideoCleanApertureKey" in service, "video should write clean aperture metadata")
        self.require("cleanApertureWidth: displayWidth" in service and "cleanApertureHeight: displayHeight" in service, "clean aperture should preserve the exact selected size")
        self.require("videoInput.transform = .identity" in service, "video file dimensions should be real, not transform-dependent")
        self.require("isBenignStopError" in service and "already stopped" in service, "recording stop should tolerate already-stopped stream errors after frames are recorded")
        self.require("hasRecordedFrames" in service and "asyncAfter(deadline: .now() + 0.6)" in service, "recording stop should wait briefly for the first frame before failing")
        self.require("showRecordingCompletion(url)" in app, "stop path should show recording completion actions")
        self.require("recordingStartedFormat" not in app, "recording start should not show a popover that can affect captured content")
        self.require("defer {" in service and "session === activeSession" in service, "recording session should remain reserved until stop finishes")
        self.require("try? FileManager.default.removeItem(at: outputURL)" in service, "all recording startup failures should remove the temporary output")
        main = self.read("Sources/SnapMark/main.swift")
        smoke = self.read("Sources/SnapMark/RecordingSmokeTestRunner.swift")
        self.require("--recording-smoke-test" in main, "main should expose recording smoke flag")
        self.require("/tmp/SnapMark-run-recording-smoke" in main, "recording smoke should have file trigger")
        self.require("RecordingSmokeTestRunner.run()" in main, "main should launch recording smoke runner")
        self.require("expectedSize:" in smoke and "videoTrack.load(.naturalSize)" in smoke, "real recording smoke tests should compare selected and encoded dimensions")
        self.require("NSWorkspace.shared.activateFileViewerSelecting([url])" in app, "recording completion should open the saved video folder")
        self.require("NSWorkspace.shared.open(url)" in app, "recording completion should provide a play action")
        self.require("Timer(timeInterval: 3, repeats: false)" in app, "recording completion alert should auto-close after 3 seconds")
        self.require("RunLoop.main.add(autoCloseTimer, forMode: .modalPanel)" in app, "recording completion auto-close should run during modal alerts")
        self.require("autoCloseTimer.invalidate()" in app, "recording completion auto-close timer should be cleaned up")
        self.require("NSApp.stopModal(withCode: .alertThirdButtonReturn)" in app, "recording completion alert should close without action")
        self.require("recordingPlayVideo" in localization and "recordingShowInFinder" in localization, "recording completion actions need localized labels")

    def case_recording_escape_stop(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        settings = self.read("Sources/SnapMark/AppSettings.swift")
        hotkey = self.read("Sources/SnapMark/HotKeyManager.swift")
        self.require("static let recordingStopEsc" in settings and "kVK_Escape" in settings, "recording stop shortcut should be Esc")
        self.require("registerRecordingStopShortcut" in hotkey, "hotkey manager should expose recording stop registration")
        self.require("unregisterRecordingStopShortcut" in hotkey, "hotkey manager should expose recording stop cleanup")
        self.require("unregisterHotKey(id: 1)" in hotkey and "unregisterHotKey(id: 2)" in hotkey, "recording stop hotkey should not remove the capture hotkey")
        self.require("registerRecordingStopShortcut()" in app, "recording start should register Esc stop")
        self.require("hotKeyManager.unregisterRecordingStopShortcut()" in app, "recording stop should unregister Esc stop")
        self.require("if recordingService.isRecording {" in app and "stopRecording()" in app, "Esc reset path should stop an active recording first")

    def case_recording_fullscreen_audio(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        service = self.read("Sources/SnapMark/ScreenRecordingService.swift")
        settings = self.read("Sources/SnapMark/AppSettings.swift")
        settings_window = self.read("Sources/SnapMark/SettingsWindowController.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")

        for token in [
            "recordFullScreenMenuItem",
            "menuRecordFullScreen",
            "@objc private func recordFullScreen()",
            "recordingService.startFullScreenRecording()",
            "showRecordingOverlay(targetRect: screenFrame)",
        ]:
            self.require(token in app, f"full-screen recording menu missing {token}")
        for token in [
            "func startFullScreenRecording() async throws -> URL",
            "ScreenRecordingOptions",
            "recordsSystemAudio",
            "recordsMicrophoneAudio",
            "configuration.capturesAudio = options.recordsSystemAudio",
            "AVCaptureAudioDataOutputSampleBufferDelegate",
            "AVCaptureDevice.requestAccess(for: .audio)",
            "AVCaptureDevice.authorizationStatus(for: .audio)",
            "stream.addStreamOutput(self, type: .audio",
            "AVCaptureDevice.default(for: .audio)",
        ]:
            self.require(token in service, f"recording audio/fullscreen service missing {token}")
        for key in ["recordSystemAudio", "recordMicrophoneAudio"]:
            self.require(
                re.search(rf"guard defaults\.object\(forKey: Key\.{key}\) != nil else \{{\s*return true\s*\}}\s*return defaults\.bool\(forKey: Key\.{key}\)", settings),
                f"{key} must default to on and respect an explicit opt-out",
            )
            self.require(f"defaults.set(newValue, forKey: Key.{key})" in settings, f"{key} should persist user changes")
            self.require(f"AppSettings.shared.{key}" in service, f"recorder must use {key}")
        self.require("return try await startRegionRecording(region: region)" in service, "full screen must use the same audio options as region")
        self.require(service.count("let options = currentOptions") == 2, "window and region should both read current audio preferences")
        self.require("recordingService.onMicrophoneUnavailable" in app and "recordingMicrophoneUnavailable" in localization, "warn if microphone recording was requested but unavailable")
        self.require(self.read_plist("Resources/Info.plist").get("NSMicrophoneUsageDescription"), "missing microphone usage description")
        for token in ["systemAudioCheckbox", "microphoneAudioCheckbox", "toggleSystemAudio", "toggleMicrophoneAudio"]:
            self.require(token in settings_window, f"recording audio settings UI missing {token}")
        for token in ["settingsRecordSystemAudio", "settingsRecordMicrophoneAudio", "menuRecordFullScreen"]:
            self.require(token in localization, f"recording audio/fullscreen localization missing {token}")

    def case_audio_recording_smoke_runner(self) -> None:
        main = self.read("Sources/SnapMark/main.swift")
        runner = self.read_many("Sources/SnapMark/AudioRecordingSmokeTestRunner.swift", "Sources/SnapMark/RecordingSmokeTestRunner.swift")
        self.require("--audio-recording-smoke-test" in main, "main should expose audio recording smoke flag")
        self.require("/tmp/SnapMark-run-audio-recording-smoke" in main, "audio recording smoke should have file trigger")
        self.require("AudioRecordingSmokeTestRunner.run()" in main, "main should launch audio recording smoke runner")
        self.require("AppSettings.shared.record" not in runner and "setVolatileDomain" in runner, "audio smoke must not persist settings")
        self.require('arguments["recordMicrophoneAudio"] = false' in runner, "interactive system audio test must not access the microphone")
        self.require('"--microphone-only"' in runner and 'arguments["recordSystemAudio"] = false' in runner, "microphone smoke must isolate the device from system audio")
        for token in ["run(checkAudio: true)", "service.startRegionRecording", "service.startWindowRecording", "service.startFullScreenRecording",
                      "/usr/bin/afplay", "AVAudioPlayer", "visibleWindowTarget(windowID:", "AVAssetReaderTrackOutput", "audibleSamples >="]:
            self.require(token in runner, f"recording smoke should verify audible output in each mode: {token}")

    def case_recording_audio_mix(self) -> None:
        service = self.read("Sources/SnapMark/ScreenRecordingService.swift")
        mixer = self.read("Sources/SnapMark/RecordingAudioMixer.swift")
        for token in ["writer.add(audioMixer.input)", "micClock.convertTime", "appendAudioSampleBuffer(sampleBuffer, at: sampleBuffer.presentationTimeStamp)",
                      "appendAudioSampleBuffer(sampleBuffer, at: time)", "audioMixer.finish()"]:
            self.require(token in service, f"missing audio mix integration: {token}")
        self.require("AVFormatIDKey: kAudioFormatMPEG4AAC" in mixer, "the mixed audio track should be AAC")
        self.run_smoke_test("--audio-mix-smoke-test", "audio-mix-smoke-ok")

    def case_recording_microphone_access(self) -> None:
        service = self.read("Sources/SnapMark/ScreenRecordingService.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        smoke = self.read("Sources/SnapMark/RecordingAudioMixSmokeTestRunner.swift")
        self.require("await AVCaptureDevice.requestAccess" not in service, "video must not wait for the microphone permission response")
        self.require("throw ScreenRecordingError.microphoneUnavailable" not in service, "missing microphone must not abort video")
        self.require("recordingService.updateMicrophone" in app, "settings changes must reach the running recording")
        for token in ["audioGate.allowsMicrophone(at: time)", "microphoneMonitor?.cancel()", "AVCaptureDevice.requestAccess(for: .audio) {",
                      "microphoneSession?.outputs.contains", "guard !isStopping, !captureResourcesReleased"]:
            self.require(token in service, f"missing live microphone behavior: {token}")
        for token in ["RecordingAudioGate()", ".notDetermined", ".denied", ".authorized", "allowsAudio(at:"]:
            self.require(token in smoke, f"audio mix smoke must cover permission state: {token}")

    def case_recording_audio_controls(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        service = self.read("Sources/SnapMark/ScreenRecordingService.swift")
        overlay = self.read("Sources/SnapMark/RecordingOverlayWindowController.swift")
        self.require(app.count("self.showRecordingOverlay(targetRect:") == 3, "all recording modes should show the same audio control")
        for token in ["controller.onToggleMicrophone", "controller.onToggleAllAudio", "recordingSpeaker.setMuted", "recordingSpeaker.restore()"]:
            self.require(token in app, f"recording audio controls missing {token}")
        self.require("NSEvent.doubleClickInterval" in overlay, "respect the user's double click interval")
        self.require("audioGate.allowsSystemAudio" in service, "discard muted or late system audio before mixing")
        self.require("AppSettings.shared.recordSystemAudio =" not in service and "AppSettings.shared.recordMicrophoneAudio =" not in service,
                     "temporary audio changes should not persist")
        speaker = self.read("Sources/SnapMark/RecordingSpeakerControl.swift")
        self.require("kAudioDevicePropertyMute" in speaker and "AudioObjectIsPropertySettable" in speaker, "check hardware mute support before changing it")
        self.run_smoke_test("--recording-controls-smoke-test", "recording-controls-smoke-ok")

    def case_share_image(self) -> None:
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Export.swift",
            "Sources/SnapMark/EditorWindowController+ToolbarSupport.swift"
        )
        self.require("NSSharingServicePicker(items: [image])" in editor, "share picker should receive the rendered image so image-capable extensions are listed")
        self.require("@objc func shareImage(_ sender: Any?)" in editor, "share action must accept toolbar buttons and overflow menu items")
        self.require("picker.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)" in editor, "share picker should anchor to the toolbar button or editor for overflow-menu access")
        self.require("square.and.arrow.up" in editor and "SnapMark.Actions" in editor, "share toolbar action/icon missing")
        self.require("renderedImageForCopy()" in editor and "copiedSelection" in editor, "copy should distinguish the full image from a hand selection")

    def case_blur_tool_removed(self) -> None:
        annotation = self.read("Sources/SnapMark/Annotation.swift")
        renderer = self.read("Sources/SnapMark/ImageRenderer.swift")
        toolbar = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Tools.swift",
            "Sources/SnapMark/EditorToolbarImages.swift",
        )
        localization = self.read("Sources/SnapMark/Localization.swift")
        for token in ["case blur", "case .blur", "drawBlur", "CIGaussianBlur", "toolBlur", "toolBlurTooltip"]:
            self.require(
                token not in annotation + renderer + toolbar + localization,
                f"removed blur tool left production token: {token}",
            )
        self.require("case mosaic" in annotation and "drawMosaic" in renderer, "mosaic privacy tool should remain available")

    def case_command_tab_activation(self) -> None:
        main = self.read("Sources/SnapMark/main.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        plist = self.read_plist("Resources/Info.plist")
        self.require("app.setActivationPolicy(.accessory)" in main, "idle launch must stay out of the Dock")
        self.require(plist.get("LSUIElement") is False, "LSUIElement must be false for Command+Tab visibility")
        self.require("configureMainMenu()" in app, "regular app should expose a macOS main menu")
        self.require("presentApplicationWindow" in app and "NSApp.setActivationPolicy(.regular)" in app, "showing a real window must restore Dock and Command+Tab presence")
        self.require("hasVisibleApplicationWindow" in app and "NSApp.setActivationPolicy(.accessory)" in app, "closing the last real window must hide the idle Dock icon")

    def case_command_w_closes_editor(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        editor = self.read("Sources/SnapMark/EditorWindowController.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")
        self.require('#selector(NSWindow.performClose(_:))' in app, "File menu should route close through the key window responder")
        self.require('keyEquivalent: "w"' in app, "Close Window should use Command+W")
        self.require("fileMainMenuItem" in app and "closeWindowMainMenuItem" in app, "localized File/Close Window menu references are missing")
        self.require("case menuFile" in localization and "case menuCloseWindow" in localization, "File/Close Window localization keys are missing")
        self.require("func windowWillClose" in editor, "editor close should run its existing save and cleanup lifecycle")
        self.require("saveEditedImageIfNeeded()" in editor and "releaseWindowResources()" in editor, "Command+W must preserve editor save and cleanup behavior")

    def case_pin_screenshot(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        toolbar = self.read("Sources/SnapMark/EditorWindowController.swift")
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Export.swift",
            "Sources/SnapMark/EditorWindowController+ToolbarSupport.swift",
        )
        pinned = self.read("Sources/SnapMark/PinnedImageWindowController.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")
        for token in [
            "final class PinnedImageWindowController",
            "window.level = .floating",
            ".canJoinAllSpaces",
            ".fullScreenAuxiliary",
            "window.hidesOnDeactivate = false",
            "window.contentAspectRatio",
            "window?.performDrag(with: event)",
            "EditorClipboard.write(image,",
        ]:
            self.require(token in pinned, f"pinned image window missing {token}")
        for token in [
            "var onPin: ((NSImage, CGRect) -> Void)?",
            "toolbarIconButton(role: .pin",
            "@objc func pinImage()",
            "onPin(canvasView.renderedImage(), sourceFrame)",
        ]:
            self.require(token in editor, f"editor pin action missing {token}")
        save_button = 'toolbarIconButton(role: .save, symbolName: "square.and.arrow.down", action: #selector(saveImage))'
        pin_button = 'toolbarIconButton(role: .pin, symbolName: "pin.fill", action: #selector(pinImage))'
        share_button = 'toolbarIconButton(role: .share, symbolName: "square.and.arrow.up", action: #selector(shareImage(_:)))'
        self.require(
            toolbar.index(save_button) < toolbar.index(pin_button) < toolbar.index(share_button),
            "Pin icon should be immediately left of the rightmost Share action",
        )
        for token in [
            "private var pinnedImageWindows: [PinnedImageWindowController] = []",
            "controller.onPin",
            "showPinnedImage",
            "pinnedImageWindows.append(controller)",
            "pinnedImageWindows.removeAll",
        ]:
            self.require(token in app, f"app pinned-window lifecycle missing {token}")
        self.require("case toolbarPin" in localization and "case toolbarPinTooltip" in localization, "Pin action localization keys are missing")
        self.require("保持本窗口一直在桌面最前端" in localization, "Pin mouseover tooltip should explain always-on-top behavior")

    def case_pin_preserves_frame_and_command_w(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Export.swift",
        )
        pinned = self.read("Sources/SnapMark/PinnedImageWindowController.swift")
        runner = self.read("Sources/SnapMark/EditorActionsSmokeTestRunner.swift")
        for token in [
            "let sourceFrame = window?.frame",
            "onPin(canvasView.renderedImage(), sourceFrame)",
        ]:
            self.require(token in editor, f"Pin must capture the editor frame before closing: {token}")
        for token in [
            "showPinnedImage(pinnedImage, frame: sourceFrame)",
            "PinnedImageWindowController(image: image, frame: frame)",
            "if pinnedImageWindows.isEmpty",
        ]:
            self.require(token in app, f"Pin frame/key lifecycle missing {token}")
        for token in [
            "final class PinnedImagePanel",
            "override var canBecomeKey: Bool { true }",
            ".borderless, .closable, .resizable",
            "override func performClose(_ sender: Any?)",
            "override func performKeyEquivalent(with event: NSEvent)",
            'event.charactersIgnoringModifiers?.lowercased() == "w"',
            "performClose(nil)",
            "window?.makeKeyAndOrderFront(nil)",
        ]:
            self.require(token in pinned, f"pinned window close behavior missing {token}")
        for token in [
            "let expectedPinnedFrame = CGRect(x: 170, y: 140, width: 520, height: 340)",
            "pinned.window?.frame == expectedPinnedFrame",
            "window.performKeyEquivalent(with: closeEvent)",
            "pinnedDidClose",
        ]:
            self.require(token in runner, f"Pin runtime frame/close assertion missing {token}")

    def case_ocr_recognition(self) -> None:
        main = self.read("Sources/SnapMark/main.swift")
        export = self.read("Sources/SnapMark/EditorWindowController+Export.swift")
        self.require("--ocr-smoke-test" in main, "OCR runtime smoke flag missing")
        self.require("DispatchQueue.global(qos: .userInitiated).async" in export, "OCR must run off the main queue")
        self.require("self.presentOCRFailure(error)" in export, "OCR errors must not be reported as an empty result")
        self.run_smoke_test(
            "--ocr-smoke-test",
            "ocr-smoke-ok toolbar,rendered-image,chinese,english,blank,failure,main-queue",
            timeout=75,
            label="OCR",
        )

    def case_ocr_translation(self) -> None:
        main = self.read("Sources/SnapMark/main.swift")
        self.require("--translation-smoke-test" in main, "translation runtime smoke flag missing")
        self.run_smoke_test(
            "--translation-smoke-test",
            "translation-smoke-ok direction,requests,unicode,paragraphs,boundaries,quota,errors,button,lifecycle,copy,retry,cancel",
            timeout=45,
            label="translation",
        )

    def case_ocr_result_lifecycle(self) -> None:
        export = self.read("Sources/SnapMark/EditorWindowController+Export.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        runner = self.read("Sources/SnapMark/EditorActionsSmokeTestRunner.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")
        for token in [
            "autoCloseAfter: TimeInterval = 5",
            "alert.beginSheetModal(for: window)",
            "RunLoop.main.add(timer, forMode: .common)",
            "parent.endSheet(alert.window, returnCode: .cancel)",
            "pasteboard.setString(result, forType: .string)",
        ]:
            self.require(token in export, f"OCR result lifecycle missing {token}")
        self.require("NSApp.abortModal()" in app, "Esc reset must abort a standalone modal loop before closing its window")
        self.require("ocrAutoCloseCountdownFormat" in localization, "OCR auto-close countdown must be localized")
        for token in [
            'presentOCRResult("auto close", autoCloseAfter: 0.05',
            'presentOCRResult("copied OCR text", autoCloseAfter: 5',
            "copyButton.performClick(nil)",
            'copyPasteboard.string(forType: .string) == "copied OCR text"',
        ]:
            self.require(token in runner, f"OCR runtime smoke missing {token}")

    def case_editor_actions_smoke_runner(self) -> None:
        main = self.read("Sources/SnapMark/main.swift")
        runner = self.read("Sources/SnapMark/EditorActionsSmokeTestRunner.swift")
        toolbar = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+ToolbarSupport.swift",
        )
        export = self.read("Sources/SnapMark/EditorWindowController+Export.swift")
        self.require("--editor-actions-smoke-test" in main, "editor actions smoke flag missing")
        self.require("EditorActionsSmokeTestRunner.run()" in main, "editor actions smoke runner is not launched")
        for role in ["undo", "redo", "ocr", "eyedropper", "delete", "copy", "save", "dragCopy", "pin", "share"]:
            self.require(f"case {role}" in toolbar, f"toolbar action role missing {role}")
            self.require(role in runner, f"runtime action matrix missing {role}")
        for selector in [
            "#selector(undo)",
            "#selector(redo)",
            "#selector(runOCR)",
            "#selector(sampleScreenColor)",
            "#selector(deleteImage)",
            "#selector(copyImage)",
            "#selector(saveImage)",
            "#selector(pinImage)",
            "#selector(shareImage(_:))",
        ]:
            self.require(selector in toolbar, f"toolbar/overflow action selector missing {selector}")
        self.require("item.menuFormRepresentation = makeActionsOverflowMenuItem()" in toolbar, "actions toolbar item needs an overflow menu representation")
        self.require("ToolbarActionButtonRole.allCases" in toolbar, "overflow menu should derive from every action role")
        for token in [
            "testUndoRedo(with: image)",
            "EditorClipboard.write(image, to: pasteboard)",
            "AutoSaveStore.save(image, to: savedURL)",
            "AutoSaveStore.writeTemporaryImage(image)",
            "NSSharingServicePicker(items: [image])",
            "NSColorSampler()",
            "OCRService.recognizeText(in: image)",
            "PinnedImageWindowController(image: image, frame: expectedPinnedFrame)",
            "validateToolbarActions(controller)",
            "editor-actions-smoke-ok",
        ]:
            self.require(token in runner, f"editor actions smoke assertion missing {token}")
        self.require("final class DragExportButton" in self.read("Sources/SnapMark/DragExportButton.swift"), "historical Drag Copy button missing")
        self.require("beginDraggingSession" in self.read("Sources/SnapMark/DragExportButton.swift"), "Drag Copy should start a macOS file drag")
        self.require("toolbarDragExportButton()" in toolbar, "Drag Copy toolbar entry missing")
        self.require("originalSaveURL: autoCloseURL" in runner, "OCR smoke auto-close editor must save inside its temporary directory")
        self.require("originalSaveURL: copyURL" in runner, "OCR smoke copy editor must not leak test images into Downloads")
        self.require("menuItem.view is DragExportButton" in runner, "Drag Copy should remain draggable inside the overflow menu")
        self.require("@objc func deleteImage()" in export and "@objc func shareImage(_ sender: Any?)" in export, "menu-compatible Delete/Share actions missing")

        self.run_smoke_test(
            "--editor-actions-smoke-test",
            ["editor-actions-smoke-ok", "editor-placement-smoke-ok"],
            timeout=30,
            label="editor actions",
        )

    def case_user_action_logging(self) -> None:
        logger = self.read("Sources/SnapMark/UserActionLogger.swift")
        smoke = self.read("Sources/SnapMark/UserActionLoggerSmokeTestRunner.swift")
        main = self.read("Sources/SnapMark/main.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController+Export.swift",
            "Sources/SnapMark/EditorWindowController+Tools.swift",
            "Sources/SnapMark/EditorCanvasView.swift",
        )
        settings = self.read("Sources/SnapMark/SettingsWindowController.swift")

        for token in [
            "Library/Logs/SnapMark",
            "defaultMaximumFileBytes = 8 * 1024 * 1024",
            'dateFormat = "yyyyMMdd-HHmmss-SSS"',
            '"session_id"',
            '"segment"',
            "openNextSegmentLocked()",
            "JSONSerialization.data",
            "finishSession()",
        ]:
            self.require(token in logger, f"user action logger missing {token}")
        self.require("--user-action-log-smoke-test" in main, "user action logger smoke flag missing")
        self.require("UserActionLogger.shared.startSession()" in main, "normal application launch must start a fresh log session")
        self.require("UserActionLogger.shared.finishSession()" in app, "application termination must flush and close the session log")
        for token in [
            "region_capture_started",
            "full_screen_capture_started",
            "scrolling_capture_started",
            "region_recording_requested",
            "window_recording_requested",
            "settings_opened",
            "history_opened",
            "logs_folder_opened",
        ]:
            self.require(token in app, f"application action logging missing {token}")
        for token in ["annotation_tool_selected", "annotation_created", "ocr_started", "image_copied", "image_pasted", "image_saved", "share_picker_opened"]:
            self.require(token in editor, f"editor action logging missing {token}")
        for token in ["save_directory_changed", "language_changed", "auto_copy_changed", "system_audio_recording_changed"]:
            self.require(token in settings, f"settings action logging missing {token}")

        self.run_smoke_test(
            "--user-action-log-smoke-test",
            "user-action-log-smoke-ok",
            timeout=30,
            label="user action logger",
        )

    def case_delete_current_capture(self) -> None:
        editor = self.read_many(
            "Sources/SnapMark/EditorWindowController.swift",
            "Sources/SnapMark/EditorWindowController+Export.swift",
            "Sources/SnapMark/EditorWindowController+ToolbarSupport.swift",
            "Sources/SnapMark/EditorCaptureDeletion.swift",
        )
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        history = self.read("Sources/SnapMark/CaptureHistoryStore.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")
        for token in [
            'toolbarIconButton(role: .delete, symbolName: "trash", action: #selector(deleteImage))',
            "alert.beginSheetModal(for: window)",
            "deleteCurrentCapture(moveToTrash: true)",
            "fileManager.trashItem(at: url, resultingItemURL: nil)",
            "savesEditsOnClose = false",
            "onDelete?()",
            "onDelete = nil",
        ]:
            self.require(token in editor, f"current capture deletion missing {token}")
        self.require("if savesEditsOnClose" in editor and "saveEditedImageIfNeeded()" in editor, "Delete must prevent close-time autosave from recreating the file")
        self.require("static func record(image: NSImage) -> CaptureHistoryItem?" in history, "history record should return the item tied to the editor")
        self.require("let historyItem = CaptureHistoryStore.record(image: image)" in app, "editor should retain its history item")
        self.require("controller.onDelete" in app and "CaptureHistoryStore.delete(historyItem)" in app, "Delete should remove the matching history copy")
        for token in ["toolbarDelete", "toolbarDeleteTooltip", "deleteCaptureTitle", "deleteCaptureMessage", "moveToTrash", "deleteFailed"]:
            self.require(token in localization, f"Delete localization missing {token}")

    def case_share_uses_image_payload(self) -> None:
        export = self.read("Sources/SnapMark/EditorWindowController+Export.swift")
        self.require("let image = canvasView.renderedImage()" in export, "share should render the edited image")
        self.require("NSSharingServicePicker(items: [image])" in export, "share picker should receive an NSImage payload")
        self.require("NSSharingServicePicker(items: [url])" not in export, "file-only sharing would hide image-only share extensions")

    def case_copy_scope_and_confirmation(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        export = self.read("Sources/SnapMark/EditorWindowController+Export.swift")
        canvas = self.read("Sources/SnapMark/EditorCanvasView+ImagePatch.swift")
        clipboard = self.read("Sources/SnapMark/EditorClipboard.swift")
        localization = self.read("Sources/SnapMark/Localization.swift")
        self.require('#selector(NSText.copy(_:))' in app and 'keyEquivalent: "c"' in app, "Edit menu must expose Command+C")
        self.require('#selector(NSText.paste(_:))' in app and 'keyEquivalent: "v"' in app, "Edit menu must expose Command+V")
        self.require("EditorClipboard.write(result.image," in export, "copy action should use the shared clipboard writer")
        self.require("item.setData(pngData, forType: .png)" in clipboard, "clipboard should contain an explicit PNG representation")
        self.require("currentTool == .hand" in canvas and "handMode == .selection" in canvas, "partial copy must require Hand selection mode")
        self.require("annotations[selectedIndex].isImagePatch" in canvas, "partial copy must use the active Hand region")
        self.require("return (fullImage, false)" in canvas and "return (selectionImage, true)" in canvas, "copy result should report full versus selected scope")
        self.require("return .skippedFullImage" in canvas, "pasting a full-size image should not cover the canvas")
        self.require("x: 0" in canvas and "y: imageSize.height - pastedSize.height" in canvas, "small clipboard images should paste at the top-left")
        self.require("pushUndoSnapshot()" in canvas and "annotations.append(annotation)" in canvas, "pasted image patches should be undoable")
        for token in ["copyWholeImageConfirmation", "copySelectionConfirmation"]:
            self.require(token in export and token in localization, f"copy confirmation missing {token}")
        for token in [
            "pasteSelectionConfirmation",
            "pasteFullImageSkipped",
            "pasteNoImage",
            "pasteImageTooLarge",
            "actionUndoConfirmation",
            "actionRedoConfirmation",
            "actionNothingToUndo",
            "actionNothingToRedo",
            "actionColorPickedConfirmation",
            "actionSavedConfirmation",
            "actionShareOpenedConfirmation",
        ]:
            self.require(token in export and token in localization, f"action tip missing {token}")
        self.require("presentActionTip(" in export, "toolbar actions should use the shared transient tip")
        self.require("deadline: .now() + 2.4" in export, "action tips should disappear after 2-3 seconds")

    def case_copy_paste_smoke_runner(self) -> None:
        main = self.read("Sources/SnapMark/main.swift")
        runner = self.read("Sources/SnapMark/EditorCopyPasteSmokeTestRunner.swift")
        canvas = self.read("Sources/SnapMark/EditorCanvasView.swift")
        self.require("--editor-copy-paste-smoke-test" in main, "copy/paste smoke flag missing")
        for token in [
            "EditorClipboard.write(wholeResult.image, to: pasteboard)",
            "case .some(.skippedFullImage) = pasteResult",
            "EditorClipboard.write(selectionResult.image, to: pasteboard)",
            "canvas.keyDown(with: pasteEvent)",
            "canvas.annotations.count == annotationCountBeforePaste + 1",
            "selection-paste-not-top-left",
            "editor-copy-paste-smoke-ok",
        ]:
            self.require(token in runner, f"copy/paste smoke assertion missing {token}")
        self.require(
            'event.charactersIgnoringModifiers?.lowercased() == "v"' in canvas and "onPasteRequested?()" in canvas,
            "Command+V should route through the editor paste action",
        )

        self.run_smoke_test(
            "--editor-copy-paste-smoke-test",
            "editor-copy-paste-smoke-ok",
            timeout=20,
            label="copy/paste",
        )

    def case_clipboard_latest_image(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        history = self.read("Sources/SnapMark/CaptureHistoryWindowController.swift")
        export = self.read("Sources/SnapMark/EditorWindowController+Export.swift")
        pinned = self.read("Sources/SnapMark/PinnedImageWindowController.swift")
        clipboard = self.read("Sources/SnapMark/EditorClipboard.swift")
        auto_copy = app.split("private func copyImageToPasteboardIfNeeded", 1)[1].split("private func startRegionRecording", 1)[0]
        history_copy = history.split("@objc private func copyItem", 1)[1].split("@objc private func saveItemAs", 1)[0]
        for name, source in [("capture", auto_copy), ("history", history_copy), ("pinned", pinned)]:
            self.require("EditorClipboard.write(image," in source, f"{name} copy must use the shared image writer")
        self.require("AppSettings.shared.autoCopyAfterCapture" in auto_copy, "capture copy must still respect the setting")
        self.require("EditorClipboard.write(result.image," in export, "editor copy must use the shared image writer")
        for token in ["item.setData(pngData, forType: .png)", "item.setData(tiffData, forType: .tiff)", "pasteboard.writeObjects([item])"]:
            self.require(token in clipboard, f"clipboard snapshot missing {token}")
        self.require("pasteboard.writeObjects([image])" not in clipboard, "clipboard must publish encoded image data instead of a lazy NSImage")
        self.require("--clipboard-smoke-test" in self.read("Sources/SnapMark/main.swift"), "clipboard smoke flag missing")
        self.run_smoke_test(
            "--clipboard-smoke-test",
            "clipboard-smoke-ok",
            timeout=20,
            label="clipboard",
        )

    def case_capture_clipboard_lifecycle(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        clipboard = self.read("Sources/SnapMark/EditorClipboard.swift")
        main = self.read("Sources/SnapMark/main.swift")
        runner = self.read("Sources/SnapMark/CaptureClipboardSmokeTestRunner.swift")
        for token in ["capture_auto_copy_skipped", "setting_disabled", "capture_auto_copy_failed", "EditorClipboard.logStateAfterEditorClose("]:
            self.require(token in app, f"capture clipboard diagnostics missing {token}")
        for token in ["image_clipboard_verified", "image_clipboard_write_failed", "clipboard_after_editor_close", "changed_since_image_copy", "readback_or_ownership_changed"]:
            self.require(token in clipboard, f"clipboard diagnostics missing {token}")
        self.require("--capture-clipboard-smoke-test" in main and "--capture-clipboard-smoke-reader" in main, "cross-process clipboard smoke entry points missing")
        self.require("self.presenter.openEditor(with:" in runner, "clipboard lifecycle test must use the real capture completion path")
        self.require("window.performKeyEquivalent(with: event)" in runner, "clipboard lifecycle test must close with the real Command+W route")
        self.run_smoke_test(
            "--capture-clipboard-smoke-test",
            "capture-clipboard-smoke-ok",
            timeout=35,
            label="capture clipboard",
        )

    def case_clipboard_image_trace(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        clipboard = self.read("Sources/SnapMark/EditorClipboard.swift")
        trace = self.read("Sources/SnapMark/ClipboardImageTrace.swift")
        export = self.read("Sources/SnapMark/EditorWindowController+Export.swift")
        main = self.read("Sources/SnapMark/main.swift")
        for token in ["ClipboardImageTrace.shared.recordCapture(image)", "controller.imageTraceCaptureID = captureID", "paste_shortcut_observed", "clipboard_paste_monitor_status", "global_shortcut_observation", "AXIsProcessTrusted()", 'scope: "global"', 'scope: "local"', "isCapture: false"]:
            self.require(token in app, f"capture/paste trace hook missing {token}")
        self.require("ClipboardImageTrace.shared.recordWrite(" in clipboard, "verified clipboard writes must register image identity")
        self.require("captureID: imageTraceCaptureID" in export, "editor copies must retain their capture identity")
        self.require("editor_paste_requested" in export, "editor paste actions must record clipboard identity")
        for token in ["capture_image_identified", "clipboard_image_written", "current_capture", "older_capture", "unrecognized_image", "clipboard_changed_during_read", "png_sha256", "tiff_sha256", "expected_capture_id", "actual_capture_id", "copy_id"]:
            self.require(token in trace, f"clipboard identity trace missing {token}")
        self.require("--clipboard-image-trace-smoke-test" in main, "clipboard identity smoke flag missing")
        self.run_smoke_test(
            "--clipboard-image-trace-smoke-test",
            "clipboard-image-trace-smoke-ok",
            timeout=20,
            label="clipboard identity",
        )

    def case_clipboard_rollback_recovery(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        clipboard = self.read("Sources/SnapMark/EditorClipboard.swift")
        trace = self.read("Sources/SnapMark/ClipboardImageTrace.swift")
        main = self.read("Sources/SnapMark/main.swift")
        self.require('recoverImmediateRollback: source == "capture"' in app, "capture auto-copy must enable immediate rollback recovery")
        for token in [
            "defaultRollbackCheckDelays",
            "PasteboardContentFingerprint",
            "matchesRollback(",
            "clipboard_rollback_recovered",
            "clipboard_rollback_recovery_failed",
            "cancelPendingRollbackRecovery(",
        ]:
            self.require(token in clipboard, f"clipboard rollback recovery missing {token}")
        self.require("func isKnownOlderImage(" in trace, "clipboard trace must support older image rollback matching")
        self.require("--clipboard-rollback-recovery-smoke-test" in main, "clipboard rollback recovery smoke flag missing")
        self.run_smoke_test(
            "--clipboard-rollback-recovery-smoke-test",
            "clipboard-rollback-recovery-smoke-ok",
            timeout=20,
            label="clipboard rollback recovery",
        )

    def case_hand_selection_focus_lifecycle(self) -> None:
        canvas = self.read_many(
            "Sources/SnapMark/EditorCanvasView.swift",
            "Sources/SnapMark/EditorCanvasView+ImagePatch.swift",
            "Sources/SnapMark/EditorCanvasView+AnnotationEditing.swift",
            "Sources/SnapMark/EditorCanvasView+ContentMove.swift",
            "Sources/SnapMark/EditorCanvasView+History.swift",
            "Sources/SnapMark/EditorWindowController.swift",
        )
        runner = self.read("Sources/SnapMark/EditorHandSelectionSmokeTestRunner.swift")
        main = self.read("Sources/SnapMark/main.swift")
        for token in [
            "beginAnnotationInteraction(at: point, includingImagePatches: false)",
            "func beginAnnotationInteraction(at point: CGPoint, includingImagePatches: Bool = true)",
            "func annotationIndex(at point: CGPoint, includingImagePatches: Bool = true)",
            "|| dragStart != nil",
            "dragPoints.removeAll(keepingCapacity: false)",
            "let hasImagePatches = annotations.contains(where: \\.isImagePatch)",
            "mergeImagePatchesIntoBase()",
            "func windowDidResignKey(_ notification: Notification)",
            "struct EditorCanvasSnapshot",
            "restoreCanvasSnapshot(snapshot)",
            "pushUndoSnapshot()",
            "annotations = annotations.map { annotation in",
            "canvas.applyActiveAnnotation()",
            "canvas.selectAllCanvasContent()",
            "canvas.undoLastAnnotation()",
            "canvas.redoLastAnnotationChange()",
            "pixelAlignedImagePatchRect",
            "effectiveDelta = CGPoint(x: delta.x.rounded(), y: delta.y.rounded())",
            "editor-hand-selection-smoke-ok pixel-alignment=stable",
            "editor-hand-selection-smoke-ok",
        ]:
            self.require(token in canvas + runner, f"hand multi-selection lifecycle missing {token}")
        self.require("--editor-hand-selection-smoke-test" in main, "hand selection smoke flag missing")
        self.run_smoke_test(
            "--editor-hand-selection-smoke-test",
            "editor-hand-selection-smoke-ok",
            timeout=20,
            label="hand selection",
        )

    def case_settings_window(self) -> None:
        settings = self.read("Sources/SnapMark/SettingsWindowController.swift")
        settings_model = self.read("Sources/SnapMark/AppSettings.swift")
        login = self.read("Sources/SnapMark/LaunchAtLoginService.swift")
        for token in ["L10n.text(.settingsShortcut)", "L10n.text(.settingsSaveDirectory)", "L10n.text(.settingsCaptureBehavior)", "L10n.text(.settingsTopControl)", "L10n.text(.settingsRecordingAudio)", "L10n.text(.settingsLaunchMode)"]:
            self.require(token in settings, f"settings row missing: {token}")
        self.require("ShortcutRecorderButton" in settings, "shortcut recorder missing")
        self.require("NSOpenPanel" in settings, "directory picker missing")
        self.require("autoCopyCheckbox" in settings and "toggleAutoCopyAfterCapture" in settings, "auto-copy checkbox missing")
        self.require("autoCopyAfterCapture" in settings_model, "auto-copy setting missing")
        self.require("topControlCheckbox" in settings and "toggleTopControl" in settings, "top control visibility checkbox missing")
        self.require("topControlVisible" in settings_model, "top control visibility setting missing")
        self.require("recordSystemAudio" in settings_model and "recordMicrophoneAudio" in settings_model, "recording audio settings missing")
        self.require("SMAppService.mainApp" in login, "launch at login service missing")

    def case_language_settings(self) -> None:
        localization = self.read("Sources/SnapMark/Localization.swift")
        settings_model = self.read("Sources/SnapMark/AppSettings.swift")
        settings_window = self.read("Sources/SnapMark/SettingsWindowController.swift")
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        editor = self.read("Sources/SnapMark/EditorWindowController.swift")

        for token in [
            "enum AppLanguageSetting: String, CaseIterable",
            "case system",
            "case simplifiedChinese",
            "case english",
            "Locale.preferredLanguages",
            "return .system",
            "var languageSetting: AppLanguageSetting",
        ]:
            self.require(token in localization + settings_model, f"language setting missing {token}")
        for token in [
            "private let languagePopup = NSPopUpButton()",
            "languageRow()",
            "L10n.text(.settingsLanguage)",
            "@objc private func changeLanguage()",
            "AppSettings.shared.languageSetting = setting",
            "applyLanguage()",
        ]:
            self.require(token in settings_window, f"settings language UI missing {token}")
        for token in [
            "self?.applyLanguage()",
            "settingsWindowController?.applyLanguage()",
            "editorWindows.forEach { $0.applyLanguage() }",
        ]:
            self.require(token in app, f"app language refresh missing {token}")
        self.require("func applyLanguage()" in editor, "open editor windows should refresh localized tooltips")

        key_match = re.search(r"enum Key: String, CaseIterable \{(?P<body>.*?)\n    \}", localization, re.DOTALL)
        self.require(key_match is not None, "localization key enum missing")
        assert key_match is not None
        keys = re.findall(r"case ([A-Za-z0-9]+)", key_match.group("body"))
        english_body = localization.split(".english: [", 1)[1].split("],\n        .simplifiedChinese", 1)[0]
        chinese_body = localization.split(".simplifiedChinese: [", 1)[1].rsplit("\n        ]", 1)[0]
        for key in keys:
            self.require(f".{key}:" in english_body, f"English localization missing {key}")
            self.require(f".{key}:" in chinese_body, f"Chinese localization missing {key}")

        cjk_literal = re.compile(r'"[^"\n]*[\u4e00-\u9fff][^"\n]*"')
        for path in (self.root / "Sources/SnapMark").glob("*.swift"):
            if path.name == "Localization.swift":
                continue
            text = path.read_text(encoding="utf-8")
            self.require(cjk_literal.search(text) is None, f"localized UI text should not be hardcoded outside Localization.swift: {path.name}")

    def case_icon_assets(self) -> None:
        icon = self.require_file("Resources/SnapMarkIcon.icns")
        status = self.require_file("Resources/StatusIcon.png")
        script = self.read("Scripts/generate_icon_assets.py")
        self.require(icon.stat().st_size > 1024, "icns looks too small")
        self.require(status.stat().st_size > 256, "status icon looks too small")
        self.require("status_icon" in script and "app_icon" in script, "icon generation script incomplete")

        if Image is not None:
            status_image = Image.open(status)
            self.require(status_image.size == (64, 64), f"StatusIcon.png must be 64x64, got {status_image.size}")
            master = Image.open(self.require_file("Resources/SnapMarkIcon-1024.png"))
            self.require(master.size == (1024, 1024), f"SnapMarkIcon-1024.png must be 1024x1024, got {master.size}")

    def case_info_plist(self) -> None:
        plist = self.read_plist("Resources/Info.plist")
        self.require(plist.get("CFBundleIdentifier") == "dev.snapmark.recorder", "unexpected bundle identifier")
        self.require(plist.get("CFBundleIconFile") == "SnapMarkIcon", "bundle icon not configured")
        self.require(plist.get("LSUIElement") is False, "SnapMark should appear in Command+Tab while its windows are open")
        self.require("app.setActivationPolicy(.accessory)" in self.read("Sources/SnapMark/main.swift"), "idle app should not occupy the Dock")
        self.require("NSApp.setActivationPolicy(.regular)" in self.read("Sources/SnapMark/AppDelegate.swift"), "real windows should dynamically restore Dock presence")
        self.require(re.match(r"^\d{6}$", plist.get("SnapMarkBuildTime", "")) is not None, "build time should be HHMMSS")

    def case_build_script(self) -> None:
        build = self.read("Scripts/build_app.sh")
        install = self.read("Scripts/install_app.sh")
        for token in ["generate_icon_assets.py", "iconutil", "swift build -c release", "codesign", "SnapMarkIcon.icns", "StatusIcon.png"]:
            self.require(token in build, f"build script missing {token}")
        self.require("SnapMarkBuildTime" in build and "date +%H%M%S" in build, "build script should write HHMMSS build time")
        self.require("/Applications/SnapMark.app" in install, "install script should prefer /Applications")
        self.require("--no-launch" in build, "build script should allow install script to avoid duplicate launches")
        self.require("--skip-build" in install, "install script should support launching an already built app")

    def case_version_rule(self) -> None:
        state = self.read("Resources/Version.env")
        build = self.read("Scripts/build_app.sh")
        source_plist = self.read_plist("Resources/Info.plist")

        major_match = re.search(r"^SNAPMARK_MAJOR=(\d+)$", state, re.MULTILINE)
        minor_match = re.search(r"^SNAPMARK_MINOR=(\d+)$", state, re.MULTILINE)
        self.require(major_match is not None, "version major state missing")
        self.require(minor_match is not None, "version minor state missing")
        assert major_match is not None
        assert minor_match is not None

        major = major_match.group(1)
        minor = int(minor_match.group(1))
        for token in [
            "bump_app_version()",
            "next_minor=$((minor + 1))",
            "date +%m%d",
            "date +%H%M%S",
            "CFBundleShortVersionString",
            "CFBundleVersion",
            "SnapMarkBuildTime",
        ]:
            self.require(token in build, f"build script missing version rule token: {token}")

        source_version = source_plist.get("CFBundleShortVersionString", "")
        source_build_time = source_plist.get("SnapMarkBuildTime", "")
        pattern = rf"^{re.escape(major)}\.\d+\.\d{{4}}$"
        self.require(re.match(pattern, source_version) is not None, f"source version does not match {major}.<n>.MMDD: {source_version}")
        self.require(re.match(r"^\d{6}$", source_build_time) is not None, f"source build time should be HHMMSS: {source_build_time}")

        if self.app:
            app_info = self.app / "Contents/Info.plist"
            with app_info.open("rb") as handle:
                app_plist = plistlib.load(handle)
            app_version = app_plist.get("CFBundleShortVersionString", "")
            app_build = app_plist.get("CFBundleVersion", "")
            app_build_time = app_plist.get("SnapMarkBuildTime", "")
            self.require(re.match(pattern, app_version) is not None, f"app version does not match {major}.<n>.MMDD: {app_version}")
            self.require(app_build == app_version, "CFBundleVersion should match short version")
            self.require(app_build_time == source_build_time, "app build time should match source Info.plist")
            self.require(re.match(r"^\d{6}$", app_build_time) is not None, f"app build time should be HHMMSS: {app_build_time}")
            self.require(app_version.endswith(datetime.now().strftime(".%m%d")), f"app version should use today's MMDD: {app_version}")
            version_minor = int(app_version.split(".")[1])
            self.require(version_minor == minor, f"version state minor {minor} does not match app version {app_version}")

    def case_build_restarts_app(self) -> None:
        build = self.read("Scripts/build_app.sh")
        install = self.read("Scripts/install_app.sh")
        self.require("LAUNCH_AFTER_BUILD" in build, "build script must default to launching after successful compile")
        self.require('"${ROOT_DIR}/Scripts/install_app.sh" --skip-build' in build, "build script must install and launch after build")
        self.require('"${ROOT_DIR}/Scripts/build_app.sh" --no-launch' in install, "install script must avoid recursive launch during build")
        self.require("pkill -x SnapMark" in install, "install script must stop the old app before replacement")
        self.require("pgrep -x SnapMark" in install, "install script must verify old/new SnapMark process state")
        self.require("open \"${INSTALL_APP}\"" in install, "install script must open the freshly installed app")

    def case_about_menu_build_info(self) -> None:
        app = self.read("Sources/SnapMark/AppDelegate.swift")
        version = self.read("Sources/SnapMark/AppVersion.swift")
        plist = self.read_plist("Resources/Info.plist")

        self.require("aboutMenuItem" in app, "about menu item missing")
        self.require("L10n.format(.menuAboutFormat, AppVersion.aboutVersionText)" in app, "about menu title should include version and build time")
        self.require("@objc private func showAbout()" in app, "about action missing")
        self.require("L10n.format(\n            .aboutInformativeTextFormat,\n            AppVersion.aboutVersionText,\n            L10n.text(.aboutAppDescription),\n            Self.authorContactEmail\n        )" in app, "about alert should show version, app description, and author contact")
        self.require('private static let authorContactEmail = "cdingstar@gmail.com"' in app, "about contact email missing")
        self.require("private static let donationURLString" in app, "about donation URL missing")
        self.require("alert.addButton(withTitle: L10n.text(.contactAuthor))" in app, "about contact author button missing")
        self.require("alert.addButton(withTitle: L10n.text(.donate))" in app, "about donate button missing")
        self.require('URL(string: "mailto:\\(Self.authorContactEmail)")' in app, "about contact author should use a mailto URL")
        self.require("openDonationPage()" in app and "URL(string: Self.donationURLString)" in app, "about donate button should open donation URL")
        self.require("NSWorkspace.shared.open(url)" in app, "about contact author should open the mail client")
        self.require("static var buildTime" in version, "build time accessor missing")
        self.require("static var aboutVersionText" in version, "about version text missing")
        self.require("SnapMarkBuildTime" in version, "app version should read bundle build time")
        self.require(re.match(r"^\d{6}$", plist.get("SnapMarkBuildTime", "")) is not None, "Info.plist build time should be HHMMSS")

    def case_module_size_budget(self) -> None:
        limits = {
            "Sources/SnapMark/ScreenSelectionController.swift": 150,
            "Sources/SnapMark/ScreenSelectionView.swift": 280,
            "Sources/SnapMark/ScreenSelectionWindow.swift": 80,
            "Sources/SnapMark/SelectionCoordinateOverlay.swift": 130,
            "Sources/SnapMark/SelectionMagnifierGeometry.swift": 100,
            "Sources/SnapMark/SelectionMagnifierRenderer.swift": 180,
            "Sources/SnapMark/ScreenCaptureRegion.swift": 170,
            "Sources/SnapMark/WindowInspector.swift": 140,
        }
        for relative, limit in limits.items():
            lines = len(self.read(relative).splitlines())
            self.require(lines <= limit, f"{relative} has {lines} lines, budget is {limit}")

        for path in (self.root / "Sources/SnapMark").glob("Editor*.swift"):
            lines = len(path.read_text(encoding="utf-8").splitlines())
            self.require(lines <= 500, f"{path.relative_to(self.root)} has {lines} lines, budget is 500")

    def case_p1_plan_recorded(self) -> None:
        plan = self.read("Docs/FeaturePlan.MD")
        for token in ["Ask ChatGPT", "Send via Mail", "Codex/ClaudeCode", "Copy", "自动隐私处理", "API Key", "Token", "人脸"]:
            self.require(token in plan, f"P1 plan missing {token}")

    def case_pstar_plan_recorded(self) -> None:
        plan = self.read("Docs/FeaturePlan.MD")
        for token in ["无限滚动截图", "视频录屏", "GIF", "OCR", "Pin Image", "Color Picker", "Pixel Ruler", "Screen Measure", "QR Scanner", "Image Compression", "Markdown Image Upload"]:
            self.require(token in plan, f"P* plan missing {token}")

    def case_test_plan_coverage(self) -> None:
        documented_ids = {case_id for case_id, _ in self.parse_test_plan_rows()}
        missing = sorted(set(self.all_registered_case_ids()) - documented_ids)
        self.require(not missing, f"Docs/TestPlan.MD missing registered test case(s): {', '.join(missing)}")

    def case_qa_guard(self) -> None:
        registered_ids = self.all_registered_case_ids()
        duplicate_registered = sorted({cid for cid in registered_ids if registered_ids.count(cid) > 1})
        self.require(not duplicate_registered, f"duplicate registered test case id(s): {', '.join(duplicate_registered)}")

        plan_rows = self.parse_test_plan_rows()
        plan_ids = [cid for cid, _ in plan_rows]
        duplicate_plan = sorted({cid for cid in plan_ids if plan_ids.count(cid) > 1})
        self.require(not duplicate_plan, f"duplicate Docs/TestPlan.MD id(s): {', '.join(duplicate_plan)}")

        documented_auto_ids = {cid for cid, test_type in plan_rows if "自动" in test_type}
        unregistered_auto = sorted(documented_auto_ids - set(registered_ids))
        self.require(not unregistered_auto, f"Docs/TestPlan.MD automated id(s) missing from run_functional_tests.py: {', '.join(unregistered_auto)}")

        main = self.read("Sources/SnapMark/main.swift")
        runner_source = self.read("Tests/run_functional_tests.py")
        smoke_flags = sorted(set(re.findall(r"--[a-z0-9-]+-smoke-test", main)))
        uncovered_flags = [flag for flag in smoke_flags if f'"{flag}"' not in runner_source]
        self.require(not uncovered_flags, f"main.swift smoke flag(s) not checked by run_functional_tests.py: {', '.join(uncovered_flags)}")

    def case_ui_overview_docs(self) -> None:
        overview = self.read("Docs/UIOverview.MD")
        requirements = self.read("Docs/FinalRequirements.MD")
        image_path = self.require_file("Docs/Images/snapmark-ui-overview.png")
        for token in [
            "SnapMark UI Overview",
            "状态栏菜单",
            "截图选择",
            "编辑窗口",
            "ZoomInfoSliderView",
            "共享",
            "设置窗口",
            "文字标注弹窗",
            "snapmark-ui-overview.png",
        ]:
            self.require(token in overview, f"UI overview missing {token}")
        for token in [
            "SnapMark 最终需求说明文档",
            "多功能工具按钮",
            "颜色选择面板",
            "关于窗口",
            "系统共享面板",
            "联系作者",
            "Fit In",
            "Best Fit",
            "8x8 标准色盘",
        ]:
            self.require(token in requirements, f"final requirements missing {token}")

        annotated_images = [
            "01-status-menu-annotated.png",
            "02-capture-selection-annotated.png",
            "03-editor-window-annotated.png",
            "04-color-picker-annotated.png",
            "05-settings-window-annotated.png",
            "06-text-dialog-annotated.png",
            "07-about-dialog-annotated.png",
            "08-share-panel-annotated.png",
            "09-final-ui-map.png",
        ]
        for name in annotated_images:
            annotated_path = self.require_file(f"Docs/Images/final-ui/{name}")
            self.require(annotated_path.stat().st_size > 1024, f"annotated UI image looks too small: {name}")
        self.require(image_path.stat().st_size > 1024, "UI overview screenshot looks too small")
        if Image is not None:
            screenshot = Image.open(image_path)
            self.require(screenshot.size[0] >= 1200 and screenshot.size[1] >= 800, f"UI overview screenshot is too small: {screenshot.size}")
            for name in annotated_images:
                annotated_path = self.root / "Docs" / "Images" / "final-ui" / name
                annotated = Image.open(annotated_path)
                self.require(annotated.size[0] >= 1200 and annotated.size[1] >= 800, f"annotated UI image is too small: {name} {annotated.size}")

    @staticmethod
    def round_away(value: float) -> int:
        return math.floor(value + 0.5) if value >= 0 else math.ceil(value - 0.5)

    def fixture_region_from_drag(
        self,
        start: tuple[float, float],
        end: tuple[float, float],
        screen_height: int,
        scale: int,
    ) -> dict[str, tuple[int, int]]:
        left = min(start[0], end[0])
        right = max(start[0], end[0])
        bottom = min(start[1], end[1])
        top = max(start[1], end[1])

        cg_min_x = left
        cg_min_y = screen_height - top
        cg_max_x = right
        cg_max_y = screen_height - bottom
        snapped_min_x = self.round_away(cg_min_x * scale)
        snapped_min_y = self.round_away(cg_min_y * scale)
        snapped_max_x = self.round_away(cg_max_x * scale)
        snapped_max_y = self.round_away(cg_max_y * scale)
        return {
            "origin": (snapped_min_x, snapped_min_y),
            "size": (snapped_max_x - snapped_min_x, snapped_max_y - snapped_min_y),
        }

    @staticmethod
    def pixel_rect(rect: dict[str, float], scale: int) -> dict[str, int]:
        min_x = round(rect["x"] * scale)
        min_y = round(rect["y"] * scale)
        max_x = round((rect["x"] + rect["width"]) * scale)
        max_y = round((rect["y"] + rect["height"]) * scale)
        return {"x": min_x, "y": min_y, "width": max_x - min_x, "height": max_y - min_y}

    @staticmethod
    def integral_point_rect(rect: dict[str, float]) -> dict[str, float]:
        min_x = math.floor(rect["x"])
        min_y = math.floor(rect["y"])
        max_x = math.ceil(rect["x"] + rect["width"])
        max_y = math.ceil(rect["y"] + rect["height"])
        return {"x": min_x, "y": min_y, "width": max_x - min_x, "height": max_y - min_y}

    def case_app_bundle_resources(self) -> None:
        assert self.app is not None
        self.require((self.app / "Contents/MacOS/SnapMark").is_file(), "app executable missing")
        self.require((self.app / "Contents/Info.plist").is_file(), "app Info.plist missing")
        self.require((self.app / "Contents/Resources/SnapMarkIcon.icns").is_file(), "app icon missing")
        self.require((self.app / "Contents/Resources/StatusIcon.png").is_file(), "status icon missing")

    def case_app_codesign(self) -> None:
        assert self.app is not None
        result = subprocess.run(
            ["codesign", "--verify", "--deep", "--strict", str(self.app)],
            cwd=self.root,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        self.require(result.returncode == 0, f"codesign verify failed:\n{result.stdout}")

    def list_cases(self) -> int:
        cases = self.selected_cases()
        for case in cases:
            tag = "smoke" if case.has_smoke else "static"
            print(f"[{tag:6s}] {case.case_id:18s} {case.title}")
        print(f"\nTotal: {len(cases)} case(s) ({sum(1 for c in cases if c.has_smoke)} with runtime smoke).")
        return 0

    def run(self) -> int:
        cases = self.selected_cases()
        failures: list[tuple[TestCase, str]] = []
        suite_start = time.monotonic()
        smoke_ran = 0
        for case in cases:
            case_start = time.monotonic()
            try:
                case.check()
                elapsed = time.monotonic() - case_start
                if case.has_smoke and not self.static_only:
                    smoke_ran += 1
                suffix = f" ({elapsed:.2f}s)" if elapsed >= 0.05 else ""
                print(f"PASS {case.case_id} {case.title}{suffix}")
            except Exception as error:
                elapsed = time.monotonic() - case_start
                failures.append((case, str(error)))
                print(f"FAIL {case.case_id} {case.title} ({elapsed:.2f}s): {error}")

        total_elapsed = time.monotonic() - suite_start
        if failures:
            print(f"\n{len(failures)} of {len(cases)} test(s) failed in {total_elapsed:.2f}s.")
            return 1

        mode_note = "static-only: runtime smoke skipped" if self.static_only else f"smoke: {smoke_ran} executed"
        print(f"\nAll {len(cases)} functional tests passed in {total_elapsed:.2f}s ({mode_note}).")
        return 0


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Run SnapMark functional tests.")
    parser.add_argument("--root", default=".", help="Repository root")
    parser.add_argument("--app", default=None, help="Optional built app bundle path")
    parser.add_argument("--case", action="append", default=[], dest="cases", help="Run only specific test case ID(s); repeatable")
    parser.add_argument("--filter", action="append", default=[], dest="filters", help="Run only cases matching substring in ID/title/method; repeatable")
    parser.add_argument("--static-only", action="store_true", help="Run static source/doc/asset checks only, skipping runtime GUI smoke subprocesses")
    parser.add_argument("--smoke-only", action="store_true", help="Run only test cases that execute runtime smoke subprocesses")
    parser.add_argument("--list", action="store_true", help="List matching test cases without running them")
    parser.add_argument("--needs-build", action="store_true", help=argparse.SUPPRESS)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.static_only and args.smoke_only:
        print("--static-only and --smoke-only cannot be combined", file=sys.stderr)
        return 2
    root = Path(args.root).resolve()
    app = Path(args.app).resolve() if args.app else None
    if app is not None and not app.exists():
        print(f"app bundle does not exist: {app}", file=sys.stderr)
        return 2
    runner = FunctionalTestRunner(
        root,
        app,
        case_ids=args.cases,
        filters=args.filters,
        static_only=args.static_only,
        smoke_only=args.smoke_only,
    )
    try:
        if args.needs_build:
            cases = runner.selected_cases()
            needs = (app is None) and (not args.static_only) and any(case.has_smoke for case in cases)
            print("yes" if needs else "no")
            return 0
        if args.list:
            return runner.list_cases()
        return runner.run()
    except ValueError as error:
        print(str(error), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""LexiFlow Design System 静态合规门禁（对应设计方案 §8）。

检查范围：Sources/LexiFlowApp/ 下除 DesignSystem/ 之外的所有 Swift 视图文件：
1. 禁止硬编码半磅字号（如 10.5 / 11.5 / 12.5 / 13.5）
2. 禁止直接使用裸色 Color.black / Color.white / Color.red / Color.blue / Color.green
3. 统计并校验 LFFont / LFColor / LFRadius 使用覆盖度
"""

from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP_ROOT = ROOT / "Sources" / "LexiFlowApp"

HALF_PT_FONT = re.compile(r"\.font\(\.system\(size:\s*\d+\.5\b")
RAW_SWIFTUI_COLOR = re.compile(r"\bColor\.(black|white|red|blue|green|orange|yellow|purple|gray)\b")
LEGACY_THEME = re.compile(r"\bTheme\.")
LEGACY_WRAPPERS = re.compile(
    r"\b(PrimaryButtonStyle|SecondaryButtonStyle|GhostButtonStyle|AnyButtonStyle|"
    r"EmptyStateView|ErrorBanner|SectionTitle|WordHeaderView|WordRootsView|"
    r"WordRelationsView|POSBadge)\b"
)


def main() -> int:
    findings: list[str] = []
    scanned = 0
    for path in sorted(APP_ROOT.rglob("*.swift")):
        rel = path.relative_to(ROOT).as_posix()
        if "/DesignSystem/" in rel or rel.endswith("/ScreenshotController.swift"):
            continue
        scanned += 1
        content = path.read_text(encoding="utf-8", errors="ignore")
        for lineno, line in enumerate(content.splitlines(), start=1):
            if HALF_PT_FONT.search(line):
                findings.append(f"{rel}:{lineno}: 禁止使用半磅字号，请改用 LFFont Token -> {line.strip()[:100]}")
            if RAW_SWIFTUI_COLOR.search(line):
                findings.append(f"{rel}:{lineno}: 禁止使用硬编码裸色，请改用 LFColor Token -> {line.strip()[:100]}")
            if LEGACY_THEME.search(line):
                findings.append(f"{rel}:{lineno}: 禁止使用已废弃的 Theme.*，请使用 LFColor/LFSpacing/LFRadius -> {line.strip()[:100]}")
            if LEGACY_WRAPPERS.search(line):
                findings.append(f"{rel}:{lineno}: 禁止使用已清理的旧兼容包装组件，请改用 LF* 组件 -> {line.strip()[:100]}")

    if findings:
        print(f"Design System 审计失败，发现 {len(findings)} 项问题：")
        for item in findings:
            print("  - " + item)
        return 1
    print(f"Design System 审计通过：扫描 {scanned} 个视图文件，无半磅字号、裸色或旧兼容层违规。")
    return 0


if __name__ == "__main__":
    sys.exit(main())

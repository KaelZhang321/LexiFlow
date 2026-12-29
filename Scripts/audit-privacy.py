#!/usr/bin/env python3
"""LexiFlow 发版前隐私与安全静态扫描。

检查范围：Sources/、Config/、Resources/（跳过二进制词典与锁文件）以及 project.yml。
命中任一红线即返回非零退出码。
"""

from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEXT_SUFFIXES = {
    ".swift",
    ".plist",
    ".json",
    ".xcstrings",
    ".entitlements",
    ".yml",
    ".yaml",
    ".md",
    ".txt",
    ".sh",
    ".py",
}
SKIP_DIRS = {".build", "build", ".git", "Tools/etl/.cache", "Tools/etl/.venv"}

RULES = [
    (
        re.compile(r"NSAllowsArbitraryLoads"),
        "禁止 ATS 任意加载（NSAllowsArbitraryLoads）",
    ),
    (
        re.compile(
            r"hm\.baidu\.com|google-analytics\.com|googletagmanager\.com|sentry\.io|mixpanel\.com|amplitude\.com"
        ),
        "禁止接入第三方统计/崩溃 SDK 域名",
    ),
    (re.compile(r"sk-[A-Za-z0-9_\-]{16,}"), "禁止硬编码 API Key"),
    (re.compile(r"(?i)bearer\s+[A-Za-z0-9._\-]{20,}"), "禁止硬编码 Bearer Token"),
    (re.compile(r"/Users/[A-Za-z0-9._\-]+"), "源码/配置不得包含绝对主目录路径"),
    (
        re.compile(r"iohook|robotjs|InfoflowAudioPlugin|HAL/Audio|Electron Framework"),
        "禁止引入全局键鼠 hook、系统音频驱动或 Electron",
    ),
    (re.compile(r"NSPrivacyTracking</key>\s*<true/>"), "隐私清单不得声明追踪"),
    (
        re.compile(r"Authorization[\"']?\s*[:=]\s*[\"'](?!\$)"),
        "疑似硬编码 Authorization 头",
    ),
    (
        re.compile(
            r"withTaskGroup\s*[\(\{][\s\S]{0,400}(timeout|sleep)", re.IGNORECASE
        ),
        "禁止用 withTaskGroup 包装不可取消 API 做超时",
    ),
]


def should_scan(path: pathlib.Path) -> bool:
    if path.name in {
        "dictionary.sqlite",
        "ecdict.csv",
        "package-lock.json",
        ".DS_Store",
    }:
        return False
    if path.suffix.lower() not in TEXT_SUFFIXES:
        return False
    rel = path.relative_to(ROOT).as_posix()
    for skip in SKIP_DIRS:
        if rel.startswith(skip + "/") or rel == skip:
            return False
    return True


def main() -> int:
    findings: list[str] = []
    scanned = 0
    roots = [
        ROOT / "Sources",
        ROOT / "Config",
        ROOT / "Resources",
        ROOT / "Scripts",
        ROOT / "project.yml",
    ]
    for root in roots:
        files = (
            [root]
            if root.is_file()
            else sorted(p for p in root.rglob("*") if p.is_file())
        )
        for path in files:
            if not should_scan(path):
                continue
            scanned += 1
            try:
                content = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            # 排除本扫描脚本自身与许可文本的误报
            if path == pathlib.Path(__file__).resolve():
                continue
            if "Licenses" in path.parts:
                continue
            rel = path.relative_to(ROOT).as_posix()
            for lineno, line in enumerate(content.splitlines(), start=1):
                for pattern, reason in RULES:
                    if pattern.search(line):
                        findings.append(
                            f"{rel}:{lineno}: {reason} -> {line.strip()[:120]}"
                        )

    info_plist = ROOT / "Config/Info.plist"
    if info_plist.exists():
        plist_text = info_plist.read_text(encoding="utf-8", errors="ignore")
        for required in (
            "NSAccessibilityUsageDescription",
            "NSAppleEventsUsageDescription",
            "LSMinimumSystemVersion",
        ):
            if required not in plist_text:
                findings.append(
                    f"Config/Info.plist: 缺少 {required}（最小权限用途说明）"
                )

    if findings:
        print(f"隐私审计失败，发现 {len(findings)} 项问题：")
        for f in findings:
            print("  - " + f)
        return 1
    print(f"隐私审计通过：扫描 {scanned} 个文件，未发现禁止模式。")
    return 0


if __name__ == "__main__":
    sys.exit(main())

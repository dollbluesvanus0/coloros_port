#!/usr/bin/env python3
"""Silence harmless ColorOS 16/17 OplusBatteryService Slog.e spam in decoded smali."""
from pathlib import Path
import re
import sys

TARGET_FILES = ('OplusBatteryService.smali', 'OplusBatteryServiceFeature.smali')
MARKERS = (
    '"getDataFromHalByOldInterface"',
    '"getBroadcastDataFromHal: wirelessEnable is null"',
    '"ICharger getDeepSleepClustersSleepWake failed, err = "',
)
SLOG_E_RE = re.compile(
    r'^(\s*)invoke-static(?:/range)?\s+\{[^}]+\},\s+Landroid/util/Slog;->e\(Ljava/lang/String;Ljava/lang/String;\)I\s*$'
)


def patch_battery_log(root: Path) -> int:
    candidates = []
    if root.is_file():
        candidates = [root]
    else:
        for name in TARGET_FILES:
            candidates.extend(sorted(root.rglob(name)))

    total = 0
    for path in candidates:
        source = path.read_text(encoding='utf-8')
        lines = source.split('\n')
        out = []
        in_method = False
        armed = False
        file_changes = 0

        for idx, line in enumerate(lines):
            stripped = line.strip()
            if stripped.startswith('.method '):
                in_method = True
                armed = False
            elif stripped == '.end method':
                in_method = False
                armed = False
            elif in_method:
                if any(marker in stripped for marker in MARKERS):
                    armed = True
                elif (
                    stripped.startswith('const-string')
                    and '"OplusBatteryService"' not in stripped
                    and '"OplusBatteryServiceFeature"' not in stripped
                ):
                    armed = False
                elif armed:
                    m = SLOG_E_RE.match(line)
                    if m:
                        next_non_blank = next(
                            (l.strip() for l in lines[idx + 1:] if l.strip()),
                            '',
                        )
                        armed = False
                        if not next_non_blank.startswith('move-result'):
                            out.append(f'{m.group(1)}nop')
                            file_changes += 1
                            continue
            out.append(line)

        if file_changes > 0:
            path.write_text('\n'.join(out), encoding='utf-8', newline='')
            print(f'COS17: Silenced {file_changes} OplusBatteryService Slog.e call(s) ({path})')
            total += file_changes

    return total


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('Usage: patch_cos17_battery_log.py DECODED_JAR_DIRECTORY')
    patch_battery_log(Path(sys.argv[1]))

#!/usr/bin/env python3
"""Guard missing PhoneCoolingTile setComponentEnabledSetting calls in decoded Battery.apk smali."""
from pathlib import Path
import re
import sys

TARGET_COMPONENT = 'com.oplus.battery/com.oplus.powermanager.fuelgaue.PhoneCoolingTile'
TARGET_LITERAL = f'"{TARGET_COMPONENT}"'
TARGET_SIMPLE_NAME = 'PhoneCoolingTile'

CONST_STRING_RE = re.compile(
    r'^\s*const-string(?:/jumbo)?\s+([vp]\d+)\s*,\s*"([^"]*)"\s*$'
)
UNFLATTEN_RE = re.compile(
    r'^\s*invoke-static\s+\{([vp]\d+)\}\s*,\s*Landroid/content/ComponentName;->unflattenFromString\(Ljava/lang/String;\)Landroid/content/ComponentName;\s*$'
)
MOVE_RESULT_OBJ_RE = re.compile(
    r'^\s*move-result-object\s+([vp]\d+)\s*$'
)
SET_COMP_ENABLED_RE = re.compile(
    r'^(\s*)invoke-virtual\s+\{([^}]+)\}\s*,\s*Landroid/content/pm/PackageManager;->setComponentEnabledSetting\(Landroid/content/ComponentName;II\)V\s*$'
)

MAX_WINDOW_LINES = 40


def _manifest_has_cooling_tile(root: Path) -> bool:
    manifest = root / 'AndroidManifest.xml'
    if not manifest.is_file():
        return False
    text = manifest.read_text(encoding='utf-8', errors='ignore')
    return TARGET_SIMPLE_NAME in text


def patch_battery_cooling_tile(root: Path) -> int:
    """Replace setComponentEnabledSetting calls targeting missing PhoneCoolingTile with nop."""
    if root.is_file():
        candidates = [root]
    elif root.is_dir():
        if _manifest_has_cooling_tile(root):
            return 0
        candidates = sorted(root.rglob('*.smali'))
    else:
        return 0

    total = 0
    for path in candidates:
        source = path.read_text(encoding='utf-8')
        if TARGET_LITERAL not in source:
            continue

        lines = source.split('\n')
        out = []
        in_method = False
        str_reg = None
        awaiting_move_result = False
        comp_reg = None
        window_lines = 0
        file_changes = 0

        for line in lines:
            stripped = line.strip()
            if stripped.startswith('.method '):
                in_method = True
                str_reg = None
                awaiting_move_result = False
                comp_reg = None
                window_lines = 0
            elif stripped == '.end method':
                in_method = False
                str_reg = None
                awaiting_move_result = False
                comp_reg = None
                window_lines = 0
            elif in_method:
                if awaiting_move_result:
                    m_move = MOVE_RESULT_OBJ_RE.match(line)
                    if m_move:
                        comp_reg = m_move.group(1)
                        window_lines = 0
                        awaiting_move_result = False
                        out.append(line)
                        continue
                    if stripped and not stripped.startswith('.') and not stripped.startswith('#'):
                        awaiting_move_result = False

                m_const = CONST_STRING_RE.match(line)
                if m_const:
                    reg, val = m_const.groups()
                    if val == TARGET_COMPONENT:
                        str_reg = reg
                        comp_reg = None
                        window_lines = 0
                    else:
                        if str_reg == reg:
                            str_reg = None
                        if comp_reg is not None and (reg == comp_reg or 'com.oplus.' in val):
                            comp_reg = None
                            window_lines = 0
                    out.append(line)
                    continue

                if str_reg is not None:
                    m_unflatten = UNFLATTEN_RE.match(line)
                    if m_unflatten and m_unflatten.group(1) == str_reg:
                        awaiting_move_result = True
                        str_reg = None
                        out.append(line)
                        continue

                if comp_reg is not None:
                    if stripped and not stripped.startswith('.') and not stripped.startswith('#'):
                        window_lines += 1
                    if window_lines > MAX_WINDOW_LINES:
                        comp_reg = None
                        window_lines = 0
                    else:
                        m_set = SET_COMP_ENABLED_RE.match(line)
                        if m_set:
                            indent, arg_str = m_set.groups()
                            args = [a.strip() for a in arg_str.split(',')]
                            if len(args) >= 2 and args[1] == comp_reg:
                                out.append(f'{indent}nop')
                                file_changes += 1
                                continue

            out.append(line)

        if file_changes > 0:
            path.write_text('\n'.join(out), encoding='utf-8', newline='')
            print(
                f'Battery: Patched {file_changes} missing PhoneCoolingTile '
                f'setComponentEnabledSetting call(s) ({path})'
            )
            total += file_changes

    return total


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('Usage: patch_battery_cooling_tile.py DECODED_APK_DIRECTORY')
    patch_battery_cooling_tile(Path(sys.argv[1]))

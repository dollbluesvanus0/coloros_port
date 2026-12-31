#!/usr/bin/env python3
"""Patch libcameraservice.so and CameraHWConfiguration.config for native CamX torch strength.

Usage:
    python3 bin/patch_torch_strength.py \
        --lib build/portrom/images/system/system/lib64/libcameraservice.so \
        --camera-config build/portrom/images/odm/etc/camera/CameraHWConfiguration.config \
        --max-level 4 \
        --default-level 2 \
        --currents "30; 70; 130; 195"
"""

from __future__ import annotations

import argparse
import re
import struct
import sys
from pathlib import Path

FIXUP_SYMBOL = (
    "_ZN7android21CameraProviderManager12ProviderInfo11DeviceInfo3"
    "22fixupTorchStrengthTagsEv"
)
# ANDROID_FLASH_INFO_STRENGTH_MAXIMUM_LEVEL = 0x00050002
MOV_W1_2 = 0x52800041
MOVK_W1_5_LSL16 = 0x72A000A1
MOVZ_W_MASK = 0xFFE00000
MOVZ_W_OPCODE = 0x52800000


def parse_elf64_symbol(data: bytes, symbol_name: str) -> tuple[int, int]:
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise ValueError("Unsupported ELF binary (expected ELF64 little-endian)")

    e_shoff = struct.unpack_from("<Q", data, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
    secs = [
        struct.unpack_from("<IIQQQQIIQQ", data, e_shoff + i * e_shentsize)
        for i in range(e_shnum)
    ]
    shstr_off = secs[e_shstrndx][4]
    sec_map: dict[str, tuple[int, ...]] = {}
    for s in secs:
        end = data.index(b"\x00", shstr_off + s[0])
        sec_map[data[shstr_off + s[0] : end].decode("ascii", "replace")] = s

    def vaddr_to_off(va: int) -> int:
        for s in secs:
            if s[3] and s[3] <= va < s[3] + s[5]:
                return s[4] + (va - s[3])
        raise ValueError(f"Could not map vaddr 0x{va:x} to file offset")

    for table in (".dynsym", ".symtab"):
        if table not in sec_map:
            continue
        sec = sec_map[table]
        stroff = secs[sec[6]][4]
        for off in range(0, sec[5], sec[9]):
            st_name, _, _, _, st_val, st_sz = struct.unpack_from(
                "<IBBHQQ", data, sec[4] + off
            )
            if not st_val or not st_sz:
                continue
            end = data.index(b"\x00", stroff + st_name)
            name = data[stroff + st_name : end].decode("ascii", "replace")
            if name == symbol_name:
                return vaddr_to_off(st_val), st_sz

    raise ValueError(f"Symbol not found: {symbol_name}")


def patch_libcameraservice(path: Path, max_level: int) -> str:
    if not (1 <= max_level <= 0xFFFF):
        raise ValueError(f"Invalid max_level: {max_level}")

    data = bytearray(path.read_bytes())
    fn_off, fn_sz = parse_elf64_symbol(bytes(data), FIXUP_SYMBOL)

    # Find the unique `mov wR, #imm` feeding CameraMetadata::update(0x50002, &val, 1)
    # right before `mov w1, #2` ... `movk w1, #5, lsl #16`.
    matches: list[tuple[int, int, int]] = []
    for rel in range(0, fn_sz - 4, 4):
        w_mov2 = struct.unpack_from("<I", data, fn_off + rel)[0]
        if w_mov2 != MOV_W1_2:
            continue
        if not any(
            struct.unpack_from("<I", data, fn_off + rel + d)[0] == MOVK_W1_5_LSL16
            for d in range(4, 24, 4)
            if rel + d + 4 <= fn_sz
        ):
            continue
        for back in range(4, 32, 4):
            pos = fn_off + rel - back
            if pos < fn_off:
                break
            w = struct.unpack_from("<I", data, pos)[0]
            if (w & MOVZ_W_MASK) == MOVZ_W_OPCODE:
                rd = w & 0x1F
                imm = (w >> 5) & 0xFFFF
                if rd not in (0, 1, 2, 3, 31) and imm in (1, max_level):
                    matches.append((pos, rd, imm))
                    break

    if len(matches) != 1:
        raise ValueError(
            f"Expected exactly 1 match in {FIXUP_SYMBOL}, found {len(matches)}: "
            f"{[(hex(p), f'w{r}', i) for p, r, i in matches]}"
        )

    pos, rd, imm = matches[0]
    if imm == max_level:
        return f"libcameraservice.so already patched at 0x{pos:x} (w{rd}={max_level})"

    new_insn = MOVZ_W_OPCODE | (max_level << 5) | rd
    struct.pack_into("<I", data, pos, new_insn)
    path.write_bytes(data)
    return (
        f"Patched libcameraservice.so at 0x{pos:x}: "
        f"mov w{rd}, #{imm} -> mov w{rd}, #{max_level} (0x{new_insn:08x})"
    )


def patch_camera_config(
    path: Path, max_level: int, default_level: int, currents: str
) -> str:
    raw = path.read_bytes()
    text = raw.decode("utf-8", errors="surrogateescape")
    nl = "\r\n" if "\r\n" in text else "\n"
    block = (
        f"[FeatureTorch]{nl}"
        f"    isSupportTorchStrengthLevel = TRUE{nl}"
        f"    maxStrengthLevel = {max_level}{nl}"
        f"    defaultStrengthLevel = {default_level}{nl}"
        f"    strengthLevelCurrent = {currents}{nl}"
    )

    pattern = re.compile(r"(?ms)^\[FeatureTorch\]\s*.*?(?=^\[|\Z)")
    match = pattern.search(text)
    if match:
        replacement = block + nl if match.end() < len(text) else block
        new_text = text[: match.start()] + replacement + text[match.end() :]
        action = "Updated [FeatureTorch]"
    else:
        new_text = text.rstrip("\r\n") + nl + nl + block
        action = "Appended [FeatureTorch]"

    new_raw = new_text.encode("utf-8", errors="surrogateescape")
    if new_raw == raw:
        return "CameraHWConfiguration.config already up to date"

    path.write_bytes(new_raw)
    return f"{action} in {path.name}"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lib", type=Path, required=True)
    parser.add_argument("--camera-config", type=Path, required=True)
    parser.add_argument("--max-level", type=int, default=4)
    parser.add_argument("--default-level", type=int, default=2)
    parser.add_argument("--currents", type=str, default="30; 70; 130; 195")
    args = parser.parse_args()

    vals = [v.strip() for v in args.currents.split(";") if v.strip()]
    if len(vals) < args.max_level:
        print(
            f"ERROR: currents count ({len(vals)}) < max_level ({args.max_level})",
            file=sys.stderr,
        )
        return 1
    if not (1 <= args.default_level <= args.max_level):
        print(
            f"ERROR: default_level ({args.default_level}) must be in 1..{args.max_level}",
            file=sys.stderr,
        )
        return 1

    print(patch_libcameraservice(args.lib, args.max_level))
    print(
        patch_camera_config(
            args.camera_config, args.max_level, args.default_level, "; ".join(vals)
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

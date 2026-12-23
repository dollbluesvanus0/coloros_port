#!/usr/bin/env python3
"""
Safe optimizer for SystemUI.apk (ColorOS / OxygenOS / Realme UI).

Features:
- Removes verified-non-resource metadata leftovers (META-INF/*.version,
  META-INF/androidx/**/LICENSE.txt, NOTICE.md, app-metadata.properties,
  version-control-info.textproto, old v1 signatures). Preserves .kotlin_module
  and META-INF/services/*.
- Replaces unused tablet / fold / pad / trackpad / rear_display Lottie JSONs
  with a valid 1x1 empty Lottie stub (resources.arsc IDs stay 100% intact).
- Stubs CN-irrelevant assets/upks/Flashback_Swiggy.upk (Indian food delivery).
- Minifies valid JSON assets (skipping any non-strict JSON safely).
- Optional --compress-images (requires Pillow) for large non-9-patch PNGs and
  embedded base64 PNGs inside Lottie JSONs.
- Recompresses DEFLATED entries at zlib level 9.
- Fixes ZIP alignment strictly for Android:
  * ALL .so libraries -> STORED + 16,384-byte aligned (fixes 6/8 misaligned .so!)
  * resources.arsc    -> STORED + 4-byte aligned
  * classes*.dex      -> STORED + 4-byte aligned
  * other STORED      -> STORED + 4-byte aligned
- Verifies output ZIP CRC, JSON validity (compared against original), and
  exact header alignments automatically.

NOTE: Rewriting an APK invalidates its original v2/v3 signature. Re-sign with
the ROM platform key or use a signature-bypass environment before installing.
"""

from __future__ import annotations

import argparse
import base64
import io
import json
import os
import re
import struct
import sys
import zipfile
import zlib
from collections import defaultdict

EMPTY_LOTTIE_BYTES = (
    b'{"v":"5.7.4","fr":30,"ip":0,"op":1,"w":1,"h":1,"nm":"empty","ddd":0,'
    b'"assets":[],"layers":[]}'
)

UNUSED_FORM_FACTOR_KEYWORDS = ("tablet", "fold", "pad", "open_mode", "trackpad", "rear_display")

META_REMOVE_EXACT = {
    "META-INF/NOTICE.md",
    "META-INF/com/android/build/gradle/app-metadata.properties",
    "META-INF/version-control-info.textproto",
}

FORCE_STORED_EXTS = (".so", ".arsc", ".dex")

STUB_EMPTY_EXACT = {
    "assets/upks/Flashback_Swiggy.upk",
}


def try_import_pillow():
    try:
        from PIL import Image  # type: ignore

        return Image
    except ImportError:
        return None


def is_dead_meta(name: str) -> bool:
    if name in META_REMOVE_EXACT:
        return True
    if name.startswith("META-INF/") and name.endswith(".version"):
        return True
    if name.startswith("META-INF/androidx/") and name.endswith("LICENSE.txt"):
        return True
    if name.startswith("META-INF/") and name.endswith((".SF", ".RSA", ".DSA", ".EC")):
        return True
    if name == "META-INF/MANIFEST.MF":
        return True
    return False


def is_unused_form_factor_json(name: str) -> bool:
    if not name.endswith(".json"):
        return False
    if not (name.startswith("res/raw") or name.startswith("assets/")):
        return False
    # Never stub touchpad tutorials? Actually trackpad_*_edu.json are safe Lottie stubs.
    low = name.lower()
    # Avoid accidental substring hits like "padding" or "keypad"
    if "padding" in low or "keypad" in low or "dispatch" in low:
        return False
    if any(k in low for k in ("tablet", "fold", "open_mode", "trackpad", "rear_display")):
        return True
    if re.search(r"(_pad|pad_)", os.path.basename(low)):
        return True
    return False


def optimize_png_bytes(data: bytes, image_cls, colors: int = 256) -> bytes:
    if b"npTc" in data:
        return data
    try:
        img = image_cls.open(io.BytesIO(data))
        if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
            q = img.convert("RGBA").quantize(colors=colors, method=2, dither=1)
        else:
            q = img.convert("RGB").quantize(colors=colors, dither=1)
        out = io.BytesIO()
        q.save(out, format="PNG", optimize=True)
        cand = out.getvalue()
        return cand if len(cand) < len(data) else data
    except Exception:
        return data


def optimize_embedded_b64(obj: dict, image_cls, as_webp: bool, webp_quality: int) -> int:
    saved = 0
    assets = obj.get("assets")
    if not isinstance(assets, list):
        return 0
    for asset in assets:
        if not isinstance(asset, dict):
            continue
        p = asset.get("p")
        if not isinstance(p, str) or not p.startswith("data:image/png;base64,"):
            continue
        try:
            raw = base64.b64decode(p.split(",", 1)[1])
            if len(raw) < 1024:
                continue
            if as_webp:
                img = image_cls.open(io.BytesIO(raw))
                buf = io.BytesIO()
                img.save(buf, format="WEBP", quality=webp_quality, method=6)
                new_raw = buf.getvalue()
                prefix = "data:image/webp;base64,"
            else:
                new_raw = optimize_png_bytes(raw, image_cls)
                prefix = "data:image/png;base64,"
            if len(new_raw) < len(raw):
                new_p = prefix + base64.b64encode(new_raw).decode("ascii")
                if len(new_p) < len(p):
                    saved += len(p) - len(new_p)
                    asset["p"] = new_p
        except Exception:
            continue
    return saved


def write_aligned_entry(
    out_fh,
    info: zipfile.ZipInfo,
    raw_data: bytes,
    compress_type: int,
    compress_level: int,
    alignment: int,
) -> tuple[int, int, int, int, int, int, int]:
    name_bytes = info.filename.encode("utf-8")
    crc = zlib.crc32(raw_data) & 0xFFFFFFFF
    uncomp_size = len(raw_data)

    if compress_type == zipfile.ZIP_DEFLATED:
        comp = zlib.compressobj(compress_level, zlib.DEFLATED, -zlib.MAX_WBITS)
        payload = comp.compress(raw_data) + comp.flush()
        if len(payload) >= uncomp_size and alignment <= 4:
            payload = raw_data
            compress_type = zipfile.ZIP_STORED
    else:
        payload = raw_data

    comp_size = len(payload)
    header_offset = out_fh.tell()
    extra = b""
    if compress_type == zipfile.ZIP_STORED and alignment > 1:
        base_off = header_offset + 30 + len(name_bytes)
        rem = base_off % alignment
        if rem != 0:
            extra = b"\x00" * (alignment - rem)

    yr = max(1980, info.date_time[0])
    dos_time = (info.date_time[3] << 11) | (info.date_time[4] << 5) | (info.date_time[5] // 2)
    dos_date = ((yr - 1980) << 9) | (info.date_time[1] << 5) | info.date_time[2]
    local_hdr = struct.pack(
        "<IHHHHHIIIHH",
        0x04034B50,
        20,
        0x800,
        compress_type,
        dos_time,
        dos_date,
        crc,
        comp_size,
        uncomp_size,
        len(name_bytes),
        len(extra),
    )
    out_fh.write(local_hdr)
    out_fh.write(name_bytes)
    out_fh.write(extra)
    out_fh.write(payload)
    return (header_offset, compress_type, dos_time, dos_date, crc, comp_size, uncomp_size)


def write_central_dir(out_fh, cd_entries: list[tuple[zipfile.ZipInfo, tuple]]) -> None:
    cd_start = out_fh.tell()
    for info, meta in cd_entries:
        header_offset, comp_type, dos_time, dos_date, crc, comp_size, uncomp_size = meta
        name_bytes = info.filename.encode("utf-8")
        cd_hdr = struct.pack(
            "<IHHHHHHIIIHHHHHII",
            0x02014B50,
            20,
            20,
            0x800,
            comp_type,
            dos_time,
            dos_date,
            crc,
            comp_size,
            uncomp_size,
            len(name_bytes),
            0,
            0,
            0,
            0,
            info.external_attr,
            header_offset,
        )
        out_fh.write(cd_hdr)
        out_fh.write(name_bytes)
    cd_size = out_fh.tell() - cd_start
    out_fh.write(struct.pack("<IHHHHIIH", 0x06054B50, 0, 0, len(cd_entries), len(cd_entries), cd_size, cd_start, 0))


def verify_apk(apk_path: str, orig_apk_path: str) -> bool:
    print("\n--- Проверка выходного SystemUI APK ---")
    ok = True
    orig_non_strict: set[str] = set()
    with zipfile.ZipFile(orig_apk_path, "r") as zo:
        for info in zo.infolist():
            if info.filename.endswith(".json"):
                try:
                    json.loads(zo.read(info.filename).decode("utf-8"))
                except Exception:
                    orig_non_strict.add(info.filename)

    with zipfile.ZipFile(apk_path, "r") as z:
        bad = z.testzip()
        if bad is not None:
            print(f"  [FAIL] Повреждённая запись ZIP: {bad}")
            ok = False
        else:
            print(f"  [OK]   ZIP CRC-проверка пройдена ({len(z.infolist())} записей)")

        bad_json = []
        skipped = 0
        for info in z.infolist():
            if info.filename.endswith(".json"):
                try:
                    json.loads(z.read(info.filename).decode("utf-8"))
                except Exception as exc:
                    if info.filename in orig_non_strict:
                        skipped += 1
                    else:
                        bad_json.append((info.filename, str(exc)))
        if bad_json:
            print(f"  [FAIL] Новых битых JSON: {len(bad_json)} -> {bad_json[:5]}")
            ok = False
        else:
            msg = f" (пропущено нестрогих из оригинала: {skipped})" if skipped else ""
            print(f"  [OK]   Все JSON-файлы валидны{msg}")

    bad_align = []
    so_cnt = dex_cnt = 0
    with zipfile.ZipFile(apk_path, "r") as z, open(apk_path, "rb") as raw:
        for info in z.infolist():
            raw.seek(info.header_offset)
            _, _, _, comp, _, _, _, _, _, fl, el = struct.unpack("<IHHHHHIIIHH", raw.read(30))
            doff = info.header_offset + 30 + fl + el
            if info.filename.endswith(".so"):
                so_cnt += 1
                if comp != 0 or doff % 16384 != 0:
                    bad_align.append((info.filename, comp, doff, "need STORED+16KB"))
            elif info.filename == "resources.arsc":
                if comp != 0 or doff % 4 != 0:
                    bad_align.append((info.filename, comp, doff, "need STORED+4B"))
            elif re.match(r"^classes\d*\.dex$", info.filename):
                dex_cnt += 1
                if comp != 0 or doff % 4 != 0:
                    bad_align.append((info.filename, comp, doff, "need STORED+4B"))
    if bad_align:
        print(f"  [FAIL] Нарушено выравнивание: {bad_align}")
        ok = False
    else:
        print(f"  [OK]   Выравнивание: {so_cnt} .so (STORED, 16KB), resources.arsc (STORED, 4B), {dex_cnt} .dex (STORED, 4B)")
    return ok


def main() -> int:
    parser = argparse.ArgumentParser(description="Безопасная оптимизация SystemUI.apk (очистка, заглушки, 16KB .so align).")
    parser.add_argument("input", nargs="?", default="SystemUI.apk", help="Путь к исходному SystemUI.apk")
    parser.add_argument("-o", "--output", default="SystemUI_optimized.apk", help="Путь к выходному APK")
    parser.add_argument("--keep-tablet-fold", action="store_true", help="Не заглушать tablet/fold/pad/trackpad/rear_display Lottie")
    parser.add_argument("--keep-regional-upk", action="store_true", help="Не заглушать assets/upks/Flashback_Swiggy.upk")
    parser.add_argument("--no-minify-json", action="store_true", help="Не минифицировать JSON")
    parser.add_argument("--compress-images", action="store_true", help="Сжимать крупные обычные PNG и base64 в Lottie (нужен Pillow)")
    parser.add_argument("--lottie-webp", action="store_true", help="При --compress-images конвертировать base64 PNG в WebP")
    parser.add_argument("--webp-quality", type=int, default=82, help="Качество WebP (по умолчанию 82)")
    parser.add_argument("--no-max-deflate", action="store_true", help="Использовать level=6 вместо 9")
    parser.add_argument("--dry-run", action="store_true", help="Показать расчёт без записи APK")
    parser.add_argument("--no-verify", action="store_true", help="Пропустить проверку целостности")
    args = parser.parse_args()

    if not os.path.isfile(args.input):
        print(f"Ошибка: файл не найден: {args.input}", file=sys.stderr)
        return 1

    image_cls = try_import_pillow() if args.compress_images else None
    if args.compress_images and image_cls is None:
        print("[WARN] Pillow не установлен — --compress-images пропущен. Установить: pip install pillow")

    in_sz = os.path.getsize(args.input)
    level = 6 if args.no_max_deflate else 9
    removed = defaultdict(lambda: [0, 0])
    stubbed = defaultdict(lambda: [0, 0])
    opt = defaultdict(int)
    orig_u = new_u = new_c = kept = 0

    tmp_path = args.output + ".tmp"
    out_fh = None if args.dry_run else open(tmp_path, "wb")
    cd_entries: list[tuple[zipfile.ZipInfo, tuple]] = []

    try:
        with zipfile.ZipFile(args.input, "r") as zin:
            for info in zin.infolist():
                name = info.filename
                orig_u += info.file_size

                if is_dead_meta(name):
                    removed["meta_leftover"][0] += 1
                    removed["meta_leftover"][1] += info.file_size
                    continue

                data = zin.read(name)
                comp_type = info.compress_type

                if not args.keep_tablet_fold and is_unused_form_factor_json(name):
                    saved = len(data) - len(EMPTY_LOTTIE_BYTES)
                    if saved > 0:
                        data = EMPTY_LOTTIE_BYTES
                        stubbed["form_factor_json"][0] += 1
                        stubbed["form_factor_json"][1] += saved

                elif not args.keep_regional_upk and name in STUB_EMPTY_EXACT:
                    stubbed["regional_upk"][0] += 1
                    stubbed["regional_upk"][1] += len(data)
                    data = b""

                elif name.endswith(".json") and (not args.no_minify_json or image_cls):
                    try:
                        obj = json.loads(data.decode("utf-8"))
                        cur_b64 = 0
                        if image_cls and isinstance(obj, dict):
                            cur_b64 = optimize_embedded_b64(obj, image_cls, args.lottie_webp, args.webp_quality)
                            opt["lottie_b64_saved"] += cur_b64
                        if not args.no_minify_json:
                            cand = json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
                            if len(cand) < len(data):
                                opt["json_minify_saved"] += len(data) - len(cand)
                                data = cand
                        elif cur_b64 > 0:
                            cand = json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
                            if len(cand) < len(data):
                                data = cand
                    except Exception:
                        pass

                elif image_cls and name.lower().endswith(".png") and len(data) >= 30720:
                    cand = optimize_png_bytes(data, image_cls)
                    if len(cand) < len(data):
                        opt["png_saved"] += len(data) - len(cand)
                        data = cand

                if name.endswith(".so"):
                    comp_type = zipfile.ZIP_STORED
                    alignment = 16384
                elif name.endswith(FORCE_STORED_EXTS) or comp_type == zipfile.ZIP_STORED:
                    comp_type = zipfile.ZIP_STORED
                    alignment = 4
                else:
                    comp_type = zipfile.ZIP_DEFLATED
                    alignment = 1

                kept += 1
                new_u += len(data)

                if out_fh is not None:
                    meta = write_aligned_entry(out_fh, info, data, comp_type, level, alignment)
                    cd_entries.append((info, meta))
                    new_c += meta[5]
                else:
                    if comp_type == zipfile.ZIP_DEFLATED:
                        c = zlib.compressobj(level, zlib.DEFLATED, -zlib.MAX_WBITS)
                        new_c += len(c.compress(data) + c.flush())
                    else:
                        new_c += len(data)

        if out_fh is not None:
            write_central_dir(out_fh, cd_entries)
            out_fh.close()
            out_fh = None
            os.replace(tmp_path, args.output)
    finally:
        if out_fh is not None:
            out_fh.close()
        if os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass

    mode = "DRY-RUN" if args.dry_run else f"СОХРАНЕНО -> {args.output}"
    print(f"=== Оптимизация SystemUI.apk [{mode}] ===")
    print(f"compresslevel={level} | записей: {kept}")
    if removed:
        print("\nУдалено:")
        for k, (cnt, sz) in sorted(removed.items()):
            print(f"  - {k:32s}: {cnt:4d} шт. (-{sz/1024:.1f} КБ)")
    if stubbed:
        print("\nЗаглушено (ID в resources.arsc сохранены):")
        for k, (cnt, sz) in sorted(stubbed.items()):
            print(f"  - {k:32s}: {cnt:4d} шт. (-{sz/1024:.1f} КБ)")
    if any(opt.values()):
        print("\nОптимизация:")
        for k, v in opt.items():
            if v:
                print(f"  - {k:32s}: -{v/1024:.1f} КБ")

    final_sz = new_c if args.dry_run else os.path.getsize(args.output)
    print("\nИтого:")
    print(f"  Распакованный размер: {orig_u/1024/1024:.2f} МБ -> {new_u/1024/1024:.2f} МБ  (-{(orig_u-new_u)/1024/1024:.2f} МБ)")
    print(f"  Размер APK          : {in_sz/1024/1024:.2f} МБ -> {final_sz/1024/1024:.2f} МБ  (-{(in_sz-final_sz)/1024/1024:.2f} МБ, -{(in_sz-final_sz)/in_sz*100:.1f}%)")

    if not args.dry_run and not args.no_verify:
        if not verify_apk(args.output, args.input):
            return 2
        print("\n[INFO] Выходной APK не подписан (оригинальная v2/v3 подпись сброшена).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

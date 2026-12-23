#!/usr/bin/env python3
"""
Safe optimizer for OplusLauncher.apk (ColorOS / OxygenOS / Realme UI).

Features:
- Removes verified-unused leftovers (DebugProbesKt.bin, META-INF/*.version,
  license metadata, org/apache/commons/codec/language/bm/*, unreferenced
  libdatastore_shared_counter.so).
- Replaces unused tablet/fold/open_mode Lottie JSONs with a valid minimal stub
  so resources.arsc IDs remain 100% intact (no Resources.NotFoundException).
- Stubs the unused regional app launch-times table (app_launcher_times_exp for
  CN ROM or app_launcher_times for global ROM).
- Optional --strip-cn-nlp to stub Chinese NLP/NER dictionaries for non-CN use.
- Minifies JSON assets and recompresses deflated entries at zlib level 9.
- Optional --compress-images (uses Pillow if installed) to optimize large
  non-9-patch PNGs and embedded base64 PNGs inside Lottie JSONs.
- Preserves STORED compression and aligns every entry strictly for Android:
  * .so libraries   -> 16,384-byte aligned (16 KB page support)
  * resources.arsc  -> 4-byte aligned
  * classes*.dex    -> 4-byte aligned
  * other STORED    -> 4-byte aligned
- Verifies output ZIP integrity, alignment, and JSON validity automatically.

NOTE: Rewriting an APK invalidates its original v2/v3 signature. To install over
the system launcher on Android, you must re-sign with the matching platform key
(custom ROM) or use a module/environment that allows modified system signatures.
"""

from __future__ import annotations

import argparse
import base64
import io
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import zipfile
import zlib
from collections import defaultdict

EMPTY_LOTTIE_BYTES = (
    b'{"v":"5.7.4","fr":30,"ip":0,"op":1,"w":1,"h":1,"nm":"empty","ddd":0,'
    b'"assets":[],"layers":[]}'
)

# Verified-unused tablet / foldable / open-mode animation JSONs
TABLET_FOLD_KEYWORDS = ("tablet", "fold", "open_mode")

# Verified-dead META-INF metadata (keeps .kotlin_module and META-INF/services/*!)
META_REMOVE_EXACT = {
    "META-INF/NOTICE.md",
    "META-INF/com/android/build/gradle/app-metadata.properties",
    "META-INF/version-control-info.textproto",
}

# Verified-unreferenced native library (0 hits in DEX and other .so DT_NEEDED)
DEAD_SO_FILES = {
    "lib/arm64-v8a/libdatastore_shared_counter.so",
}

# Optional CN-only NLP / dictionary assets (dynamically loaded)
CN_NLP_FILES = {
    "assets/dict/dict.txt",
    "assets/ner/location.txt",
    "assets/ner/tags.txt",
    "assets/zh/zhSimplified.table",
}

# Entries that must stay uncompressed (STORED)
FORCE_STORED_EXTS = (".so", ".arsc", ".dex")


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
    # Remove old v1 signature entries if present
    if name.startswith("META-INF/") and name.endswith((".SF", ".RSA", ".DSA", ".EC")):
        return True
    if name == "META-INF/MANIFEST.MF":
        return True
    return False


def is_tablet_fold_json(name: str) -> bool:
    if not name.endswith(".json"):
        return False
    if not (name.startswith("res/raw") or name.startswith("assets/")):
        return False
    low = name.lower()
    return any(k in low for k in TABLET_FOLD_KEYWORDS)


def is_dead_file(name: str, keep_datastore_so: bool) -> str | None:
    if name == "DebugProbesKt.bin":
        return "debug_probe"
    if name.startswith("org/apache/commons/codec/language/bm/"):
        return "unused_commons_bm"
    if is_dead_meta(name):
        return "meta_leftover"
    if not keep_datastore_so and name in DEAD_SO_FILES:
        return "unused_so"
    return None


def optimize_png_bytes(data: bytes, image_cls, quality_colors: int = 256) -> bytes:
    """Lossy-quantized PNG optimization (skipped for 9-patch PNGs with npTc)."""
    if b"npTc" in data:
        return data
    try:
        img = image_cls.open(io.BytesIO(data))
        if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
            q = img.convert("RGBA").quantize(colors=quality_colors, method=2, dither=1)
        else:
            q = img.convert("RGB").quantize(colors=quality_colors, dither=1)
        out = io.BytesIO()
        q.save(out, format="PNG", optimize=True)
        cand = out.getvalue()
        return cand if len(cand) < len(data) else data
    except Exception:
        return data


def optimize_embedded_b64_in_lottie(obj: dict, image_cls, as_webp: bool, webp_quality: int) -> int:
    """Optimize data:image/png;base64,... inside Lottie assets; returns bytes saved."""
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
        b64 = p.split(",", 1)[1]
        try:
            raw = base64.b64decode(b64)
            if len(raw) < 1024:
                continue
            if as_webp:
                img = image_cls.open(io.BytesIO(raw))
                buf = io.BytesIO()
                img.save(buf, format="WEBP", quality=webp_quality, method=6)
                new_raw = buf.getvalue()
                new_prefix = "data:image/webp;base64,"
            else:
                new_raw = optimize_png_bytes(raw, image_cls)
                new_prefix = "data:image/png;base64,"
            if len(new_raw) < len(raw):
                new_p = new_prefix + base64.b64encode(new_raw).decode("ascii")
                if len(new_p) < len(p):
                    saved += len(p) - len(new_p)
                    asset["p"] = new_p
        except Exception:
            continue
    return saved


def build_zip_aligned_entry(
    out_fh,
    info: zipfile.ZipInfo,
    raw_data: bytes,
    compress_type: int,
    compress_level: int,
    alignment: int,
) -> tuple[int, int, int, int, int, int, int]:
    """
    Write a single ZIP entry directly with exact local data offset alignment.
    Returns central-directory metadata tuple.
    """
    name_bytes = info.filename.encode("utf-8")
    crc = zlib.crc32(raw_data) & 0xFFFFFFFF
    uncomp_size = len(raw_data)

    if compress_type == zipfile.ZIP_DEFLATED:
        comp = zlib.compressobj(compress_level, zlib.DEFLATED, -zlib.MAX_WBITS)
        payload = comp.compress(raw_data) + comp.flush()
        # If deflation didn't actually shrink, fall back to STORED only when allowed
        if len(payload) >= uncomp_size and alignment <= 4:
            payload = raw_data
            compress_type = zipfile.ZIP_STORED
    else:
        payload = raw_data

    comp_size = len(payload)

    # Calculate padding needed in local header extra field so data starts aligned
    header_offset = out_fh.tell()
    extra = b""
    if compress_type == zipfile.ZIP_STORED and alignment > 1:
        base_data_offset = header_offset + 30 + len(name_bytes)
        rem = base_data_offset % alignment
        if rem != 0:
            pad = alignment - rem
            extra = b"\x00" * pad

    yr = max(1980, info.date_time[0])
    dos_time = (info.date_time[3] << 11) | (info.date_time[4] << 5) | (info.date_time[5] // 2)
    dos_date = ((yr - 1980) << 9) | (info.date_time[1] << 5) | info.date_time[2]
    flag_bits = 0x800  # UTF-8 filename flag
    version_needed = 20

    local_hdr = struct.pack(
        "<IHHHHHIIIHH",
        0x04034B50,
        version_needed,
        flag_bits,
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

    return (
        header_offset,
        compress_type,
        dos_time,
        dos_date,
        crc,
        comp_size,
        uncomp_size,
    )


def write_central_dir(out_fh, cd_entries: list[tuple[zipfile.ZipInfo, tuple]]) -> None:
    cd_start = out_fh.tell()
    for info, meta in cd_entries:
        header_offset, comp_type, dos_time, dos_date, crc, comp_size, uncomp_size = meta
        name_bytes = info.filename.encode("utf-8")
        cd_hdr = struct.pack(
            "<IHHHHHHIIIHHHHHII",
            0x02014B50,
            20,  # version made by
            20,  # version needed
            0x800,  # UTF-8
            comp_type,
            dos_time,
            dos_date,
            crc,
            comp_size,
            uncomp_size,
            len(name_bytes),
            0,  # extra len
            0,  # comment len
            0,  # disk num
            0,  # internal attrs
            info.external_attr,
            header_offset,
        )
        out_fh.write(cd_hdr)
        out_fh.write(name_bytes)

    cd_size = out_fh.tell() - cd_start
    eocd = struct.pack(
        "<IHHHHIIH",
        0x06054B50,
        0,
        0,
        len(cd_entries),
        len(cd_entries),
        cd_size,
        cd_start,
        0,
    )
    out_fh.write(eocd)


def verify_apk(apk_path: str, orig_apk_path: str | None = None) -> bool:
    print("\n--- Проверка выходного APK ---")
    ok = True
    orig_non_strict: set[str] = set()
    if orig_apk_path:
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
        skipped_non_strict = []
        for info in z.infolist():
            if info.filename.endswith(".json"):
                try:
                    json.loads(z.read(info.filename).decode("utf-8"))
                except Exception as exc:
                    if info.filename in orig_non_strict:
                        skipped_non_strict.append(info.filename)
                    else:
                        bad_json.append((info.filename, str(exc)))
        if bad_json:
            print(f"  [FAIL] Новых битых JSON: {len(bad_json)} -> {bad_json[:5]}")
            ok = False
        else:
            extra = (
                f" (пропущено нестрогих из оригинала: {len(skipped_non_strict)}: {skipped_non_strict})"
                if skipped_non_strict
                else ""
            )
            print(f"  [OK]   Все JSON-файлы валидны{extra}")

    # Verify exact alignments by inspecting local headers
    bad_align = []
    so_checked = 0
    arsc_ok = False
    dex_checked = 0
    with zipfile.ZipFile(apk_path, "r") as z, open(apk_path, "rb") as raw:
        for info in z.infolist():
            raw.seek(info.header_offset)
            lh = raw.read(30)
            _, _, _, comp, _, _, _, _, _, fnlen, exlen = struct.unpack("<IHHHHHIIIHH", lh)
            data_off = info.header_offset + 30 + fnlen + exlen
            if info.filename.endswith(".so"):
                so_checked += 1
                if comp != 0 or data_off % 16384 != 0:
                    bad_align.append((info.filename, comp, data_off, "need STORED+16KB"))
            elif info.filename == "resources.arsc":
                arsc_ok = (comp == 0 and data_off % 4 == 0)
                if not arsc_ok:
                    bad_align.append((info.filename, comp, data_off, "need STORED+4B"))
            elif re.match(r"^classes\d*\.dex$", info.filename):
                dex_checked += 1
                if comp != 0 or data_off % 4 != 0:
                    bad_align.append((info.filename, comp, data_off, "need STORED+4B"))

    if bad_align:
        print(f"  [FAIL] Нарушено выравнивание: {bad_align}")
        ok = False
    else:
        print(
            f"  [OK]   Выравнивание: {so_checked} .so (STORED, 16KB), "
            f"resources.arsc (STORED, 4B), {dex_checked} .dex (STORED, 4B)"
        )
    return ok


def sign_apk(apk_path: str, keystore: str, ks_pass: str, key_alias: str | None) -> bool:
    apksigner = shutil.which("apksigner")
    if not apksigner:
        print("  [WARN] apksigner не найден в PATH — APK оставлен неподписанным.")
        return False
    cmd = [
        apksigner,
        "sign",
        "--ks",
        keystore,
        "--ks-pass",
        f"pass:{ks_pass}",
        "--v1-signing-enabled",
        "false",
        "--v2-signing-enabled",
        "true",
        "--v3-signing-enabled",
        "true",
    ]
    if key_alias:
        cmd += ["--ks-key-alias", key_alias]
    cmd.append(apk_path)
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode == 0:
        print("  [OK]   APK подписан схемой v2/v3.")
        return True
    print(f"  [FAIL] Ошибка apksigner:\n{res.stderr or res.stdout}")
    return False


def format_mb(num_bytes: int) -> str:
    return f"{num_bytes / 1024 / 1024:.2f} МБ"


def format_kb(num_bytes: int) -> str:
    return f"{num_bytes / 1024:.1f} КБ"


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Безопасная оптимизация OplusLauncher.apk (очистка мусора, заглушки, выравнивание 16KB)."
    )
    parser.add_argument("input", nargs="?", default="OplusLauncher.apk", help="Путь к исходному APK")
    parser.add_argument(
        "-o",
        "--output",
        default="OplusLauncher_optimized.apk",
        help="Путь к выходному APK",
    )
    parser.add_argument(
        "--region",
        choices=("cn", "global", "all"),
        default="cn",
        help="Какую таблицу времени запуска оставить: cn (заглушит *_exp), global (заглушит CN), all (оставить обе)",
    )
    parser.add_argument(
        "--keep-tablet-fold",
        action="store_true",
        help="Не заменять Lottie-анимации для планшетов и складных устройств заглушкой",
    )
    parser.add_argument(
        "--keep-datastore-so",
        action="store_true",
        help="Не удалять неиспользуемый libdatastore_shared_counter.so",
    )
    parser.add_argument(
        "--strip-cn-nlp",
        action="store_true",
        help="Опционально заглушить китайские словари NLP/NER (dict.txt, location.txt, tags.txt, zhSimplified.table)",
    )
    parser.add_argument(
        "--no-minify-json",
        action="store_true",
        help="Не минифицировать JSON-файлы",
    )
    parser.add_argument(
        "--compress-images",
        action="store_true",
        help="Пережать крупные обычные PNG и base64-картинки внутри Lottie JSON (требует Pillow)",
    )
    parser.add_argument(
        "--lottie-webp",
        action="store_true",
        help="При --compress-images конвертировать base64 PNG внутри Lottie JSON в WebP",
    )
    parser.add_argument(
        "--webp-quality",
        type=int,
        default=82,
        help="Качество WebP при --lottie-webp (по умолчанию 82)",
    )
    parser.add_argument(
        "--no-max-deflate",
        action="store_true",
        help="Не пересжимать DEFLATED-записи с zlib level=9",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Показать статистику экономии без записи выходного файла",
    )
    parser.add_argument(
        "--no-verify",
        action="store_true",
        help="Пропустить проверку целостности и выравнивания после сборки",
    )
    parser.add_argument("--keystore", help="Путь к keystore для подписи через apksigner")
    parser.add_argument("--ks-pass", default="", help="Пароль от keystore")
    parser.add_argument("--key-alias", help="Алиас ключа в keystore")
    args = parser.parse_args()

    if not os.path.isfile(args.input):
        print(f"Ошибка: файл не найден: {args.input}", file=sys.stderr)
        return 1

    image_cls = None
    if args.compress_images:
        image_cls = try_import_pillow()
        if image_cls is None:
            print(
                "[WARN] Pillow не установлен — флаг --compress-images будет пропущен. "
                "Установить: pip install pillow"
            )

    in_file_size = os.path.getsize(args.input)
    compress_level = 6 if args.no_max_deflate else 9

    stats_removed = defaultdict(lambda: [0, 0])  # category -> [count, uncomp_bytes]
    stats_stubbed = defaultdict(lambda: [0, 0])  # category -> [count, saved_uncomp_bytes]
    stats_opt = defaultdict(int)
    orig_uncomp_total = 0
    new_uncomp_total = 0
    orig_comp_total = 0
    new_comp_total = 0
    kept_entries = 0

    out_path = args.output
    tmp_path = out_path + ".tmp"

    out_fh = None if args.dry_run else open(tmp_path, "wb")
    cd_entries: list[tuple[zipfile.ZipInfo, tuple]] = []

    try:
        with zipfile.ZipFile(args.input, "r") as zin:
            for info in zin.infolist():
                name = info.filename
                orig_uncomp_total += info.file_size
                orig_comp_total += info.compress_size

                # 1. Remove verified-dead entries
                reason = is_dead_file(name, keep_datastore_so=args.keep_datastore_so)
                if reason:
                    stats_removed[reason][0] += 1
                    stats_removed[reason][1] += info.file_size
                    continue

                data = zin.read(name)
                comp_type = info.compress_type

                # 2. Stub unused tablet / fold / open_mode Lottie JSONs
                if not args.keep_tablet_fold and is_tablet_fold_json(name):
                    saved = len(data) - len(EMPTY_LOTTIE_BYTES)
                    if saved > 0:
                        data = EMPTY_LOTTIE_BYTES
                        stats_stubbed["tablet_fold_json"][0] += 1
                        stats_stubbed["tablet_fold_json"][1] += saved

                # 3. Stub unused regional app_launcher_times table
                elif args.region == "cn" and name == "assets/app_launcher_times_exp":
                    stats_stubbed["region_launch_times_exp"][0] += 1
                    stats_stubbed["region_launch_times_exp"][1] += len(data)
                    data = b""
                elif args.region == "global" and name == "assets/app_launcher_times":
                    stats_stubbed["region_launch_times_cn"][0] += 1
                    stats_stubbed["region_launch_times_cn"][1] += len(data)
                    data = b""

                # 4. Optional CN NLP dictionaries
                elif args.strip_cn_nlp and name in CN_NLP_FILES:
                    stats_stubbed["cn_nlp_dict"][0] += 1
                    stats_stubbed["cn_nlp_dict"][1] += len(data)
                    data = b""

                # 5. Minify JSON & optionally optimize embedded base64 images
                elif name.endswith(".json") and (not args.no_minify_json or image_cls):
                    try:
                        obj = json.loads(data.decode("utf-8"))
                        cur_b64_saved = 0
                        if image_cls and isinstance(obj, dict):
                            cur_b64_saved = optimize_embedded_b64_in_lottie(
                                obj,
                                image_cls,
                                as_webp=args.lottie_webp,
                                webp_quality=args.webp_quality,
                            )
                            stats_opt["lottie_b64_saved"] += cur_b64_saved
                        if not args.no_minify_json:
                            cand = json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
                            if len(cand) < len(data):
                                stats_opt["json_minify_saved"] += len(data) - len(cand)
                                data = cand
                        elif cur_b64_saved > 0:
                            cand = json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
                            if len(cand) < len(data):
                                data = cand
                    except Exception:
                        pass

                # 6. Optional standalone PNG optimization (skips 9-patch)
                elif image_cls and name.lower().endswith(".png") and len(data) >= 15360:
                    cand = optimize_png_bytes(data, image_cls)
                    if len(cand) < len(data):
                        stats_opt["png_saved"] += len(data) - len(cand)
                        data = cand

                # Alignment policy
                if name.endswith(".so"):
                    comp_type = zipfile.ZIP_STORED
                    alignment = 16384
                elif name.endswith(FORCE_STORED_EXTS) or comp_type == zipfile.ZIP_STORED:
                    comp_type = zipfile.ZIP_STORED
                    alignment = 4
                else:
                    comp_type = zipfile.ZIP_DEFLATED
                    alignment = 1

                kept_entries += 1
                new_uncomp_total += len(data)

                if out_fh is not None:
                    meta = build_zip_aligned_entry(
                        out_fh, info, data, comp_type, compress_level, alignment
                    )
                    cd_entries.append((info, meta))
                    new_comp_total += meta[5]
                else:
                    if comp_type == zipfile.ZIP_DEFLATED:
                        c = zlib.compressobj(compress_level, zlib.DEFLATED, -zlib.MAX_WBITS)
                        new_comp_total += len(c.compress(data) + c.flush())
                    else:
                        new_comp_total += len(data)

        if out_fh is not None:
            write_central_dir(out_fh, cd_entries)
            out_fh.close()
            out_fh = None
            os.replace(tmp_path, out_path)
    finally:
        if out_fh is not None:
            out_fh.close()
        if os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass

    # Summary report
    mode_label = "DRY-RUN (без записи)" if args.dry_run else f"СОХРАНЕНО -> {out_path}"
    print(f"=== Оптимизация OplusLauncher.apk [{mode_label}] ===")
    print(f"Регион таблиц: {args.region} | compresslevel={compress_level} | записей: {kept_entries}")

    if stats_removed:
        print("\nУдалено неиспользуемых файлов:")
        labels = {
            "debug_probe": "DebugProbesKt.bin (отладка корутин)",
            "unused_commons_bm": "org/apache/commons/codec/language/bm/* (мёртвые таблицы)",
            "meta_leftover": "META-INF/*.version, LICENSE, NOTICE, app-metadata",
            "unused_so": "libdatastore_shared_counter.so (0 ссылок)",
        }
        for k, (cnt, sz) in sorted(stats_removed.items()):
            print(f"  - {labels.get(k, k):56s}: {cnt:4d} шт. (-{format_kb(sz)})")

    if stats_stubbed:
        print("\nЗаменено безопасными заглушками (ID в resources.arsc сохранены):")
        labels = {
            "tablet_fold_json": "Lottie для tablet / fold / open_mode",
            "region_launch_times_exp": "assets/app_launcher_times_exp (глобальная база)",
            "region_launch_times_cn": "assets/app_launcher_times (китайская база)",
            "cn_nlp_dict": "Китайские словари NLP/NER",
        }
        for k, (cnt, sz) in sorted(stats_stubbed.items()):
            print(f"  - {labels.get(k, k):56s}: {cnt:4d} шт. (-{format_kb(sz)})")

    if any(stats_opt.values()):
        print("\nДополнительная оптимизация:")
        if stats_opt["json_minify_saved"]:
            print(f"  - Минификация JSON                                      : -{format_kb(stats_opt['json_minify_saved'])}")
        if stats_opt["lottie_b64_saved"]:
            print(f"  - Сжатие base64-картинок в Lottie                       : -{format_kb(stats_opt['lottie_b64_saved'])}")
        if stats_opt["png_saved"]:
            print(f"  - Сжатие обычных PNG (>15 КБ)                           : -{format_kb(stats_opt['png_saved'])}")

    est_final = new_comp_total if args.dry_run else os.path.getsize(out_path)
    saved_uncomp = orig_uncomp_total - new_uncomp_total
    saved_apk = in_file_size - est_final
    pct_apk = (saved_apk / in_file_size * 100) if in_file_size else 0

    print("\nИтого:")
    print(f"  Распакованный размер: {format_mb(orig_uncomp_total)} -> {format_mb(new_uncomp_total)}  (-{format_mb(saved_uncomp)})")
    print(f"  Размер APK          : {format_mb(in_file_size)} -> {format_mb(est_final)}  (-{format_mb(saved_apk)}, -{pct_apk:.1f}%)")

    if not args.dry_run:
        if not args.no_verify:
            ok = verify_apk(out_path, orig_apk_path=args.input)
            if not ok:
                return 2
        if args.keystore:
            sign_apk(out_path, args.keystore, args.ks_pass, args.key_alias)
        else:
            print(
                "\n[INFO] Выходной APK не подписан (оригинальная v2/v3 подпись сброшена).\n"
                "       Для установки поверх системного лаунчера переподпишите своим platform-ключом\n"
                "       (--keystore ...) или используйте среду с отключённой проверкой подписи."
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

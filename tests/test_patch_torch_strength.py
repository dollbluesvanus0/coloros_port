from pathlib import Path
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bin"))
import patch_torch_strength as pts


def _make_synthetic_elf(code_words: list[int], symbol_name: str = pts.FIXUP_SYMBOL) -> bytes:
    """Build a minimal little-endian ELF64 binary with .text, .dynsym, .dynstr, .shstrtab."""
    shstrtab = b"\x00.text\x00.dynsym\x00.dynstr\x00.shstrtab\x00"
    dynstr = b"\x00" + symbol_name.encode("ascii") + b"\x00"
    text = struct.pack(f"<{len(code_words)}I", *code_words)
    text_va = 0x1000
    text_off = 0x100

    dynsym = struct.pack("<IBBHQQ", 0, 0, 0, 0, 0, 0) + struct.pack(
        "<IBBHQQ", 1, 0x12, 0, 1, text_va, len(text)
    )

    dynsym_off = text_off + len(text)
    dynstr_off = dynsym_off + len(dynsym)
    shstrtab_off = dynstr_off + len(dynstr)
    shoff = (shstrtab_off + len(shstrtab) + 7) & ~7

    ehdr = bytearray(64)
    ehdr[0:4] = b"\x7fELF"
    ehdr[4] = 2  # ELFCLASS64
    ehdr[5] = 1  # ELFDATA2LSB
    ehdr[6] = 1  # EV_CURRENT
    struct.pack_into("<HHIQQQIHHHHHH", ehdr, 16, 3, 183, 1, 0, 0, shoff, 0, 64, 0, 0, 64, 5, 4)

    def shdr(name_off: int, sh_type: int, flags: int, addr: int, off: int, size: int, link: int = 0, entsize: int = 0) -> bytes:
        return struct.pack("<IIQQQQIIQQ", name_off, sh_type, flags, addr, off, size, link, 0, 8, entsize)

    sections = b"".join(
        [
            shdr(0, 0, 0, 0, 0, 0),
            shdr(shstrtab.index(b".text"), 1, 6, text_va, text_off, len(text)),
            shdr(shstrtab.index(b".dynsym"), 11, 2, 0, dynsym_off, len(dynsym), link=3, entsize=24),
            shdr(shstrtab.index(b".dynstr"), 3, 2, 0, dynstr_off, len(dynstr)),
            shdr(shstrtab.index(b".shstrtab"), 3, 0, 0, shstrtab_off, len(shstrtab)),
        ]
    )

    out = bytearray(shoff + len(sections))
    out[0:64] = ehdr
    out[text_off : text_off + len(text)] = text
    out[dynsym_off : dynsym_off + len(dynsym)] = dynsym
    out[dynstr_off : dynstr_off + len(dynstr)] = dynstr
    out[shstrtab_off : shstrtab_off + len(shstrtab)] = shstrtab
    out[shoff : shoff + len(sections)] = sections
    return bytes(out)


class TorchStrengthPatchTests(unittest.TestCase):
    def test_patches_mov_w8_and_is_idempotent(self):
        words = [
            0xF9409A61,  # ldr x1, [x19, #0x130]
            0x52800028,  # mov w8, #1
            0xAA1403E0,  # mov x0, x20
            0xB9001FA8,  # str w8, [x29, #0x1c]
            0x94000000,  # bl __cfi_slowpath
            0x52800041,  # mov w1, #2
            0x9104C260,  # add x0, x19, #0x130
            0x910073A2,  # add x2, x29, #0x1c
            0x72A000A1,  # movk w1, #5, lsl #16 (0x50002)
            0x52800023,  # mov w3, #1
        ]
        with tempfile.TemporaryDirectory() as tmp:
            lib = Path(tmp) / "libcameraservice.so"
            lib.write_bytes(_make_synthetic_elf(words))

            msg1 = pts.patch_libcameraservice(lib, 4)
            self.assertIn("Patched libcameraservice.so", msg1)
            patched = struct.unpack_from("<I", lib.read_bytes(), 0x104)[0]
            self.assertEqual(patched, 0x52800088)  # mov w8, #4

            msg2 = pts.patch_libcameraservice(lib, 4)
            self.assertIn("already patched", msg2)

    def test_preserves_register_for_non_w8(self):
        words = [
            0x52800029,  # mov w9, #1
            0xB9001FA9,  # str w9, [x29, #0x1c]
            0x52800041,  # mov w1, #2
            0x72A000A1,  # movk w1, #5, lsl #16
        ]
        with tempfile.TemporaryDirectory() as tmp:
            lib = Path(tmp) / "libcameraservice.so"
            lib.write_bytes(_make_synthetic_elf(words))

            pts.patch_libcameraservice(lib, 5)
            patched = struct.unpack_from("<I", lib.read_bytes(), 0x100)[0]
            self.assertEqual(patched, 0x528000A9)  # mov w9, #5

    def test_fails_when_symbol_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            lib = Path(tmp) / "libcameraservice.so"
            lib.write_bytes(_make_synthetic_elf([0x52800028], symbol_name="other_sym"))
            with self.assertRaisesRegex(ValueError, "Symbol not found"):
                pts.patch_libcameraservice(lib, 4)

    def test_camera_config_append_update_and_crlf(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = Path(tmp) / "CameraHWConfiguration.config"
            cfg.write_bytes(b"[DualLedConfig]\n    DualTorchCurrent = 195; 0\n")

            msg1 = pts.patch_camera_config(cfg, 4, 2, "30; 70; 130; 195")
            self.assertIn("Appended", msg1)
            text = cfg.read_bytes().decode("utf-8")
            self.assertNotIn("\r\n", text)
            self.assertIn("strengthLevelCurrent = 30; 70; 130; 195\n", text)

            msg2 = pts.patch_camera_config(cfg, 4, 2, "30; 70; 130; 195")
            self.assertIn("already up to date", msg2)

            # Update existing section in the middle of a CRLF file.
            cfg.write_bytes(
                b"[A]\r\n    k = 1\r\n\r\n[FeatureTorch]\r\n    maxStrengthLevel = 4\r\n\r\n[B]\r\n    k = 2\r\n"
            )
            msg3 = pts.patch_camera_config(cfg, 4, 2, "30; 70; 130; 195")
            self.assertIn("Updated", msg3)
            raw = cfg.read_bytes()
            self.assertIn(b"\r\n[FeatureTorch]\r\n", raw)
            self.assertIn(b"\r\n[B]\r\n", raw)
            self.assertIn(b"strengthLevelCurrent = 30; 70; 130; 195\r\n", raw)
            self.assertIn("already up to date", pts.patch_camera_config(cfg, 4, 2, "30; 70; 130; 195"))

    def test_port_sh_wires_torch_patch_for_re547f_before_pack(self):
        port_sh = (Path(__file__).resolve().parents[1] / "port.sh").read_text(encoding="utf-8")
        marker = 'python3 bin/patch_torch_strength.py'
        self.assertIn('if [[ "${base_product_device}" == "RE547F" ]] && [[ "${port_android_version}" == 17 ]]; then', port_sh)
        self.assertIn(marker, port_sh)
        self.assertLess(
            port_sh.index(marker),
            port_sh.index("port_pack_images ${super_list} || exit 1"),
        )


if __name__ == "__main__":
    unittest.main()

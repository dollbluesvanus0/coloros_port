import contextlib
import hashlib
import io
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import zipfile
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'bin'))
import patch_subsys_radio as psr


def _make_synthetic_dex(code_items: list[tuple[int, int, list[int]]]) -> bytearray:
    # Minimal header + code area for unit-testing bytecode patching and checksums.
    buf = bytearray(0x100)
    buf[0:8] = b'dex\n039\x00'
    struct.pack_into('<I', buf, 32, len(buf))
    for code_off, tries, insns in code_items:
        struct.pack_into('<HHHHII', buf, code_off, 4, 2, 2, tries, 0, len(insns))
        struct.pack_into(f'<{len(insns)}H', buf, code_off + 16, *insns)
        if tries:
            toff = code_off + 16 + len(insns) * 2 + (2 if len(insns) % 2 else 0)
            # One valid try_item spanning the full body
            struct.pack_into('<IHH', buf, toff, 0, len(insns), 1)
    psr.update_dex_checksums(buf)
    return buf


class SubsysRadioPatchTests(unittest.TestCase):
    def test_noop_when_jar_or_so_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            images = Path(tmp)
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(psr.patch_images(images), 0)
            jar = images / 'system_ext' / 'framework' / 'oplus-subsystem-service.jar'
            jar.parent.mkdir(parents=True)
            jar.write_bytes(b'not-even-read')
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(psr.patch_images(images), 0)

    def test_demangle_and_decode_mov_imm(self):
        sym = '_ZN4aidl6vendor5oplus8hardware16subsys_interface12subsys_radio13BpSubsysRadio17setUimPowerStatusEia'
        self.assertEqual(psr.demangle_method(sym), 'BpSubsysRadio::setUimPowerStatus')
        # movz w1, #134 -> 0x52800001 | (134 << 5)
        self.assertEqual(psr.decode_mov_imm(0x52800001 | (134 << 5)), ('movz', 1, 134))
        # mov w1, w3 -> 0x2a0303e1
        self.assertEqual(psr.decode_mov_imm(0x2A0303E1), ('movr', 1, 3))

    def test_patch_method_return_void_and_checksums(self):
        # invoke-virtual (3 units) followed by move-result-object (1 unit) and return-void (1 unit)
        dex = _make_synthetic_dex([(0x80, 1, [0x106E, 0x0001, 0x0005, 0x000C, 0x000E])])
        self.assertTrue(psr.patch_method_return_void(dex, 0x80))
        self.assertEqual(struct.unpack_from('<5H', dex, 0x80 + 16), (0x000E, 0x0000, 0x0000, 0x000C, 0x000E))
        # Second call is idempotent
        self.assertFalse(psr.patch_method_return_void(dex, 0x80))
        psr.update_dex_checksums(dex)
        self.assertEqual(struct.unpack_from('<I', dex, 8)[0], zlib.adler32(dex[12:]) & 0xFFFFFFFF)
        self.assertEqual(bytes(dex[12:32]), hashlib.sha1(dex[32:]).digest())

    def test_write_aligned_jar_and_remove_stale_oat(self):
        with tempfile.TemporaryDirectory() as tmp:
            images = Path(tmp)
            jar = images / 'system_ext' / 'framework' / 'oplus-subsystem-service.jar'
            jar.parent.mkdir(parents=True)
            oat = images / 'system_ext' / 'framework' / 'oat' / 'arm64'
            oat.mkdir(parents=True)
            for ext in ('odex', 'vdex', 'art'):
                (oat / f'oplus-subsystem-service.{ext}').write_bytes(b'stale')
            info_dex = zipfile.ZipInfo('classes.dex')
            info_dex.compress_type = zipfile.ZIP_STORED
            info_txt = zipfile.ZipInfo('build.properties')
            info_txt.compress_type = zipfile.ZIP_DEFLATED
            psr.write_aligned_jar(jar, [(info_dex, b'dex\n039\x00' + b'\x00' * 100), (info_txt, b'k=v\n')], b'dex\n039\x00' + b'\x01' * 100)
            raw = jar.read_bytes()
            lfn_len, lfx_len = struct.unpack_from('<HH', raw, 26)
            self.assertEqual((30 + lfn_len + lfx_len) % 4, 0)
            with zipfile.ZipFile(jar) as zf:
                self.assertIsNone(zf.testzip())
                self.assertEqual(zf.getinfo('classes.dex').compress_type, zipfile.ZIP_STORED)
                self.assertEqual(zf.read('build.properties'), b'k=v\n')
            removed = psr.remove_stale_oat(images)
            self.assertEqual(len(removed), 3)
            self.assertFalse((oat / 'oplus-subsystem-service.odex').exists())

    def test_find_highest_subsys_radio_so(self):
        with tempfile.TemporaryDirectory() as tmp:
            images = Path(tmp)
            lib_dir = images / 'odm' / 'lib64'
            lib_dir.mkdir(parents=True)
            (lib_dir / 'vendor.oplus.hardware.subsys_radio-V2-ndk_platform.so').write_bytes(b'')
            (lib_dir / 'vendor.oplus.hardware.subsys_radio-V4-ndk_platform.so').write_bytes(b'')
            (lib_dir / 'vendor.oplus.hardware.subsys_radio-V10-ndk.so').write_bytes(b'')
            self.assertEqual(
                psr.find_subsys_radio_so(images).name,
                'vendor.oplus.hardware.subsys_radio-V10-ndk.so',
            )

    def test_port_sh_invokes_subsys_radio_patch_before_pack(self):
        port_sh = (Path(__file__).resolve().parents[1] / 'port.sh').read_text(encoding='utf-8')
        hook = 'python3 bin/patch_subsys_radio.py "${work_dir}/build/portrom/images" || exit 1'
        self.assertIn(hook, port_sh)
        self.assertLess(port_sh.index(hook), port_sh.index('port_pack_images ${super_list} || exit 1'))

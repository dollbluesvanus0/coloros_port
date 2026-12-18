"""Unit tests for Play Integrity preset, TEESimulator keybox seeding, and KernelSU staging."""

from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PORT_SH = ROOT / 'port.sh'
FUNCTIONS_SH = ROOT / 'functions.sh'
PORT_CONFIG = ROOT / 'bin' / 'port_config'
GITIGNORE = ROOT / '.gitignore'


def _run_bash(script: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ['bash', '-c', script],
        cwd=ROOT,
        text=True,
        capture_output=True,
        check=False,
    )


def _make_module_zip(dest: Path, files: dict[str, bytes | str]) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(dest, 'w') as zf:
        for rel, content in files.items():
            zf.writestr(rel, content)


class PlayIntegrityPresetTests(unittest.TestCase):
    def test_config_port_and_gitignore_wire_play_integrity_preset(self):
        cfg = PORT_CONFIG.read_text(encoding='utf-8')
        port_text = PORT_SH.read_text(encoding='utf-8')
        gitignore = GITIGNORE.read_text(encoding='utf-8')

        self.assertIn('enable_play_integrity_preset=true', cfg)
        self.assertIn('susfs_module_repo=dollbluesvanus0/android_kernel_common_oneplus_sm8450', cfg)
        self.assertIn('zygisk_repo=Dr-TSNG/ZygiskNext', cfg)
        self.assertIn('pif_repo=osm0sis/PlayIntegrityFork', cfg)
        self.assertIn('PORT_ZYGISK_REPO', port_text)
        self.assertIn('_port::stage_play_integrity_preset "build/portrom/images"', port_text)
        self.assertIn('**/keybox.xml', gitignore)

    def test_stage_play_integrity_preset_stages_modules_enforces_spoof_provider_and_cleans_up(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'system_ext' / 'etc').mkdir(parents=True, exist_ok=True)
            cfg = port / 'config'
            cfg.mkdir(parents=True, exist_ok=True)
            (cfg / 'system_ext_file_contexts').write_text('', encoding='utf-8')
            (cfg / 'system_ext_fs_config').write_text('', encoding='utf-8')

            preset_src = root / 'devices' / 'common' / 'ksu_preset'
            _make_module_zip(
                preset_src / 'ksu_module_susfs-5.10.zip',
                {
                    'META-INF/com/google/android/update-binary': b'#!/sbin/sh\n',
                    'module.prop': 'id=susfs4ksu\nname=SUSFS4KSU\n',
                    'service.sh': '#!/system/bin/sh\necho ok\n',
                    'bin/ksu_susfs': b'\x7fELF',
                },
            )
            _make_module_zip(
                preset_src / 'Zygisk-Next-1.5.3-release.zip',
                {
                    'META-INF/com/google/android/update-binary': b'#!/sbin/sh\n',
                    'module.prop': 'id=zygisksu\nname=Zygisk Next\n',
                    'customize.sh': '#!/system/bin/sh\necho zygisksu\n',
                },
            )
            _make_module_zip(
                preset_src / 'PlayIntegrityFork_v12.zip',
                {
                    'META-INF/MANIFEST.MF': 'Manifest-Version: 1.0\n',
                    'module.prop': 'id=PlayIntegrityFork\nname=PlayIntegrityFork\n',
                    'post-fs-data.sh': '#!/system/bin/sh\necho pif\n',
                    'custom.pif.prop': 'FINGERPRINT=google/foo\nspoofProvider=1\n',
                },
            )

            res = _run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                PORT_ENABLE_PI_PRESET=true _port::stage_play_integrity_preset "build/portrom/images" || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

            mods = port / 'system_ext' / 'etc' / 'ksu_preset' / 'modules'
            self.assertTrue((mods / 'susfs4ksu.zip').is_file())
            self.assertTrue((mods / 'zygisksu.zip').is_file())
            self.assertTrue((mods / 'PlayIntegrityFork.zip').is_file())
            self.assertTrue(zipfile.is_zipfile(mods / 'susfs4ksu.zip'))
            self.assertTrue(zipfile.is_zipfile(mods / 'zygisksu.zip'))
            self.assertTrue(zipfile.is_zipfile(mods / 'PlayIntegrityFork.zip'))

            pi_sh = port / 'system_ext' / 'bin' / 'coloros_port_pi_init.sh'
            pi_rc = port / 'system_ext' / 'etc' / 'init' / 'coloros_port_pi_init.rc'
            self.assertTrue(pi_sh.is_file())
            self.assertTrue(pi_rc.is_file())
            self.assertEqual(subprocess.run(['sh', '-n', str(pi_sh)], check=False).returncode, 0)
            pi_sh_text = pi_sh.read_text(encoding='utf-8')
            self.assertIn('/data/adb/.coloros_port_pi_inited', pi_sh_text)
            self.assertIn('/data/adb/coloros_port_pi_init.log', pi_sh_text)
            self.assertIn('module install "${mod_zip}"', pi_sh_text)
            self.assertIn('ksud not found yet', pi_sh_text)
            self.assertIn('/data/adb/modules/tricky_store', pi_sh_text)
            self.assertIn('failed=0', pi_sh_text)
            self.assertIn('[ "${failed}" -eq 0 ]', pi_sh_text)
            self.assertIn('spoofProvider=0', pi_sh_text)

            pi_rc_text = pi_rc.read_text(encoding='utf-8')
            self.assertNotIn('on post-fs-data', pi_rc_text)
            self.assertIn('property:sys.boot_completed=1 && property:sys.user.0.ce_available=true', pi_rc_text)
            self.assertIn('user root', pi_rc_text)
            self.assertIn('seclabel u:r:ksu:s0', pi_rc_text)

            se_ctx = (cfg / 'system_ext_file_contexts').read_text(encoding='utf-8')
            se_fs = (cfg / 'system_ext_fs_config').read_text(encoding='utf-8')
            self.assertIn('system_ext/etc/ksu_preset/modules/susfs4ksu.zip 0 0 0644', se_fs)
            self.assertIn('system_ext/etc/ksu_preset/modules/zygisksu.zip 0 0 0644', se_fs)
            self.assertIn('system_ext/etc/ksu_preset/modules/PlayIntegrityFork.zip 0 0 0644', se_fs)
            self.assertIn('system_ext/bin/coloros_port_pi_init.sh 0 2000 0755', se_fs)
            self.assertIn('coloros_port_pi_init\\.rc', se_ctx)

            res_off = _run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                PORT_ENABLE_PI_PRESET=false _port::stage_play_integrity_preset "build/portrom/images" || exit 2
                '''
            )
            self.assertEqual(res_off.returncode, 0, res_off.stdout + res_off.stderr)
            self.assertFalse(mods.exists())
            self.assertFalse(pi_sh.exists())
            self.assertFalse(pi_rc.exists())

    def test_stage_play_integrity_preset_cleans_up_when_zero_modules_staged(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'system_ext' / 'etc').mkdir(parents=True, exist_ok=True)
            cfg = port / 'config'
            cfg.mkdir(parents=True, exist_ok=True)
            (cfg / 'system_ext_file_contexts').write_text('', encoding='utf-8')
            (cfg / 'system_ext_fs_config').write_text('', encoding='utf-8')

            res = _run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                _port::resolve_ksu_module_zip() {{ return 1; }}
                PORT_ENABLE_PI_PRESET=true PORT_PI_STRICT=false _port::stage_play_integrity_preset "build/portrom/images" || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertFalse((port / 'system_ext' / 'etc' / 'ksu_preset' / 'modules').exists())
            self.assertFalse((port / 'system_ext' / 'bin' / 'coloros_port_pi_init.sh').exists())
            self.assertFalse((port / 'system_ext' / 'etc' / 'init' / 'coloros_port_pi_init.rc').exists())
            self.assertEqual((cfg / 'system_ext_file_contexts').read_text(encoding='utf-8'), '')
            self.assertEqual((cfg / 'system_ext_fs_config').read_text(encoding='utf-8'), '')

    def test_stage_play_integrity_preset_uses_kernel_release_tag_for_susfs_only(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'system_ext' / 'etc').mkdir(parents=True, exist_ok=True)
            cfg = port / 'config'
            cfg.mkdir(parents=True, exist_ok=True)
            (cfg / 'system_ext_file_contexts').write_text('', encoding='utf-8')
            (cfg / 'system_ext_fs_config').write_text('', encoding='utf-8')

            susfs_zip = root / 'ksu_module_susfs.zip'
            _make_module_zip(susfs_zip, {'module.prop': 'id=susfs4ksu\n'})
            rezygisk_zip = root / 'Zygisk-Next-1.5.3-release.zip'
            _make_module_zip(rezygisk_zip, {'module.prop': 'id=zygisksu\n'})
            pif_zip = root / 'PlayIntegrityFork.zip'
            _make_module_zip(pif_zip, {'module.prop': 'id=PlayIntegrityFork\n', 'custom.pif.prop': 'spoofProvider=1\n'})

            res = _run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                curl() {{
                    local out="" url="" expect_out="" after_dash=false arg
                    for arg in "$@"; do
                        if [[ "$after_dash" == true ]]; then
                            url="$arg"
                            continue
                        fi
                        if [[ "$arg" == "--" ]]; then
                            after_dash=true
                            continue
                        fi
                        if [[ -n "$expect_out" ]]; then
                            out="$arg"
                            expect_out=""
                        elif [[ "$arg" == "-o" ]]; then
                            expect_out=1
                        fi
                    done
                    printf '%s\n' "$url" >> "{(root / 'urls.log').as_posix()}"
                    case "$url" in
                        "https://api.github.com/repos/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/tags/v5.10.274-sync")
                            printf '{{"assets":[{{"browser_download_url":"https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/download/v5.10.274-sync/ksu_module_susfs.zip"}}]}}\n' > "$out"
                            return 0
                            ;;
                        "https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/download/v5.10.274-sync/ksu_module_susfs.zip")
                            cp -f "{susfs_zip.as_posix()}" "$out"
                            return 0
                            ;;
                        "https://api.github.com/repos/Dr-TSNG/ZygiskNext/releases/latest")
                            printf '{{"assets":[{{"browser_download_url":"https://github.com/Dr-TSNG/ZygiskNext/releases/download/v1.0.0/Zygisk-Next-1.5.3-debug.zip"}},{{"browser_download_url":"https://github.com/Dr-TSNG/ZygiskNext/releases/download/v1.0.0/Zygisk-Next-1.5.3-release.zip"}}]}}\n' > "$out"
                            return 0
                            ;;
                        "https://github.com/Dr-TSNG/ZygiskNext/releases/download/v1.0.0/Zygisk-Next-1.5.3-release.zip")
                            cp -f "{rezygisk_zip.as_posix()}" "$out"
                            return 0
                            ;;
                        "https://api.github.com/repos/osm0sis/PlayIntegrityFork/releases/latest")
                            printf '{{"assets":[{{"browser_download_url":"https://github.com/osm0sis/PlayIntegrityFork/releases/download/v12/PlayIntegrityFork_v12.zip"}}]}}\n' > "$out"
                            return 0
                            ;;
                        "https://github.com/osm0sis/PlayIntegrityFork/releases/download/v12/PlayIntegrityFork_v12.zip")
                            cp -f "{pif_zip.as_posix()}" "$out"
                            return 0
                            ;;
                    esac
                    return 22
                }}
                PORT_ENABLE_PI_PRESET=true PORT_KERNEL_RELEASE_TAG="v5.10.274-sync" \
                    _port::stage_play_integrity_preset "build/portrom/images" || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            urls = (root / 'urls.log').read_text(encoding='utf-8').splitlines()
            self.assertIn(
                'https://api.github.com/repos/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/tags/v5.10.274-sync',
                urls,
            )
            self.assertIn(
                'https://api.github.com/repos/Dr-TSNG/ZygiskNext/releases/latest',
                urls,
            )
            self.assertIn(
                'https://api.github.com/repos/osm0sis/PlayIntegrityFork/releases/latest',
                urls,
            )
            self.assertTrue((root / 'assets' / 'preinstall' / 'ksu_module_susfs-v5.10.274-sync.zip').is_file())
            self.assertTrue((port / 'system_ext' / 'etc' / 'ksu_preset' / 'modules' / 'susfs4ksu.zip').is_file())
            self.assertTrue((port / 'system_ext' / 'etc' / 'ksu_preset' / 'modules' / 'zygisksu.zip').is_file())
            self.assertTrue((port / 'system_ext' / 'etc' / 'ksu_preset' / 'modules' / 'PlayIntegrityFork.zip').is_file())

    def test_stage_patch_teesim_seeds_keybox_and_runtime_dir(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'system' / 'system' / 'etc' / 'selinux').mkdir(parents=True, exist_ok=True)
            (port / 'system' / 'system' / 'build.prop').write_text('ro.test=1\n', encoding='utf-8')
            (port / 'config').mkdir(parents=True, exist_ok=True)
            (port / 'config' / 'system_fs_config').write_text('', encoding='utf-8')
            (port / 'config' / 'system_file_contexts').write_text('', encoding='utf-8')
            (port / 'system' / 'system' / 'etc' / 'selinux' / 'plat_file_contexts').write_text('', encoding='utf-8')

            src = root / 'devices' / 'common' / 'oplus_identity_teesim'
            _make_module_zip(
                src / 'payload.zip',
                {
                    'arm64-v8a/inject': b'\x7fELF',
                    'arm64-v8a/teesim-uds': b'\x7fELF',
                    'arm64-v8a/libteesim_keymint.so': b'\x7fELF',
                    'arm64-v8a/libteesim_logcat.so': b'\x7fELF',
                    'classes.dex': b'dex\n035\x00',
                    'config.default.json': '{"packages":["com.google.android.gms"]}\n',
                },
            )
            keybox = root / 'secret_keybox.xml'
            keybox.write_text('<AndroidAttestation><NumberOfKeyboxes>1</NumberOfKeyboxes></AndroidAttestation>\n', encoding='utf-8')

            res = _run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                PORT_PI_KEYBOX_PATH="{keybox.as_posix()}" _port::stage_patch_teesim || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

            sys_dir = port / 'system' / 'system'
            self.assertTrue((sys_dir / 'etc' / 'oplus-teesim-keybox.xml').is_file())
            self.assertIn(
                'system/system/etc/oplus-teesim-keybox.xml 0 0 0600',
                (port / 'config' / 'system_fs_config').read_text(encoding='utf-8'),
            )
            self.assertIn(
                '/system/system/etc/oplus-teesim-keybox.xml u:object_r:system_file:s0',
                (port / 'config' / 'system_file_contexts').read_text(encoding='utf-8'),
            )
            daemon_text = (sys_dir / 'bin' / 'oplus-teesim-daemon').read_text(encoding='utf-8')
            self.assertIn('/data/adb/teesim/config.json', daemon_text)
            self.assertIn('/data/adb/teesim/keybox.xml', daemon_text)


if __name__ == '__main__':
    unittest.main()

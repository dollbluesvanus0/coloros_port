"""Regression tests for port.sh bugfixes, Rust tool wrappers, parallelism, and CI alignment."""

import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PORT_SH = ROOT / 'port.sh'
FUNCTIONS_SH = ROOT / 'functions.sh'
SETUP_SH = ROOT / 'setup.sh'
PERF_SH = ROOT / 'bin' / 'port_performance.sh'
PORT_CONFIG = ROOT / 'bin' / 'port_config'


class PortScriptStaticRegressionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.port_text = PORT_SH.read_text(encoding='utf-8')
        cls.functions_text = FUNCTIONS_SH.read_text(encoding='utf-8')
        cls.setup_text = SETUP_SH.read_text(encoding='utf-8')
        cls.perf_text = PERF_SH.read_text(encoding='utf-8')
        cls.config_text = PORT_CONFIG.read_text(encoding='utf-8')

    def test_port_sh_variable_and_typo_bugfixes(self):
        # Missing $ on base_brand and port_vendor_brand
        self.assertIn('elif [[ "$base_brand" == "realme" ]];then', self.port_text)
        self.assertNotIn('"base_brand" == "realme"', self.port_text)
        self.assertIn('[[ "$port_vendor_brand" != "realme" ]]', self.port_text)
        self.assertIsNone(re.search(r'\[\[\s*port_vendor_brand\b', self.port_text))

        # SDK comparison must check $base_android_sdk, not $base_android_version
        self.assertIn('if [[ $base_android_sdk -lt 33 ]];then', self.port_text)
        self.assertNotIn('$base_android_version -lt 33', self.port_text)

        # Invalid mv -rfv flag removed
        self.assertNotIn('mv -rfv', self.port_text)

        # vbmeta_system.img and $custom_bootimg_file typo fixes
        self.assertIn('vbmeta_system.img', self.port_text)
        self.assertNotIn('vbmeta_sytem.img', self.port_text)
        self.assertIn('$custom_bootimg_file', self.port_text)
        self.assertNotIn('$custom_botimg_file', self.port_text)

        # Duplicate BTFM elif removed
        self.assertEqual(
            len(re.findall(r'elif\s+\[\[\s+\$\{fwimg\}\s+==\s+"BTFM"\s+\]\]', self.port_text)),
            1,
        )

    def test_port_sh_guards_and_no_duplicate_overwrites_or_a17_compat(self):
        # No active overwrite of my_product/etc/permissions/*.xml from baserom
        active_lines = [
            line for line in self.port_text.splitlines()
            if not line.lstrip().startswith('#')
        ]
        active_text = '\n'.join(active_lines)
        # Only the initial baserom permissions copy before selective donor restore
        # should remain; the duplicate post-restore overwrite must be gone.
        perm_glob = 'build/baserom/images/my_product/etc/permissions/*.xml'
        self.assertEqual(active_text.count(perm_glob), 1)
        self.assertLess(
            active_text.index(perm_glob),
            active_text.index('find tmp/etc/permissions/'),
        )

        # Optional device asset directories must be guarded with -d
        self.assertIn('if [[ -d devices/common/via ]]; then', self.port_text)
        self.assertIn('[[ -d devices/common/super_computing ]]', self.port_text)

        # A17 compat deduplication: single source of truth in functions.sh
        self.assertIsNone(
            re.search(r'^a17_patch_vendor_context_file\s*\(\)', self.port_text, re.MULTILINE)
        )
        self.assertIn('_port::stage_postdata_compat', self.port_text)
        self.assertIn('a17_patch_vendor_context_file()', self.functions_text)
        self.assertIn('_port::stage_postdata_compat()', self.functions_text)

    def test_port_sh_dependencies_and_parallel_wiring(self):
        self.assertRegex(self.port_text, re.compile(r'^check\b.*\bjq\b', re.MULTILINE))
        self.assertIn('check unix2dos', self.port_text)

        # Parallel baserom extraction & parallel APK patching
        self.assertIn('_port::extract_baserom_worker', self.port_text)
        self.assertIn('port_extract_job_count', self.port_text)
        self.assertIn('_port::patch_apk_worker', self.port_text)
        self.assertIn('port_patch_job_count', self.port_text)
        self.assertIn('PORT_PATCH_JOBS', self.port_text)
        self.assertIn('patch_jobs=auto', self.config_text)

        # Rust accelerators wired with 127 fallback
        for helper in ('run_rom_ops', 'run_xml_tool', 'run_prop_tool'):
            self.assertIn(helper, self.port_text)
            self.assertIn(f'{helper}()', self.functions_text)

    def test_ota_payload_gen_and_parallel_map_wiring(self):
        self.assertIn('ota_engine=auto', self.config_text)
        self.assertIn('payload_compression=fast-xz', self.config_text)
        self.assertIn('PORT_OTA_ENGINE', self.port_text)
        self.assertIn('PORT_PAYLOAD_COMPRESSION', self.port_text)
        self.assertIn('_port::generate_map_file', self.port_text)
        self.assertIn('_port::generate_map_file()', self.functions_text)
        self.assertIn('LC_ALL=C sort', self.port_text)
        for fn_name in (
            'run_payload_gen',
            '_port::write_ota_metadata',
            '_port::sign_ota_zip',
            '_port::package_and_sign_ota_zip',
            '_port::build_ab_ota_rust',
            '_port::build_ab_ota_delta',
        ):
            self.assertIn(f'{fn_name}()', self.functions_text)
        self.assertIn('_port::build_ab_ota_rust', self.port_text)
        self.assertIn('_port::build_ab_ota_delta', self.port_text)
        self.assertIn('_port::ensure_ota_map_files()', self.port_text)
        self.assertIn('PORT_DISABLE_PAYLOAD_GEN', self.functions_text)
        self.assertNotIn('"--out-file" "${payload_bin}"', self.functions_text)

    def test_setup_sh_installs_jq_and_dos2unix_on_all_platforms(self):
        for line_marker in ('x86_64', 'aarch64', 'Darwin'):
            self.assertIn(line_marker, self.setup_text)
        apt_lines = [
            line for line in self.setup_text.splitlines()
            if line.lstrip().startswith(('apt install', 'brew install'))
        ]
        self.assertEqual(len(apt_lines), 3)
        for line in apt_lines:
            self.assertIn('jq', line)
            self.assertIn('dos2unix', line)

    def test_ci_workflows_align_with_rust_tools_and_tests(self):
        expected_aliases = (
            'rom-fs-patcher',
            'dex-patcher',
            'smali-patcher',
            'prop-tool',
            'xml-tool',
            'rom-ops',
            'payload-gen',
        )
        port_rom_yml = (ROOT / '.github/workflows/port-rom.yml').read_text(encoding='utf-8')
        rust_tools_yml = (ROOT / '.github/workflows/rust-tools.yml').read_text(encoding='utf-8')
        script_checks_yml = (ROOT / '.github/workflows/script-checks.yml').read_text(encoding='utf-8')

        self.assertIn('jq', port_rom_yml)
        self.assertIn('actions/cache@v4', port_rom_yml)
        self.assertIn('tools-rust/target', port_rom_yml)
        for alias in expected_aliases:
            self.assertIn(alias, port_rom_yml)
            self.assertIn(alias, rust_tools_yml)

        for script in (
            'port.sh',
            'functions.sh',
            'setup.sh',
            'bin/port_performance.sh',
            'bin/systemui_color_compat.sh',
            'bin/getSuperSize.sh',
        ):
            self.assertIn(script, script_checks_yml)
        self.assertIn('python3 -m unittest discover -s tests -v', script_checks_yml)

    def test_ota_card_kept_and_guarded_in_port_sh(self):
        self.assertIn('Keeping the donor OTA.apk unchanged', self.port_text)
        self.assertIn("_donor_ota_card_apks=()", self.port_text)
        self.assertIn("-name 'OTA.apk' -o -name 'RomUpdate.apk'", self.port_text)
        self.assertIn('OTA card APK was removed before packing:', self.port_text)
        debloat_pos = self.port_text.index('run_rom_ops debloat build/portrom/images bin/donor-debloat.txt')
        snapshot_pos = self.port_text.index('_donor_ota_card_apks=()')
        verify_pos = self.port_text.index('OTA card APK was removed before packing:')
        pack_pos = self.port_text.index('port_pack_images ${super_list} || exit 1')
        self.assertLess(snapshot_pos, debloat_pos)
        self.assertLess(debloat_pos, verify_pos)
        self.assertLess(verify_pos, pack_pos)

        overlay_cleanup = self.port_text[
            self.port_text.index('# Device overlays may reintroduce these apps after donor debloat.'):verify_pos
        ]
        self.assertNotIn('/OTA', overlay_cleanup)
        self.assertNotIn('/RomUpdate', overlay_cleanup)


@unittest.skipUnless(shutil.which('bash'), 'bash is not installed')
class PortScriptShellBehaviorTests(unittest.TestCase):
    def run_bash(self, script, env_overrides=None):
        env = dict(os.environ)
        for key in (
            'PORT_DISABLE_DEX_PATCHER',
            'PORT_DISABLE_PROP_TOOL',
            'PORT_DISABLE_XML_TOOL',
            'PORT_DISABLE_ROM_OPS',
            'PORT_DISABLE_PAYLOAD_GEN',
            'PORT_EXTRACT_JOBS',
            'PORT_PATCH_JOBS',
            'PORT_OTA_ENGINE',
            'PORT_PAYLOAD_COMPRESSION',
        ):
            env.pop(key, None)
        if env_overrides:
            env.update(env_overrides)
        return subprocess.run(
            ['bash', '-c', script],
            cwd=ROOT,
            env=env,
            text=True,
            encoding='utf-8',
            errors='replace',
            capture_output=True,
            timeout=30,
        )

    def test_shell_syntax_all_scripts(self):
        scripts = (
            'port.sh',
            'functions.sh',
            'setup.sh',
            'bin/port_performance.sh',
            'bin/systemui_color_compat.sh',
            'bin/getSuperSize.sh',
        )
        for script in scripts:
            with self.subTest(script=script):
                res = self.run_bash(f'bash -n "{script}"')
                self.assertEqual(res.returncode, 0, res.stderr)

    def test_rust_wrappers_resolve_aliases_and_fallback_to_127(self):
        with tempfile.TemporaryDirectory() as td:
            bin_dir = Path(td) / 'bin'
            bin_dir.mkdir()
            for tool in ('xml-tool', 'rom-ops', 'prop-tool', 'dex-patcher', 'payload-gen'):
                exe = bin_dir / tool
                exe.write_text(f'#!/usr/bin/env bash\necho "{tool}:$*"\n', encoding='utf-8')
                exe.chmod(0o755)

            res = self.run_bash(
                f'''
                tools_dir="{bin_dir.as_posix()}"
                PATH="{bin_dir.as_posix()}:$PATH"
                source functions.sh
                run_xml_tool add-features --stdin
                run_rom_ops tree-size /tmp
                run_prop_tool batch-dir --dir /tmp
                run_dex_patcher stub-method --file app.apk
                run_payload_gen generate --images-dir /tmp
                ''',
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            lines = res.stdout.strip().splitlines()
            self.assertIn('xml-tool:add-features --stdin', lines)
            self.assertIn('rom-ops:tree-size /tmp', lines)
            self.assertIn('prop-tool:batch-dir --dir /tmp', lines)
            self.assertIn('dex-patcher:stub-method --file app.apk', lines)
            self.assertIn('payload-gen:generate --images-dir /tmp', lines)

            # Disabled flags must force exit 127 for transparent legacy fallback
            res_disabled = self.run_bash(
                '''
                source functions.sh
                for fn in run_xml_tool run_rom_ops run_prop_tool run_dex_patcher run_payload_gen _port::build_ab_ota_rust; do
                    "$fn" --help
                    echo "$fn:$?"
                done
                ''',
                env_overrides={
                    'PORT_DISABLE_XML_TOOL': 'true',
                    'PORT_DISABLE_ROM_OPS': 'true',
                    'PORT_DISABLE_PROP_TOOL': 'true',
                    'PORT_DISABLE_DEX_PATCHER': 'true',
                    'PORT_DISABLE_PAYLOAD_GEN': 'true',
                },
            )
            self.assertEqual(res_disabled.returncode, 0, res_disabled.stderr)
            self.assertEqual(
                res_disabled.stdout.strip().splitlines(),
                [
                    'run_xml_tool:127',
                    'run_rom_ops:127',
                    'run_prop_tool:127',
                    'run_dex_patcher:127',
                    'run_payload_gen:127',
                    '_port::build_ab_ota_rust:127',
                ],
            )

    def test_coloros_tools_multicall_fallback_and_tree_size_fallback(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bin_dir = root / 'bin'
            bin_dir.mkdir()
            (root / 'sample').mkdir()
            (root / 'sample/a.bin').write_bytes(b'12345')
            multicall = bin_dir / 'coloros-tools'
            multicall.write_text('#!/usr/bin/env bash\necho "multicall:$*"\n', encoding='utf-8')
            multicall.chmod(0o755)

            res = self.run_bash(
                f'''
                PATH="{bin_dir.as_posix()}:$PATH"
                _port::resolve_rust_bin() {{
                    [[ "$1" == coloros-tools ]] && printf '%s\\n' "{multicall.as_posix()}" && return 0
                    return 1
                }}
                source functions.sh
                # Re-define after sourcing to isolate PATH from host repo bin/
                _port::resolve_rust_bin() {{
                    [[ "$1" == coloros-tools ]] && printf '%s\\n' "{multicall.as_posix()}" && return 0
                    return 1
                }}
                run_xml_tool delete-elements --tag foo
                run_rom_ops strip-non-ascii file.txt
                run_payload_gen verify --file p.bin
                if command -v python3 >/dev/null 2>&1; then
                    PORT_DISABLE_ROM_OPS=true port_tree_size_bytes "{(root / 'sample').as_posix()}"
                else
                    echo 5
                fi
                ''',
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            lines = res.stdout.strip().splitlines()
            self.assertIn('multicall:xml-tool delete-elements --tag foo', lines)
            self.assertIn('multicall:rom-ops strip-non-ascii file.txt', lines)
            self.assertIn('multicall:payload-gen verify --file p.bin', lines)
            self.assertIn('5', lines)

    def test_write_ota_metadata_helper(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            tf = root / 'target_files'
            (tf / 'SYSTEM').mkdir(parents=True)
            (tf / 'SYSTEM/build.prop').write_text(
                '\n'.join([
                    'ro.build.fingerprint=OnePlus/PJZ110/OP5CF9L1:16/UKQ1.231108.001/T.1:user/release-keys',
                    'ro.build.version.incremental=16.0.0.100',
                    'ro.build.version.sdk=36',
                    'ro.build.version.security_patch=2026-08-05',
                    'ro.build.date.utc=1755000000',
                    'ro.product.device=RE54E4L1',
                ]) + '\n',
                encoding='utf-8',
            )
            out_meta = root / 'metadata'
            res = self.run_bash(
                f'''
                source functions.sh
                _port::write_ota_metadata "{tf.as_posix()}" "{out_meta.as_posix()}"
                '''
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            meta = dict(
                line.split('=', 1)
                for line in out_meta.read_text(encoding='utf-8').splitlines()
                if '=' in line
            )
            self.assertEqual(meta['ota-type'], 'AB')
            self.assertEqual(meta['ota-required-cache'], '0')
            self.assertEqual(meta['post-sdk-level'], '36')
            self.assertEqual(meta['post-security-patch-level'], '2026-08-05')
            self.assertEqual(meta['post-timestamp'], '1755000000')
            self.assertEqual(meta['pre-device'], 'RE54E4L1')

    def test_extract_and_patch_job_count_validation(self):
        res = self.run_bash(
            '''
            source bin/port_performance.sh
            [[ "$(port_extract_job_count 8)" == 4 ]] || exit 1
            [[ "$(port_extract_job_count 2)" == 2 ]] || exit 2
            [[ "$(port_patch_job_count 8)" -le 4 ]] || exit 3
            PORT_EXTRACT_JOBS=6
            [[ "$(port_extract_job_count 8)" == 6 ]] || exit 4
            PORT_PATCH_JOBS=3
            [[ "$(port_patch_job_count 8)" == 3 ]] || exit 5
            for bad in 0 33 01 abc; do
                PORT_EXTRACT_JOBS="$bad"
                if port_extract_job_count 4 2>/dev/null; then exit 6; fi
                PORT_PATCH_JOBS="$bad"
                if port_patch_job_count 4 2>/dev/null; then exit 7; fi
            done
            '''
        )
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_rom_optimization_and_camera_unit_sdk_permission_helpers(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('ensure_oplus_camera_unit_sdk_permission', port_text)
        self.assertIn('_port::restore_stock_oplus_camera', port_text)
        self.assertIn('_port::stage_rom_optimizations', port_text)
        self.assertIn('debug.sf.oplus_display_trace.enable', port_text)
        self.assertIn('debug.sf.predict_hwc_composition_strategy', port_text)
        self.assertIn('ro.surface_flinger.use_content_detection_for_refresh_rate', port_text)
        self.assertIn('dalvik.vm.dex2oat-threads', port_text)
        self.assertIn('dalvik.vm.boot-dex2oat-threads', port_text)
        self.assertIn('dalvik.vm.background-dex2oat-threads', port_text)
        self.assertNotIn('dalvik.vm.isa.arm64.variant', port_text)
        self.assertIn('ro.audio.voiplog.on', port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            img = root / 'build' / 'portrom' / 'images'
            jar = img / 'my_product' / 'product_overlay' / 'framework' / 'com.oplus.camera.unit.sdk.jar'
            jar.parent.mkdir(parents=True, exist_ok=True)
            jar.write_bytes(b'jar')
            cfg = img / 'config'
            cfg.mkdir(parents=True, exist_ok=True)
            (cfg / 'my_product_file_contexts').write_text('', encoding='utf-8')
            (cfg / 'my_product_fs_config').write_text('', encoding='utf-8')
            (cfg / 'system_ext_file_contexts').write_text('', encoding='utf-8')
            (cfg / 'system_ext_fs_config').write_text('', encoding='utf-8')
            sys_prop = img / 'system' / 'system' / 'build.prop'
            sys_prop.parent.mkdir(parents=True, exist_ok=True)
            sys_prop.write_text('dalvik.vm.usap_pool_enabled=false\n', encoding='utf-8')
            ven_prop = img / 'vendor' / 'build.prop'
            ven_prop.parent.mkdir(parents=True, exist_ok=True)
            ven_prop.write_text(
                'ro.surface_flinger.game_default_frame_rate_override=60\n'
                'debug.sf.oplus_display_trace.enable=1\n'
                'debug.sf.predict_hwc_composition_strategy=0\n'
                'ro.surface_flinger.use_content_detection_for_refresh_rate=false\n'
                'dalvik.vm.dex2oat-threads=4\n',
                encoding='utf-8',
            )
            my_prod_prop = img / 'my_product' / 'build.prop'
            my_prod_prop.parent.mkdir(parents=True, exist_ok=True)
            my_prod_prop.write_text('ro.product.test=1\n', encoding='utf-8')
            ven_def = img / 'vendor' / 'default.prop'
            ven_def.write_text('debug.oplus.systrace_enhance=true\n', encoding='utf-8')
            (img / 'system_ext' / 'etc').mkdir(parents=True, exist_ok=True)
            se_prop = img / 'system_ext' / 'etc' / 'build.prop'
            se_prop.write_text('debug.oplus.systrace_enhance=true\n', encoding='utf-8')
            post_boot = img / 'vendor' / 'bin' / 'init.kernel.post_boot-taro.sh'
            post_boot.parent.mkdir(parents=True, exist_ok=True)
            post_boot.write_text(
                'function configure_read_ahead_kb_values() {\n'
                '    if [ $MemTotal -le 3145728 ]; then\n'
                '        ra_kb=256\n'
                '    elif [ $MemTotal -le 6291456 ]; then\n'
                '        ra_kb=512\n'
                '    else\n'
                '        ra_kb=1024\n'
                '    fi\n'
                '}\n',
                encoding='utf-8',
            )

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                PORT_DISABLE_PROP_TOOL=true _port::stage_rom_optimizations || exit 2
                # Idempotent second pass
                PORT_DISABLE_PROP_TOOL=true _port::stage_rom_optimizations || exit 3
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

            cam_xml = (img / 'my_product' / 'etc' / 'permissions' / 'com.oplus.camera.unit.sdk.xml').read_text(encoding='utf-8')
            self.assertIn('name="com.oplus.camera.unit.sdk"', cam_xml)
            self.assertIn('/product/framework/com.oplus.camera.unit.sdk.jar', cam_xml)
            cam_ctx = (cfg / 'my_product_file_contexts').read_text(encoding='utf-8')
            self.assertEqual(cam_ctx.count('com\\.oplus\\.camera\\.unit\\.sdk\\.xml'), 1)

            self.assertIn('dalvik.vm.usap_pool_enabled=true', sys_prop.read_text(encoding='utf-8'))
            ven_prop_text = ven_prop.read_text(encoding='utf-8')
            self.assertIn('ro.surface_flinger.game_default_frame_rate_override=120', ven_prop_text)
            self.assertIn('debug.sf.oplus_display_trace.enable=0', ven_prop_text)
            self.assertIn('debug.sf.predict_hwc_composition_strategy=1', ven_prop_text)
            self.assertIn('ro.surface_flinger.use_content_detection_for_refresh_rate=true', ven_prop_text)
            self.assertIn('dalvik.vm.dex2oat-threads=6', ven_prop_text)
            my_prod_text = my_prod_prop.read_text(encoding='utf-8')
            for expected_prop in (
                'dalvik.vm.dex2oat-threads=6',
                'dalvik.vm.boot-dex2oat-threads=8',
                'dalvik.vm.background-dex2oat-threads=4',
                'debug.sf.oplus_display_trace.enable=0',
                'debug.sf.predict_hwc_composition_strategy=1',
                'ro.surface_flinger.use_content_detection_for_refresh_rate=true',
            ):
                self.assertEqual(my_prod_text.count(expected_prop), 1, expected_prop)
            self.assertEqual(ven_def.read_text(encoding='utf-8').strip(), 'debug.oplus.systrace_enhance=false')
            self.assertEqual(se_prop.read_text(encoding='utf-8').strip(), 'debug.oplus.systrace_enhance=false')
            rc_text = (img / 'system_ext' / 'etc' / 'init' / 'coloros_port_tuning.rc').read_text(encoding='utf-8')
            self.assertIn('service coloros_port_tuning /system/bin/sh /system_ext/bin/coloros_port_tuning.sh', rc_text)
            self.assertIn('user root', rc_text)
            self.assertIn('start coloros_port_tuning', rc_text)
            self.assertIn('write /dev/memcg/apps/memory.swappiness 60', rc_text)
            self.assertIn('write /dev/memcg/system/memory.swappiness 50', rc_text)
            self.assertIn('write /proc/sys/vm/swappiness 60', rc_text)
            self.assertIn('write /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness 80', rc_text)
            self.assertIn('write /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness_threshold1 60', rc_text)
            self.assertIn('write /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness_threshold2 80', rc_text)
            self.assertIn('write /sys/block/dm-0/queue/read_ahead_kb 128', rc_text)
            self.assertNotIn('dm-73', rc_text)

            tuning_sh = img / 'system_ext' / 'bin' / 'coloros_port_tuning.sh'
            self.assertTrue(tuning_sh.is_file())
            tuning_sh_text = tuning_sh.read_text(encoding='utf-8')
            self.assertIn('sleep 5', tuning_sh_text)
            for snippet in (
                '/dev/cpuctl/top-app/cpu.uclamp.min 10',
                '/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 1',
                'for grp in display systemui touch; do',
                '/dev/cpuctl/foreground/cpu.uclamp.min 5',
                '/dev/cpuctl/background/cpu.uclamp.max 40',
                '/dev/cpuctl/dex2oat/cpu.uclamp.max 50',
                '/sys/block/dm-*/queue /sys/block/sd*/queue',
                'write_val "${q}/scheduler" ssg',
                'sleep 10',
                '/proc/sys/vm/dirty_background_ratio 5',
                '/proc/sys/vm/dirty_ratio 15',
                '/proc/sys/vm/stat_interval 10',
                '/proc/sys/vm/compaction_proactiveness 0',
                '/proc/sys/vm/watermark_scale_factor 10',
                '/proc/sys/kernel/sched_schedstats 0',
                '/dev/memcg/apps/memory.swappiness 60',
                '/dev/memcg/system/memory.swappiness 50',
                '/sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness 80',
                '/sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness_threshold1 60',
                '/sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness_threshold2 80',
                '/system/bin/setprop debug.sf.oplus_display_trace.enable 0',
                'sub(/.*\\) /, "", s); split(s, f, " "); print f[17]',
            ):
                self.assertIn(snippet, tuning_sh_text)
            self.assertNotIn("awk '{print $19}'", tuning_sh_text)
            self.assertEqual(subprocess.run(['sh', '-n', str(tuning_sh)], check=False).returncode, 0)

            ui_sh = img / 'system_ext' / 'bin' / 'coloros_port_ui_dexopt.sh'
            ui_rc = img / 'system_ext' / 'etc' / 'init' / 'coloros_port_ui_dexopt.rc'
            self.assertTrue(ui_sh.is_file())
            self.assertTrue(ui_rc.is_file())
            ui_sh_text = ui_sh.read_text(encoding='utf-8')
            self.assertEqual(subprocess.run(['sh', '-n', str(ui_sh)], check=False).returncode, 0)
            self.assertIn('/system/bin/pm path "${pkg}"', ui_sh_text)
            self.assertIn('*status=extract*', ui_sh_text)
            for pkg in (
                'com.android.systemui',
                'com.android.launcher',
                'com.android.settings',
                'com.oplus.battery',
                'com.coloros.gallery3d',
                'com.oplus.aod',
                'com.oplus.wallpapers',
                'com.google.android.inputmethod.latin',
            ):
                self.assertIn(pkg, ui_sh_text)
            ui_rc_text = ui_rc.read_text(encoding='utf-8')
            self.assertIn('user root', ui_rc_text)
            self.assertIn('seclabel u:r:ksu:s0', ui_rc_text)

            se_ctx = (cfg / 'system_ext_file_contexts').read_text(encoding='utf-8')
            self.assertEqual(se_ctx.count('coloros_port_tuning\\.sh'), 1)
            self.assertEqual(se_ctx.count('coloros_port_tuning\\.rc'), 1)
            self.assertEqual(se_ctx.count('coloros_port_ui_dexopt\\.sh'), 1)
            self.assertEqual(se_ctx.count('coloros_port_ui_dexopt\\.rc'), 1)
            se_fs = (cfg / 'system_ext_fs_config').read_text(encoding='utf-8')
            self.assertEqual(se_fs.count('system_ext/bin/coloros_port_tuning.sh 0 2000 0755'), 1)
            self.assertEqual(se_fs.count('system_ext/etc/init/coloros_port_tuning.rc'), 1)
            self.assertEqual(se_fs.count('system_ext/bin/coloros_port_ui_dexopt.sh 0 2000 0755'), 1)

            bruce_dir = img / 'my_product' / 'etc' / 'bruce'
            bruce_dir.mkdir(parents=True, exist_ok=True)
            (bruce_dir / 'build.prop').write_text('ro.logd.size=256K\n', encoding='utf-8')
            res_logd = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                PORT_DISABLE_PROP_TOOL=true PORT_LOGD_LITE=true PORT_UI_BOOT_DEXOPT=false _port::stage_rom_optimizations || exit 2
                '''
            )
            self.assertEqual(res_logd.returncode, 0, res_logd.stdout + res_logd.stderr)
            self.assertFalse(ui_sh.exists())
            self.assertFalse(ui_rc.exists())
            bruce_text = (bruce_dir / 'build.prop').read_text(encoding='utf-8')
            self.assertIn('ro.logd.size=64K', bruce_text)
            self.assertIn('persist.logd.log.load.on=0', bruce_text)
            self.assertIn('persist.logd.flowctrl.on=0', bruce_text)

            pb_text = post_boot.read_text(encoding='utf-8')
            self.assertNotIn('ra_kb=256', pb_text)
            self.assertNotIn('ra_kb=512', pb_text)
            self.assertNotIn('ra_kb=1024', pb_text)
            self.assertEqual(pb_text.count('ra_kb=128'), 3)
            self.assertEqual(pb_text.count('# coloros_port_io_tuning'), 1)
            self.assertIn('grep -q ssg "$sdq/scheduler"', pb_text)
            self.assertIn('echo ssg > "$sdq/scheduler"', pb_text)

    def test_audit_device_cleanup_and_debloat_wiring(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertNotIn('"com.oplus.aiwriter.input_entrance_enabled^^args=\\"boolean:true\\""', port_text)
        self.assertIn('if [[ "${PORT_KEEP_AIMEMORY:-false}" == "true" ]]; then\n            printf \'app_feature\\tcom.oplus.aimemory.mind_map_enable\\n\'', port_text)
        for rel in (
            'my_stock/priv-app/MyDevices',
            'my_stock/priv-app/AccessoryFramework',
            'my_stock/priv-app/UMS',
            'my_stock/priv-app/SceneService',
            'my_stock/app/ColorAccessibilityAssistant',
            'my_stock/app/COSA',
            'my_stock/app/AIWidgets',
            'my_stock/app/AIWriter',
            'my_stock/app/Karaoke',
            'my_stock/app/OVoiceManagerSkillService',
            'my_product/priv-app/OVoiceManagerService',
            'my_stock/app/AIMemory',
        ):
            self.assertIn(rel, port_text)
        self.assertIn('_port::cleanup_device_props_and_features', port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            img = root / 'build' / 'portrom' / 'images'
            ext_dir = img / 'my_product' / 'etc' / 'extension'
            perm_dir = img / 'my_product' / 'etc' / 'permissions'
            bruce_dir = img / 'my_product' / 'etc' / 'bruce'
            ext_dir.mkdir(parents=True, exist_ok=True)
            perm_dir.mkdir(parents=True, exist_ok=True)
            bruce_dir.mkdir(parents=True, exist_ok=True)
            (img / 'vendor' / 'bin').mkdir(parents=True, exist_ok=True)
            (img / 'vendor' / 'bin' / 'init.kernel.post_boot-taro.sh').write_text('#!/vendor/bin/sh\n', encoding='utf-8')
            (img / 'my_stock').mkdir(parents=True, exist_ok=True)

            # Orphaned features + Iris features
            bruce_xml = ext_dir / 'com.oplus.app-features-ext-bruce.xml'
            bruce_xml.write_text(
                '<extend_features>\n'
                '  <app_feature name="com.oplus.aiwriter.input_entrance_enabled" args="boolean:true"/>\n'
                '  <app_feature name="com.oplus.aimemory.mind_map_enable"/>\n'
                '  <app_feature name="com.oplus.keep.feature"/>\n'
                '</extend_features>\n',
                encoding='utf-8',
            )
            disp_xml = perm_dir / 'oplus.product.display_features.xml'
            disp_xml.write_text(
                '<permissions>\n'
                '  <!-- <oplus-feature name="pixelworks_x7_enable"/> -->\n'
                '  <oplus-feature name="pixelworks_x7_enable"/>\n'
                '  <oplus-feature name="pixelworks_x7_enable_v2"/>\n'
                '  <oplus-feature name="game_color_plus_iris_sdr2hdr_support"/>\n'
                '  <oplus-feature name="oplus.software.display.keep"/>\n'
                '</permissions>\n',
                encoding='utf-8',
            )
            my_prod = img / 'my_product' / 'build.prop'
            my_prod.write_text(
                'ro.build.version.oplusrom=V15.0.0\n'
                'ro.build.version.oplusrom=V15.0.0\n'
                'ro.vendor.dolby.model=PAFM00\n'
                'ro.vendor.dolby.device=OP46C3\n'
                'ro.oplus.system.camera.flashlight=com.oplus.motor.flashlight\n'
                'ro.oplus.memc.support=1\n'
                'ro.hardware.uwb_uci=SR100\n'
                'ro.camera.privileged.3rdpartyApp=com.mediatek.expert.mtkcamhelper;com.aiunit.aon;\n'
                'ro.test.first=one\n'
                'ro.test.first=two\n'
                'persist.test.last=old\n'
                'persist.test.last=new\n'
                'import /mnt/vendor/my_product/etc/bruce/build.prop\n',
                encoding='utf-8',
            )
            (bruce_dir / 'build.prop').write_text(
                'ro.build.version.oplusrom=V17.0.0\n'
                'persist.sys.oplus.bt.cache_hcilog_mode=1\n'
                'persist.sys.oplus.bt.diagnose_tool_on=true\n'
                'ro.audio.asyncdump.support=1\n',
                encoding='utf-8',
            )
            ven_prop = img / 'vendor' / 'build.prop'
            ven_prop.write_text(
                'debug.stagefright.c2inputsurface=-1\n'
                'debug.stagefright.c2inputsurface=-1\n'
                'ro.board.platform=taro\n',
                encoding='utf-8',
            )

            # First verify non-GT2Pro device keeps Iris/PAFM00/UWB/MEMC untouched.
            res_other = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                PORT_KEEP_AIMEMORY=false _port::cleanup_device_props_and_features "{img.as_posix()}" "OnePlus12" || exit 2
                '''
            )
            self.assertEqual(res_other.returncode, 0, res_other.stdout + res_other.stderr)
            self.assertEqual(disp_xml.read_text(encoding='utf-8').count('<oplus-feature name="pixelworks_x7_enable"/>'), 2)
            self.assertIn('\nro.vendor.dolby.model=PAFM00\n', '\n' + my_prod.read_text(encoding='utf-8'))
            self.assertIn('\nro.hardware.uwb_uci=SR100\n', '\n' + my_prod.read_text(encoding='utf-8'))
            # Universal fixes still ran:
            self.assertNotIn('aiwriter.input_entrance_enabled', bruce_xml.read_text(encoding='utf-8'))
            self.assertNotIn('aimemory.mind_map_enable', bruce_xml.read_text(encoding='utf-8'))
            self.assertIn('com.oplus.keep.feature', bruce_xml.read_text(encoding='utf-8'))
            mp_other = my_prod.read_text(encoding='utf-8')
            self.assertEqual(mp_other.count('ro.build.version.oplusrom=V17.0.0'), 1)
            self.assertNotIn('V15.0.0', mp_other)
            self.assertIn('ro.camera.privileged.3rdpartyApp=com.aiunit.aon;\n', mp_other)
            self.assertNotIn('mtkcamhelper', mp_other)
            self.assertIn('ro.test.first=one\n', mp_other)
            self.assertNotIn('ro.test.first=two\n', mp_other)
            self.assertIn('persist.test.last=new\n', mp_other)
            self.assertNotIn('persist.test.last=old\n', mp_other)
            self.assertEqual(ven_prop.read_text(encoding='utf-8').count('debug.stagefright.c2inputsurface=-1'), 1)

            # Now run as RE547F: GT 2 Pro phantom hardware and Find X leftovers must be stripped.
            res_re = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                PORT_KEEP_AIMEMORY=false _port::cleanup_device_props_and_features "{img.as_posix()}" "RE547F" || exit 2
                PORT_DISABLE_PROP_TOOL=true PORT_LOGD_LITE=true _port::enforce_perf_props "{img.as_posix()}" || exit 3
                '''
            )
            self.assertEqual(res_re.returncode, 0, res_re.stdout + res_re.stderr)
            disp_after = disp_xml.read_text(encoding='utf-8')
            self.assertIn('<!-- <oplus-feature name="pixelworks_x7_enable"/> -->', disp_after)
            self.assertEqual(disp_after.count('name="pixelworks_x7_enable"'), 1)
            self.assertIn('pixelworks_x7_enable_v2', disp_after)
            self.assertNotIn('game_color_plus_iris_sdr2hdr_support', disp_after)
            self.assertIn('oplus.software.display.keep', disp_after)
            mp_after = my_prod.read_text(encoding='utf-8')
            self.assertIn('#ro.vendor.dolby.model=PAFM00', mp_after)
            self.assertIn('#ro.vendor.dolby.device=OP46C3', mp_after)
            self.assertIn('#ro.oplus.system.camera.flashlight=com.oplus.motor.flashlight', mp_after)
            self.assertIn('#ro.oplus.memc.support=1', mp_after)
            self.assertIn('#ro.hardware.uwb_uci=SR100', mp_after)
            bruce_after = (bruce_dir / 'build.prop').read_text(encoding='utf-8')
            self.assertIn('persist.sys.oplus.bt.cache_hcilog_mode=0', bruce_after)
            self.assertIn('persist.sys.oplus.bt.diagnose_tool_on=false', bruce_after)
            self.assertIn('ro.audio.asyncdump.support=0', bruce_after)

            # Verify stale OplusLauncher/oat is preserved by stage_kernelsu_data_installer
            # and purged only when ui_boot_dexopt=true.
            (img / 'system_ext' / 'etc').mkdir(parents=True, exist_ok=True)
            (img / 'config').mkdir(parents=True, exist_ok=True)
            (img / 'config' / 'system_ext_file_contexts').write_text('', encoding='utf-8')
            (img / 'config' / 'system_ext_fs_config').write_text('', encoding='utf-8')
            launcher_dir = img / 'system_ext' / 'priv-app' / 'OplusLauncher'
            (launcher_dir / 'oat' / 'arm64').mkdir(parents=True, exist_ok=True)
            (launcher_dir / 'OplusLauncher.apk').write_bytes(b'apk')
            (launcher_dir / 'oat' / 'arm64' / 'OplusLauncher.odex').write_bytes(b'stale')
            res_ksu = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                _port::stage_kernelsu_data_installer "{img.as_posix()}" "true" || exit 2
                '''
            )
            self.assertEqual(res_ksu.returncode, 0, res_ksu.stdout + res_ksu.stderr)
            self.assertTrue((launcher_dir / 'oat' / 'arm64' / 'OplusLauncher.odex').is_file())
            res_opt = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                PORT_DISABLE_PROP_TOOL=true PORT_UI_BOOT_DEXOPT=true _port::stage_ui_boot_dexopt "{img.as_posix()}" || exit 2
                '''
            )
            self.assertEqual(res_opt.returncode, 0, res_opt.stdout + res_opt.stderr)
            self.assertFalse((launcher_dir / 'oat').exists())

            # Test set_exact_nice awk parsing when comm contains spaces and parentheses.
            stat_line = '4285 (Render Thread (1)) R 100 4285 4285 0 -1 4194560 1 0 0 0 10 20 0 0 16 -4 1 0 100 100 10\n'
            res_awk = self.run_bash(
                f'''
                printf '%s' '{stat_line}' | awk '{{s=$0; sub(/.*\\) /, "", s); split(s, f, " "); print f[17]}}'
                '''
            )
            self.assertEqual(res_awk.stdout.strip(), '-4')

    def test_restore_stock_oplus_camera_purges_donor_and_restores_stock(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            base = root / 'build' / 'baserom' / 'images'
            port = root / 'build' / 'portrom' / 'images'

            # Stock OplusCamera in product/app/OplusCamera plus camera cfg & unit SDK jar
            stock_apk = base / 'product' / 'app' / 'OplusCamera' / 'OplusCamera.apk'
            stock_apk.parent.mkdir(parents=True, exist_ok=True)
            stock_apk.write_bytes(b'stock-camera')
            (base / 'my_product' / 'etc' / 'camera').mkdir(parents=True, exist_ok=True)
            (base / 'my_product' / 'etc' / 'camera' / 'cfg.xml').write_text('stock-cfg', encoding='utf-8')
            stock_jar = base / 'my_product' / 'product_overlay' / 'framework' / 'com.oplus.camera.unit.sdk.jar'
            stock_jar.parent.mkdir(parents=True, exist_ok=True)
            stock_jar.write_bytes(b'stock-sdk')

            # Donor OplusCamera shadows across multiple partitions + stale donor jar
            for rel in ('my_product/app/OplusCamera', 'my_stock/priv-app/OplusCamera', 'product/priv-app/OplusCamera'):
                donor_apk = port / rel / 'OplusCamera.apk'
                donor_apk.parent.mkdir(parents=True, exist_ok=True)
                donor_apk.write_bytes(b'donor-camera')
            stale_jar = port / 'my_product' / 'product_overlay' / 'framework' / 'com.oplus.camera.donor.jar'
            stale_jar.parent.mkdir(parents=True, exist_ok=True)
            stale_jar.write_bytes(b'donor-jar')

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                _port::restore_stock_oplus_camera || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

            self.assertEqual((port / 'product' / 'app' / 'OplusCamera' / 'OplusCamera.apk').read_bytes(), b'stock-camera')
            self.assertFalse((port / 'my_product' / 'app' / 'OplusCamera').exists())
            self.assertFalse((port / 'my_stock' / 'priv-app' / 'OplusCamera').exists())
            self.assertFalse((port / 'product' / 'priv-app' / 'OplusCamera').exists())
            self.assertFalse(stale_jar.exists())
            self.assertEqual((port / 'my_product' / 'product_overlay' / 'framework' / 'com.oplus.camera.unit.sdk.jar').read_bytes(), b'stock-sdk')
            self.assertEqual((port / 'my_product' / 'etc' / 'camera' / 'cfg.xml').read_text(encoding='utf-8'), 'stock-cfg')
            self.assertTrue((port / 'my_product' / 'etc' / 'permissions' / 'com.oplus.camera.unit.sdk.xml').exists())

    def test_install_preinstalled_apps_via_phonesky_and_kernelsu(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        config_text = PORT_CONFIG.read_text(encoding='utf-8')
        self.assertIn('_port::install_preinstalled_apps', port_text)
        for key in ('install_via=true', 'install_play_store=true', 'install_kernelsu=true'):
            self.assertIn(key, config_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'product').mkdir(parents=True, exist_ok=True)
            (port / 'system_ext' / 'etc').mkdir(parents=True, exist_ok=True)
            cfg = port / 'config'
            cfg.mkdir(parents=True, exist_ok=True)
            (cfg / 'system_ext_file_contexts').write_text('', encoding='utf-8')
            (cfg / 'system_ext_fs_config').write_text('', encoding='utf-8')
            (port / 'my_product' / 'priv-app' / 'GooglePlayServicesUpdater').mkdir(parents=True, exist_ok=True)
            (port / 'my_product' / 'priv-app' / 'GooglePlayServicesUpdater' / 'GooglePlayServicesUpdater.apk').write_bytes(b'stub')
            cn_gms = port / 'my_product' / 'etc' / 'permissions' / 'oplus_google_cn_gms_features.xml'
            cn_gms.parent.mkdir(parents=True, exist_ok=True)
            cn_gms.write_text(
                '<permissions>\n'
                '    <feature name="cn.google.services" />\n'
                '    <feature name="com.google.android.feature.services_updater" />\n'
                '</permissions>\n',
                encoding='utf-8',
            )

            apps_src = root / 'devices' / 'common' / 'apps'
            for app, extra in (('Via', None), ('Phonesky', None), ('KernelSU', 'lib/arm64-v8a/libksud.so')):
                apk_path = apps_src / app / f'{app}.apk'
                apk_path.parent.mkdir(parents=True, exist_ok=True)
                with zipfile.ZipFile(apk_path, 'w') as zf:
                    zf.writestr('AndroidManifest.xml', f'<manifest package="{app}"/>')
                    if extra:
                        zf.writestr(extra, b'elf-so')

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                _port::install_preinstalled_apps || exit 2
                # Idempotent second pass
                _port::install_preinstalled_apps || exit 3
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

            self.assertTrue((port / 'product' / 'app' / 'Via' / 'Via.apk').is_file())
            self.assertTrue((port / 'product' / 'priv-app' / 'Phonesky' / 'Phonesky.apk').is_file())
            self.assertFalse((port / 'my_product' / 'priv-app' / 'GooglePlayServicesUpdater').exists())
            self.assertNotIn('services_updater', cn_gms.read_text(encoding='utf-8'))
            self.assertIn('cn.google.services', cn_gms.read_text(encoding='utf-8'))
            priv_xml = port / 'product' / 'etc' / 'permissions' / 'privapp-permissions-phonesky.xml'
            self.assertTrue(priv_xml.is_file())
            self.assertIn('com.android.vending', priv_xml.read_text(encoding='utf-8'))
            self.assertFalse((port / 'product' / 'app' / 'KernelSU').exists())
            self.assertTrue((port / 'system_ext' / 'etc' / 'ksu_preset' / 'KernelSU.apk').is_file())

            ksu_sh = port / 'system_ext' / 'bin' / 'coloros_port_ksu_install.sh'
            ksu_rc = port / 'system_ext' / 'etc' / 'init' / 'coloros_port_ksu_install.rc'
            self.assertTrue(ksu_sh.is_file())
            self.assertTrue(ksu_rc.is_file())
            self.assertIn('/system_ext/etc/ksu_preset/KernelSU.apk', ksu_sh.read_text(encoding='utf-8'))
            self.assertIn('.coloros_port_ksu_installed', ksu_sh.read_text(encoding='utf-8'))
            self.assertIn('pm install -r -d "${KSU_APK}"', ksu_sh.read_text(encoding='utf-8'))
            ksu_rc_text = ksu_rc.read_text(encoding='utf-8')
            self.assertIn('user root', ksu_rc_text)
            self.assertIn('seclabel u:r:ksu:s0', ksu_rc_text)
            self.assertIn('property:sys.user.0.ce_available=true', ksu_rc_text)
            se_ctx = (cfg / 'system_ext_file_contexts').read_text(encoding='utf-8')
            se_fs = (cfg / 'system_ext_fs_config').read_text(encoding='utf-8')
            self.assertIn('/system_ext/etc/ksu_preset/KernelSU\\.apk u:object_r:system_file:s0', se_ctx)
            self.assertIn('system_ext/etc/ksu_preset/KernelSU.apk 0 0 0644', se_fs)
            self.assertEqual(se_ctx.count('coloros_port_ksu_install\\.sh'), 1)
            self.assertEqual(se_ctx.count('coloros_port_ksu_install\\.rc'), 1)
            self.assertEqual(se_fs.count('system_ext/bin/coloros_port_ksu_install.sh 0 2000 0755'), 1)
            self.assertEqual(se_fs.count('system_ext/etc/init/coloros_port_ksu_install.rc 0 0 0644'), 1)

            res_off = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                PORT_INSTALL_VIA=false PORT_INSTALL_PLAY_STORE=false PORT_INSTALL_KERNELSU=false _port::install_preinstalled_apps || exit 2
                '''
            )
            self.assertEqual(res_off.returncode, 0, res_off.stdout + res_off.stderr)
            self.assertFalse(ksu_sh.exists())
            self.assertFalse(ksu_rc.exists())

            # Keyboard replacement removes SogouInput_U_Product only when Gboard is installed.
            sogou_dir = port / 'my_product' / 'app' / 'SogouInput_U_Product'
            sogou_dir.mkdir(parents=True, exist_ok=True)
            (sogou_dir / 'SogouInput_U_Product.apk').write_bytes(b'sogou')
            kb_src = apps_src / 'Keyboard' / 'Keyboard.apk'
            kb_src.parent.mkdir(parents=True, exist_ok=True)
            with zipfile.ZipFile(kb_src, 'w') as zf:
                zf.writestr('AndroidManifest.xml', '<manifest package="com.google.android.inputmethod.latin"/>')

            res_kb_off = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                PORT_INSTALL_VIA=false PORT_INSTALL_PLAY_STORE=false PORT_INSTALL_KERNELSU=false PORT_INSTALL_KEYBOARD=false _port::install_preinstalled_apps || exit 2
                '''
            )
            self.assertEqual(res_kb_off.returncode, 0, res_kb_off.stdout + res_kb_off.stderr)
            self.assertTrue(sogou_dir.exists())

            res_kb_on = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                PORT_INSTALL_VIA=false PORT_INSTALL_PLAY_STORE=false PORT_INSTALL_KERNELSU=false PORT_INSTALL_KEYBOARD=true _port::install_preinstalled_apps || exit 2
                '''
            )
            self.assertEqual(res_kb_on.returncode, 0, res_kb_on.stdout + res_kb_on.stderr)
            self.assertTrue((port / 'product' / 'app' / 'Gboard' / 'Gboard.apk').is_file())
            self.assertFalse(sogou_dir.exists())

    def test_download_valid_apk_passes_output_flag_before_double_dash(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            sample_zip = root / 'sample.apk'
            with zipfile.ZipFile(sample_zip, 'w') as zf:
                zf.writestr('AndroidManifest.xml', '<manifest/>')
                zf.writestr('pad.bin', b'x' * 70000)

            dest = root / 'out' / 'Via.apk'
            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                curl() {{
                    local out="" after_dash=false expect_out="" arg
                    for arg in "$@"; do
                        if [[ "$after_dash" == true ]]; then
                            [[ "$arg" != "-o" ]] || return 64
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
                    [[ -n "$out" ]] || return 65
                    cp -f "{sample_zip.as_posix()}" "$out"
                }}
                _port::download_valid_apk "https://example.invalid/via.apk" "{dest.as_posix()}" 1024 || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertTrue(dest.is_file())

    def test_download_valid_apk_rejects_bundle_zip_and_mirrors_fall_back(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bundle_zip = root / 'bundle.zip'
            with zipfile.ZipFile(bundle_zip, 'w') as zf:
                zf.writestr('info.json', '{}')
                zf.writestr('base.apk', b'x' * 70000)

            valid_apk = root / 'valid.apk'
            with zipfile.ZipFile(valid_apk, 'w') as zf:
                zf.writestr('AndroidManifest.xml', '<manifest/>')
                zf.writestr('classes.dex', b'x' * 70000)

            dest = root / 'out' / 'Via.apk'
            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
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
                    if [[ "$url" == *"bundle"* ]]; then
                        cp -f "{bundle_zip.as_posix()}" "$out"
                    elif [[ "$url" == *"fail"* ]]; then
                        return 28
                    else
                        cp -f "{valid_apk.as_posix()}" "$out"
                    fi
                }}
                if _port::download_valid_apk "https://example.invalid/bundle.xapk" "{dest.as_posix()}" 1024; then
                    exit 91
                fi
                _port::download_apk_from_mirrors "{dest.as_posix()}" 1024 \
                    "https://example.invalid/fail.apk" \
                    "https://example.invalid/bundle.xapk" \
                    "https://example.invalid/good.apk" || exit 92
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertTrue(dest.is_file())

    def test_install_preinstalled_apps_falls_back_when_apkmirror_fails(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'product').mkdir(parents=True, exist_ok=True)

            valid_apk = root / 'valid.apk'
            with zipfile.ZipFile(valid_apk, 'w', compression=zipfile.ZIP_STORED) as zf:
                zf.writestr('AndroidManifest.xml', '<manifest package="demo.app"/>')
                zf.writestr('classes.dex', b'x' * 5_100_000)

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                install_via=true
                install_play_store=true
                install_kernelsu=false
                _port::download_apkmirror_apk() {{ return 1; }}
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
                    if [[ "$url" == *"d.apkpure.com/b/APK/mark.via.gp"* ]] || [[ "$url" == *"d.apkpure.com/b/APK/com.android.vending"* ]]; then
                        cp -f "{valid_apk.as_posix()}" "$out"
                        return 0
                    fi
                    return 22
                }}
                _port::install_preinstalled_apps || exit 93
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertTrue((port / 'product' / 'app' / 'Via' / 'Via.apk').is_file())
            self.assertTrue((port / 'product' / 'priv-app' / 'Phonesky' / 'Phonesky.apk').is_file())
            urls = (root / 'urls.log').read_text(encoding='utf-8').splitlines()
            self.assertIn('https://d.apkpure.com/b/APK/mark.via.gp?version=latest', urls)
            self.assertIn('https://d.apkpure.com/b/APK/com.android.vending?version=latest', urls)

    def test_install_preinstalled_apps_falls_back_to_aptoide_when_apkpure_fails(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'product').mkdir(parents=True, exist_ok=True)

            valid_apk = root / 'valid.apk'
            with zipfile.ZipFile(valid_apk, 'w', compression=zipfile.ZIP_STORED) as zf:
                zf.writestr('AndroidManifest.xml', '<manifest package="mark.via.gp"/>')
                zf.writestr('classes.dex', b'x' * 600_000)

            aptoide_json = root / 'aptoide.json'
            aptoide_json.write_text(
                '{"nodes":{"meta":{"data":{"package":"mark.via.gp","file":{"malware":{"rank":"TRUSTED"},"path":"https://pool.apk.aptoide.com/appupdater/via-test.apk"}}}}}',
                encoding='utf-8',
            )

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                install_via=true
                install_play_store=false
                install_kernelsu=false
                _port::download_apkmirror_apk() {{ return 1; }}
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
                    if [[ "$url" == *"ws75.aptoide.com/api/7/app/get/package_name=mark.via.gp"* ]]; then
                        cp -f "{aptoide_json.as_posix()}" "$out"
                        return 0
                    fi
                    if [[ "$url" == "https://pool.apk.aptoide.com/appupdater/via-test.apk" ]]; then
                        cp -f "{valid_apk.as_posix()}" "$out"
                        return 0
                    fi
                    return 22
                }}
                _port::install_preinstalled_apps || exit 94
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertTrue((port / 'product' / 'app' / 'Via' / 'Via.apk').is_file())
            urls = (root / 'urls.log').read_text(encoding='utf-8').splitlines()
            self.assertIn('https://pool.apk.aptoide.com/appupdater/via-test.apk', urls)

    def test_install_preinstalled_apps_kernelsu_falls_back_to_expanded_assets_on_403(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'product').mkdir(parents=True, exist_ok=True)

            valid_apk = root / 'ksu.apk'
            with zipfile.ZipFile(valid_apk, 'w', compression=zipfile.ZIP_STORED) as zf:
                zf.writestr('AndroidManifest.xml', '<manifest package="me.weishu.kernelsu"/>')
                zf.writestr('classes.dex', b'x' * 600_000)

            expanded_html = root / 'expanded_assets.html'
            expanded_html.write_text(
                '<a href="/tiann/KernelSU/releases/download/v3.3.1/KernelSU_v3.3.1-release.apk">apk</a>\n',
                encoding='utf-8',
            )

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                install_via=false
                install_play_store=false
                install_kernelsu=true
                curl() {{
                    local out="" url="" expect_out="" after_dash=false has_I=false arg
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
                        elif [[ "$arg" == *"I"* && "$arg" == -* ]]; then
                            has_I=true
                        fi
                    done
                    if [[ "$url" == *"api.github.com/"* ]]; then
                        return 22
                    fi
                    if [[ "$url" == "https://github.com/tiann/KernelSU/releases/latest" && "$has_I" == true ]]; then
                        printf 'https://github.com/tiann/KernelSU/releases/tag/v3.3.1'
                        return 0
                    fi
                    if [[ "$url" == "https://github.com/tiann/KernelSU/releases/expanded_assets/v3.3.1" ]]; then
                        cp -f "{expanded_html.as_posix()}" "$out"
                        return 0
                    fi
                    if [[ "$url" == "https://github.com/tiann/KernelSU/releases/download/v3.3.1/KernelSU_v3.3.1-release.apk" ]]; then
                        cp -f "{valid_apk.as_posix()}" "$out"
                        return 0
                    fi
                    return 22
                }}
                _port::install_preinstalled_apps || exit 95
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertFalse((port / 'product' / 'app' / 'KernelSU').exists())
            self.assertTrue((port / 'system_ext' / 'etc' / 'ksu_preset' / 'KernelSU.apk').is_file())

    def test_write_ota_metadata_normalizes_rmx3300_and_respects_override(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            tf = root / 'target_files'
            (tf / 'MY_MANIFEST').mkdir(parents=True)
            (tf / 'MY_MANIFEST/build.prop').write_text(
                '\n'.join([
                    'ro.build.fingerprint=OnePlus/RMX3300/RE547F:17/CP2A.260605.016/1:user/release-keys',
                    'ro.build.version.incremental=1794225082897',
                    'ro.build.version.sdk=37',
                    'ro.build.date.utc=1794225082',
                    'ro.product.device=RE547F',
                ]) + '\n',
                encoding='utf-8',
            )
            out_default = root / 'metadata_default'
            out_override = root / 'metadata_override'
            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                _port::write_ota_metadata "{tf.as_posix()}" "{out_default.as_posix()}" || exit 2
                PORT_OTA_PRE_DEVICE=RE547F _port::write_ota_metadata "{tf.as_posix()}" "{out_override.as_posix()}" || exit 3
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            meta_default = dict(
                line.split('=', 1)
                for line in out_default.read_text(encoding='utf-8').splitlines()
                if '=' in line
            )
            meta_override = dict(
                line.split('=', 1)
                for line in out_override.read_text(encoding='utf-8').splitlines()
                if '=' in line
            )
            self.assertEqual(meta_default['pre-device'], 'RED8ACL1|RE547F|RMX3300|RMX3301|ferrarri|ferrari')
            self.assertEqual(meta_override['pre-device'], 'RE547F')

    def test_get_super_size_includes_realme_gt2_pro(self):
        for dev in ('RE547F', 'RED8ACL1', 'RMX3300', 'RMX3301', 'ferrarri', 'ferrari'):
            res = self.run_bash(f'bash bin/getSuperSize.sh "{dev}"')
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(res.stdout.strip(), '11274289152', dev)

    def test_stock_ota_super_classification_includes_dlkm_partitions(self):
        text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('[[ "$partname" == "odm_dlkm" || "$partname" == "vendor_dlkm" || "$partname" == "system_dlkm" ]]', text)
        self.assertNotIn('if [ ! -d build/portrom/images/system_dlkm ];then', text)

    def test_extract_portrom_part_skips_absent_optional_dlkm_partitions(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            (root / 'build' / 'portrom' / 'images').mkdir(parents=True, exist_ok=True)
            (root / 'build' / 'baserom' / 'images').mkdir(parents=True, exist_ok=True)
            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                for part in system_dlkm vendor_dlkm odm_dlkm my_preload my_company; do
                    _port::extract_portrom_part "${{part}}" || exit 1
                done
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_install_preinstalled_apps_kernelsu_downloads_pinned_actions_run(self):
        config_text = PORT_CONFIG.read_text(encoding='utf-8')
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('ksu_manager_run_id=44884831714', config_text)
        self.assertIn('ksu_manager_run_id=', port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'product').mkdir(parents=True, exist_ok=True)

            valid_apk = root / 'KernelSU_v3.3.1-55-g2a60b289_32735-release.apk'
            with zipfile.ZipFile(valid_apk, 'w', compression=zipfile.ZIP_STORED) as zf:
                zf.writestr('AndroidManifest.xml', '<manifest package="me.weishu.kernelsu"/>')
                zf.writestr('classes.dex', b'k' * 600_000)

            manager_zip = root / 'manager.zip'
            with zipfile.ZipFile(manager_zip, 'w', compression=zipfile.ZIP_STORED) as zf:
                zf.write(valid_apk, arcname=valid_apk.name)

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                install_via=false
                install_play_store=false
                install_kernelsu=true
                ksu_manager_run_id=44884831714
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
                    if [[ "$url" == "https://nightly.link/tiann/KernelSU/actions/runs/44884831714/manager.zip" ]]; then
                        cp -f "{manager_zip.as_posix()}" "$out"
                        return 0
                    fi
                    return 22
                }}
                _port::install_preinstalled_apps || exit 96
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertTrue((root / 'assets' / 'preinstall' / 'KernelSU-run-44884831714.apk').is_file())
            self.assertFalse((port / 'product' / 'app' / 'KernelSU').exists())
            self.assertTrue((port / 'system_ext' / 'etc' / 'ksu_preset' / 'KernelSU.apk').is_file())

    def test_patch_apollo_backlight_xml_normalizes_pcc_and_preserves_nits(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('_port::patch_apollo_backlight_xml', port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            etc = root / 'build' / 'portrom' / 'images' / 'my_product' / 'vendor' / 'etc'
            etc.mkdir(parents=True, exist_ok=True)

            legacy_xml = etc / 'display_apollo_list.xml'
            legacy_orig = (
                '<?xml version="1.0" encoding="UTF-8"?>\r\n'
                '<!-- <Level>5   ,5   ,5   ,0.50000,0.50000,0.50000,0.50000,0.50000,0.50000</Level> -->\r\n'
                '<filter-conf>\r\n'
                '    <Levels apollo="mode_01" range="8191">\r\n'
                '        <Level>4   ,4   ,4   ,1.00000,1.00000,1.00000,1.00000,1.00000,1.00000</Level>\r\n'
                '        <Level>883 ,21  ,21  ,0.99728,0.99728,0.99728,0.99403,0.99403,0.99403</Level>\r\n'
                '    </Levels>\r\n'
                '</filter-conf>\r\n'
            )
            legacy_xml.write_bytes(legacy_orig.encode('utf-8'))

            panel_xml = etc / 'display_apollo_list_AA569_panel.xml'
            panel_orig = (
                '<filter-conf>\r\n'
                '    <Levels apollo="mode_01" range="8191">\r\n'
                '        <Level>4    ,   17,   17, 0.997741, 0.997741, 0.997741, 0.995038, 0.995038, 0.995038,    1.988289</Level>\r\n'
                '    </Levels>\r\n'
                '</filter-conf>\r\n'
            )
            panel_xml.write_bytes(panel_orig.encode('utf-8'))

            # Native same-version port (17 -> 17) must not modify the XMLs.
            res_skip = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_android_version=17
                port_android_version=17
                _port::patch_apollo_backlight_xml || exit 2
                '''
            )
            self.assertEqual(res_skip.returncode, 0, res_skip.stdout + res_skip.stderr)
            self.assertEqual(legacy_xml.read_bytes(), legacy_orig.encode('utf-8'))
            self.assertEqual(panel_xml.read_bytes(), panel_orig.encode('utf-8'))

            # Cross-version port (15 -> 17) must normalize cols 3..8 while keeping CRLF and trailing nits.
            res_patch = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_android_version=15
                port_android_version=17
                _port::patch_apollo_backlight_xml || exit 2
                # Idempotent second pass
                _port::patch_apollo_backlight_xml || exit 3
                '''
            )
            self.assertEqual(res_patch.returncode, 0, res_patch.stdout + res_patch.stderr)

            legacy_patched = legacy_xml.read_bytes().decode('utf-8')
            self.assertIn('<!-- <Level>5   ,5   ,5   ,0.50000', legacy_patched)
            self.assertIn('<Level>883 ,21  ,21  ,1.00000,1.00000,1.00000,1.00000,1.00000,1.00000</Level>\r\n', legacy_patched)

            panel_patched = panel_xml.read_bytes().decode('utf-8')
            self.assertIn(
                '<Level>4    ,   17,   17, 1.000000, 1.000000, 1.000000, 1.000000, 1.000000, 1.000000,    1.988289</Level>\r\n',
                panel_patched,
            )

    def test_patch_legacy_vendor_sepolicy_adds_nlmsg_and_hal_rules_idempotently(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('_port::patch_legacy_vendor_sepolicy', port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            img = root / 'build' / 'portrom' / 'images'
            plat_dir = img / 'system' / 'system' / 'etc' / 'selinux'
            vendor_dir = img / 'vendor' / 'etc' / 'selinux'
            sysext_dir = img / 'system_ext' / 'etc' / 'selinux'
            for d in (plat_dir, vendor_dir, sysext_dir):
                d.mkdir(parents=True, exist_ok=True)

            (plat_dir / 'plat_sepolicy.cil').write_text(
                '(class netlink_route_socket (nlmsg_read nlmsg_write nlmsg_readpriv nlmsg_getneigh nlmsg ))\n'
                '(class qipcrtr_socket (create read write))\n'
                '(type servicemanager)\n'
                '(type system_app)\n'
                '(type vndbinder_device)\n',
                encoding='utf-8',
            )
            vendor_base = (
                '(type vendor_netmgrd)\n'
                '(type hal_cryptoeng_oplus)\n'
                '(type hal_urcc_default)\n'
                '(type vendor_latency_device)\n'
                '(type hal_project_oplus_aidl)\n'
                '(type occe_create)\n'
                '(type rild)\n'
                '(type hal_oplus_rpmh_aidl_default)\n'
            )
            vendor_prod = vendor_dir / 'vendor_sepolicy.cil'
            vendor_dbg = vendor_dir / 'vendor_sepolicy_debug.cil'
            vendor_prod.write_text(vendor_base, encoding='utf-8')
            vendor_dbg.write_text(vendor_base, encoding='utf-8')

            sysext_base = '(type oplus_dump_netcfg)\n(type criticallog)\n'
            sysext_prod = sysext_dir / 'system_ext_sepolicy.cil'
            sysext_dbg = sysext_dir / 'system_ext_sepolicy_debug.cil'
            sysext_prod.write_text(sysext_base, encoding='utf-8')
            sysext_dbg.write_text(sysext_base, encoding='utf-8')

            # Same-version port (17 -> 17) must be a no-op.
            res_skip = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_android_version=17
                port_android_version=17
                _port::patch_legacy_vendor_sepolicy || exit 2
                '''
            )
            self.assertEqual(res_skip.returncode, 0, res_skip.stdout + res_skip.stderr)
            self.assertEqual(vendor_prod.read_text(encoding='utf-8'), vendor_base)
            self.assertEqual(sysext_prod.read_text(encoding='utf-8'), sysext_base)

            # Cross-version port (12 -> 17) must add all rules idempotently to both prod & debug.
            res_patch = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_android_version=12
                port_android_version=17
                _port::patch_legacy_vendor_sepolicy || exit 2
                _port::patch_legacy_vendor_sepolicy || exit 3
                '''
            )
            self.assertEqual(res_patch.returncode, 0, res_patch.stdout + res_patch.stderr)

            expected_vendor_rules = [
                '(allow vendor_netmgrd self (netlink_route_socket (nlmsg)))',
                '(allowx vendor_netmgrd self (nlmsg netlink_route_socket ((range 0x10 0x7a))))',
                '(allow hal_cryptoeng_oplus self (qipcrtr_socket (create read write getattr setattr lock append bind connect getopt setopt shutdown)))',
                '(allow hal_urcc_default vendor_latency_device (chr_file (open read write getattr ioctl)))',
                '(allow criticallog hal_project_oplus_aidl (binder (call)))',
                '(allow occe_create servicemanager (binder (call)))',
                '(allow rild system_app (binder (call)))',
                '(allow hal_oplus_rpmh_aidl_default vndbinder_device (chr_file (ioctl read write getattr lock append map open)))',
            ]
            for path in (vendor_prod, vendor_dbg):
                text = path.read_text(encoding='utf-8')
                for rule in expected_vendor_rules:
                    self.assertEqual(text.splitlines().count(rule), 1, f'Missing or duplicated {rule} in {path}')

            expected_sysext_rules = [
                '(allow oplus_dump_netcfg self (netlink_route_socket (nlmsg)))',
                '(allowx oplus_dump_netcfg self (nlmsg netlink_route_socket ((range 0x10 0x1d) (range 0x1f 0x7a))))',
            ]
            for path in (sysext_prod, sysext_dbg):
                text = path.read_text(encoding='utf-8')
                for rule in expected_sysext_rules:
                    self.assertEqual(text.splitlines().count(rule), 1, f'Missing or duplicated {rule} in {path}')

            # Omitting a type (e.g. vendor_latency_device) must skip the rule using it.
            vendor_no_lat = vendor_base.replace('(type vendor_latency_device)\n', '')
            vendor_prod.write_text(vendor_no_lat, encoding='utf-8')
            vendor_dbg.write_text(vendor_no_lat, encoding='utf-8')
            res_partial = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_android_version=12
                port_android_version=17
                _port::patch_legacy_vendor_sepolicy || exit 2
                '''
            )
            self.assertEqual(res_partial.returncode, 0, res_partial.stdout + res_partial.stderr)
            self.assertNotIn('vendor_latency_device', vendor_prod.read_text(encoding='utf-8'))

    def test_patch_legacy_init_services_fixes_boot_failures_and_is_idempotent(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('_port::patch_legacy_init_services', port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            img = root / 'build' / 'portrom' / 'images'
            init_rc = img / 'system' / 'system' / 'etc' / 'init' / 'hw' / 'init.rc'
            a2l_sh = img / 'system' / 'system' / 'bin' / 'a2lrootfs.sh'
            target_rc = img / 'vendor' / 'etc' / 'init' / 'hw' / 'init.target.rc'
            for p in (init_rc, a2l_sh, target_rc):
                p.parent.mkdir(parents=True, exist_ok=True)

            init_rc_orig = (
                'on property:sys.boot_completed=1\n'
                '    exec_start dump_storaged_appio\n'
            )
            a2l_sh_orig = (
                '#!/system/bin/sh\n'
                f'rootfs="{(root / "missing_a2lrootfs").as_posix()}"\n'
                'set_timezone()\n'
                '{\n'
                '    sleep 0.5\n'
                '    chroot "$rootfs/" /usr/bin/ln -s /usr/share/zoneinfo/UTC /etc/localtime\n'
                '}\n'
                'if [ "$1" = "set_timezone" ]; then\n'
                '    set_timezone\n'
                'fi\n'
            )
            target_rc_orig = (
                'on property:sys.boot_completed=1\n'
                '    enable vendor.qvirtmgr\n'
                '    start  vendor.qvirtmgr\n'
            )
            init_rc.write_text(init_rc_orig, encoding='utf-8')
            a2l_sh.write_text(a2l_sh_orig, encoding='utf-8')
            a2l_sh.chmod(0o755)
            target_rc.write_text(target_rc_orig, encoding='utf-8')

            # Same-version port (17 -> 17) must be a no-op.
            res_skip = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_android_version=17
                port_android_version=17
                _port::patch_legacy_init_services || exit 2
                '''
            )
            self.assertEqual(res_skip.returncode, 0, res_skip.stdout + res_skip.stderr)
            self.assertEqual(init_rc.read_text(encoding='utf-8'), init_rc_orig)
            self.assertEqual(a2l_sh.read_text(encoding='utf-8'), a2l_sh_orig)
            self.assertEqual(target_rc.read_text(encoding='utf-8'), target_rc_orig)

            # Cross-version port (12 -> 17) must patch all three files idempotently.
            res_patch = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_android_version=12
                port_android_version=17
                _port::patch_legacy_init_services || exit 2
                _port::patch_legacy_init_services || exit 3
                '''
            )
            self.assertEqual(res_patch.returncode, 0, res_patch.stdout + res_patch.stderr)

            init_rc_text = init_rc.read_text(encoding='utf-8')
            self.assertIn('    # Disabled for enforcing port builds: exec_start dump_storaged_appio\n', init_rc_text)
            self.assertNotRegex(init_rc_text, r'(?m)^\s*exec_start\s+dump_storaged_appio\b')

            a2l_text = a2l_sh.read_text(encoding='utf-8')
            self.assertEqual(a2l_text.count('# Guard: skip container timezone setup when a2lrootfs is absent'), 1)
            self.assertEqual(a2l_sh.stat().st_mode & 0o777, 0o755)
            res_sh = subprocess.run(['sh', str(a2l_sh), 'set_timezone'], capture_output=True, text=True)
            self.assertEqual(res_sh.returncode, 0, res_sh.stdout + res_sh.stderr)

            target_rc_text = target_rc.read_text(encoding='utf-8')
            self.assertIn('    # Disabled: vendor lacks vendor.qti.qvirt backend: enable vendor.qvirtmgr\n', target_rc_text)
            self.assertIn('    # Disabled: vendor lacks vendor.qti.qvirt backend: start  vendor.qvirtmgr\n', target_rc_text)

            # If vendor VINTF declares vendor.qti.qvirt, init.target.rc must stay untouched.
            vintf_dir = img / 'vendor' / 'etc' / 'vintf'
            vintf_dir.mkdir(parents=True, exist_ok=True)
            (vintf_dir / 'manifest.xml').write_text('<hal><name>vendor.qti.qvirt</name></hal>\n', encoding='utf-8')
            target_rc.write_text(target_rc_orig, encoding='utf-8')
            res_keep_qvirt = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_android_version=12
                port_android_version=17
                _port::patch_legacy_init_services || exit 2
                '''
            )
            self.assertEqual(res_keep_qvirt.returncode, 0, res_keep_qvirt.stdout + res_keep_qvirt.stderr)
            self.assertEqual(target_rc.read_text(encoding='utf-8'), target_rc_orig)

    def test_purge_stale_oat_and_nandswap_prop_defaults(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('persist.sys.oplus.nandswap=false', port_text)
        self.assertIn('add_prop_v2 "persist.sys.oplus.nandswap" "false"', port_text)
        self.assertNotIn('window_animation_scale', port_text)
        self.assertNotIn('transition_animation_scale', port_text)
        self.assertNotIn('animator_duration_scale', port_text)
        self.assertIn('PORT_EROFS_COMPRESSION', port_text)
        self.assertIn('erofs_compression=lz4hc,12', PORT_CONFIG.read_text(encoding='utf-8'))
        self.assertIn('install_keyboard=true', PORT_CONFIG.read_text(encoding='utf-8'))
        self.assertIn('ui_boot_dexopt=true', PORT_CONFIG.read_text(encoding='utf-8'))
        self.assertIn('logd_lite=true', PORT_CONFIG.read_text(encoding='utf-8'))

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            img = root / 'build' / 'portrom' / 'images'
            cache = root / 'cache'
            cache.mkdir(parents=True, exist_ok=True)

            # 1. Single APK dir (SystemUI): entire oat dir must be removed.
            sysui_dir = img / 'system_ext' / 'priv-app' / 'SystemUI'
            (sysui_dir / 'oat' / 'arm64').mkdir(parents=True, exist_ok=True)
            sysui_apk = sysui_dir / 'SystemUI.apk'
            sysui_apk.write_bytes(b'old-apk')
            for ext in ('art', 'odex', 'vdex'):
                (sysui_dir / 'oat' / 'arm64' / f'SystemUI.{ext}').write_bytes(b'stale')
            patched_sysui = cache / 'SystemUI.apk'
            patched_sysui.write_bytes(b'patched-apk')

            # 2. Framework JAR dir (services.jar): only services.* oat files removed; boot/other preserved.
            fw_dir = img / 'system' / 'system' / 'framework'
            (fw_dir / 'oat' / 'arm64').mkdir(parents=True, exist_ok=True)
            services_jar = fw_dir / 'services.jar'
            services_jar.write_bytes(b'old-jar')
            for fname in (
                'services.art', 'services.art.fsv_meta',
                'services.odex', 'services.odex.fsv_meta',
                'services.vdex', 'services.vdex.fsv_meta',
                'boot.art', 'other.odex',
            ):
                (fw_dir / 'oat' / 'arm64' / fname).write_bytes(b'oat')
            patched_services = cache / 'services.jar'
            patched_services.write_bytes(b'patched-jar')

            # 3. Shared APK dir with two APKs: only target APK oat files removed.
            shared_dir = img / 'product' / 'app' / 'Shared'
            (shared_dir / 'oat' / 'arm64').mkdir(parents=True, exist_ok=True)
            foo_apk = shared_dir / 'Foo.apk'
            bar_apk = shared_dir / 'Bar.apk'
            foo_apk.write_bytes(b'old-foo')
            bar_apk.write_bytes(b'bar')
            (shared_dir / 'oat' / 'arm64' / 'Foo.odex').write_bytes(b'stale-foo')
            (shared_dir / 'oat' / 'arm64' / 'Bar.odex').write_bytes(b'keep-bar')
            patched_foo = cache / 'Foo.apk'
            patched_foo.write_bytes(b'new-foo')

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                _port::install_patched_artifact copy "{patched_sysui.as_posix()}" "{sysui_apk.as_posix()}" || exit 2
                _port::install_patched_artifact copy "{patched_services.as_posix()}" "{services_jar.as_posix()}" || exit 3
                _port::install_patched_artifact move "{patched_foo.as_posix()}" "{foo_apk.as_posix()}" || exit 4
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

            self.assertEqual(sysui_apk.read_bytes(), b'patched-apk')
            self.assertFalse((sysui_dir / 'oat').exists())

            self.assertEqual(services_jar.read_bytes(), b'patched-jar')
            for fname in (
                'services.art', 'services.art.fsv_meta',
                'services.odex', 'services.odex.fsv_meta',
                'services.vdex', 'services.vdex.fsv_meta',
            ):
                self.assertFalse((fw_dir / 'oat' / 'arm64' / fname).exists())
            self.assertTrue((fw_dir / 'oat' / 'arm64' / 'boot.art').exists())
            self.assertTrue((fw_dir / 'oat' / 'arm64' / 'other.odex').exists())

            self.assertEqual(foo_apk.read_bytes(), b'new-foo')
            self.assertFalse(patched_foo.exists())
            self.assertFalse((shared_dir / 'oat' / 'arm64' / 'Foo.odex').exists())
            self.assertTrue((shared_dir / 'oat' / 'arm64' / 'Bar.odex').exists())

            # 4. Boot-image artifacts for patched framework.jar must also be purged.
            (fw_dir / 'arm64').mkdir(parents=True, exist_ok=True)
            (fw_dir / 'arm').mkdir(parents=True, exist_ok=True)
            framework_jar = fw_dir / 'framework.jar'
            framework_jar.write_bytes(b'old-fw')
            (fw_dir / 'boot-framework.vdex').write_bytes(b'vdex')
            (fw_dir / 'arm64' / 'boot-framework.art').write_bytes(b'art64')
            (fw_dir / 'arm64' / 'boot-framework.oat').write_bytes(b'oat64')
            (fw_dir / 'arm' / 'boot-framework.oat').write_bytes(b'oat32')
            (fw_dir / 'arm64' / 'boot.art').write_bytes(b'keep-boot-art')
            patched_fw = cache / 'framework.jar'
            patched_fw.write_bytes(b'patched-fw')
            res_fw = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                _port::install_patched_artifact copy "{patched_fw.as_posix()}" "{framework_jar.as_posix()}" || exit 2
                '''
            )
            self.assertEqual(res_fw.returncode, 0, res_fw.stdout + res_fw.stderr)
            self.assertFalse((fw_dir / 'boot-framework.vdex').exists())
            self.assertFalse((fw_dir / 'arm64' / 'boot-framework.art').exists())
            self.assertFalse((fw_dir / 'arm64' / 'boot-framework.oat').exists())
            self.assertFalse((fw_dir / 'arm' / 'boot-framework.oat').exists())
            self.assertTrue((fw_dir / 'arm64' / 'boot.art').exists())

    def test_custom_kernel_and_recovery_staging(self):
        import zipfile

        port_config_text = PORT_CONFIG.read_text(encoding='utf-8')
        for key in ('custom_kernel=', 'custom_dtbo=', 'custom_recovery=', 'custom_vendor_boot='):
            self.assertIn(key, port_config_text)

        port_text = PORT_SH.read_text(encoding='utf-8')
        for symbol in (
            'PORT_CUSTOM_KERNEL',
            'PORT_CUSTOM_DTBO',
            'PORT_CUSTOM_RECOVERY',
            'PORT_CUSTOM_VENDOR_BOOT',
            '_port::stage_custom_kernel',
            '_port::stage_custom_recovery',
        ):
            self.assertIn(symbol, port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            caller_cwd = root / 'caller'
            port_root = root / 'repo'
            device_dir = port_root / 'devices' / 'RMX3300'
            caller_cwd.mkdir(parents=True)
            device_dir.mkdir(parents=True)
            (caller_cwd / 'rel_kernel.img').write_bytes(b'ANDROID!customboot')

            # 1. _port::resolve_input_path & _port::clear_anykernel_outputs
            (device_dir / 'boot_ksu.img').write_bytes(b'ksu')
            (device_dir / 'boot_custom.img').write_bytes(b'prebuilt-custom')
            (device_dir / 'dtbo_custom.img').write_bytes(b'prebuilt-dtbo')

            res_paths = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                PORT_CALLER_CWD="{caller_cwd.as_posix()}"
                PORT_ROOT="{port_root.as_posix()}"
                echo "EMPTY=$(_port::resolve_input_path '')"
                echo "ABS=$(_port::resolve_input_path '/tmp/abs.img')"
                echo "CALLER=$(_port::resolve_input_path 'rel_kernel.img')"
                echo "ROOT=$(_port::resolve_input_path 'devices/RMX3300/boot_custom.img')"
                _port::clear_anykernel_outputs "{device_dir.as_posix()}" || exit 2
                '''
            )
            self.assertEqual(res_paths.returncode, 0, res_paths.stdout + res_paths.stderr)
            self.assertIn('EMPTY=\n', res_paths.stdout)
            self.assertIn('ABS=/tmp/abs.img\n', res_paths.stdout)
            self.assertIn(f'CALLER={(caller_cwd / "rel_kernel.img").as_posix()}\n', res_paths.stdout)
            self.assertIn(f'ROOT={(port_root / "devices/RMX3300/boot_custom.img").as_posix()}\n', res_paths.stdout)
            self.assertFalse((device_dir / 'boot_ksu.img').exists())
            self.assertTrue((device_dir / 'boot_custom.img').exists())
            self.assertTrue((device_dir / 'dtbo_custom.img').exists())

            # 2. _port::stage_custom_kernel with prebuilt ANDROID! boot.img + dtbo
            custom_dtbo = caller_cwd / 'my_dtbo.img'
            custom_dtbo.write_bytes(b'custom-dtbo-bytes')
            res_prebuilt = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{port_root.as_posix()}"
                base_product_device="RMX3300"
                enable_ksu="false"
                PORT_CUSTOM_KERNEL="{(caller_cwd / 'rel_kernel.img').as_posix()}"
                PORT_CUSTOM_DTBO="{custom_dtbo.as_posix()}"
                _port::stage_custom_kernel || exit 2
                '''
            )
            self.assertEqual(res_prebuilt.returncode, 0, res_prebuilt.stdout + res_prebuilt.stderr)
            self.assertEqual((device_dir / 'boot_custom.img').read_bytes(), b'ANDROID!customboot')
            self.assertEqual((device_dir / 'dtbo_custom.img').read_bytes(), b'custom-dtbo-bytes')

            # 3. _port::stage_custom_kernel with raw Image (mocking patch_kernel)
            raw_image = caller_cwd / 'Image'
            raw_image.write_bytes(b'raw-arm64-kernel-image')
            res_raw = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{port_root.as_posix()}"
                base_product_device="RMX3300"
                enable_ksu="false"
                PORT_CUSTOM_KERNEL="{raw_image.as_posix()}"
                PORT_CUSTOM_DTBO=""
                patch_kernel() {{
                    cp -f -- "$1" "${{work_dir}}/devices/${{base_product_device}}/$3"
                }}
                _port::stage_custom_kernel || exit 2
                '''
            )
            self.assertEqual(res_raw.returncode, 0, res_raw.stdout + res_raw.stderr)
            self.assertEqual((device_dir / 'boot_custom.img').read_bytes(), b'raw-arm64-kernel-image')

            # 4. _port::stage_custom_kernel with AnyKernel3-KSU zip and enable_ksu=false
            ak_zip = device_dir / 'AnyKernel3-RealmeGT2Pro-KSU-SUSFS-test.zip'
            with zipfile.ZipFile(ak_zip, 'w') as zf:
                zf.writestr('anykernel.sh', '# AnyKernel3')
                zf.writestr('Image', b'ak3-kernel-image')
                zf.writestr('dtbo.img', b'ak3-dtbo-image')
            (device_dir / 'boot_custom.img').unlink()
            (device_dir / 'dtbo_custom.img').unlink()

            res_ak = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{port_root.as_posix()}"
                base_product_device="RMX3300"
                enable_ksu="false"
                PORT_CUSTOM_KERNEL=""
                PORT_CUSTOM_DTBO=""
                patch_kernel() {{
                    cp -f -- "$1" "${{work_dir}}/devices/${{base_product_device}}/$3"
                }}
                _port::stage_custom_kernel || exit 2
                '''
            )
            self.assertEqual(res_ak.returncode, 0, res_ak.stdout + res_ak.stderr)
            self.assertEqual((device_dir / 'boot_custom.img').read_bytes(), b'ak3-kernel-image')
            self.assertEqual((device_dir / 'dtbo_custom.img').read_bytes(), b'ak3-dtbo-image')

            # 5. _port::stage_custom_recovery: zip fallback (ofox_recovery.img) & explicit overrides
            rec_zip = device_dir / 'recovery.zip'
            with zipfile.ZipFile(rec_zip, 'w') as zf:
                zf.writestr('ofox_recovery.img', b'zip-ofox-recovery')

            res_rec_zip = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{port_root.as_posix()}"
                base_product_device="RMX3300"
                PORT_CUSTOM_RECOVERY=""
                PORT_CUSTOM_VENDOR_BOOT=""
                _port::stage_custom_recovery || exit 2
                '''
            )
            self.assertEqual(res_rec_zip.returncode, 0, res_rec_zip.stdout + res_rec_zip.stderr)
            images_dir = port_root / 'build' / 'baserom' / 'images'
            self.assertEqual((images_dir / 'recovery.img').read_bytes(), b'zip-ofox-recovery')

            (device_dir / 'recovery.img').write_bytes(b'device-rec')
            (device_dir / 'vendor_boot.img').write_bytes(b'device-vboot')
            exp_rec = caller_cwd / 'twrp.img'
            exp_vboot = caller_cwd / 'vboot_custom.img'
            exp_rec.write_bytes(b'explicit-twrp')
            exp_vboot.write_bytes(b'explicit-vboot')

            res_rec = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{port_root.as_posix()}"
                base_product_device="RMX3300"
                PORT_CUSTOM_RECOVERY="{exp_rec.as_posix()}"
                PORT_CUSTOM_VENDOR_BOOT="{exp_vboot.as_posix()}"
                _port::stage_custom_recovery || exit 2
                '''
            )
            self.assertEqual(res_rec.returncode, 0, res_rec.stdout + res_rec.stderr)
            self.assertEqual((images_dir / 'recovery.img').read_bytes(), b'explicit-twrp')
            self.assertEqual((images_dir / 'vendor_boot.img').read_bytes(), b'explicit-vboot')

            res_missing = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{port_root.as_posix()}"
                base_product_device="RMX3300"
                PORT_CUSTOM_RECOVERY="{(caller_cwd / 'does_not_exist.img').as_posix()}"
                _port::stage_custom_recovery
                '''
            )
            self.assertNotEqual(res_missing.returncode, 0)

            # 6. Fallback to base_device_code (RMX3300) when base_product_device (RE547F) differs
            re547f_dir = port_root / 'devices' / 'RE547F'
            re547f_dir.mkdir(parents=True, exist_ok=True)
            (device_dir / 'boot_custom.img').unlink(missing_ok=True)
            (device_dir / 'dtbo_custom.img').unlink(missing_ok=True)
            (device_dir / 'recovery.img').unlink(missing_ok=True)
            (images_dir / 'recovery.img').unlink(missing_ok=True)
            res_fallback = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{port_root.as_posix()}"
                base_product_device="RE547F"
                base_device_code="RMX3300"
                enable_ksu="false"
                PORT_CUSTOM_KERNEL=""
                PORT_CUSTOM_DTBO=""
                PORT_CUSTOM_RECOVERY=""
                PORT_CUSTOM_VENDOR_BOOT=""
                patch_kernel() {{
                    cp -f -- "$1" "${{work_dir}}/devices/${{base_product_device}}/$3"
                }}
                _port::stage_custom_kernel || exit 2
                _port::stage_custom_recovery || exit 3
                '''
            )
            self.assertEqual(res_fallback.returncode, 0, res_fallback.stdout + res_fallback.stderr)
            self.assertEqual((re547f_dir / 'boot_custom.img').read_bytes(), b'ak3-kernel-image')
            self.assertEqual((images_dir / 'recovery.img').read_bytes(), b'zip-ofox-recovery')

            # 7. patch_kernel must not touch or emit vendor_boot.img when dtb_file is empty
            patch_fn = FUNCTIONS_SH.read_text(encoding='utf-8')
            self.assertIn('if [[ -n "${dtb_file:-}" && -f "${dtb_file}" ]]; then', patch_fn)

            # 8. Global/non-CN ROMs automatically disable data encryption
            self.assertIn('if [[ "${remove_data_encrypt}" != "true" && -n "${regionmark:-}" && "${regionmark}" != "CN" ]]; then', port_text)

    def test_convert_vendor_to_64bit_only_rewrites_all_vendor_and_odm_props(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('_port::convert_vendor_to_64bit_only "${work_dir}/build/portrom/images"', port_text)
        self.assertIn(
            'if [[ -n $vendor_cpu_abilist32 && -f build/portrom/images/system/system/bin/app_process32 && -f build/portrom/images/system/system/etc/init/hw/init.zygote64_32.rc ]]; then',
            port_text,
        )

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)

            # Case 1: 64-bit-only donor (init.zygote64.rc present, no app_process32 / init.zygote64_32.rc)
            img64 = root / 'rom64' / 'images'
            (img64 / 'system' / 'system' / 'etc' / 'init' / 'hw').mkdir(parents=True)
            (img64 / 'system' / 'system' / 'etc' / 'init' / 'hw' / 'init.zygote64.rc').write_text('# z64\n', encoding='utf-8')
            (img64 / 'vendor').mkdir(parents=True)
            (img64 / 'odm' / 'etc').mkdir(parents=True)

            v_build = img64 / 'vendor' / 'build.prop'
            v_default = img64 / 'vendor' / 'default.prop'
            o_build = img64 / 'odm' / 'etc' / 'build.prop'

            v_build.write_text(
                '\n'.join([
                    'ro.zygote=zygote64_32',
                    '#ro.zygote?=zygote32',
                    'ro.vendor.product.cpu.abilist=arm64-v8a,armeabi-v7a',
                    'ro.vendor.product.cpu.abilist32=armeabi-v7a',
                ]) + '\n',
                encoding='utf-8',
            )
            v_default.write_text('ro.zygote=zygote64_32\n', encoding='utf-8')
            o_build.write_text(
                '\n'.join([
                    'ro.odm.product.cpu.abilist=arm64-v8a,armeabi-v7a',
                    'ro.odm.product.cpu.abilist32=armeabi-v7a',
                    'ro.zygote=zygote64_32',
                ]) + '\n',
                encoding='utf-8',
            )

            omx_bin = img64 / 'vendor' / 'bin' / 'hw' / 'android.hardware.media.omx@1.0-service'
            omx_bin.parent.mkdir(parents=True)
            omx_bin.write_bytes(b'\x7fELF\x01' + b'\x00' * 16)
            omx_rc = img64 / 'vendor' / 'etc' / 'init' / 'android.hardware.media.omx@1.0-service.rc'
            omx_rc.parent.mkdir(parents=True)
            omx_rc.write_text(
                'service vendor.media.omx /vendor/bin/hw/android.hardware.media.omx@1.0-service\n    class main\n',
                encoding='utf-8',
            )
            ssg_bin = img64 / 'vendor' / 'bin' / 'ssgqmigd'
            ssg_bin.write_bytes(b'\x7fELF\x01' + b'\x00' * 16)
            ssg_rc = img64 / 'vendor' / 'etc' / 'init' / 'ssgqmigd.rc'
            ssg_rc.write_text('service ssgqmigd /vendor/bin/ssgqmigd\n    class main\n', encoding='utf-8')

            vintf_dir = img64 / 'vendor' / 'etc' / 'vintf'
            vintf_dir.mkdir(parents=True)
            manifest_taro = vintf_dir / 'manifest_taro.xml'
            manifest_taro.write_text(
                '\n'.join([
                    '<manifest version="1.0" type="device">',
                    '    <hal format="hidl">',
                    '        <name>android.hardware.camera.provider</name>',
                    '        <transport>hwbinder</transport>',
                    '        <version>2.7</version>',
                    '    </hal>',
                    '    <hal format="hidl">',
                    '        <name>android.hardware.media.omx</name>',
                    '        <transport>hwbinder</transport>',
                    '        <version>1.0</version>',
                    '    </hal>',
                    '</manifest>',
                ]) + '\n',
                encoding='utf-8',
            )
            compat_matrix = vintf_dir / 'compatibility_matrix.xml'
            compat_orig = (
                '<compatibility-matrix version="1.0" type="framework">\n'
                '    <hal format="hidl">\n'
                '        <name>android.hardware.media.omx</name>\n'
                '    </hal>\n'
                '</compatibility-matrix>\n'
            )
            compat_matrix.write_text(compat_orig, encoding='utf-8')

            res64 = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                _port::convert_vendor_to_64bit_only "{img64.as_posix()}" || exit 2
                _port::convert_vendor_to_64bit_only "{img64.as_posix()}" || exit 3
                '''
            )
            self.assertEqual(res64.returncode, 0, res64.stdout + res64.stderr)

            vb_text = v_build.read_text(encoding='utf-8')
            self.assertIn('ro.zygote=zygote64\n', vb_text)
            self.assertNotIn('ro.zygote=zygote64_32', vb_text)
            self.assertIn('#ro.zygote?=zygote32\n', vb_text)
            self.assertIn('ro.vendor.product.cpu.abilist=arm64-v8a\n', vb_text)
            self.assertIn('ro.vendor.product.cpu.abilist32=\n', vb_text)

            self.assertEqual(v_default.read_text(encoding='utf-8'), 'ro.zygote=zygote64\n')

            ob_text = o_build.read_text(encoding='utf-8')
            self.assertIn('ro.odm.product.cpu.abilist=arm64-v8a\n', ob_text)
            self.assertIn('ro.odm.product.cpu.abilist32=\n', ob_text)
            self.assertIn('ro.zygote=zygote64\n', ob_text)

            omx_rc_text = omx_rc.read_text(encoding='utf-8')
            self.assertEqual(omx_rc_text.count('disabled'), 1)
            self.assertEqual(ssg_rc.read_text(encoding='utf-8').count('disabled'), 1)

            import xml.etree.ElementTree as ET
            manifest_text = manifest_taro.read_text(encoding='utf-8')
            self.assertNotIn('android.hardware.media.omx', manifest_text)
            self.assertIn('android.hardware.camera.provider', manifest_text)
            ET.fromstring(manifest_text)
            self.assertEqual(compat_matrix.read_text(encoding='utf-8'), compat_orig)

            # Case 2: 32+64 donor (both app_process32 and init.zygote64_32.rc present) -> no-op
            img32 = root / 'rom32' / 'images'
            (img32 / 'system' / 'system' / 'bin').mkdir(parents=True)
            (img32 / 'system' / 'system' / 'bin' / 'app_process32').write_bytes(b'elf32')
            (img32 / 'system' / 'system' / 'etc' / 'init' / 'hw').mkdir(parents=True)
            (img32 / 'system' / 'system' / 'etc' / 'init' / 'hw' / 'init.zygote64_32.rc').write_text('# z64_32\n', encoding='utf-8')
            (img32 / 'vendor' / 'bin' / 'hw').mkdir(parents=True)
            (img32 / 'vendor' / 'bin' / 'hw' / 'android.hardware.media.omx@1.0-service').write_bytes(b'\x7fELF\x01' + b'\x00' * 16)
            (img32 / 'vendor' / 'etc' / 'vintf').mkdir(parents=True)
            manifest32 = img32 / 'vendor' / 'etc' / 'vintf' / 'manifest_taro.xml'
            manifest32_orig = '<manifest version="1.0" type="device"><hal><name>android.hardware.media.omx</name></hal></manifest>\n'
            manifest32.write_text(manifest32_orig, encoding='utf-8')
            vb32 = img32 / 'vendor' / 'build.prop'
            vb32_orig = 'ro.zygote=zygote64_32\nro.vendor.product.cpu.abilist32=armeabi-v7a\n'
            vb32.write_text(vb32_orig, encoding='utf-8')

            res32 = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                _port::convert_vendor_to_64bit_only "{img32.as_posix()}" || exit 2
                '''
            )
            self.assertEqual(res32.returncode, 0, res32.stdout + res32.stderr)
            self.assertEqual(vb32.read_text(encoding='utf-8'), vb32_orig)
            self.assertEqual(manifest32.read_text(encoding='utf-8'), manifest32_orig)

    def test_relocate_cust_overlays_prevents_zygote_fd_allowlist_crash(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('_port::relocate_cust_overlays "${work_dir}/build/portrom/images" "${regionmark:-}"', port_text)

        with tempfile.TemporaryDirectory() as td:
            img_root = Path(td) / 'build' / 'portrom' / 'images'
            (img_root / 'my_region').mkdir(parents=True)
            (img_root / 'my_region' / 'build.prop').write_text('ro.oplus.pipeline.region=ROW\n', encoding='utf-8')

            existing_common = img_root / 'my_product' / 'overlay' / 'OplusGmsConfigOverlayCommon' / 'OplusGmsConfigOverlayCommon.apk'
            existing_common.parent.mkdir(parents=True)
            existing_common.write_bytes(b'existing-common')

            dup_common = img_root / 'my_product' / 'cust' / 'ROW' / 'overlay' / 'OplusGmsConfigOverlayCommon' / 'OplusGmsConfigOverlayCommon.apk'
            dup_common.parent.mkdir(parents=True)
            dup_common.write_bytes(b'dup-common')

            row_only = img_root / 'my_product' / 'cust' / 'ROW' / 'overlay' / 'RegionOnlyOverlay' / 'RegionOnlyOverlay.apk'
            row_only.parent.mkdir(parents=True)
            row_only.write_bytes(b'row-only')

            keep_xml = img_root / 'my_product' / 'cust' / 'ROW' / 'etc' / 'permissions' / 'keep.xml'
            keep_xml.parent.mkdir(parents=True)
            keep_xml.write_text('<keep/>\n', encoding='utf-8')

            eu_only = img_root / 'my_product' / 'cust' / 'EUEX' / 'overlay' / 'EuOnlyOverlay' / 'EuOnlyOverlay.apk'
            eu_only.parent.mkdir(parents=True)
            eu_only.write_bytes(b'eu-only')

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                _port::relocate_cust_overlays "{img_root.as_posix()}" "" || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertEqual(existing_common.read_bytes(), b'existing-common')
            self.assertEqual(
                (img_root / 'my_product' / 'overlay' / 'RegionOnlyOverlay' / 'RegionOnlyOverlay.apk').read_bytes(),
                b'row-only',
            )
            self.assertFalse((img_root / 'my_product' / 'cust' / 'ROW' / 'overlay').exists())
            self.assertFalse((img_root / 'my_product' / 'cust' / 'EUEX' / 'overlay').exists())
            self.assertEqual(keep_xml.read_text(encoding='utf-8'), '<keep/>\n')
            self.assertFalse((img_root / 'my_product' / 'overlay' / 'EuOnlyOverlay').exists())

    def test_install_preinstalled_apps_preserves_existing_full_latinimegoogle(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            latin_ime = port / 'my_product' / 'app' / 'LatinImeGoogle' / 'LatinImeGoogle.apk'
            latin_ime.parent.mkdir(parents=True, exist_ok=True)
            with zipfile.ZipFile(latin_ime, 'w', compression=zipfile.ZIP_STORED) as zf:
                zf.writestr('AndroidManifest.xml', 'android.view.InputMethod'.encode('utf-16le'))
                zf.writestr('resources.arsc', b'x' * 5_100_000)

            sogou_dir = port / 'my_product' / 'app' / 'SogouInput_U_Product'
            sogou_dir.mkdir(parents=True, exist_ok=True)
            (sogou_dir / 'SogouInput_U_Product.apk').write_bytes(b'sogou')
            (port / 'product').mkdir(parents=True, exist_ok=True)

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                curl() {{ echo "unexpected curl call: $*" >&2; return 99; }}
                PORT_INSTALL_VIA=false PORT_INSTALL_PLAY_STORE=false PORT_INSTALL_KERNELSU=false PORT_INSTALL_KEYBOARD=true _port::install_preinstalled_apps || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertTrue(latin_ime.is_file())
            self.assertFalse((port / 'product' / 'app' / 'Gboard' / 'Gboard.apk').exists())
            self.assertFalse(sogou_dir.exists())

    def test_install_preinstalled_apps_rejects_fake_gboard_and_skips_aptoide(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'product').mkdir(parents=True, exist_ok=True)
            sogou_dir = port / 'my_product' / 'app' / 'SogouInput_U_Product'
            sogou_dir.mkdir(parents=True, exist_ok=True)
            (sogou_dir / 'SogouInput_U_Product.apk').write_bytes(b'sogou')

            fake_apk = root / 'fake.apk'
            with zipfile.ZipFile(fake_apk, 'w', compression=zipfile.ZIP_STORED) as zf:
                zf.writestr('AndroidManifest.xml', '<manifest package="com.google.android.inputmethod.latin"/>')
                zf.writestr('classes.dex', b'x' * 5_100_000)

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                _port::download_apkmirror_apk() {{ return 1; }}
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
                    if [[ "$url" == *"d.apkpure.com/b/APK/com.google.android.inputmethod.latin"* ]]; then
                        cp -f "{fake_apk.as_posix()}" "$out"
                        return 0
                    fi
                    return 22
                }}
                PORT_INSTALL_VIA=false PORT_INSTALL_PLAY_STORE=false PORT_INSTALL_KERNELSU=false PORT_INSTALL_KEYBOARD=true _port::install_preinstalled_apps || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            urls = (root / 'urls.log').read_text(encoding='utf-8').splitlines() if (root / 'urls.log').exists() else []
            self.assertFalse(any('ws75.aptoide.com' in u for u in urls), urls)
            self.assertFalse((port / 'product' / 'app' / 'Gboard' / 'Gboard.apk').exists())
            self.assertTrue(sogou_dir.exists())

    def test_ensure_gms_default_permissions_stages_xml_and_is_idempotent(self):
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('_port::ensure_gms_default_permissions', port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            img_root = root / 'build' / 'portrom' / 'images'
            (img_root / 'system_ext' / 'etc').mkdir(parents=True, exist_ok=True)

            res = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                _port::ensure_gms_default_permissions || exit 2
                '''
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            staged_xml = img_root / 'system_ext' / 'etc' / 'default-permissions' / 'default-permissions-coloros-gms.xml'
            self.assertTrue(staged_xml.is_file())
            xml_text = staged_xml.read_text(encoding='utf-8')
            self.assertIn('package="com.google.android.gms"', xml_text)
            self.assertIn('android.permission.BLUETOOTH_CONNECT', xml_text)
            self.assertIn('android.permission.BLUETOOTH_SCAN', xml_text)
            self.assertIn('android.permission.BLUETOOTH_ADVERTISE', xml_text)

            # When another default-permissions XML already grants BLUETOOTH_CONNECT to GMS, skip creating ours.
            staged_xml.unlink()
            existing_xml = img_root / 'my_product' / 'etc' / 'default-permissions' / 'custom.xml'
            existing_xml.parent.mkdir(parents=True, exist_ok=True)
            existing_xml.write_text(
                '<exceptions><exception package="com.google.android.gms">'
                '<permission name="android.permission.BLUETOOTH_CONNECT" fixed="false"/>'
                '</exception></exceptions>\n',
                encoding='utf-8',
            )
            res2 = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                _port::ensure_gms_default_permissions || exit 3
                '''
            )
            self.assertEqual(res2.returncode, 0, res2.stdout + res2.stderr)
            self.assertFalse(staged_xml.exists())

    def test_kernel_release_tag_sync_and_local_fallback(self):
        config_text = PORT_CONFIG.read_text(encoding='utf-8')
        port_text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('kernel_release_tag=latest', config_text)
        self.assertIn('PORT_KERNEL_RELEASE_TAG', port_text)
        self.assertIn('ksu_manager_sha256=', config_text)
        self.assertIn('PORT_KSU_MANAGER_SHA256', port_text)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            device_dir = root / 'devices' / 'RE547F'
            device_dir.mkdir(parents=True, exist_ok=True)

            local_ak = device_dir / 'AnyKernel3-RealmeGT2Pro-KSU-SUSFS-local.zip'
            with zipfile.ZipFile(local_ak, 'w') as zf:
                zf.writestr('anykernel.sh', '# AnyKernel3')
                zf.writestr('Image', b'local-kernel-image')

            remote_ak = root / 'remote_ak.zip'
            with zipfile.ZipFile(remote_ak, 'w') as zf:
                zf.writestr('anykernel.sh', '# AnyKernel3')
                zf.writestr('Image', b'release-kernel-image')
                zf.writestr('dtbo.img', b'release-dtbo-image')

            # 1. Explicit PORT_KERNEL_RELEASE_TAG fetches from releases/tags/<tag> and takes precedence
            res_tag = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_product_device="RE547F"
                enable_ksu="false"
                PORT_CUSTOM_KERNEL=""
                PORT_CUSTOM_DTBO=""
                PORT_KERNEL_RELEASE_TAG="v5.10.274-sync"
                patch_kernel() {{
                    cp -f -- "$1" "${{work_dir}}/devices/${{base_product_device}}/$3"
                }}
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
                    case "$url" in
                        "https://api.github.com/repos/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/tags/v5.10.274-sync")
                            printf '{{"assets":[{{"browser_download_url":"https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/download/v5.10.274-sync/AnyKernel3-RealmeGT2Pro-KSU-SUSFS-5.10.274-sync.zip"}}]}}\n' > "$out"
                            return 0
                            ;;
                        "https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/download/v5.10.274-sync/AnyKernel3-RealmeGT2Pro-KSU-SUSFS-5.10.274-sync.zip")
                            cp -f "{remote_ak.as_posix()}" "$out"
                            return 0
                            ;;
                    esac
                    return 22
                }}
                _port::stage_custom_kernel || exit 2
                '''
            )
            self.assertEqual(res_tag.returncode, 0, res_tag.stdout + res_tag.stderr)
            self.assertEqual((device_dir / 'boot_custom.img').read_bytes(), b'release-kernel-image')
            self.assertEqual((device_dir / 'dtbo_custom.img').read_bytes(), b'release-dtbo-image')
            self.assertTrue(
                (root / 'assets' / 'preinstall' / 'AnyKernel3-RealmeGT2Pro-KSU-SUSFS-5.10.274-sync.zip').is_file()
            )

            # 2. PORT_KERNEL_RELEASE_TAG=local skips network and uses local AnyKernel3 zip
            (device_dir / 'boot_custom.img').unlink()
            res_local = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_product_device="RE547F"
                enable_ksu="false"
                PORT_CUSTOM_KERNEL=""
                PORT_CUSTOM_DTBO=""
                PORT_KERNEL_RELEASE_TAG="local"
                patch_kernel() {{
                    cp -f -- "$1" "${{work_dir}}/devices/${{base_product_device}}/$3"
                }}
                curl() {{ echo "unexpected curl call: $*" >&2; return 99; }}
                _port::stage_custom_kernel || exit 2
                '''
            )
            self.assertEqual(res_local.returncode, 0, res_local.stdout + res_local.stderr)
            self.assertEqual((device_dir / 'boot_custom.img').read_bytes(), b'local-kernel-image')

    def test_kernelsu_manager_fallback_to_susfs_repo_and_sha256_verification(self):
        import hashlib

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            port = root / 'build' / 'portrom' / 'images'
            (port / 'product').mkdir(parents=True, exist_ok=True)

            valid_apk = root / 'KernelSU_release.apk'
            with zipfile.ZipFile(valid_apk, 'w', compression=zipfile.ZIP_STORED) as zf:
                zf.writestr('AndroidManifest.xml', '<manifest package="me.weishu.kernelsu"/>')
                zf.writestr('classes.dex', b'k' * 600_000)
            apk_sha256 = hashlib.sha256(valid_apk.read_bytes()).hexdigest()

            curl_mock = f'''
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
                    case "$url" in
                        "https://nightly.link/"*)
                            return 22
                            ;;
                        "https://api.github.com/repos/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/latest")
                            printf '{{"assets":[{{"browser_download_url":"https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/download/v1/KernelSU_v3.3.1.apk"}}]}}\n' > "$out"
                            return 0
                            ;;
                        "https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450/releases/download/v1/KernelSU_v3.3.1.apk")
                            cp -f "{valid_apk.as_posix()}" "$out"
                            return 0
                            ;;
                    esac
                    return 22
                }}
            '''

            # 1. nightly.link fails -> falls back to susfs_module_repo release and passes SHA-256
            res_ok = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                install_via=false
                install_play_store=false
                install_kernelsu=true
                install_keyboard=false
                ksu_manager_run_id=44884831714
                PORT_KSU_MANAGER_SHA256="{apk_sha256}"
                {curl_mock}
                _port::install_preinstalled_apps || exit 2
                '''
            )
            self.assertEqual(res_ok.returncode, 0, res_ok.stdout + res_ok.stderr)
            self.assertTrue((port / 'system_ext' / 'etc' / 'ksu_preset' / 'KernelSU.apk').is_file())

            # 2. Wrong SHA-256 fails cleanly
            res_bad = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                cd "{root.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                install_via=false
                install_play_store=false
                install_kernelsu=true
                install_keyboard=false
                ksu_manager_run_id=44884831714
                PORT_KSU_MANAGER_SHA256="{'0' * 64}"
                {curl_mock}
                _port::install_preinstalled_apps
                '''
            )
            self.assertNotEqual(res_bad.returncode, 0)


    def test_fastboot_lpmake_includes_dlkm_readonly_and_group_slack(self):
        text = PORT_SH.read_text(encoding='utf-8')
        self.assertIn('_lp_group_size=$((superSize - 1048576))', text)
        self.assertIn('for pname in ${super_list} odm_dlkm vendor_dlkm system_dlkm; do', text)
        self.assertIn('build/baserom/images/${pname}.img', text)
        self.assertIn('--partition ${pname}_a:readonly:${subsize}:qti_dynamic_partitions_a --image ${pname}_a=${pimg}', text)
        self.assertIn('--partition ${pname}_b:readonly:0:qti_dynamic_partitions_b', text)
        self.assertIn('--group=qti_dynamic_partitions_a:$_lp_group_size', text)
        self.assertIn('--group=qti_dynamic_partitions_b:$_lp_group_size', text)

    def test_ci_recovery_type_and_stage_custom_recovery_selection(self):
        workflow = (ROOT / '.github' / 'workflows' / 'port-rom.yml').read_text(encoding='utf-8')
        self.assertIn('recovery_type:', workflow)
        self.assertIn('- orangefox', workflow)
        self.assertIn('- skyward', workflow)
        self.assertIn('skyward_recovery_url:', workflow)
        self.assertIn('PORT_RECOVERY_TYPE: ${{ inputs.recovery_type }}', workflow)
        self.assertIn('build/ci-recovery/skyward-recovery.zip', workflow)
        self.assertNotIn('build/ci-inputs/skyward-recovery.zip', workflow)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            dev_dir = root / 'devices' / 'RE547F'
            dev_dir.mkdir(parents=True)
            (dev_dir / 'recovery.img').write_bytes(b'OFOX')
            explicit = root / 'explicit_skyward.img'
            explicit.write_bytes(b'EXPLICIT_SKYWARD')

            # Default orangefox picks recovery.img
            res_ofox = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_product_device="RE547F"
                PORT_RECOVERY_TYPE="orangefox"
                _port::stage_custom_recovery
                '''
            )
            self.assertEqual(res_ofox.returncode, 0, res_ofox.stdout + res_ofox.stderr)
            self.assertEqual((root / 'build/baserom/images/recovery.img').read_bytes(), b'OFOX')

            # skyward without skyward_recovery.* or PORT_CUSTOM_RECOVERY refuses OrangeFox fallback
            res_missing = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_product_device="RE547F"
                PORT_RECOVERY_TYPE="skyward"
                _port::stage_custom_recovery
                '''
            )
            self.assertNotEqual(res_missing.returncode, 0)

            # skyward picks skyward_recovery.zip when present
            sky_zip = dev_dir / 'skyward_recovery.zip'
            with zipfile.ZipFile(sky_zip, 'w') as zf:
                zf.writestr('skyward-rmx3301.img', b'SKYWARD_ZIP')
            res_sky = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_product_device="RE547F"
                PORT_RECOVERY_TYPE="skyward"
                _port::stage_custom_recovery
                '''
            )
            self.assertEqual(res_sky.returncode, 0, res_sky.stdout + res_sky.stderr)
            self.assertEqual((root / 'build/baserom/images/recovery.img').read_bytes(), b'SKYWARD_ZIP')

            # Explicit PORT_CUSTOM_RECOVERY overrides both
            res_exp = self.run_bash(
                f'''
                source "{FUNCTIONS_SH.as_posix()}" || exit 1
                work_dir="{root.as_posix()}"
                base_product_device="RE547F"
                PORT_RECOVERY_TYPE="skyward"
                PORT_CUSTOM_RECOVERY="{explicit.as_posix()}"
                _port::stage_custom_recovery
                '''
            )
            self.assertEqual(res_exp.returncode, 0, res_exp.stdout + res_exp.stderr)
            self.assertEqual((root / 'build/baserom/images/recovery.img').read_bytes(), b'EXPLICIT_SKYWARD')


if __name__ == '__main__':
    unittest.main()

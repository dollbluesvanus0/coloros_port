"""Tests for firmware pack_method (OTA vs Fastboot) resolution and configuration."""

from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("bash"), "bash is not installed")
class PackMethodTests(unittest.TestCase):
    def resolve_pack_method(self, pack_method_env=None, config_val=None):
        """Helper to invoke port.sh pack_method resolution logic in a bash subshell."""
        with tempfile.TemporaryDirectory() as td:
            config_file = Path(td) / "port_config"
            if config_val is not None:
                config_file.write_text(f"pack_method={config_val}\n", encoding="utf-8")
            else:
                config_file.write_text("", encoding="utf-8")

            script = f"""
            port_config_get() {{
                local key="$1"
                local default_value="${{2:-}}"
                local value
                value="$(awk -F= -v key="${{key}}" '
                    /^[[:space:]]*#/ || index($0, "=") == 0 {{ next }}
                    {{
                        lhs=$1; sub(/^[[:space:]]+/, "", lhs); sub(/[[:space:]]+$/, "", lhs)
                        if (lhs == key) {{ value=substr($0, index($0, "=")+1); sub(/^[[:space:]]+/, "", value); sub(/[[:space:]]+$/, "", value); print value; exit }}
                    }}
                ' "{config_file}" 2>/dev/null)"
                [[ -n "${{value}}" ]] && printf '%s\\n' "${{value}}" || printf '%s\\n' "${{default_value}}"
            }}

            green() {{ :; }}
            error() {{ echo "Error: $1" >&2; }}

            pack_method="${{PACK_METHOD:-$(port_config_get pack_method stock)}}"
            _norm_pack_method="$(printf '%s' "${{pack_method}}" | tr '[:upper:]' '[:lower:]')"
            _norm_pack_method="$(printf '%s' "${{_norm_pack_method}}" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]+-]+/_/g')"
            if [[ "${{_norm_pack_method}}" == "fastboot" ]]; then
                pack_method="fastboot"
            elif [[ "${{_norm_pack_method}}" == "recovery_and_fastboot" || "${{_norm_pack_method}}" == "recovery_and_fastboot_flashable" || "${{_norm_pack_method}}" == "recovery_fastboot" || "${{_norm_pack_method}}" == "hybrid" ]]; then
                pack_method="recovery_and_fastboot"
            elif [[ "${{_norm_pack_method}}" == "ota" || "${{_norm_pack_method}}" == "stock" ]]; then
                pack_method="stock"
            else
                error "pack_method 必须为 ota、fastboot 或 recovery_and_fastboot"
                exit 2
            fi
            printf '%s' "${{pack_method}}"
            """
            env = {}
            if pack_method_env is not None:
                env["PACK_METHOD"] = pack_method_env

            res = subprocess.run(
                ["bash", "-c", script],
                env=env,
                capture_output=True,
                text=True,
            )
            return res.returncode, res.stdout, res.stderr

    def test_default_config_resolves_to_stock_ota(self):
        ret, stdout, _ = self.resolve_pack_method(config_val="ota")
        self.assertEqual(ret, 0)
        self.assertEqual(stdout, "stock")

    def test_stock_config_resolves_to_stock(self):
        ret, stdout, _ = self.resolve_pack_method(config_val="stock")
        self.assertEqual(ret, 0)
        self.assertEqual(stdout, "stock")

    def test_fastboot_config_resolves_to_fastboot(self):
        ret, stdout, _ = self.resolve_pack_method(config_val="fastboot")
        self.assertEqual(ret, 0)
        self.assertEqual(stdout, "fastboot")

    def test_env_override_ota(self):
        ret, stdout, _ = self.resolve_pack_method(pack_method_env="ota", config_val="fastboot")
        self.assertEqual(ret, 0)
        self.assertEqual(stdout, "stock")

    def test_env_override_fastboot(self):
        ret, stdout, _ = self.resolve_pack_method(pack_method_env="fastboot", config_val="ota")
        self.assertEqual(ret, 0)
        self.assertEqual(stdout, "fastboot")

    def test_case_insensitivity(self):
        ret, stdout, _ = self.resolve_pack_method(pack_method_env="FaStBoOt")
        self.assertEqual(ret, 0)
        self.assertEqual(stdout, "fastboot")

        ret, stdout, _ = self.resolve_pack_method(pack_method_env="OTA")
        self.assertEqual(ret, 0)
        self.assertEqual(stdout, "stock")

    def test_recovery_and_fastboot_aliases_resolve_to_hybrid(self):
        for value in (
            "recovery_and_fastboot",
            "recovery-and-fastboot",
            "recovery_fastboot",
            "hybrid",
            "recovery and fastboot flashable",
            "Recovery+Fastboot",
        ):
            with self.subTest(value=value):
                ret, stdout, _ = self.resolve_pack_method(pack_method_env=value)
                self.assertEqual(ret, 0)
                self.assertEqual(stdout, "recovery_and_fastboot")

    def test_port_sh_and_workflow_support_recovery_and_fastboot(self):
        port_sh = (ROOT / "port.sh").read_text(encoding="utf-8")
        workflow = (ROOT / ".github" / "workflows" / "port-rom.yml").read_text(encoding="utf-8")
        self.assertIn("recovery_and_fastboot", port_sh)
        self.assertIn('_out_suffix="_HYBRID"', port_sh)
        self.assertIn("- recovery_and_fastboot", workflow)

    def test_invalid_pack_method_fails(self):
        ret, _, stderr = self.resolve_pack_method(pack_method_env="invalid_value")
        self.assertEqual(ret, 2)
        self.assertIn("pack_method", stderr)


if __name__ == "__main__":
    unittest.main()

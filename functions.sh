#!/bin/bash
# shellcheck disable=SC2250,SC2086,SC2312,SC2027,SC2034,SC2154

REMAKE_FALSE='.locals 1
    invoke-static {}, Lcom/android/internal/util/HookHelper;->RETURN_FALSE()Z
    move-result v0
    return v0'

REMAKE_TRUE='.locals 1
    invoke-static {}, Lcom/android/internal/util/HookHelper;->RETURN_TRUE()Z
    move-result v0
    return v0'

REMAKE_VOID='.locals 0
    return-void'

INVOKE_TRUE="invoke-static {}, Lcom/android/internal/util/HookHelper;->RETURN_TRUE()Z"

PRELOADS_SHAREDUIDS='.locals 1
    invoke-static {}, Lcom/android/internal/util/HookHelper;->RETURN_TRUE()Z
    move-result v0
    sput-boolean v0, Lcom/android/server/pm/ReconcilePackageUtils;->ALLOW_NON_PRELOADS_SYSTEM_SHAREDUIDS:Z
    return-void'

# Keep the helper under the remote repository's existing bin/ tree.  The
# refactored worktree used utils/smalikit.py, but adding a new top-level utils/
# directory would change the online repository layout.
# When the Rust toolset (coloros-tools / smali-patcher) is available, prefer it
# with automatic fallback to the legacy Python scripts.
_port::resolve_rust_bin() {
    local bin_name="$1"
    local root="${work_dir:-${PORT_PROJECT_ROOT:-$(pwd)}}"
    local sys_arch
    sys_arch="$(uname -m 2>/dev/null || echo x86_64)"
    [[ "${sys_arch}" == "arm64" ]] && sys_arch="aarch64"
    local sys_os
    sys_os="$(uname -s 2>/dev/null || echo Linux)"
    local candidate
    for candidate in \
        "${tools_dir:-}/${bin_name}" \
        "${root}/bin/${sys_os}/${sys_arch}/${bin_name}" \
        "${root}/bin/${bin_name}" \
        "${root}/tools-rust/target/release/${bin_name}" \
        "${root}/tools-rust/target/release/${bin_name}.exe"; do
        if [[ -n "${candidate}" && -x "${candidate}" ]]; then
            printf '%s\n' "${candidate}"
            return 0
        fi
    done
    if command -v "${bin_name}" >/dev/null 2>&1; then
        command -v "${bin_name}"
        return 0
    fi
    return 1
}

run_smali_kit() {
    local bin=""
    if bin="$(_port::resolve_rust_bin smali-patcher)"; then
        "${bin}" smalikit "$@"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" smali-patcher smalikit "$@"
    else
        python3 bin/smalikit.py "$@"
    fi
}

run_patchmethod_v2() {
    local bin=""
    if bin="$(_port::resolve_rust_bin smali-patcher)"; then
        "${bin}" patchmethod_v2 "$@"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" smali-patcher patchmethod_v2 "$@"
    else
        python3 bin/patchmethod_v2.py "$@"
    fi
}

run_patchmethod() {
    local bin=""
    if bin="$(_port::resolve_rust_bin smali-patcher)"; then
        "${bin}" patchmethod "$@"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" smali-patcher patchmethod "$@"
    else
        python3 bin/patchmethod.py "$@"
    fi
}

run_dex_patcher() {
    if [[ "${PORT_DISABLE_DEX_PATCHER:-false}" == "true" ]]; then
        return 127
    fi
    local bin=""
    if bin="$(_port::resolve_rust_bin dex-patcher)"; then
        "${bin}" "$@"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" dex-patcher "$@"
    else
        return 127
    fi
}

run_patch_apk_protection() {
    local target="$1"
    local bin=""
    if [[ -f "${target}" ]] && { [[ "${target}" == *.jar ]] || [[ "${target}" == *.apk ]] || [[ "${target}" == *.dex ]]; }; then
        if bin="$(_port::resolve_rust_bin dex-patcher)"; then
            "${bin}" patch-apk-protection --file "${target}"
            return $?
        elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
            "${bin}" dex-patcher patch-apk-protection --file "${target}"
            return $?
        fi
    fi
    if bin="$(_port::resolve_rust_bin smali-patcher)"; then
        "${bin}" apk-protection "${target}"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" smali-patcher apk-protection "${target}"
    else
        python3 bin/patch_apk_protection.py "${target}"
    fi
}

run_patch_cos17_engineer() {
    local target="$1"
    local bin=""
    if [[ -f "${target}" ]] && { [[ "${target}" == *.jar ]] || [[ "${target}" == *.apk ]] || [[ "${target}" == *.dex ]]; }; then
        if bin="$(_port::resolve_rust_bin dex-patcher)"; then
            "${bin}" stub-method --file "${target}" --class OplusEngineerFwService --method "onBootPhase(I)V" --return-void
            return $?
        elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
            "${bin}" dex-patcher stub-method --file "${target}" --class OplusEngineerFwService --method "onBootPhase(I)V" --return-void
            return $?
        fi
    fi
    if bin="$(_port::resolve_rust_bin smali-patcher)"; then
        "${bin}" cos17-engineer "${target}"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" smali-patcher cos17-engineer "${target}"
    else
        python3 bin/patch_cos17_engineer.py "${target}"
    fi
}

run_patch_inspiration_aod_gate() {
    local target="$1"
    local bin=""
    if [[ -f "${target}" ]] && { [[ "${target}" == *.jar ]] || [[ "${target}" == *.apk ]] || [[ "${target}" == *.dex ]]; }; then
        if bin="$(_port::resolve_rust_bin dex-patcher)"; then
            "${bin}" patch-inspiration-aod-gate --file "${target}"
            return $?
        elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
            "${bin}" dex-patcher patch-inspiration-aod-gate --file "${target}"
            return $?
        fi
    fi
    if bin="$(_port::resolve_rust_bin smali-patcher)"; then
        "${bin}" inspiration-aod-gate "${target}"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" smali-patcher inspiration-aod-gate "${target}"
    else
        python3 bin/patch_inspiration_aod_gate.py "${target}"
    fi
}

run_fs_and_context_patch() {
    local part_dir="$1"
    local fs_cfg="$2"
    local file_ctx="$3"
    local bin=""
    if bin="$(_port::resolve_rust_bin rom-fs-patcher)"; then
        "${bin}" patch-all "${part_dir}" "${fs_cfg}" "${file_ctx}"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" fs-patcher patch-all "${part_dir}" "${fs_cfg}" "${file_ctx}"
    else
        python3 bin/fspatch.py "${part_dir}" "${fs_cfg}" && \
        python3 bin/contextpatch.py "${part_dir}" "${file_ctx}"
    fi
}

run_fspatch() {
    local part_dir="$1"
    local fs_cfg="$2"
    local bin=""
    if bin="$(_port::resolve_rust_bin rom-fs-patcher)"; then
        "${bin}" fs-patch "${part_dir}" "${fs_cfg}"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" fs-patcher fs-patch "${part_dir}" "${fs_cfg}"
    else
        python3 bin/fspatch.py "${part_dir}" "${fs_cfg}"
    fi
}

run_contextpatch() {
    local part_dir="$1"
    local file_ctx="$2"
    local bin=""
    if bin="$(_port::resolve_rust_bin rom-fs-patcher)"; then
        "${bin}" context-patch "${part_dir}" "${file_ctx}"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" fs-patcher context-patch "${part_dir}" "${file_ctx}"
    else
        python3 bin/contextpatch.py "${part_dir}" "${file_ctx}"
    fi
}

run_prop_tool() {
    if [[ "${PORT_DISABLE_PROP_TOOL:-false}" == "true" ]]; then
        return 127
    fi
    local bin=""
    if bin="$(_port::resolve_rust_bin prop-tool)"; then
        "${bin}" "$@"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" prop-tool "$@"
    else
        return 127
    fi
}

run_xml_tool() {
    if [[ "${PORT_DISABLE_XML_TOOL:-false}" == "true" ]]; then
        return 127
    fi
    local bin=""
    if bin="$(_port::resolve_rust_bin xml-tool)"; then
        "${bin}" "$@"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" xml-tool "$@"
    else
        return 127
    fi
}

run_rom_ops() {
    if [[ "${PORT_DISABLE_ROM_OPS:-false}" == "true" ]]; then
        return 127
    fi
    local bin=""
    if bin="$(_port::resolve_rust_bin rom-ops)"; then
        "${bin}" "$@"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" rom-ops "$@"
    else
        return 127
    fi
}

run_payload_gen() {
    if [[ "${PORT_DISABLE_PAYLOAD_GEN:-false}" == "true" ]]; then
        return 127
    fi
    local bin=""
    if bin="$(_port::resolve_rust_bin payload-gen)"; then
        "${bin}" "$@"
    elif bin="$(_port::resolve_rust_bin coloros-tools)"; then
        "${bin}" payload-gen "$@"
    else
        return 127
    fi
}

smali_kit="run_smali_kit"

_port::lower() {
    printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]'
}

# Shared by port.sh and Actions. aria2 handles redirects, ranged downloads,
# continuation and low-speed timeouts; OPlus headers also work for plain URLs.
port_download_rom() {
    local url="$1" destination="$2"
    mkdir -p -- "$(dirname -- "${destination}")" || return 1
    # Note: allawnfs CDN returns HTTP 403 when User-Agent is okhttp/* or browser Mozilla/*,
    # requiring lian86 as recommended by roms.lian86.top FAQ.
    local ua='okhttp/5.3.2'
    if [[ "${url}" =~ allawnfs\.com ]]; then
        ua='lian86'
    fi
    aria2c --continue=true --auto-file-renaming=false --allow-overwrite=true \
        --file-allocation=none --split=4 --max-connection-per-server=4 \
        --min-split-size=16M --connect-timeout=15 --timeout=30 \
        --lowest-speed-limit=64K --max-tries=5 --retry-wait=5 \
        --summary-interval=10 --console-log-level=notice --download-result=full \
        --check-certificate=true --http-accept-gzip=false \
        --user-agent="${ua}" --header='userId: oplus-ota|16000020' \
        --dir="$(dirname -- "${destination}")" --out="$(basename -- "${destination}")" \
        -- "${url}" || return $?
    [[ -s "${destination}" && ! -e "${destination}.aria2" ]]
}

port_apply_bluetooth_display_overrides() {
    local images="$1"
    local prop_file="${images}/vendor/build.prop"
    local bruce_file="${images}/my_product/etc/bruce/build.prop"
    local feature_file="${images}/my_product/etc/permissions/oplus.product.feature_multimedia_unique.xml"
    [[ -f "${prop_file}" ]] || return 1
    mkdir -p -- "$(dirname -- "${bruce_file}")" || return 1
    local rc=127
    run_prop_tool batch --file "${prop_file}" \
        --set 'bluetooth.profile.bap.broadcast.source.enabled=false'
    rc=$?
    if [[ ${rc} -eq 0 ]]; then
        run_prop_tool batch --file "${bruce_file}" \
            --set 'bluetooth.profile.bap.broadcast.source.enabled=false' \
            --set 'bluetooth.profile.bap.unicast.client.enabled=false' || return 1
    elif [[ ${rc} -ne 127 ]]; then
        return "${rc}"
    else
        # Match the complete property key and replace all active definitions with
        # one value. Preserve the file's existing permissions and ownership.
        python3 - "${prop_file}" "${bruce_file}" <<'PY'
from pathlib import Path
import sys
broadcast = 'bluetooth.profile.bap.broadcast.source.enabled'
unicast = 'bluetooth.profile.bap.unicast.client.enabled'
for filename, keys in ((sys.argv[1], (broadcast,)), (sys.argv[2], (broadcast, unicast))):
    path = Path(filename)
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = path.read_text().splitlines() if path.exists() else []
    lines = [line for line in lines if line.split('=', 1)[0].strip() not in keys]
    path.write_text('\n'.join(lines + [key + '=false' for key in keys]) + '\n')
PY
        [[ $? -eq 0 ]] || return 1
    fi
    if [[ -f "${feature_file}" ]]; then
        rc=127
        run_xml_tool delete-elements --file "${feature_file}" \
            --attr name --value 'oplus.software.display.dcbacklight_support'
        rc=$?
        if [[ ${rc} -eq 127 ]]; then
            # Delete only this named XML element, including multiline entries.
            xmlstarlet ed -L -d "//*[@name='oplus.software.display.dcbacklight_support']" \
                "${feature_file}" || return 1
        elif [[ ${rc} -ne 0 ]]; then
            return "${rc}"
        fi
    fi
}

_port::cleanup_device_props_and_features() {
    local images="$1"
    local device="${2:-}"
    local keep_aimemory="${PORT_KEEP_AIMEMORY:-false}"
    [[ -d "${images}" ]] || return 0
    python3 - "${images}" "${device}" "${keep_aimemory}" <<'PY'
from pathlib import Path
import re
import sys

images = Path(sys.argv[1])
device = sys.argv[2].strip()
keep_aimemory = sys.argv[3].strip().lower() == 'true'

gt2pro_devices = {'RE547F', 'RED8ACL1', 'RMX3300', 'RMX3301', 'ferrarri', 'ferrari'}
is_gt2pro = device in gt2pro_devices

force_sync_keys = (
    'ro.build.version.oplusrom',
    'ro.build.version.oplusrom.display',
    'ro.build.version.oplusrom.confidential',
    'ro.build.version.realmeui',
)


def read_lines(path: Path) -> tuple[list[str], str]:
    raw = path.read_bytes().decode('utf-8', errors='surrogateescape')
    eol = '\r\n' if '\r\n' in raw else '\n'
    return raw.splitlines(), eol


def write_lines(path: Path, lines: list[str], eol: str) -> None:
    content = eol.join(lines) + (eol if lines else '')
    path.write_bytes(content.encode('utf-8', errors='surrogateescape'))


def prop_kv(line: str) -> tuple[str, str] | None:
    stripped = line.strip()
    if not stripped or stripped.startswith('#') or stripped.startswith('import ') or '=' not in line:
        return None
    key, value = line.split('=', 1)
    key = key.strip()
    if not key or ' ' in key:
        return None
    return key, value


def remove_xml_features(xml_path: Path, names: set[str]) -> bool:
    if not names or not xml_path.is_file():
        return False
    original = xml_path.read_text(encoding='utf-8', errors='surrogateescape')
    updated = original
    for name in sorted(names):
        escaped = re.escape(name)
        pattern = re.compile(
            r'(<!--.*?-->)|[ \t]*<([A-Za-z0-9_.:-]+)\b[^>]*\bname\s*=\s*(["\'])' + escaped + r'\3[^>]*?(?:/>|>.*?</\2\s*>)[ \t]*\r?\n?',
            re.DOTALL,
        )
        updated = pattern.sub(lambda m: m.group(1) if m.group(1) is not None else '', updated)
    if updated != original:
        xml_path.write_text(updated, encoding='utf-8', errors='surrogateescape')
        return True
    return False


# 1. Remove orphaned app features whose APKs were debloated.
features_to_drop: set[str] = set()
aiwriter_exists = any(
    (images / part / 'app' / 'AIWriter').exists()
    for part in ('my_stock', 'my_product', 'product')
)
if not aiwriter_exists:
    features_to_drop.add('com.oplus.aiwriter.input_entrance_enabled')

aimemory_exists = any(
    (images / part / 'app' / 'AIMemory').exists()
    for part in ('my_stock', 'my_product', 'product')
)
if not keep_aimemory and not aimemory_exists:
    features_to_drop.add('com.oplus.aimemory.mind_map_enable')

if features_to_drop:
    for subdir in ('my_product/etc/extension', 'my_product/etc/permissions'):
        xml_dir = images / subdir
        if xml_dir.is_dir():
            for xml_file in sorted(xml_dir.glob('*.xml')):
                remove_xml_features(xml_file, features_to_drop)

# 2. On GT 2 Pro (RE547F family), remove phantom Pixelworks Iris X7 display features.
if is_gt2pro:
    iris_features = {'pixelworks_x7_enable', 'game_color_plus_iris_sdr2hdr_support'}
    for rel in (
        'my_product/etc/permissions/oplus.product.display_features.xml',
        'my_product/etc/permissions/oplus.product.feature_multimedia_unique.xml',
    ):
        remove_xml_features(images / rel, iris_features)

# 3. Sync forced Oplus ROM version keys from bruce/build.prop into my_product/build.prop
#    so stale base versions (e.g. V15.0.0) do not win under ro.* first-write-wins.
my_prod_prop = images / 'my_product' / 'build.prop'
bruce_prop = images / 'my_product' / 'etc' / 'bruce' / 'build.prop'
forced_vals: dict[str, str] = {}
if bruce_prop.is_file():
    b_lines, _ = read_lines(bruce_prop)
    for line in b_lines:
        kv = prop_kv(line)
        if kv and kv[0] in force_sync_keys and kv[1].strip():
            forced_vals[kv[0]] = kv[1].strip()

if my_prod_prop.is_file() and forced_vals:
    mp_lines, mp_eol = read_lines(my_prod_prop)
    changed = False
    for i, line in enumerate(mp_lines):
        kv = prop_kv(line)
        if kv and kv[0] in forced_vals and kv[1] != forced_vals[kv[0]]:
            mp_lines[i] = f'{kv[0]}={forced_vals[kv[0]]}'
            changed = True
    if changed:
        write_lines(my_prod_prop, mp_lines, mp_eol)

# 4. Comment phantom hardware and stale Find X leftovers on GT 2 Pro only.
if is_gt2pro:
    comment_always = {'ro.oplus.memc.support', 'ro.hardware.uwb_uci'}
    comment_exact = {
        'ro.vendor.dolby.model': 'PAFM00',
        'ro.vendor.dolby.device': 'OP46C3',
        'ro.oplus.system.camera.flashlight': 'com.oplus.motor.flashlight',
    }
    for rel in (
        'my_product/build.prop',
        'my_product/etc/bruce/build.prop',
        'vendor/build.prop',
    ):
        pf = images / rel
        if not pf.is_file():
            continue
        lines, eol = read_lines(pf)
        changed = False
        for i, line in enumerate(lines):
            kv = prop_kv(line)
            if not kv:
                continue
            k, v = kv
            if k in comment_always or (k in comment_exact and v.strip() == comment_exact[k]):
                lines[i] = '#' + line
                changed = True
        if changed:
            write_lines(pf, lines, eol)

# 5. Strip MediaTek camera helper leftover on Qualcomm bases while preserving other entries.
vendor_prop = images / 'vendor' / 'build.prop'
is_qcom = is_gt2pro or any((images / 'vendor' / 'bin').glob('init.kernel.post_boot-*.sh'))
if not is_qcom and vendor_prop.is_file():
    v_lines, _ = read_lines(vendor_prop)
    for line in v_lines:
        kv = prop_kv(line)
        if kv and kv[0] == 'ro.board.platform':
            plat = kv[1].strip().lower()
            if plat in {'taro', 'waipio', 'lahaina', 'kona', 'kalama', 'pineapple'} or plat.startswith('sm'):
                is_qcom = True
            break

if is_qcom:
    for rel in ('my_product/build.prop', 'my_stock/build.prop'):
        pf = images / rel
        if not pf.is_file():
            continue
        lines, eol = read_lines(pf)
        changed = False
        for i, line in enumerate(lines):
            kv = prop_kv(line)
            if not kv or kv[0] != 'ro.camera.privileged.3rdpartyApp':
                continue
            raw_val = kv[1]
            if 'com.mediatek.expert.mtkcamhelper' not in raw_val:
                continue
            trailing_semi = raw_val.endswith(';')
            parts = [p for p in raw_val.split(';') if p and p != 'com.mediatek.expert.mtkcamhelper']
            new_val = ';'.join(parts) + (';' if trailing_semi and parts else '')
            lines[i] = f'{kv[0]}={new_val}'
            changed = True
        if changed:
            write_lines(pf, lines, eol)

# 6. Deduplicate active property keys while preserving Android runtime precedence
#    (ro.* is first-write-wins; mutable properties are last-write-wins).
for rel in ('my_product/build.prop', 'vendor/build.prop'):
    pf = images / rel
    if not pf.is_file():
        continue
    lines, eol = read_lines(pf)
    seen_ro: set[str] = set()
    last_non_ro: dict[str, int] = {}
    for i, line in enumerate(lines):
        kv = prop_kv(line)
        if kv and not kv[0].startswith('ro.'):
            last_non_ro[kv[0]] = i
    out: list[str] = []
    changed = False
    for i, line in enumerate(lines):
        kv = prop_kv(line)
        if not kv:
            out.append(line)
            continue
        key = kv[0]
        if key.startswith('ro.'):
            if key in seen_ro:
                changed = True
                continue
            seen_ro.add(key)
            out.append(line)
        else:
            if last_non_ro[key] != i:
                changed = True
                continue
            out.append(line)
    if changed:
        write_lines(pf, out, eol)
PY
}

# Define color output function
error() {
    [[ -n "${PORT_LOG_FILE:-}" ]] && printf '[%s] [ERR] %s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$*" >> "${PORT_LOG_FILE}" 2>/dev/null
    if [ "$#" -eq 2 ]; then

        if [[ "$LANG" == zh_CN* ]]; then
            echo -e \[$(date +%m%d-%T)\] "\033[1;31m"$1"\033[0m"
        elif [[ "$LANG" == en* ]]; then
            echo -e \[$(date +%m%d-%T)\] "\033[1;31m"$2"\033[0m"
        else
            echo -e \[$(date +%m%d-%T)\] "\033[1;31m"$2"\033[0m"
        fi
    elif [ "$#" -eq 1 ]; then
        echo -e \[$(date +%m%d-%T)\] "\033[1;31m"$1"\033[0m"
    else
        echo "Usage: error <Chinese> <English>"
    fi
    return 1
}

yellow() {
    [[ -n "${PORT_LOG_FILE:-}" ]] && printf '[%s] [WARN] %s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$*" >> "${PORT_LOG_FILE}" 2>/dev/null
    if [ "$#" -eq 2 ]; then

        if [[ "$LANG" == zh_CN* ]]; then
            echo -e \[$(date +%m%d-%T)\] "\033[1;33m"$1"\033[0m"
        elif [[ "$LANG" == en* ]]; then
            echo -e \[$(date +%m%d-%T)\] "\033[1;33m"$2"\033[0m"
        else
            echo -e \[$(date +%m%d-%T)\] "\033[1;33m"$2"\033[0m"
        fi
    elif [ "$#" -eq 1 ]; then
        echo -e \[$(date +%m%d-%T)\] "\033[1;33m"$1"\033[0m"
    else
        echo "Usage: yellow <Chinese> <English>"
    fi
}

blue() {
    [[ -n "${PORT_LOG_FILE:-}" ]] && printf '[%s] [INFO] %s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$*" >> "${PORT_LOG_FILE}" 2>/dev/null
    if [ "$#" -eq 2 ]; then

        if [[ "$LANG" == zh_CN* ]]; then
            echo -e \[$(date +%m%d-%T)\] "\033[1;34m"$1"\033[0m"
        elif [[ "$LANG" == en* ]]; then
            echo -e \[$(date +%m%d-%T)\] "\033[1;34m"$2"\033[0m"
        else
            echo -e \[$(date +%m%d-%T)\] "\033[1;34m"$2"\033[0m"
        fi
    elif [ "$#" -eq 1 ]; then
        echo -e \[$(date +%m%d-%T)\] "\033[1;34m"$1"\033[0m"
    else
        echo "Usage: blue <Chinese> <English>"
    fi
}

green() {
    [[ -n "${PORT_LOG_FILE:-}" ]] && printf '[%s] [INFO] %s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$*" >> "${PORT_LOG_FILE}" 2>/dev/null
    if [ "$#" -eq 2 ]; then
        if [[ "$LANG" == zh_CN* ]]; then
            echo -e \[$(date +%m%d-%T)\] "\033[1;32m"$1"\033[0m"
        elif [[ "$LANG" == en* ]]; then
            echo -e \[$(date +%m%d-%T)\] "\033[1;32m"$2"\033[0m"
        else
            echo -e \[$(date +%m%d-%T)\] "\033[1;32m"$2"\033[0m"
        fi
    elif [ "$#" -eq 1 ]; then
        echo -e \[$(date +%m%d-%T)\] "\033[1;32m"$1"\033[0m"
    else
        echo "Usage: green <Chinese> <English>"
    fi
}

#Check for the existence of the requirements command, proceed if it exists, or abort otherwise.
exists() {
    command -v "$1" > /dev/null 2>&1
}

abort() {
    error "--> Missing $1 abort! please run ./setup.sh first"
    error "--> 命令 $1 缺失!请重新运行setup.sh"
    exit 1
}

check() {
    for b in "$@"; do
        exists "$b" || abort "$b"
    done
}

# Legacy single-smali patch entry point retained for device overrides that
# predate the apk_decode/apk_build backend wrappers.  It now validates every
# intermediate command and keeps the original APK until the rebuilt artifact
# has been aligned and signed successfully.
patch_smali() {
    local artifact_name="${1:-}"
    local smali_name="${2:-}"
    local search_pattern="${3:-}"
    local replacement_pattern="${4:-}"
    local mode="${5:-}"
    local target_file
    local target_name
    local folder_name
    local work
    local dex_file
    local smali_dir
    local target_smali
    local baksmali_command
    local smali_command

    [[ -n "${artifact_name}" && -n "${smali_name}" ]] || return 2
    target_file="$(find "${work_dir:-.}/build/portrom/images" -type f -name "${artifact_name}" -print -quit 2>/dev/null)"
    if [[ ! -f "${target_file}" ]]; then
        error "找不到 ${artifact_name}，请手动检查" "Failed to find ${artifact_name}; check it manually"
        return 1
    fi
    target_name="$(basename "${target_file}")"
    folder_name="${target_name%.*}"
    work="${work_dir:-.}/tmp/${folder_name}"
    rm -rf -- "${work}"
    mkdir -p "${work}" || return 1
    cp -p -- "${target_file}" "${work}/${target_name}" || return 1
    if [[ "${is_eu_rom:-false}" == true ]]; then
        smali_command="java -jar bin/apktool/smali-3.0.5.jar"
        baksmali_command="java -jar bin/apktool/baksmali-3.0.5.jar"
    else
        smali_command="java -jar bin/apktool/smali.jar"
        baksmali_command="java -jar bin/apktool/baksmali.jar"
    fi
    7z x -y "${work}/${target_name}" '*.dex' -o"${work}" >/dev/null || return 1
    shopt -s nullglob
    for dex_file in "${work}"/*.dex; do
        smali_dir="${dex_file%.dex}"
        "${baksmali_command%% *}" ${baksmali_command#* } d --api "${port_android_sdk:-35}" "${dex_file}" -o "${smali_dir}" >/dev/null 2>&1 || return 1
    done
    shopt -u nullglob
    target_smali="$(find "${work}" -type f -path "*/${smali_name}" -print -quit 2>/dev/null)"
    [[ -f "${target_smali}" ]] || { error "未找到 Smali 目标 ${smali_name}" "Smali target ${smali_name} not found"; return 1; }
    if [[ "${mode}" == regex ]]; then
        sed -i "/${search_pattern}/c\\${replacement_pattern}" "${target_smali}" || return 1
    else
        sed -i "s/${search_pattern}/${replacement_pattern}/g" "${target_smali}" || return 1
    fi
    for smali_dir in "${work}"/classes*; do
        [[ -d "${smali_dir}" ]] || continue
        "${smali_command%% *}" ${smali_command#* } a --api "${port_android_sdk:-35}" "${smali_dir}" -o "${smali_dir}.dex" >/dev/null 2>&1 || return 1
        (cd "${work}" && 7z d -y "${target_name}" "$(basename "${smali_dir}").dex" >/dev/null 2>&1 || true)
        (cd "${work}" && 7z a -y -mx0 -tzip "${target_name}" "$(basename "${smali_dir}").dex" >/dev/null 2>&1) || return 1
    done
    if [[ "${target_name}" == *.apk ]]; then
        zipalign -p -f 4 "${work}/${target_name}" "${target_file}.new" >/dev/null 2>&1 || return 1
        apksigner sign --key otatools/key/testkey.pk8 --cert otatools/key/testkey.x509.pem "${target_file}.new" >/dev/null 2>&1 || return 1
        apksigner verify "${target_file}.new" >/dev/null 2>&1 || return 1
        mv -f -- "${target_file}.new" "${target_file}" || return 1
    else
        cp -p -- "${work}/${target_name}" "${target_file}" || return 1
    fi
    return 0
}

shopt -s expand_aliases
if [[ "$OSTYPE" == "darwin"* ]]; then
    yellow "检测到Mac，设置alias" "macOS detected,setting alias"
    alias sed=gsed
    alias tr=gtr
    alias grep=ggrep
    alias du=gdu
    alias date=gdate
    alias stat=gstat
    alias find=gfind
fi

# Decode backend: apkeditor | apktool
APK_BACKEND="${APK_BACKEND:-apktool}"
# Optional per-artifact override rules (comma-separated).
# Example:
# APK_BACKEND_OVERRIDES="framework.jar=apktool,services.jar=apktool,SystemUI.apk=apkeditor"
APK_BACKEND_OVERRIDES="${APK_BACKEND_OVERRIDES:-}"
# Built-in safe defaults for APKs that often fail with apktool resource rebuild.
# User rules in APK_BACKEND_OVERRIDES take precedence.
APK_BACKEND_DEFAULT_OVERRIDES="${APK_BACKEND_DEFAULT_OVERRIDES:-OplusLauncher.apk=apkeditor,SystemUI.apk=apkeditor,Aod.apk=apkeditor,AIUnit.apk=apkeditor,HeyTapSpeechAssist.apk=apkeditor,OppoGallery2.apk=apkeditor,Battery.apk=apkeditor,Settings.apk=apkeditor}"

resolve_backend_for_artifact() {
    local default_backend
    default_backend="$(_port::lower "${1:-}")"
    local artifact="$2"
    local rules="${APK_BACKEND_OVERRIDES}"
    local default_rules="${APK_BACKEND_DEFAULT_OVERRIDES}"
    local rule=""

    [[ -z "${artifact}" ]] && { echo "${default_backend}"; return; }

    if [[ -n "${rules}" ]]; then
        IFS=',' read -r -a _backend_rules <<< "${rules}"
        for rule in "${_backend_rules[@]}"; do
            local key="${rule%%=*}"
            local val="${rule#*=}"
            [[ -z "${key}" || -z "${val}" ]] && continue
            if [[ "${artifact}" == "${key}" ]]; then
                _port::lower "${val}"
                return
            fi
        done
    fi

    if [[ -n "${default_rules}" ]]; then
        IFS=',' read -r -a _default_backend_rules <<< "${default_rules}"
        for rule in "${_default_backend_rules[@]}"; do
            local key="${rule%%=*}"
            local val="${rule#*=}"
            [[ -z "${key}" || -z "${val}" ]] && continue
            if [[ "${artifact}" == "${key}" ]]; then
                _port::lower "${val}"
                return
            fi
        done
    fi

    echo "${default_backend}"
}

normalize_decode_layout() {
    local decoded_dir="$1"
    # Keep decode tree clean for apktool build. Symlinks under smali/
    # can be recursively picked up by apktool and cause classes.dex overflow.
    # If old compatibility links exist, remove them.
    if [[ -d "${decoded_dir}/smali" ]]; then
        find "${decoded_dir}/smali" -maxdepth 1 -type l -name "classes*" -exec rm -f {} \;
    fi
}

get_smali_class_dirs() {
    local decoded_dir="$1"
    local classes_dir=""

    # APKEditor style
    for classes_dir in "${decoded_dir}"/smali/classes*; do
        [[ -d "${classes_dir}" ]] && printf '%s\n' "${classes_dir}"
    done

    # apktool primary smali dir
    if [[ -d "${decoded_dir}/smali" ]]; then
        printf '%s\n' "${decoded_dir}/smali"
    fi

    # apktool extra dex dirs
    for classes_dir in "${decoded_dir}"/smali_classes*; do
        [[ -d "${classes_dir}" ]] && printf '%s\n' "${classes_dir}"
    done | awk '!seen[$0]++'
}

_port::run_apkeditor() {
    if [[ "${PORT_VERBOSE:-false}" == "true" ]]; then
        java -jar "$@"
        return $?
    fi
    local log_file=""
    local rc=0
    log_file="$(mktemp "${TMPDIR:-/tmp}/apkeditor.XXXXXX")" || {
        java -jar "$@"
        return $?
    }
    java -jar "$@" >"${log_file}" 2>&1 || rc=$?
    if [[ ${rc} -ne 0 ]]; then
        local err_tail=""
        err_tail="$(tr '\r' '\n' < "${log_file}" | grep -Ev '^[[:space:]]*$|Encoding:[[:space:]]|^(\[?(DECOMPILE|BUILD)\]?[[:space:]]+)?(Decoding|Writing|Copying|Loading|Parsing|Adding|Packing|Compiling|Merging|Scanning|Reading)[[:space:]:]' | tail -n 80)"
        if [[ -n "${err_tail}" ]]; then
            printf '%s\n' "${err_tail}" >&2
        else
            tr '\r' '\n' < "${log_file}" | tail -n 40 >&2
        fi
        rm -f -- "${log_file}"
        return "${rc}"
    fi
    tr '\r' '\n' < "${log_file}" | awk '
        /^[[:space:]]*$/ { next }
        /Encoding:[[:space:]]/ { next }
        /^(\[?(DECOMPILE|BUILD)\]?[[:space:]]+)?(Decoding|Writing|Copying|Loading|Parsing|Adding|Packing|Compiling|Merging|Scanning|Reading)[[:space:]:]/ { next }
        /^[[:space:]]*[0-9]+([.][0-9]+)?%([[:space:]]|$)/ { next }
        /^[[:space:]]*\[[=#>.* -]+\]/ { next }
        { print }
    '
    rm -f -- "${log_file}"
    return 0
}

apk_decode() {
    local input_file="$1"
    local output_dir="$2"
    shift 2
    local backend=""
    local artifact=""
    local args=()

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --backend)
                backend="$(_port::lower "${2:-}")"
                shift 2
                ;;
            --artifact)
                artifact="$2"
                shift 2
                ;;
            *)
                args+=("$1")
                shift
                ;;
        esac
    done

    if [[ -z "${backend}" ]]; then
        backend="$(resolve_backend_for_artifact "${APK_BACKEND:-apktool}" "${artifact}")"
    fi

    case "${backend}" in
        apktool)
            local apktool_args=()
            local i=0
            while [[ ${i} -lt ${#args[@]} ]]; do
                case "${args[i]}" in
                    -framework)
                        # Skip value after -framework as well.
                        ((i+=2))
                        continue
                        ;;
                    -p)
                        # apktool supports -p; keep pair
                        apktool_args+=("${args[i]}")
                        if [[ $((i + 1)) -lt ${#args[@]} ]]; then
                            apktool_args+=("${args[i+1]}")
                        fi
                        ((i+=2))
                        continue
                        ;;
                    -no-dex-debug)
                        apktool_args+=(--no-debug-info)
                        ((i+=1))
                        continue
                        ;;
                    *)
                        apktool_args+=("${args[i]}")
                        ((i+=1))
                        ;;
                esac
            done
            java -jar bin/apktool/apktool.jar d -f "${input_file}" -o "${output_dir}" "${apktool_args[@]}" || return 1
            ;;
        apkeditor|*)
            _port::run_apkeditor bin/apktool/APKEditor.jar d -f -i "${input_file}" -o "${output_dir}" "${args[@]}" || return 1
            ;;
    esac

    normalize_decode_layout "${output_dir}"
}

_port::purge_stale_oat() {
    local target_file="$1"
    [[ -n "${target_file}" ]] || return 0
    local target_dir oat_dir base_name stem
    target_dir="$(dirname -- "${target_file}")"
    oat_dir="${target_dir}/oat"
    base_name="$(basename -- "${target_file}")"
    stem="${base_name%.*}"

    if [[ -d "${oat_dir}" ]]; then
        if [[ "${base_name}" == *.apk ]]; then
            local other_apk
            other_apk="$(find "${target_dir}" -maxdepth 1 -type f -name '*.apk' ! -name "${base_name}" -print -quit 2>/dev/null)"
            if [[ -z "${other_apk}" ]]; then
                rm -rf -- "${oat_dir}"
                return 0
            fi
        fi

        find "${oat_dir}" -type f -name "${stem}.*" -delete 2>/dev/null || true
        find "${oat_dir}" -depth -type d -empty -delete 2>/dev/null || true
    fi

    if [[ "${base_name}" == *.jar ]]; then
        local abi_dir
        for abi_dir in "${target_dir}" "${target_dir}/arm64" "${target_dir}/arm"; do
            [[ -d "${abi_dir}" ]] || continue
            find "${abi_dir}" -maxdepth 1 \( -type f -o -type l \) -name "boot-${stem}.*" -delete 2>/dev/null || true
        done
    fi
}

_port::install_patched_artifact() {
    local mode="$1"
    local src="$2"
    local dst="$3"
    case "${mode}" in
        move) mv -f -- "${src}" "${dst}" || return 1 ;;
        copy|*) cp -p -- "${src}" "${dst}" || return 1 ;;
    esac
    _port::purge_stale_oat "${dst}"
}

apk_build() {
    local input_dir="$1"
    local output_file="$2"
    shift 2
    local backend=""
    local artifact=""
    local args=()

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --backend)
                backend="$(_port::lower "${2:-}")"
                shift 2
                ;;
            --artifact)
                artifact="$2"
                shift 2
                ;;
            *)
                args+=("$1")
                shift
                ;;
        esac
    done

    if [[ -z "${backend}" ]]; then
        backend="$(resolve_backend_for_artifact "${APK_BACKEND:-apktool}" "${artifact}")"
    fi

    case "${backend}" in
        apktool)
            local apktool_args=()
            local i=0
            while [[ ${i} -lt ${#args[@]} ]]; do
                case "${args[i]}" in
                    -framework)
                        # APKEditor-only option; apktool backend ignores it.
                        ((i+=2))
                        continue
                        ;;

                    *)
                        apktool_args+=("${args[i]}")
                        ((i+=1))
                        ;;
                esac
            done
            java -jar bin/apktool/apktool.jar b -f "${input_dir}" -o "${output_file}" "${apktool_args[@]}" || return 1
            ;;
        apkeditor|*)
            _port::run_apkeditor bin/apktool/APKEditor.jar b -f -i "${input_dir}" -o "${output_file}" "${args[@]}" || return 1
            ;;
    esac

    if [[ "${output_file}" == */build/portrom/images/* || "${output_file}" == build/portrom/images/* ]]; then
        _port::purge_stale_oat "${output_file}"
    fi
}



extract_partition() {
    local part_img="$1"
    local part_name
    part_name="$(basename "${part_img}")"
    local target_dir="$2"
    if [[ ! -f "${part_img}" ]]; then
        error "找不到分区镜像 ${part_img}" "Partition image ${part_img} is missing."
        return 1
    fi
    local img_type
    img_type="$("${tools_dir}/gettype" -i "${part_img}")"
    if [[ "${img_type}" == "ext" ]]; then
        blue "[ext] 正在分解${part_name}" "[ext] Extracing ${part_name} "
        python3 bin/imgextractor/imgextractor.py "${part_img}" "${target_dir}" || { error "分解 ${part_name} 失败" "Extracting ${part_name} failed."; return 1; }
        green "[ext]分解[${part_name}] 完成" "[ext] ${part_name} extracted."
        rm -rf -- "${part_img}"
    elif [[ "${img_type}" == "erofs" ]]; then
        blue "[erofs] 正在分解${part_name} " "[erofs] Extracing ${part_name} "
        extract.erofs -x -i "${part_img}" -o "${target_dir}" > /dev/null 2>&1 || { error "分解 ${part_name} 失败" "Extracting ${part_name} failed."; return 1; }
        green "[erofs] 分解[${part_name}] 完成" "[erofs] ${part_name} extracted."
        rm -rf -- "${part_img}"
    else
        error "无法识别img文件类型，请检查" "Unable to handle img, exit."
        return 1
    fi
}

_port::extract_baserom_part() {
    local part="$1"
    local base_images="${work_dir}/build/baserom/images"
    if [[ -d "${base_images}/${part}" ]]; then
        if [[ -f "${base_images}/${part}/.unpacked.done" ]]; then
            yellow "跳过已完成的底包分区 [${part}]" "Skipping completed BASEROM partition [${part}]"
            return 0
        fi
        yellow "发现上次未完成的底包分区 [${part}]，正在清理" "Removing incomplete BASEROM partition [${part}]"
        rm -rf -- "${base_images}/${part}"
    fi
    if [[ ! -s "${base_images}/${part}.img" ]]; then
        error "底包缺少必需分区 ${part}.img" "BASEROM is missing required ${part}.img"
        return 1
    fi
    extract_partition "${base_images}/${part}.img" "${base_images}" || return 1
    if [[ -d "${base_images}/${part}" ]]; then
        : > "${base_images}/${part}/.unpacked.done"
    fi
}

_port::extract_baserom_to_port_part() {
    local image="$1"
    local base_images="${work_dir}/build/baserom/images"
    local port_images="${work_dir}/build/portrom/images"
    if [[ -f "${base_images}/${image}.img" ]]; then
        mv -f -- "${base_images}/${image}.img" "${port_images}/${image}.img" || return 1
    fi
    if [[ -d "${port_images}/${image}" && -f "${port_images}/${image}/.unpacked.done" ]]; then
        yellow "跳过已完成的底包分区 [${image}]" "Skipping completed BASEROM partition [${image}]"
        return 0
    fi
    if [[ ! -f "${port_images}/${image}.img" ]]; then
        return 0
    fi
    [[ -d "${port_images}/${image}" ]] && rm -rf -- "${port_images}/${image}"
    extract_partition "${port_images}/${image}.img" "${port_images}/" || return 1
    if [[ -d "${port_images}/${image}" ]]; then
        : > "${port_images}/${image}/.unpacked.done"
    fi
}

_port::extract_portrom_part() {
    local part="$1"
    local port_images="${work_dir}/build/portrom/images"
    local base_images="${work_dir}/build/baserom/images"
    if [[ -d "${port_images}/${part}" && ! -f "${port_images}/${part}/.unpacked.done" ]]; then
        yellow "发现上次未完成的分区目录 [${part}]，正在清理" "Removing incomplete partition directory [${part}]"
        rm -rf -- "${port_images}/${part}"
    fi
    if [[ ! -d "${port_images}/${part}" || ! -f "${port_images}/${part}/.unpacked.done" ]]; then
        if [[ ! -s "${port_images}/${part}.img" ]]; then
            if [[ "${part}" == my_preload || "${part}" == my_company || "${part}" == system_dlkm || "${part}" == vendor_dlkm || "${part}" == odm_dlkm ]]; then
                blue "移植包未提供可选分区 [${part}]，留给打包阶段处理" "Optional partition [${part}] absent; packing stage will handle it"
                return 0
            fi
            error "移植包缺少必需分区镜像 [${part}.img]" "PORTROM is missing required partition image [${part}.img]"
            return 1
        fi
        blue "提取 [${part}] 分区..." "Extracting [${part}]"
        extract_partition "${port_images}/${part}.img" "${port_images}/" || return 1
        : > "${port_images}/${part}/.unpacked.done"
        rm -f -- "${base_images}/${part}.img"
    else
        yellow "跳过从PORTORM提取分区[${part}]" "Skip extracting [${part}] from PORTROM"
    fi
}

_port::extract_baserom_worker() {
    local part="$1"
    case "${part}" in
        system|product|system_ext|my_product|my_manifest)
            _port::extract_baserom_part "${part}"
            ;;
        vendor|odm|my_company|my_preload|system_dlkm|vendor_dlkm|my_engineering)
            _port::extract_baserom_to_port_part "${part}"
            ;;
        *)
            error "未知底包分区: ${part}" "Unknown BASEROM partition: ${part}"
            return 1
            ;;
    esac
}

disable_avb_verify() {
    fstab=$(find $1 -name "fstab*")
    if [[ $fstab == "" ]];then
        error "未找到 fstab 文件！" "No fstab found!"
        sleep 5
    else
        blue "禁用 AVB 验证中..." "Disabling AVB verfication...."
        local prop_bin=""
        if prop_bin="$(_port::resolve_rust_bin prop-tool)" || prop_bin="$(_port::resolve_rust_bin coloros-tools)"; then
            local extra_flags=(--disable-avb)
            [[ "${pack_type}" == "EXT" ]] && extra_flags+=(--remove-erofs)
            for file in $fstab; do
                if [[ "${prop_bin}" == *coloros-tools* ]]; then
                    "${prop_bin}" prop-tool clean-fstab --fstab "$file" "${extra_flags[@]}"
                else
                    "${prop_bin}" clean-fstab --fstab "$file" "${extra_flags[@]}"
                fi
            done
        else
            for file in $fstab; do
                sed -i 's/,avb.*system//g' $file
                sed -i 's/,avb,/,/g' $file
                sed -i 's/,avb=.*a,/,/g' $file
                sed -i 's/,avb_keys.*key//g' $file
                if [[ "${pack_type}" == "EXT" ]];then
                    sed -i "/erofs/d" $file
                fi
            done
        fi
        blue "AVB 验证禁用完成" "AVB verification disabled successfully"
    fi
}
spoof_bootimg() {
    bootimg=$1
    mkdir -p ${work_dir}/tmp/boot_official
    cp $bootimg ${work_dir}/tmp/boot_official/boot.img
    pushd "${work_dir}/tmp/boot_official" || return 1
    magiskboot unpack -h ${work_dir}/tmp/boot_official/boot.img > /dev/null 2>&1
    sed -i '/^cmdline=/ s/$/ androidboot.vbmeta.device_state=unlocked/' header
    magiskboot repack ${work_dir}/tmp/boot_official/boot.img  ${work_dir}/tmp/boot_official/new-boot.img
    popd
    cp ${work_dir}/tmp/boot_official/new-boot.img $bootimg
}



patch_kernel() {
    kernel_file=$1
    dtb_file=$2
    bootimg_name=$3
    echo ">> patch_kernel() started ..."
    local tmp_dir="${work_dir}/tmp/patch"
    mkdir -p "${tmp_dir}" || { error "无法创建临时目录 ${tmp_dir}"; exit 1; }
    cd "${tmp_dir}" || { error "无法进入 ${tmp_dir}"; exit 1; }

    #############################
    ### 1. Patch boot.img ###
    blue "查找 boot.img" "Looking under ${work_dir}/build/baserom/"
    local bootimg
    bootimg=$(find "${work_dir}/build/baserom/" -name boot.img | head -n 1)
    if [[ -z "$bootimg" ]]; then
        error "未找到 boot.img"
        exit 1
    fi
    cp "$bootimg" boot.img

    blue "解包 boot.img" "调用 magiskboot unpack"
    if ! magiskboot unpack -h boot.img > /dev/null 2>&1; then
        error "解包 boot.img 失败"
        exit 1
    fi

    # Handle ramdisk.cpio (when present).
    if [ -f ramdisk.cpio ]; then
        local comp
        comp=$(magiskboot decompress ramdisk.cpio | grep -v 'raw' | sed -n 's;.*\[\(.*\)\];\1;p')
        if [ -n "$comp" ]; then
            mv -f ramdisk.cpio ramdisk.cpio."$comp"
            if ! magiskboot decompress ramdisk.cpio."$comp" ramdisk.cpio > /dev/null 2>&1 && $comp --help > /dev/null 2>&1; then
                $comp -dc ramdisk.cpio."$comp" > ramdisk.cpio
            fi
        fi
        mkdir -p ramdisk
        chmod 755 ramdisk
        cd ramdisk || { error "无法进入 ramdisk 目录"; exit 1; }
        EXTRACT_UNSAFE_SYMLINKS=1 cpio -d -F ../ramdisk.cpio -i > /dev/null 2>&1
        cd .. || return 1
    fi

    # Disable AVB verification.
    disable_avb_verify "${tmp_dir}/"

    # Replace the kernel image.
    blue "替换 kernel" "复制新内核文件到临时目录"
    cp -f "$kernel_file" "${tmp_dir}/kernel"

    # Replace the dtb when one was unpacked (Android 10 and earlier).
    if [[ -f dtb ]] && [[ -n $dtb_file ]]; then
        blue "检测到 dtb 文件" "替换 boot.img 中的 dtb 文件"
        cp -f "$dtb_file" "${tmp_dir}/dtb"
    fi

    # Check the ramdisk for fstab files (fstab.qcom, fstab.default, fstab.emmc).
    if [ -d ramdisk ]; then
        for f in fstab.qcom fstab.default fstab.emmc; do
            if [ -f "ramdisk/${f}" ]; then
                yellow "检测到" "${tmp_dir}/ramdisk/${f} 存在，无需额外处理"
                if [[ $convert_to_aonly == true ]];then
                    yellow "修改${f}转为A-only"
                    sed -i "/,slotselect/d" ramdisk/${f}
                fi
            fi
        done
    fi

    # Repack the ramdisk (when present).
    if [ -d ramdisk ]; then
        cd ramdisk || { error "无法进入 ramdisk 目录"; exit 1; }
        find . | sed 1d | cpio -H newc -R 0:0 -o -F ../ramdisk_new.cpio > /dev/null 2>&1
        cd .. || return 1
        if [ -n "$comp" ]; then
            if ! magiskboot compress=$comp ramdisk_new.cpio > /dev/null 2>&1 && $comp --help > /dev/null 2>&1; then
                $comp -9c ramdisk_new.cpio > ramdisk.cpio."$comp"
            fi
        fi
        local ramdisk_file
        ramdisk_file=$(ls ramdisk_new.cpio* | tail -n1)
        [ -n "$ramdisk_file" ] && cp -f "$ramdisk_file" ramdisk.cpio
    fi

    # Set repack flags based on the compression tool.
    local nocompflag=""
    case $comp in
        cpio) nocompflag="-n" ;;
    esac

    blue "重打包 boot.img" "生成新 boot 镜像"
    if ! magiskboot repack $nocompflag boot.img "${work_dir}/devices/${base_product_device}/${bootimg_name}"; then
        error "重打包 boot.img 失败"
        exit 1
    fi

    #############################
    ### 2. Patch vendor_boot.img (only when replacing dtb) ###
    local vendor_boot=""
    if [[ -n "${dtb_file:-}" && -f "${dtb_file}" ]]; then
        vendor_boot=$(find "${work_dir}/build/baserom/" -name vendor_boot.img | head -n 1)
    fi
    if [ -n "$vendor_boot" ]; then
        blue "检测到 vendor_boot.img 开始处理 vendor_boot 镜像" "vendor_boot detected, patching..."
        vendor_boot_tmp=$tmp_dir/vendor_boot_tmp
        mkdir -p $vendor_boot_tmp || { error "无法创建 vendor_tmp 目录"; exit 1; }
        cp "$vendor_boot" $vendor_boot_tmp/vendor_boot.img
        cd "$vendor_boot_tmp" || return 1
        if ! magiskboot unpack -h vendor_boot.img > /dev/null 2>&1; then
            error "解包 vendor_boot.img 失败"
            exit 1
        fi

        # Handle vendor_boot's ramdisk.cpio (when present).
        if [ -f ramdisk.cpio ]; then
            local vcomp
            vcomp=$(magiskboot decompress ramdisk.cpio | grep -v 'raw' | sed -n 's;.*\[\(.*\)\];\1;p')
            if [ -n "$vcomp" ]; then
                mv -f ramdisk.cpio ramdisk.cpio."$vcomp"
                if ! magiskboot decompress ramdisk.cpio."$vcomp" ramdisk.cpio > /dev/null 2>&1 && $vcomp --help > /dev/null 2>&1; then
                    $vcomp -dc ramdisk.cpio."$vcomp" > ramdisk.cpio
                fi
            fi
            mkdir -p ramdisk
            chmod 755 ramdisk
            cd ramdisk || { error "无法进入 vendor ramdisk 目录"; exit 1; }
            EXTRACT_UNSAFE_SYMLINKS=1 cpio -d -F ../ramdisk.cpio -i > /dev/null 2>&1
            cd .. || return 1
        fi

        # Replace the dtb inside vendor_boot (when present).
        if [ -f dtb ] && [[ -n "${dtb_file:-}" && -f "${dtb_file}" ]]; then
            blue "替换 dtb 文件" "Replacing dtb"
            cp -f "$dtb_file" "${vendor_boot_tmp}/dtb"
        fi

        # Check the vendor_boot ramdisk for fstab files.
        if [ -d ramdisk ]; then
            for f in fstab.qcom fstab.default fstab.emmc; do
                if [ -f "ramdisk/${f}" ]; then
                    yellow "检测到" "${vendor_boot_tmp}/ramdisk/${f} 存在，无需额外处理"
                fi
            done
        fi

        # Repack vendor_boot's ramdisk (when present).
        if [ -d ramdisk ]; then
            cd ramdisk || { error "无法进入 vendor ramdisk 目录"; exit 1; }
            find . | sed 1d | cpio -H newc -R 0:0 -o -F ../ramdisk_new.cpio > /dev/null 2>&1
            cd .. || return 1
            if [ -n "$vcomp" ]; then
                if ! magiskboot compress=$vcomp ramdisk_new.cpio > /dev/null 2>&1 && $vcomp --help > /dev/null 2>&1; then
                    $vcomp -9c ramdisk_new.cpio > ramdisk.cpio."$vcomp"
                fi
            fi
            local vramdisk
            vramdisk=$(ls ramdisk_new.cpio* | tail -n1)
            [ -n "$vramdisk" ] && cp -f "$vramdisk" ramdisk.cpio
        fi

        local v_nocompflag=""
        case $vcomp in
            cpio) v_nocompflag="-n" ;;
        esac
        blue "重打包 vendor_boot.img" "Repacking vendor_boot.img"
        if ! magiskboot repack $v_nocompflag vendor_boot.img "${work_dir}/devices/${base_product_device}/vendor_boot.img" > /dev/null 2>&1; then
            error "重打包 vendor_boot.img 失败"
            exit 1
        fi

        # (vendor_tmp removal intentionally skipped for resume.)
    else
        blue "未检测到 vendor_boot.img 仅处理 boot.img"
    fi

    # Clean up the temporary directory.
    cd "${work_dir}" || exit 1
    #rm -rf "${tmp_dir}"
    blue "patch_kernel() 处理完成" "patching done"
}

add_feature() {
    feature=$1
    file=$2
    local port_etc="${work_dir}/build/portrom/images/my_product/etc"
    local rc=127
    if [[ -f "${file}" ]]; then
        run_xml_tool add-features --file "${file}" --scan-dir "${port_etc}" --feature "${feature}"
        rc=$?
        if [[ ${rc} -ne 127 ]]; then
            return "${rc}"
        fi
    fi
    parent_node=$(xmlstarlet sel -t -m "/*" -v "name()" "$file")
    feature_node=$(xmlstarlet sel -t -m "/*/*" -v "name()" -n "$file" | head -n 1)
    found=0
    while IFS= read -r -d '' xml; do
        if grep -nq "$feature" "$xml" ; then
            blue "功能${feature}已存在，跳过" "Feature $feature already exists, skipping..."
            found=1
        fi
    done < <(find "${work_dir}/build/portrom/images/my_product/etc/" -type f -name "*.xml" -print0)
    if [[ $found == 0 ]] ; then
        blue "添加功能: $feature" "Adding feature $feature"
        sed -i "/<\/$parent_node>/i\\\t\\<$feature_node name=\"$feature\"\/>" "$file"
    fi
}

add_feature_v2() {
    type=$1
    shift # drop the type; the rest are feature entries

    local port_etc="${work_dir}/build/portrom/images/my_product/etc"
    local rc=127
    if [[ $# -gt 0 ]]; then
        run_xml_tool add-features --port-dir "${port_etc}" --type "${type}" "$@"
        rc=$?
        if [[ ${rc} -ne 127 ]]; then
            return "${rc}"
        fi
    fi

    case "$type" in
        oplus_feature)
            dir="${work_dir}/build/portrom/images/my_product/etc/extension"
            base_file="com.oplus.oplus-feature"
            root_tag="oplus-config"
            node_tag="oplus-feature"
            attr_prefix='name='
            ;;
        app_feature)
            dir="${work_dir}/build/portrom/images/my_product/etc/extension"
            base_file="com.oplus.app-features"
            root_tag="extend_features"
            node_tag="app_feature"
            attr_prefix='name=' # args are appended later
            ;;
        permission_feature)
            dir="${work_dir}/build/portrom/images/my_product/etc/permissions"
            base_file="com.oplus.android-features"
            root_tag="permissions"
            node_tag="feature"
            attr_prefix='name='
            ;;
        permission_oplus_feature)
            dir="${work_dir}/build/portrom/images/my_product/etc/permissions"
            base_file="oplus.feature-android"
            root_tag="oplus-config"
            node_tag="oplus-feature"
            attr_prefix='name='
            ;;
        *)
            echo "Invalid feature type: $type"
            return 1
            ;;
    esac

    output_file="$dir/${base_file}-ext-bruce.xml"
    mkdir -p "$dir"

    # Create the file when it does not exist.
    if [[ ! -f "$output_file" ]]; then
        echo "Creating new file: $output_file"
        cat > "$output_file" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<$root_tag>
</$root_tag>
EOF
    fi

    for entry in "$@"; do
    # Split entry into feature, comment, and extra attributes.
    IFS='^' read -r feature comment extra <<< "$entry"

    # Default comment is empty.
    [[ "$feature" == "$comment" ]] && comment=""

    # Default extra is empty.
    [[ -z "$extra" ]] && extra=""

found=0
for xml in $(find ${work_dir}/build/portrom/images/my_product/etc/ -type f -name "*.xml"); do
	if grep -n "$feature" "$xml" | grep -vq "<!--"; then
           blue "功能${feature}已存在，跳过" "Feature $feature already exists, skipping..."
           found=1
           break
    fi
done

    if [[ $found == 0 ]]; then
        blue "✅ 添加 feature: $feature" "✅ feature: $feature Added."

        # Build the attribute string.
        if [[ "$type" == "app_feature" ]]; then
            attrs="name=\"$feature\""
            [[ -n "$extra" ]] && attrs="$attrs $extra"
        else
            attrs="name=\"$feature\""
            [[ -n "$extra" ]] && attrs="$attrs $extra"
        fi

        # Write the comment.
        if [[ -n "$comment" ]]; then
            sed -i "/<\/$root_tag>/i\\\    <!-- $comment -->" "$output_file"
        fi
        # Write the feature node.
        sed -i "/<\/$root_tag>/i\\\    <$node_tag $attrs\/>" "$output_file"
    fi
done
}

remove_feature() {
    feature=$1
    force=$2  # optional second argument, may be "force"

    local port_etc="${work_dir}/build/portrom/images/my_product/etc"
    local base_etc="${work_dir}/build/baserom/images/my_product/etc"
    local rc=127
    if [[ "$force" == "force" ]]; then
        run_xml_tool remove-features --port-dir "${port_etc}" --force --feature "${feature}"
        rc=$?
    else
        run_xml_tool remove-features --port-dir "${port_etc}" --base-dir "${base_etc}" --feature "${feature}"
        rc=$?
    fi
    if [[ ${rc} -ne 127 ]]; then
        return "${rc}"
    fi

    if [[ "$force" == "force" ]]; then
        blue "强制删除模式开启：忽略原机检测，直接删除 $feature"
    else
        # Non-force mode checks the base ROM first.
        for file in $(find ${work_dir}/build/baserom/images/my_product/etc/ -type f -name "*.xml"); do
            if grep -nq "<!--.*$feature.*-->" "$file"; then
                blue "原机有该feature：$feature，但已被注释，继续删除" "Deleting $feature from $(basename $file) as it is commented out..."
            elif grep -nq "$feature" "$file"; then
                blue "原机有该feature：$feature，跳过删除" "Skip deleting $feature from $(basename $file)..."
                return
            fi
        done
    fi

    # Force or not, delete the feature from the port ROM here.
    for file in $(find ${work_dir}/build/portrom/images/my_product/etc/ -type f -name "*.xml"); do
        if grep -nq "$feature" "$file"; then
            sed -i "/$feature/d" "$file"
            blue "已删除 $feature 于 $(basename $file)"
        fi
    done
}




add_prop_v2(){
    prop=$1
    value=$2
    bruce_prop="${work_dir}/build/portrom/images/my_product/etc/bruce/build.prop"
    portrom_prop="${work_dir}/build/portrom/images/my_product/build.prop"

    local rc=127
    run_prop_tool batch --file "$portrom_prop" --bruce-file "$bruce_prop" --set "${prop}=${value}"
    rc=$?
    if [[ ${rc} -ne 127 ]]; then
        return "${rc}"
    fi

    # Add to bruce_prop only when neither file has the prop; the key-exists
    # check keeps a resumed run from appending duplicate lines.
    if ! grep -q "^${prop}=" "$bruce_prop" && ! grep -q "^${prop}=" "$portrom_prop"; then
        blue "添加prop: $prop=$value" "Adding prop: $prop=$value"
        echo "$prop=$value" >> "$bruce_prop"
        return
    fi

    # Replace the prop in bruce_prop (when present).
    if grep -q "^${prop}=" "$bruce_prop"; then
        blue "修改prop（bruce）: $prop=$value" "Editing prop (bruce): $prop=$value"
        sed -i "s|^${prop}=.*|${prop}=${value}|" "$bruce_prop"
    fi

    # Replace the prop in portrom_prop (when present).
    if grep -q "^${prop}=" "$portrom_prop"; then
        blue "修改prop（portrom）: $prop=$value" "Editing prop (portrom): $prop=$value"
        sed -i "s|^${prop}=.*|${prop}=${value}|" "$portrom_prop"
    fi
}

remove_prop_v2() {
    prop="${1}"
    force="${2}"
    local bruce_prop="${work_dir}/build/portrom/images/my_product/etc/bruce/build.prop"
    local portrom_prop="${work_dir}/build/portrom/images/my_product/build.prop"
    local base_prop="${work_dir}/build/baserom/images/my_product/build.prop"

    local force_args=(--base "$base_prop")
    [[ -n "${force}" ]] && force_args+=(--force)
    local rc=127
    run_prop_tool batch --file "$portrom_prop" --bruce-file "$bruce_prop" --comment "${prop}" "${force_args[@]}"
    rc=$?
    if [[ ${rc} -ne 127 ]]; then
        return "${rc}"
    fi

    escaped_prop=$(echo "${prop}" | sed 's/\./\\./g')

    if [[ -n ${force} ]]; then
        blue "强制删除prop: ${prop}" "Force remove prop: ${prop}"
        # Match the full prop name or a prefixed variant (dot, underscore,
        # wildcard suffix). Regex ^ro\.panel\.pad([=_\.].*|$) covers
        # ro.panel.pad= / ro.panel.pad_xxx / ro.panel.pad.xxx.
        sed -i -E "/^(${escaped_prop}([=_\.].*)?$)/s/^/#/" ${work_dir}/build/portrom/images/my_product/etc/bruce/build.prop
        sed -i -E "/^(${escaped_prop}([=_\.].*)?$)/s/^/#/" ${work_dir}/build/portrom/images/my_product/build.prop
    else
        # Check whether the base ROM has the prop (full name or prefix).
        if ! grep -q -E "^(${escaped_prop}([=_\.].*)?$)" ${work_dir}/build/baserom/images/my_product/build.prop; then
            blue "删除prop: ${prop}" "Remove prop: ${prop}"
            sed -i -E "/^(${escaped_prop}([=_\.].*)?$)/s/^/#/" ${work_dir}/build/portrom/images/my_product/etc/bruce/build.prop
        else
            blue "原机存在该prop：${prop}，保留" "Keep prop (exists in base): ${prop}"
        fi
    fi
}
prepare_base_prop() {
    source_build_prop="${work_dir}/build/baserom/images/my_product/build.prop"
    target_build_prop="${work_dir}/build/portrom/images/my_product/build.prop"
    bruce_prop="${work_dir}/build/portrom/images/my_product/etc/bruce/build.prop"

    mkdir -p "$(dirname "$target_build_prop")"
    mkdir -p "$(dirname "$bruce_prop")"

    # Back up the current port ROM build.prop.
    [[ ! -d tmp ]] && mkdir tmp

    cp -f "$target_build_prop" tmp/build.prop.portrom.bak

    # Overwrite the port ROM build.prop with the base ROM's.
    cp -f "$source_build_prop" "$target_build_prop"

    # Reset bruce.build.prop.
    echo "# Properties added by the port" > "$bruce_prop"

    # Add the import line to the new build.prop (avoiding duplicates).
    if ! grep -q "^import /mnt/vendor/my_product/etc/bruce/build.prop" "$target_build_prop"; then
        echo "" >> "$target_build_prop"
        echo "import /mnt/vendor/my_product/etc/bruce/build.prop" >> "$target_build_prop"
    fi
}

add_prop_from_port() {
    base_build_prop="${work_dir}/build/baserom/images/my_product/build.prop"
    old_portrom_prop="${work_dir}/tmp/build.prop.portrom.bak"
    target_build_prop="${work_dir}/build/portrom/images/my_product/build.prop"
    bruce_prop="${work_dir}/build/portrom/images/my_product/etc/bruce/build.prop"

    local rc=127
    run_prop_tool merge --base "$base_build_prop" --port "$old_portrom_prop" --output "$target_build_prop" --bruce-output "$bruce_prop"
    rc=$?
    if [[ ${rc} -ne 127 ]]; then
        return "${rc}"
    fi

    # Properties that are always forced through.
    force_keys=(
        ro.build.version.oplusrom
        ro.build.version.oplusrom.display
        ro.build.version.oplusrom.confidential
        ro.build.version.realmeui
    )

    # Work through a temporary file.
    temp_file=$(mktemp)

    # Handle ordinary props.
    while IFS='=' read -r key value; do
        [[ -z "$key" || "$key" =~ ^# ]] && continue

        # Skip force-added props (handled below).
        if [[ " ${force_keys[*]} " == *" $key "* ]]; then
            continue
        fi

        if ! awk -F'=' -v property="$key" '$1 == property { found = 1; exit } END { exit !found }' "$base_build_prop"; then
            # Deduplicate repeated port keys (latest definition wins cleanly).
            sed -i "\|^${key}=|d" "$temp_file" 2>/dev/null
            echo "$key=$value" >> "$temp_file"
            blue "新增: $key=$value" "Added: $key=$value"
        fi
    done < "$old_portrom_prop"

    # Handle force-added props.
    for key in "${force_keys[@]}"; do
        # Read the value safely (strip newlines).
        value=$(grep -m1 "^${key}=" "$old_portrom_prop" | awk -F'=' '{print $2}' | tr -d '\n\r')

        if [[ -n "$value" ]]; then
            # Remove any pre-existing value.
            sed -i "/^${key}=/d" "$temp_file" 2>/dev/null
            echo "$key=$value" >> "$temp_file"
            blue "强制更新属性: $key=$value" "Force update: $key=$value"
        fi
    done

    # Append to the final file.
    cat "$temp_file" >> "$bruce_prop"
    rm -f "$temp_file"
}

smali_wrapper() {
    source_dr=$(realpath $1)
    source_apk=$(realpath $2)
    if [[ $is_eu_rom == "true" ]]; then
       SMALI_COMMAND="java -jar bin/apktool/smali-3.0.5.jar"
       BAKSMALI_COMMAND="java -jar bin/apktool/baksmali-3.0.5.jar"
    else
       SMALI_COMMAND="java -jar bin/apktool/smali.jar"
       BAKSMALI_COMMAND="java -jar bin/apktool/baksmali.jar"
    fi

    for classes_folder in $(find $source_dr -maxdepth 1 -type d -name "classes*");do
        classes=$(basename $classes_folder)
        ${SMALI_COMMAND} a --api ${port_android_sdk} $source_dr/${classes} -o $source_dr/${classes}.dex || error " Smaling 失败" "Smaling failed"
    done

    pushd $source_dr >/dev/null || exit
    for classes_dex in $(find . -type f -name "*.dex"); do
        7z a -y -mx0 -tzip $(realpath $source_apk) $classes_dex >/dev/null || error "修改$source_apk" "Failed to modify $source_apk"
    done
    popd >/dev/null || exit


    yellow "修补$source_apk 完成" "Fix $source_apk completed"
}

baksmali_wrapper() {
    if [[ $is_eu_rom == "true" ]]; then
       SMALI_COMMAND="java -jar bin/apktool/smali-3.0.5.jar"
       BAKSMALI_COMMAND="java -jar bin/apktool/baksmali-3.0.5.jar"
    else
       SMALI_COMMAND="java -jar bin/apktool/smali.jar"
       BAKSMALI_COMMAND="java -jar bin/apktool/baksmali.jar"
    fi
    targetfilefullpath=$1
    if [ -f $targetfilefullpath ];then
        targetfilename=$(basename $targetfilefullpath)
        yellow "正在修改 $targetfilename" "Modifying $targetfilename"
        foldername=${targetfilename%.*}
        rm -rf tmp/$foldername/
        mkdir -p tmp/$foldername/
        cp -rf $targetfilefullpath tmp/$foldername/
        cp tmp/$foldername/$foldername.apk tmp/$foldername/${foldername}_org.apk
        7z x -y tmp/$foldername/$targetfilename *.dex -otmp/$foldername >/dev/null
        for dexfile in tmp/$foldername/*.dex;do
            smalifname=${dexfile%.*}
            smalifname=$(echo $smalifname | cut -d "/" -f 3)
            ${BAKSMALI_COMMAND} d --api ${port_android_sdk} ${dexfile} -o tmp/$foldername/$smalifname 2>&1 || error " Baksmaling 失败" "Baksmaling failed"
        done
    fi
}




convert_version_to_number() {
    local version="$1"
    # Split the version on dots.
    IFS='.' read -ra parts <<< "$version"

    # Pad to at least three parts.
    local major=${parts[0]:-0}
    local minor=${parts[1]:-0}
    local patch=${parts[2]:-0}

    # Numeric form: major*10000 + minor*100 + patch.
    echo $((major * 10000 + minor * 100 + patch))
}

# Read ro.build.version.oplusrom and return the numeric version (V16.1.0 -> 16.1.0).
get_oplusrom_raw_version() {
    local prop_file="${work_dir}/build/portrom/images/my_manifest/build.prop"
    local value
    local candidate
    local best=""
    local best_number=0

    # Newer images expose the plain key; older ColorOS releases only expose
    # the display key (sometimes in more than one partition).  Prefer the
    # plain key, then retain the highest display version for legacy images.
    value=$(grep -E "^ro\.build\.version\.oplusrom=" "${prop_file}" 2>/dev/null | cut -d'=' -f2)
    value=$(printf '%s' "${value}" | sed 's/[^0-9.]//g')
    if [[ -n "${value}" ]]; then
        printf '%s\n' "${value}"
        return 0
    fi

    for prop_file in \
        "${work_dir}/build/portrom/images/my_manifest/build.prop" \
        "${work_dir}/build/portrom/images/my_product/build.prop"; do
        [[ -f "${prop_file}" ]] || continue
        while IFS= read -r candidate; do
            candidate=$(printf '%s' "${candidate}" | sed 's/[^0-9.]//g')
            [[ -n "${candidate}" ]] || continue
            candidate_number=$(convert_version_to_number "${candidate}")
            if (( candidate_number > best_number )); then
                best_number=${candidate_number}
                best=${candidate}
            fi
        done < <(grep -E '^ro\.build\.version\.oplusrom\.display=' "${prop_file}" 2>/dev/null | cut -d'=' -f2)
    done
    printf '%s\n' "${best}"
}

# Compatibility alias retained for the original monolithic port.sh.  Newer
# callers use get_oplusrom_raw_version(), while the online script historically
# called get_oplusrom_version().
get_oplusrom_version() {
    get_oplusrom_raw_version
}

# Small compatibility helpers retained for device-specific overrides from the
# original monolithic script.  Keep the historical API while routing kernel
# surgery through the safer implementation above.
is_property_exists() {
    local property="${1:-}"
    local file="${2:-}"
    [[ -n "${property}" && -f "${file}" ]] || return 1
    grep -Fq -- "${property}" "${file}"
}

patch_kernel_to_bootimg() {
    patch_kernel "$@"
}

# Content-addressed ROM extraction helpers.  The monolithic port script keeps
# its historical build/<version>/ layout, while these helpers add a source
# digest sidecar so a different archive with the same version name can never be
# mistaken for a valid cache hit.
source "$(dirname "${BASH_SOURCE[0]}")/bin/port_performance.sh" || return 1
source "$(dirname "${BASH_SOURCE[0]}")/bin/systemui_color_compat.sh" || return 1

port_sha256_file() {
    local file="${1:-}"
    local output=""
    [[ -f "${file}" ]] || return 1
    if command -v sha256sum >/dev/null 2>&1; then
        output=$(sha256sum -- "${file}") || return 1
    elif command -v shasum >/dev/null 2>&1; then
        output=$(shasum -a 256 "${file}") || return 1
    else
        return 1
    fi
    printf '%s\n' "${output%% *}"
}

port_file_size_bytes() {
    local file="${1:-}"
    [[ -f "${file}" ]] || return 1
    if [[ "${OSTYPE:-}" == darwin* ]]; then
        stat -f%z "${file}"
    else
        stat -c%s "${file}"
    fi
}

port_rom_fingerprint() {
    local rom="${1:-}"
    port_sha256_file "${rom}"
}

port_cache_dir() {
    local role="${1:-rom}"
    local hash="${2:-}"
    [[ "${hash}" =~ ^[[:xdigit:]]{16,64}$ ]] || return 1
    printf '%s/build/cache/roms/%s_%s\n' "${work_dir:-$(pwd)}" "${hash:0:16}" "${role}"
}

port_cache_has_images() {
    local dir="${1:-}"
    local partition_list="${2:-}"
    local part
    local -a parts=()
    [[ -d "${dir}" ]] || return 1
    IFS=',' read -r -a parts <<< "${partition_list}"
    for part in "${parts[@]}"; do
        [[ -z "${part}" ]] && continue
        [[ -s "${dir}/${part}.img" ]] || return 1
    done
}

port_cache_store_images() {
    # CI removes this cache immediately after extraction. Do not write a
    # second multi-gigabyte copy only to delete it in the same run.
    [[ "${PORT_LOW_DISK:-false}" != true ]] || return 0
    local dir="${1:-}"
    local source_dir="${2:-}"
    local hash="${3:-}"
    local role="${4:-rom}"
    local version="${5:-}"
    local image
    local image_count=0
    [[ -d "${source_dir}" && -n "${hash}" ]] || return 1
    mkdir -p "${dir}" || return 1
    for image in "${source_dir}"/*.img; do
        [[ -s "${image}" ]] || continue
        port_copy_image "${image}" "${dir}/${image##*/}" || return 1
        image_count=$((image_count + 1))
    done
    # Do not publish an apparently valid sidecar for an empty extraction.  A
    # zero-image entry would make a later run treat the cache directory as
    # authoritative even though no partition can be restored from it.
    (( image_count > 0 )) || return 1
    printf 'role=%s\nhash=%s\nversion_name=%s\nsource=%s\ntimestamp=%s\n' \
        "${role}" "${hash}" "${version}" "${source_dir}" \
        "$(date +%Y-%m-%dT%H:%M:%S%z)" > "${dir}/${hash}.info"
}

# Safely clear only a cache entry that belongs to the project root.
port_cache_clear() {
    local dir="${1:-}"
    local root="${work_dir:-$(pwd)}/build/cache/roms"
    [[ -n "${dir}" && "${dir}" == "${root}"/* ]] || return 1
    rm -rf -- "${dir}"
}

# Transactional image packers shared by the monolithic entry point.  Build into
# a temporary file and publish only after the tool succeeds and the output is
# non-empty, so a failed rerun cannot leave a stale image that looks valid.
_port::pack_partition_erofs() {
    local pname="$1"
    local src_dir="$2"
    local fs_cfg="$3"
    local file_ctx="$4"
    local out_img="$5"
    local tmp_img="${out_img}.tmp.$$"
    local log_file="${tmp_img}.log"
    local rc=0
    local -a worker_args=()
    [[ -z "${PORT_EROFS_WORKERS:-}" ]] || worker_args+=("--workers=${PORT_EROFS_WORKERS}")
    local erofs_comp="${PORT_EROFS_COMPRESSION:-${erofs_compression:-lz4hc,12}}"
    if [[ ! "${erofs_comp}" =~ ^[A-Za-z0-9,._-]+$ ]]; then
        error "erofs_compression 格式无效: ${erofs_comp}" "Invalid erofs_compression: ${erofs_comp}"
        return 2
    fi
    rm -f -- "${tmp_img}" "${log_file}"
    if [[ "${PORT_VERBOSE:-false}" == "true" ]]; then
        mkfs.erofs "${worker_args[@]}" "-z${erofs_comp}" --mount-point "${pname}" \
            --fs-config-file "${fs_cfg}" \
            --file-contexts "${file_ctx}" \
            -T 1648635685 "${tmp_img}" "${src_dir}" || rc=$?
    else
        mkfs.erofs "${worker_args[@]}" "-z${erofs_comp}" --mount-point "${pname}" \
            --fs-config-file "${fs_cfg}" \
            --file-contexts "${file_ctx}" \
            -T 1648635685 "${tmp_img}" "${src_dir}" >"${log_file}" 2>&1 || rc=$?
        if [[ ${rc} -ne 0 ]]; then
            local err_tail=""
            err_tail="$(grep -Ev '^[[:space:]]*Processing ' "${log_file}" | tail -n 80)"
            if [[ -n "${err_tail}" ]]; then
                printf '%s\n' "${err_tail}" >&2
            else
                tail -n 40 "${log_file}" >&2
            fi
            rm -f -- "${tmp_img}" "${log_file}"
            return "${rc}"
        fi
        grep -Ev '^[[:space:]]*Processing |^[[:space:]]*$' "${log_file}" || true
        rm -f -- "${log_file}"
    fi
    if [[ ${rc} -ne 0 ]]; then
        rm -f -- "${tmp_img}" "${log_file}"
        return "${rc}"
    fi
    [[ -s "${tmp_img}" ]] || { rm -f -- "${tmp_img}"; return 1; }
    mv -f -- "${tmp_img}" "${out_img}"
}

_port::pack_partition_ext4() {
    local pname="$1"
    local src_dir="$2"
    local fs_cfg="$3"
    local file_ctx="$4"
    local out_img="$5"
    local raw_size="${6:-0}"
    local tmp_img="${out_img}.tmp.$$"
    local margin=$(( raw_size * 15 / 100 ))
    (( margin < 33554432 )) && margin=33554432
    local total_size=$(( raw_size + margin ))
    total_size=$(( ((total_size + 4095) / 4096) * 4096 ))
    rm -f -- "${tmp_img}"
    if ! make_ext4fs -J -T 1648635685 \
        -S "${file_ctx}" -l "${total_size}" -C "${fs_cfg}" \
        -L "${pname}" -a "${pname}" "${tmp_img}" "${src_dir}"; then
        rm -f -- "${tmp_img}"
        return 1
    fi
    [[ -s "${tmp_img}" ]] || { rm -f -- "${tmp_img}"; return 1; }
    mv -f -- "${tmp_img}" "${out_img}"
}

# Legacy property helpers used by older device overrides.  Keep them beside
# the optimized add_prop_v2/remove_prop_v2 implementations so existing
# devices continue to work after the helper library is upgraded.
update_prop_from_base() {
    local source_build_prop="${work_dir}/build/baserom/images/my_product/build.prop"
    local target_build_prop="${work_dir}/build/portrom/images/my_product/build.prop"
    [[ -f "${source_build_prop}" && -f "${target_build_prop}" ]] || return 1
    mkdir -p "${work_dir}/tmp"
    cp -f -- "${target_build_prop}" "${work_dir}/tmp/$(basename "${target_build_prop}").port"
    while IFS= read -r line; do
        [[ -z "${line}" || "${line}" == \#* || "${line}" == *oplusrom* || "${line}" == *date* ]] && continue
        local key="${line%%=*}"
        local value="${line#*=}"
        [[ -n "${key}" ]] || continue
        if grep -q "^${key}=" "${target_build_prop}"; then
            sed -i "s|^${key}=.*|${key}=${value}|" "${target_build_prop}"
        else
            printf '%s=%s\n' "${key}" "${value}" >> "${target_build_prop}"
        fi
    done < "${source_build_prop}"
}

add_prop() {
    local prop="${1:-}"
    local value="${2:-}"
    local target="${work_dir}/build/portrom/images/my_product/build.prop"
    [[ -n "${prop}" && -f "${target}" ]] || return 1
    if grep -q "^${prop}=" "${target}"; then
        sed -i "s|^${prop}=.*|${prop}=${value}|" "${target}"
    else
        printf '%s=%s\n' "${prop}" "${value}" >> "${target}"
    fi
}

remove_prop() {
    local prop="${1:-}"
    local target="${work_dir}/build/portrom/images/my_product/build.prop"
    local base="${work_dir}/build/baserom/images/my_product/build.prop"
    [[ -n "${prop}" && -f "${target}" ]] || return 1
    if [[ ! -f "${base}" ]] || ! grep -q "^${prop}=" "${base}"; then
        sed -i "/^${prop}=/d" "${target}"
    fi
}

# AnyKernel helpers used by the legacy monolithic entry point.  Keep the
# classifier strict about NoKSU before KSU because both tokens overlap, and
# normalize common ReSukiSU spellings used by device archives.
_port::anykernel_variant_for_zip() {
    local zip_name="${1##*/}"
    local normalized
    normalized="$(_port::lower "${zip_name}")"
    local compact="${normalized//[-_]/}"
    if [[ "${compact}" == *noksu* || "${compact}" == *nokisu* ]]; then
        printf '%s\n' noksu
    elif [[ "${compact}" == *ksu* || "${compact}" == *sukisu* || "${compact}" == *resukisu* ]]; then
        printf '%s\n' ksu
    else
        printf '%s\n' custom
    fi
}

_port::resolve_input_path() {
    local raw_path="${1:-}"
    [[ -n "${raw_path}" ]] || return 0
    if [[ "${raw_path}" == /* ]]; then
        printf '%s\n' "${raw_path}"
        return 0
    fi
    if [[ -n "${PORT_CALLER_CWD:-}" && -e "${PORT_CALLER_CWD}/${raw_path}" ]]; then
        printf '%s\n' "${PORT_CALLER_CWD}/${raw_path}"
        return 0
    fi
    if [[ -n "${PORT_ROOT:-}" ]]; then
        printf '%s\n' "${PORT_ROOT}/${raw_path}"
        return 0
    fi
    printf '%s\n' "${raw_path}"
}

_port::clear_anykernel_outputs() {
    local device_dir="${1:-}"
    local include_custom="${2:-false}"
    [[ -n "${device_dir}" ]] || return 1
    rm -f -- \
        "${device_dir}/boot_ksu.img" \
        "${device_dir}/boot_noksu.img" \
        "${device_dir}/dtbo_ksu.img" \
        "${device_dir}/dtbo_noksu.img"
    if [[ "${include_custom}" == "--include-custom" || "${include_custom}" == "true" ]]; then
        rm -f -- \
            "${device_dir}/boot_custom.img" \
            "${device_dir}/dtbo_custom.img"
    fi
}

_port::is_android_boot_image() {
    local img_path="${1:-}"
    [[ -f "${img_path}" ]] || return 1
    [[ "$(LC_ALL=C dd if="${img_path}" bs=8 count=1 2>/dev/null)" == "ANDROID!" ]]
}

_port::verify_file_sha256() {
    local file="${1:-}"
    local expected="${2:-}"
    expected="$(printf '%s' "${expected}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
    [[ -n "${expected}" ]] || return 0
    [[ -f "${file}" ]] || return 1
    local actual=""
    actual="$(port_sha256_file "${file}" 2>/dev/null | tr '[:upper:]' '[:lower:]')" || actual=""
    if [[ -z "${actual}" || "${actual}" != "${expected}" ]]; then
        error "SHA-256 校验失败 (${file}): 期望=${expected}, 实际=${actual:-unknown}" \
            "SHA-256 verification failed (${file}): expected=${expected}, actual=${actual:-unknown}"
        return 1
    fi
    return 0
}

_port::resolve_release_kernel_zip() {
    local release_tag="${1:-latest}"
    local repo_slug="${PORT_SUSFS_MODULE_REPO:-${susfs_module_repo:-dollbluesvanus0/android_kernel_common_oneplus_sm8450}}"
    local owner="${repo_slug%%/*}"
    local repo="${repo_slug#*/}"
    local root="${work_dir:-.}"
    local cache_dir="${root}/assets/preinstall"
    if [[ -z "${owner}" || -z "${repo}" || "${owner}" == "${repo_slug}" ]]; then
        return 1
    fi

    mkdir -p "${cache_dir}" || return 1
    local doc_tmp dl_url=""
    doc_tmp="$(mktemp "${cache_dir}/.kernel_release.XXXXXX")" || return 1
    if _port::fetch_github_latest_release_doc "${owner}" "${repo}" "${doc_tmp}" "${release_tag}"; then
        dl_url="$(_port::extract_github_asset_url "${doc_tmp}" "${owner}" "${repo}" 'AnyKernel3-RealmeGT2Pro-KSU-SUSFS[^"]*\.zip' 2>/dev/null || true)"
        if [[ -z "${dl_url}" ]]; then
            dl_url="$(_port::extract_github_asset_url "${doc_tmp}" "${owner}" "${repo}" 'AnyKernel3[^"]*\.zip' 2>/dev/null || true)"
        fi
    fi
    rm -f -- "${doc_tmp}"
    [[ -n "${dl_url}" ]] || return 1

    local asset_name=""
    asset_name="$(basename -- "${dl_url%%\?*}")"
    [[ -n "${asset_name}" && "${asset_name}" == *.zip ]] || asset_name="AnyKernel3-release.zip"
    local cached_zip="${cache_dir}/${asset_name}"

    if [[ -f "${cached_zip}" ]] && unzip -tq "${cached_zip}" >/dev/null 2>&1 \
        && unzip -l "${cached_zip}" 2>/dev/null | grep -q "anykernel.sh"; then
        printf '%s\n' "${cached_zip}"
        return 0
    fi

    local dl_tmp="${cached_zip}.tmp.$$"
    blue "从 GitHub Release 下载内核包 (${repo_slug}@${release_tag}): ${asset_name}" \
        "Downloading kernel package from GitHub Release (${repo_slug}@${release_tag}): ${asset_name}" >&2
    if curl -fsSL --connect-timeout 15 --max-time 300 --retry 2 --retry-delay 2 \
        -o "${dl_tmp}" -- "${dl_url}" 2>/dev/null \
        && unzip -tq "${dl_tmp}" >/dev/null 2>&1 \
        && unzip -l "${dl_tmp}" 2>/dev/null | grep -q "anykernel.sh"; then
        mv -f -- "${dl_tmp}" "${cached_zip}" || {
            rm -f -- "${dl_tmp}"
            return 1
        }
        printf '%s\n' "${cached_zip}"
        return 0
    fi
    rm -f -- "${dl_tmp}"
    return 1
}

_port::stage_custom_kernel() {
    local device_dir="${work_dir}/devices/${base_product_device}"
    local code_dir=""
    if [[ -n "${base_device_code:-}" && "${base_device_code}" != "${base_product_device}" ]]; then
        code_dir="${work_dir}/devices/${base_device_code}"
    fi
    local tmp_root="${work_dir}/tmp"
    local explicit_kernel="${PORT_CUSTOM_KERNEL:-}"
    local explicit_dtbo="${PORT_CUSTOM_DTBO:-}"
    local release_tag="${PORT_KERNEL_RELEASE_TAG:-}"
    local zip anykernel_variant anykernel_dir kernel_file dtb_file dtbo_img
    local explicit_kernel_applied="false"
    local search_dirs=("${device_dir}")
    [[ -n "${code_dir}" && -d "${code_dir}" ]] && search_dirs+=("${code_dir}")

    mkdir -p "${tmp_root}" "${device_dir}" || return 1
    rm -rf -- \
        "${tmp_root}/anykernel" \
        "${tmp_root}/anykernel-ksu" \
        "${tmp_root}/anykernel-noksu" \
        "${tmp_root}/anykernel-explicit"

    local has_local_ak="false"
    if [[ -n "$(find "${search_dirs[@]}" -type f -name 'AnyKernel3*.zip' -print -quit 2>/dev/null)" ]]; then
        has_local_ak="true"
    fi
    if [[ -z "${explicit_kernel}" && "${release_tag}" != "local" && ( -n "${release_tag}" || "${has_local_ak}" != "true" ) ]]; then
        local resolved_kernel_zip=""
        if resolved_kernel_zip="$(_port::resolve_release_kernel_zip "${release_tag:-latest}")"; then
            explicit_kernel="${resolved_kernel_zip}"
            blue "使用 GitHub Release 内核包 (${release_tag:-latest}): ${explicit_kernel}" \
                "Using GitHub Release kernel package (${release_tag:-latest}): ${explicit_kernel}"
        elif [[ "${has_local_ak}" == "true" ]]; then
            yellow "未能从 GitHub Release 获取内核包 (${release_tag:-latest})，回退至本地 AnyKernel3 压缩包" \
                "Failed to fetch kernel package from GitHub Release (${release_tag:-latest}); falling back to local AnyKernel3 zip"
        fi
    fi

    if [[ -n "${explicit_kernel}" ]]; then
        if [[ ! -f "${explicit_kernel}" ]]; then
            error "找不到指定的自定义内核文件: ${explicit_kernel}" "Custom kernel file not found: ${explicit_kernel}"
            return 1
        fi
        rm -f -- "${device_dir}/boot_custom.img"
        if unzip -l "${explicit_kernel}" 2>/dev/null | grep -q "anykernel.sh"; then
            blue "检测到自定义内核 AnyKernel 压缩包: ${explicit_kernel}" "Custom kernel AnyKernel archive detected: ${explicit_kernel}"
            if ! unzip -qo "${explicit_kernel}" -d "${tmp_root}/anykernel-explicit" >/dev/null 2>&1; then
                error "自定义内核 AnyKernel 压缩包解压失败: ${explicit_kernel}" "Failed to extract custom kernel AnyKernel archive: ${explicit_kernel}"
                rm -rf -- "${tmp_root}/anykernel-explicit"
                return 1
            fi
            kernel_file=$(find "${tmp_root}/anykernel-explicit" -type f -name "Image*" -print -quit)
            dtb_file=$(find "${tmp_root}/anykernel-explicit" -type f -name "dtb" -print -quit)
            dtbo_img=$(find "${tmp_root}/anykernel-explicit" -type f -name "dtbo.img" -print -quit)
            if [[ -z "${kernel_file}" || ! -f "${kernel_file}" ]]; then
                error "自定义内核 AnyKernel 压缩包缺少 Image: ${explicit_kernel}" "Custom kernel AnyKernel archive has no Image: ${explicit_kernel}"
                rm -rf -- "${tmp_root}/anykernel-explicit"
                return 1
            fi
            [[ -f "${dtbo_img}" ]] && cp -f -- "${dtbo_img}" "${device_dir}/dtbo_custom.img"
            patch_kernel "${kernel_file}" "${dtb_file}" "boot_custom.img" || return 1
            rm -rf -- "${tmp_root}/anykernel-explicit"
            blue "生成自定义内核 boot_custom.img 完毕" "Custom boot_custom.img generated"
        elif _port::is_android_boot_image "${explicit_kernel}"; then
            blue "使用自定义 boot 镜像: ${explicit_kernel}" "Using custom prebuilt boot image: ${explicit_kernel}"
            cp -f -- "${explicit_kernel}" "${device_dir}/boot_custom.img" || return 1
        else
            blue "使用自定义内核镜像打包 boot_custom.img: ${explicit_kernel}" "Packing boot_custom.img from raw kernel image: ${explicit_kernel}"
            patch_kernel "${explicit_kernel}" "" "boot_custom.img" || return 1
            blue "生成自定义内核 boot_custom.img 完毕" "Custom boot_custom.img generated"
        fi
        explicit_kernel_applied="true"
    fi

    if [[ -n "${explicit_dtbo}" ]]; then
        if [[ ! -f "${explicit_dtbo}" ]]; then
            error "找不到指定的自定义 dtbo 镜像: ${explicit_dtbo}" "Custom dtbo image not found: ${explicit_dtbo}"
            return 1
        fi
        blue "使用自定义 dtbo 镜像: ${explicit_dtbo}" "Using custom dtbo image: ${explicit_dtbo}"
        cp -f -- "${explicit_dtbo}" "${device_dir}/dtbo_custom.img" || return 1
    fi

    while IFS= read -r -d '' zip; do
        if unzip -l "${zip}" 2>/dev/null | grep -q "anykernel.sh"; then
            anykernel_variant="$(_port::anykernel_variant_for_zip "${zip}")"
            if [[ "${explicit_kernel_applied}" == "true" && ( "${enable_ksu}" != "true" || ( "${anykernel_variant}" != "ksu" && "${anykernel_variant}" != "noksu" ) ) ]]; then
                continue
            fi
            blue "检查到第三方内核压缩包 ${zip} [AnyKernel类型]" "Custom Kernel zip ${zip} detected [Anykernel]"
            local extract_dir="${tmp_root}/anykernel"
            if [[ "${enable_ksu}" == "true" && ( "${anykernel_variant}" == "ksu" || "${anykernel_variant}" == "noksu" ) ]]; then
                extract_dir="${tmp_root}/anykernel-${anykernel_variant}"
            fi
            if ! unzip -qo "${zip}" -d "${extract_dir}" >/dev/null 2>&1; then
                yellow "AnyKernel 压缩包解压失败，跳过 ${zip}" "Failed to extract AnyKernel archive; skipping ${zip}"
                rm -rf -- "${extract_dir}"
            fi
        fi
    done < <(find "${search_dirs[@]}" -type f -name "*.zip" -print0)

    for anykernel_dir in \
        "${tmp_root}/anykernel" \
        "${tmp_root}/anykernel-ksu" \
        "${tmp_root}/anykernel-noksu"; do
        if [[ -d "${anykernel_dir}" ]]; then
            blue "开始整合第三方内核进boot.img" "Start integrating custom kernel into boot.img"
            kernel_file=$(find "${anykernel_dir}" -type f -name "Image*" -print -quit)
            dtb_file=$(find "${anykernel_dir}" -type f -name "dtb" -print -quit)
            dtbo_img=$(find "${anykernel_dir}" -type f -name "dtbo.img" -print -quit)
            if [[ -z "${kernel_file}" || ! -f "${kernel_file}" ]]; then
                yellow "AnyKernel 压缩包缺少 Image，跳过内核整合" "AnyKernel archive has no Image; skipping kernel integration"
                rm -rf -- "${anykernel_dir}"
                continue
            fi
            if [[ "${anykernel_dir}" == *"-ksu" ]]; then
                [[ -f "${dtbo_img}" ]] && cp -f -- "${dtbo_img}" "${device_dir}/dtbo_ksu.img"
                patch_kernel "${kernel_file}" "${dtb_file}" "boot_ksu.img" || return 1
                blue "生成内核boot_ksu.img完毕" "New boot_ksu.img generated"
            elif [[ "${anykernel_dir}" == *"-noksu" ]]; then
                [[ -f "${dtbo_img}" ]] && cp -f -- "${dtbo_img}" "${device_dir}/dtbo_noksu.img"
                patch_kernel "${kernel_file}" "${dtb_file}" "boot_noksu.img" || return 1
                blue "生成内核boot_noksu.img" "New boot_noksu.img generated"
            else
                if [[ -z "${explicit_dtbo}" && -f "${dtbo_img}" ]]; then
                    cp -f -- "${dtbo_img}" "${device_dir}/dtbo_custom.img"
                fi
                patch_kernel "${kernel_file}" "${dtb_file}" "boot_custom.img" || return 1
                blue "生成内核boot_custom.img完毕" "New boot_custom.img generated"
            fi
        fi
        if [[ -d "${anykernel_dir}" ]]; then
            rm -rf -- "${anykernel_dir}"
        fi
    done
    return 0
}

_port::extract_image_from_zip() {
    local zip_path="${1:-}"
    local preferred_name="${2:-}"
    local dest_img="${3:-}"
    local tmp_extract="${work_dir}/tmp/custom-img-extract"
    local found_img=""

    [[ -f "${zip_path}" && -n "${dest_img}" ]] || return 1
    rm -rf -- "${tmp_extract}"
    mkdir -p "${tmp_extract}" || return 1

    if ! unzip -qo "${zip_path}" -d "${tmp_extract}" >/dev/null 2>&1; then
        rm -rf -- "${tmp_extract}"
        return 1
    fi

    if [[ -n "${preferred_name}" ]]; then
        found_img=$(find "${tmp_extract}" -type f -name "${preferred_name}" -print -quit)
    fi
    if [[ -z "${found_img}" || ! -f "${found_img}" ]]; then
        found_img=$(find "${tmp_extract}" -type f -name "*.img" -print -quit)
    fi
    if [[ -z "${found_img}" || ! -f "${found_img}" ]]; then
        rm -rf -- "${tmp_extract}"
        return 1
    fi

    cp -f -- "${found_img}" "${dest_img}" || {
        rm -rf -- "${tmp_extract}"
        return 1
    }
    rm -rf -- "${tmp_extract}"
    return 0
}

_port::stage_single_custom_partition_image() {
    local label="${1:-}"
    local preferred_name="${2:-}"
    local explicit_path="${3:-}"
    local device_img="${4:-}"
    local device_zip="${5:-}"
    local dest_img="${6:-}"

    if [[ -n "${explicit_path}" ]]; then
        if [[ ! -f "${explicit_path}" ]]; then
            error "找不到指定的自定义 ${label} 镜像: ${explicit_path}" "Custom ${label} image not found: ${explicit_path}"
            return 1
        fi
        blue "使用自定义 ${label} 镜像: ${explicit_path}" "Using custom ${label} image: ${explicit_path}"
        if [[ "${explicit_path}" == *.zip ]] || unzip -l "${explicit_path}" >/dev/null 2>&1; then
            if ! _port::extract_image_from_zip "${explicit_path}" "${preferred_name}" "${dest_img}"; then
                error "自定义 ${label} 压缩包中未找到有效镜像: ${explicit_path}" "No valid image found in custom ${label} archive: ${explicit_path}"
                return 1
            fi
        else
            cp -f -- "${explicit_path}" "${dest_img}" || return 1
        fi
    elif [[ -f "${device_img}" ]]; then
        blue "使用设备目录 ${label} 镜像: ${device_img}" "Using device ${label} image: ${device_img}"
        cp -f -- "${device_img}" "${dest_img}" || return 1
    elif [[ -f "${device_zip}" ]]; then
        blue "使用设备目录 ${label} 压缩包: ${device_zip}" "Using device ${label} archive: ${device_zip}"
        if ! _port::extract_image_from_zip "${device_zip}" "${preferred_name}" "${dest_img}"; then
            error "设备目录 ${label} 压缩包中未找到有效镜像: ${device_zip}" "No valid image found in device ${label} archive: ${device_zip}"
            return 1
        fi
    fi
    return 0
}

_port::stage_custom_recovery() {
    local device_dir="${work_dir}/devices/${base_product_device}"
    local code_dir=""
    if [[ -n "${base_device_code:-}" && "${base_device_code}" != "${base_product_device}" ]]; then
        code_dir="${work_dir}/devices/${base_device_code}"
    fi
    local images_dir="${work_dir}/build/baserom/images"
    local explicit_recovery="${PORT_CUSTOM_RECOVERY:-}"
    local explicit_vendor_boot="${PORT_CUSTOM_VENDOR_BOOT:-}"

    mkdir -p "${images_dir}" || return 1

    local rec_type
    rec_type="$(_port::lower "${PORT_RECOVERY_TYPE:-orangefox}")"
    case "${rec_type}" in
        orangefox|skyward) ;;
        *)
            error "不支持的 recovery_type: ${rec_type}" "Unsupported recovery_type: ${rec_type}"
            return 1
            ;;
    esac

    local rec_img="${device_dir}/recovery.img"
    local rec_zip="${device_dir}/recovery.zip"
    if [[ "${rec_type}" == "skyward" ]]; then
        rec_img="${device_dir}/skyward_recovery.img"
        rec_zip="${device_dir}/skyward_recovery.zip"
        if [[ ! -f "${rec_img}" && ! -f "${rec_zip}" && -n "${code_dir}" ]]; then
            rec_img="${code_dir}/skyward_recovery.img"
            rec_zip="${code_dir}/skyward_recovery.zip"
        fi
        if [[ -z "${explicit_recovery}" && ! -f "${rec_img}" && ! -f "${rec_zip}" ]]; then
            error "已选择 skyward recovery，但未提供镜像 (${rec_img} / ${rec_zip} / PORT_CUSTOM_RECOVERY)" \
                  "Skyward recovery selected, but no image was provided (${rec_img} / ${rec_zip} / PORT_CUSTOM_RECOVERY)"
            return 1
        fi
    elif [[ ! -f "${rec_img}" && ! -f "${rec_zip}" && -n "${code_dir}" ]]; then
        rec_img="${code_dir}/recovery.img"
        rec_zip="${code_dir}/recovery.zip"
    fi

    _port::stage_single_custom_partition_image \
        "recovery" \
        "recovery.img" \
        "${explicit_recovery}" \
        "${rec_img}" \
        "${rec_zip}" \
        "${images_dir}/recovery.img" || return 1

    local vboot_img="${device_dir}/vendor_boot.img"
    local vboot_zip="${device_dir}/vendor_boot.zip"
    if [[ ! -f "${vboot_img}" && ! -f "${vboot_zip}" && -n "${code_dir}" ]]; then
        vboot_img="${code_dir}/vendor_boot.img"
        vboot_zip="${code_dir}/vendor_boot.zip"
    fi

    _port::stage_single_custom_partition_image \
        "vendor_boot" \
        "vendor_boot.img" \
        "${explicit_vendor_boot}" \
        "${vboot_img}" \
        "${vboot_zip}" \
        "${images_dir}/vendor_boot.img" || return 1

    return 0
}

_port::is_elf32_binary() {
    local bin_path="${1:-}"
    [[ -f "${bin_path}" ]] || return 1
    [[ "$(od -An -tx1 -N 5 "${bin_path}" 2>/dev/null | tr -d ' \n')" == "7f454c4601" ]]
}

_port::convert_vendor_to_64bit_only() {
    local images_root="${1:-${work_dir}/build/portrom/images}"
    local prop_file dir omx_bin omx_rc vintf_dir ssgqmigd_bin rc_file

    if [[ -f "${images_root}/system/system/bin/app_process32" && -f "${images_root}/system/system/etc/init/hw/init.zygote64_32.rc" ]]; then
        return 0
    fi

    blue "64bit only portrom detected. Converting vendor/odm props to 64bit-only" "64bit only portrom detected. Converting vendor/odm props to 64bit-only"

    for dir in "${images_root}/vendor" "${images_root}/odm"; do
        [[ -d "${dir}" ]] || continue
        while IFS= read -r -d '' prop_file; do
            sed -i -E 's/^ro\.vendor\.product\.cpu\.abilist=.*/ro.vendor.product.cpu.abilist=arm64-v8a/' "${prop_file}" || return 1
            sed -i -E 's/^ro\.vendor\.product\.cpu\.abilist32=.*/ro.vendor.product.cpu.abilist32=/' "${prop_file}" || return 1
            sed -i -E 's/^ro\.odm\.product\.cpu\.abilist=.*/ro.odm.product.cpu.abilist=arm64-v8a/' "${prop_file}" || return 1
            sed -i -E 's/^ro\.odm\.product\.cpu\.abilist32=.*/ro.odm.product.cpu.abilist32=/' "${prop_file}" || return 1
            sed -i -E 's/^ro\.zygote=.*/ro.zygote=zygote64/' "${prop_file}" || return 1
        done < <(find "${dir}" -type f -name "*.prop" -print0)
    done

    if [[ -f "${images_root}/vendor/build.prop" ]]; then
        if ! grep -q '^ro\.zygote=zygote64$' "${images_root}/vendor/build.prop" 2>/dev/null && \
           ! grep -q '^ro\.zygote=zygote64$' "${images_root}/vendor/default.prop" 2>/dev/null; then
            printf 'ro.zygote=zygote64\n' >> "${images_root}/vendor/build.prop" || return 1
        fi
    fi

    omx_bin="${images_root}/vendor/bin/hw/android.hardware.media.omx@1.0-service"
    if _port::is_elf32_binary "${omx_bin}"; then
        blue "检测到 32 位 media.omx 服务，64 位 ROM 中禁用 OMX 并切换至 Codec2" \
             "Detected 32-bit media.omx service on 64-bit-only ROM; disabling OMX in init and VINTF for Codec2"
        omx_rc="${images_root}/vendor/etc/init/android.hardware.media.omx@1.0-service.rc"
        if [[ -f "${omx_rc}" ]] && ! grep -qE '^[[:space:]]*disabled([[:space:]]|$)' "${omx_rc}"; then
            printf '    disabled\n' >> "${omx_rc}" || return 1
        fi

        vintf_dir="${images_root}/vendor/etc/vintf"
        if [[ -d "${vintf_dir}" ]]; then
            python3 - "${vintf_dir}" <<'PY' || return 1
import pathlib
import re
import sys

vintf_dir = pathlib.Path(sys.argv[1])
pattern = re.compile(
    r'\s*<hal\b[^>]*>\s*<name>\s*android\.hardware\.media\.omx\s*</name>.*?</hal>\s*',
    re.DOTALL,
)
for xml_path in vintf_dir.rglob('*.xml'):
    if xml_path.is_symlink() or not xml_path.is_file():
        continue
    text = xml_path.read_text(encoding='utf-8', errors='ignore')
    if '<manifest' not in text or 'android.hardware.media.omx' not in text:
        continue
    updated, count = pattern.subn('\n', text)
    if count:
        xml_path.write_text(updated, encoding='utf-8')
PY
        fi
    fi

    ssgqmigd_bin="${images_root}/vendor/bin/ssgqmigd"
    if _port::is_elf32_binary "${ssgqmigd_bin}" && [[ -d "${images_root}/vendor/etc/init" ]]; then
        while IFS= read -r -d '' rc_file; do
            if grep -q 'ssgqmigd' "${rc_file}" && ! grep -qE '^[[:space:]]*disabled([[:space:]]|$)' "${rc_file}"; then
                printf '    disabled\n' >> "${rc_file}" || return 1
            fi
        done < <(find "${images_root}/vendor/etc/init" -type f -name "*.rc" -print0)
    fi

    return 0
}

_port::relocate_cust_overlays() {
    local images_root="${1:-${work_dir}/build/portrom/images}"
    local active_region="${2:-${regionmark:-}}"
    local pipeline_region=""
    local prop_file part reg src_overlay entry base_name cust_overlay_dir
    local regions=()
    local cleaned=0

    for prop_file in \
        "${images_root}/my_region/build.prop" \
        "${images_root}/my_manifest/build.prop" \
        "${images_root}/my_product/build.prop"; do
        if [[ -f "${prop_file}" ]]; then
            pipeline_region="$(grep -m1 '^ro\.oplus\.pipeline\.region=' "${prop_file}" 2>/dev/null | cut -d '=' -f2 | tr -d '\r')"
            [[ -n "${pipeline_region}" ]] && break
        fi
    done

    [[ -n "${active_region}" ]] && regions+=("${active_region}")
    if [[ -n "${pipeline_region}" && "${pipeline_region}" != "${active_region}" ]]; then
        regions+=("${pipeline_region}")
    fi

    for part in my_product my_region my_stock my_carrier my_bigball my_heytap my_preload my_engineering; do
        [[ -d "${images_root}/${part}/cust" ]] || continue

        for reg in "${regions[@]}"; do
            src_overlay="${images_root}/${part}/cust/${reg}/overlay"
            [[ -d "${src_overlay}" ]] || continue
            mkdir -p "${images_root}/${part}/overlay" || return 1
            while IFS= read -r -d '' entry; do
                base_name="$(basename -- "${entry}")"
                if [[ ! -e "${images_root}/${part}/overlay/${base_name}" ]]; then
                    cp -a -- "${entry}" "${images_root}/${part}/overlay/${base_name}" || return 1
                fi
            done < <(find "${src_overlay}" -mindepth 1 -maxdepth 1 -print0)
        done

        while IFS= read -r -d '' cust_overlay_dir; do
            rm -rf -- "${cust_overlay_dir}" || return 1
            cleaned=$((cleaned + 1))
        done < <(find "${images_root}/${part}/cust" -mindepth 2 -maxdepth 2 -type d -name "overlay" -print0)
    done

    if (( cleaned > 0 )); then
        blue "已迁移并清理 ${cleaned} 个 cust/*/overlay 目录以避免 Zygote fd allowlist 崩溃" \
             "Relocated and cleaned ${cleaned} cust/*/overlay directory(ies) to prevent Zygote fd allowlist crash"
    fi
    return 0
}

# Version comparison: ver_gte <current> <target>.
# Returns 0 (true) when current >= target, otherwise 1 (false).
# Usage: if ver_gte $port_oplusrom_version 16.1.0; then ...
ver_gte() {
    local current_num
    local target_num
    current_num=$(convert_version_to_number "$1")
    target_num=$(convert_version_to_number "$2")
    [[ $current_num -ge $target_num ]]
}


trap 'error "强制中断脚本运行，以免误删重要文件！" "Script interrupted! Exiting to prevent accidental deletion." ; exit 1' SIGINT


certificatechainPatch() {
 certificatechainPatch="
    # OplusIdentityFramework rewrites the returned leaf certificate below.
"
}

ApplicationPackageManagerPatch() {
    # The register holding the primitive result is not stable across Android
    # releases.  Android 15's hasSystemFeature() keeps the query object in v1
    # and returns the Boolean result through v0, while newer framework builds
    # commonly return through v1.  Reusing the query-object register as a Z
    # argument makes ART reject the method with VerifyError.
    local result_reg="${1:-v1}"
    ApplicationPackageManagerPatch="
        invoke-static {p1, ${result_reg}}, Lcom/android/internal/util/PropsHookUtils;->hasSystemFeature(Ljava/lang/String;Z)Z

        move-result ${result_reg}
    "
}

instrumentationPatch() {
	returnline=$(( $2 + 1 ))
	instrumentationPatch="    invoke-static {$1}, Lcom/android/internal/util/PropsHookUtils;->setProps(Landroid/content/Context;)V

    invoke-static {$1}, Lcom/android/internal/security/oplusidentity/OplusIdentityFramework;->onNewApplication(Landroid/content/Context;)V

    "

}

blSpoofPatch() {
	blSpoofPatch="    invoke-static {$1}, Lcom/android/internal/security/oplusidentity/OplusIdentityFramework;->spoofCertificateChain([Ljava/security/cert/Certificate;)[Ljava/security/cert/Certificate;

    move-result-object $1
    "
}

expressions_fix() {
	var=$1
	escaped_var=$(printf '%s\n' "$var" | sed 's/[\/&]/\\&/g')
	escaped_var=$(printf '%s\n' "$escaped_var" | sed 's/\[/\\[/g' | sed 's/\]/\\]/g' | sed 's/\./\\./g' | sed 's/;/\\;/g')
	echo $escaped_var
}

# Get the image size, handling the sparse format (avoids duplicated code).
function get_image_size() {
    local img_path="$1"

    # 1. Convert the sparse image to raw first.
    # Invariant: the sparse image must be converted before measuring, otherwise
    # the size is taken from the sparse header and the build fails with
    # "Image for partition ... is greater than its size".
    mv "$img_path" "${img_path}.bak"
    if ! simg2img "${img_path}.bak" "$img_path" 2>/dev/null; then
        # Conversion failure usually means it is already raw; restore it.
        mv "${img_path}.bak" "$img_path"
    else
        # Conversion succeeded; drop the backup.
        rm "${img_path}.bak"
    fi

    # 2. Compute the file size (macOS and Linux compatible).
    local raw_size
    raw_size="$(port_file_size_bytes "$img_path")" || return 1

    # 3. Add a 4KB safety buffer to prevent alignment overflow.
    echo $(($raw_size + 4096))
}

# =========================================================
# KernelSU (KSU) Integration Functions
# Ported from Python firmware_modifier.py
# =========================================================

# Check if KMI version supports KernelSU (GKI 2.0+)
# KSU requires Android 12+ (KMI format: android12-5.10 or higher)
# Usage: is_kmi_ksu_supported <kmi_version>
# Returns: 0 if supported, 1 if not
is_kmi_ksu_supported() {
    local kmi_version="$1"

    if [[ -z "$kmi_version" ]]; then
        return 1
    fi

    # Extract Android version number from KMI (e.g., "android14-5.15" -> 14)
    local android_ver
    android_ver=$(echo "$kmi_version" | grep -oE 'android[0-9]+' | grep -oE '[0-9]+')

    if [[ -z "$android_ver" ]]; then
        return 1
    fi

    # KSU requires Android 12+ (GKI 2.0)
    if [[ "$android_ver" -ge 12 ]]; then
        return 0
    else
        return 1
    fi
}

# Analyze kernel image to extract KMI version
# Usage: analyze_kmi_from_boot <boot_img_path>
# Returns: KMI string (e.g., "android14-5.15") or empty string on failure
analyze_kmi_from_boot() {
    local boot_img="$1"
    local tmp_dir=""
    PORT_KMI_RESULT=""

    if [[ ! -f "$boot_img" ]]; then
        yellow "boot.img 不存在，跳过 KMI 分析" "boot.img not found, skipping KMI analysis"
        return 1
    fi

    if ! tmp_dir=$(mktemp -d -p "${work_dir}/tmp" ksu_kmi_XXXXXX); then
        yellow "无法创建 KMI 临时目录" "Could not create KMI temporary directory"
        return 1
    fi

    blue "分析 KMI 版本..." "Analyzing KMI version..."

    if ! cp "$boot_img" "${tmp_dir}/boot.img"; then
        rm -rf -- "$tmp_dir"
        return 1
    fi

    # Unpack boot image using magiskboot
    if ! (cd "${tmp_dir}" && magiskboot unpack boot.img > /dev/null 2>&1); then
        yellow "magiskboot 解包失败" "magiskboot unpack failed"
        rm -rf -- "$tmp_dir"
        return 1
    fi

    # Check if kernel file exists
    if [[ ! -f "${tmp_dir}/kernel" ]]; then
        yellow "未找到 kernel 文件" "Kernel file not found after unpack"
        rm -rf -- "$tmp_dir"
        return 1
    fi

    # Extract printable strings and search for KMI pattern
    # Pattern: version number followed by android version (e.g., "5.15.android14")
    local kmi_version=""

    # Use strings command to extract printable strings, then grep for pattern
    # Look for lines containing "Linux version" or "android"
    while IFS= read -r line; do
        if [[ "$line" == *"Linux version"* ]] || [[ "$line" == *"android"* ]]; then
            # Extract pattern like "5.15.android14" or "6.1.android15"
            local match
            match=$(echo "$line" | grep -oE '[0-9]+\.[0-9]+[^[:space:]]*android[0-9]+' | head -n1)
            if [[ -n "$match" ]]; then
                # Extract version components
                local kernel_ver android_ver
                kernel_ver=$(echo "$match" | grep -oE '^[0-9]+\.[0-9]+')
                android_ver=$(echo "$match" | grep -oE 'android[0-9]+')
                if [[ -n "$kernel_ver" && -n "$android_ver" ]]; then
                    kmi_version="${android_ver}-${kernel_ver}"
                    break
                fi
            fi
        fi
    done < <(strings "${tmp_dir}/kernel" 2>/dev/null)

    # Fallback: try alternative patterns if first method failed
    if [[ -z "$kmi_version" ]]; then
        local kernel_strings
        kernel_strings=$(strings "${tmp_dir}/kernel" 2>/dev/null | grep -E '[0-9]+\.[0-9]+.*android[0-9]+' | head -n1)
        if [[ -n "$kernel_strings" ]]; then
            local kernel_part android_part
            kernel_part=$(echo "$kernel_strings" | grep -oE '[0-9]+\.[0-9]+' | head -n1)
            android_part=$(echo "$kernel_strings" | grep -oE 'android[0-9]+' | head -n1)
            if [[ -n "$kernel_part" && -n "$android_part" ]]; then
                kmi_version="${android_part}-${kernel_part}"
            fi
        fi
    fi

    rm -rf -- "$tmp_dir"

    if [[ -n "$kmi_version" ]]; then
        PORT_KMI_RESULT="$kmi_version"
        green "检测到 KMI 版本: $kmi_version" "Detected KMI version: $kmi_version"
        return 0
    else
        yellow "无法从 kernel 中提取 KMI 版本" "Could not extract KMI version from kernel"
        return 1
    fi
}

_port::fetch_github_latest_release_doc() {
    local owner="$1"
    local repo="$2"
    local out_file="$3"
    local req_tag="${4:-}"
    local gh_token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
    local -a auth_args=()
    [[ -n "${gh_token}" ]] && auth_args=(-H "Authorization: Bearer ${gh_token}")

    local api_url="https://api.github.com/repos/${owner}/${repo}/releases/latest"
    if [[ -n "${req_tag}" && "${req_tag}" != "latest" ]]; then
        api_url="https://api.github.com/repos/${owner}/${repo}/releases/tags/${req_tag}"
    fi

    if curl -fsSL "${auth_args[@]}" --connect-timeout 15 --max-time 60 -o "${out_file}" -- "${api_url}" 2>/dev/null; then
        if grep -q '/releases/download/' "${out_file}" 2>/dev/null; then
            return 0
        fi
    fi

    if [[ -n "${req_tag}" && "${req_tag}" != "latest" ]]; then
        local exp_url="https://github.com/${owner}/${repo}/releases/expanded_assets/${req_tag}"
        if curl -fsSL --connect-timeout 15 --max-time 60 -o "${out_file}" -- "${exp_url}" 2>/dev/null; then
            return 0
        fi
        return 1
    fi

    local latest_url="https://github.com/${owner}/${repo}/releases/latest"
    local effective_url="" tag=""
    effective_url="$(curl -fsSLI --connect-timeout 15 --max-time 30 -o /dev/null -w '%{url_effective}' -- "${latest_url}" 2>/dev/null || true)"
    tag="${effective_url##*/}"
    if [[ -n "${tag}" && "${effective_url}" == *"/releases/tag/"* ]]; then
        local exp_url="https://github.com/${owner}/${repo}/releases/expanded_assets/${tag}"
        if curl -fsSL --connect-timeout 15 --max-time 60 -o "${out_file}" -- "${exp_url}" 2>/dev/null; then
            return 0
        fi
    fi
    return 1
}

_port::extract_github_asset_url() {
    local doc_file="$1"
    local owner="$2"
    local repo="$3"
    local asset_regex="$4"
    local url=""
    url="$(grep -ioE "\"browser_download_url\": *\"[^\"]*${asset_regex}\"" "${doc_file}" 2>/dev/null | sed -E 's/.*"browser_download_url": *"([^"]*)".*/\1/i' | head -n1)"
    if [[ -z "${url}" ]]; then
        local rel_path=""
        rel_path="$(grep -ioE "/${owner}/${repo}/releases/download/[^\"]*${asset_regex}" "${doc_file}" 2>/dev/null | head -n1)"
        [[ -n "${rel_path}" ]] && url="https://github.com${rel_path}"
    fi
    [[ -n "${url}" ]] || return 1
    printf '%s\n' "${url}"
}

# Download KernelSU assets from GitHub release
# Usage: prepare_ksu_assets <kmi_version>
# Returns: 0 on success, 1 on failure
prepare_ksu_assets() {
    local kmi_version="$1"
    local assets_dir="${work_dir}/assets"
    local ksu_repo_owner="${ksu_repo_owner:-tiann}"
    local ksu_repo_name="${ksu_repo_name:-KernelSU}"

    if [[ -z "$kmi_version" ]]; then
        error "KMI 版本为空，无法准备 KSU 资源" "KMI version is empty, cannot prepare KSU assets"
        return 1
    fi

    # Check if KMI supports KSU (Android 12+ / GKI 2.0+)
    if ! is_kmi_ksu_supported "$kmi_version"; then
        yellow "KMI $kmi_version 不支持 KernelSU（需要 Android 12+ GKI 2.0）" "KMI $kmi_version does not support KernelSU (requires Android 12+ GKI 2.0)"
        return 1
    fi

    mkdir -p "$assets_dir"

    local ko_filename="${kmi_version}_kernelsu.ko"
    local init_filename="ksuinit"
    local target_ko="${assets_dir}/${ko_filename}"
    local target_init="${assets_dir}/${init_filename}"

    # Check if assets already exist
    if [[ -f "$target_ko" && -f "$target_init" ]]; then
        green "KSU 资源已存在，跳过下载" "KSU assets already exist, skipping download"
        return 0
    fi

    blue "下载 KernelSU 资源..." "Downloading KernelSU assets..."

    local temp_json
    temp_json=$(mktemp -p "${work_dir}/tmp")

    # Download release info (API with token if present, falling back to expanded_assets HTML on 403)
    if ! _port::fetch_github_latest_release_doc "${ksu_repo_owner}" "${ksu_repo_name}" "${temp_json}"; then
        error "下载 KSU 发布信息失败" "Failed to download KSU release info"
        rm -f "$temp_json"
        return 1
    fi

    # Download ksuinit if needed
    if [[ ! -f "$target_init" ]]; then
        local init_url
        init_url="$(_port::extract_github_asset_url "${temp_json}" "${ksu_repo_owner}" "${ksu_repo_name}" "ksuinit" 2>/dev/null || true)"
        if [[ -n "$init_url" ]]; then
            blue "下载 ksuinit..." "Downloading ksuinit..."
            if curl -sL --connect-timeout 30 --max-time 120 "$init_url" -o "$target_init" 2>/dev/null; then
                chmod 755 "$target_init"
                green "ksuinit 下载成功" "ksuinit downloaded successfully"
            else
                yellow "ksuinit 下载失败" "Failed to download ksuinit"
            fi
        else
            yellow "未找到 ksuinit 下载链接" "ksuinit download URL not found"
        fi
    fi

    # Download kernel module if needed
    if [[ ! -f "$target_ko" ]]; then
        local ko_url
        ko_url="$(_port::extract_github_asset_url "${temp_json}" "${ksu_repo_owner}" "${ksu_repo_name}" "${ko_filename}" 2>/dev/null || true)"
        if [[ -n "$ko_url" ]]; then
            blue "下载 ${ko_filename}..." "Downloading ${ko_filename}..."
            if curl -sL --connect-timeout 30 --max-time 120 "$ko_url" -o "$target_ko" 2>/dev/null; then
                green "${ko_filename} 下载成功" "${ko_filename} downloaded successfully"
            else
                yellow "${ko_filename} 下载失败" "Failed to download ${ko_filename}"
            fi
        else
            yellow "未找到 ${ko_filename} 下载链接" "${ko_filename} download URL not found"
        fi
    fi

    rm -f "$temp_json"

    # Verify both files exist
    if [[ -f "$target_ko" && -f "$target_init" ]]; then
        green "KSU 资源准备完成" "KSU assets prepared successfully"
        return 0
    else
        error "KSU 资源准备失败" "Failed to prepare KSU assets"
        return 1
    fi
}

# Apply KernelSU patch to boot/init_boot image
# Usage: apply_ksu_patch <target_img_path> <kmi_version>
apply_ksu_patch() {
    local target_img="$1"
    local kmi_version="$2"
    local tmp_dir
    tmp_dir=$(mktemp -d -p "${work_dir}/tmp" ksu_patch_XXXXXX)

    if [[ ! -f "$target_img" ]]; then
        error "目标镜像不存在: $target_img" "Target image not found: $target_img"
        rm -rf "$tmp_dir"
        return 1
    fi

    if [[ -z "$kmi_version" ]]; then
        error "KMI 版本为空" "KMI version is empty"
        rm -rf "$tmp_dir"
        return 1
    fi

    local assets_dir="${work_dir}/assets"
    local ko_filename="${kmi_version}_kernelsu.ko"
    local init_filename="ksuinit"
    local ko_file="${assets_dir}/${ko_filename}"
    local init_file="${assets_dir}/${init_filename}"

    if [[ ! -f "$ko_file" || ! -f "$init_file" ]]; then
        error "KSU 资源文件缺失" "KSU asset files missing"
        rm -rf "$tmp_dir"
        return 1
    fi

    local img_name
    img_name=$(basename "$target_img")
    blue "正在为 ${img_name} 应用 KernelSU 补丁..." "Applying KernelSU patch to ${img_name}..."

    # Copy target image to temp directory
    cp "$target_img" "${tmp_dir}/boot.img"
    cd "$tmp_dir" || { rm -rf "$tmp_dir"; return 1; }

    # Step 1: Unpack boot image
    if ! magiskboot unpack boot.img > /dev/null 2>&1; then
        error "magiskboot 解包失败" "magiskboot unpack failed"
        cd "$work_dir" || true
        rm -rf "$tmp_dir"
        return 1
    fi

    # Step 2: Check if ramdisk.cpio exists
    if [[ ! -f "ramdisk.cpio" ]]; then
        error "未找到 ramdisk.cpio" "ramdisk.cpio not found"
        cd "$work_dir" || true
        rm -rf "$tmp_dir"
        return 1
    fi

    # Step 3: Move init to init.real
    if ! magiskboot cpio ramdisk.cpio "mv init init.real" > /dev/null 2>&1; then
        yellow "移动 init 失败，可能不存在" "Moving init failed, may not exist"
    fi

    # Step 4: Copy ksuinit as init and add to ramdisk
    cp "$init_file" "${tmp_dir}/init"
    if ! magiskboot cpio ramdisk.cpio "add 0755 init init" > /dev/null 2>&1; then
        error "添加 init 到 ramdisk 失败" "Failed to add init to ramdisk"
        cd "$work_dir" || true
        rm -rf "$tmp_dir"
        return 1
    fi

    # Step 5: Copy kernel module and add to ramdisk
    cp "$ko_file" "${tmp_dir}/kernelsu.ko"
    if ! magiskboot cpio ramdisk.cpio "add 0755 kernelsu.ko kernelsu.ko" > /dev/null 2>&1; then
        error "添加 kernelsu.ko 到 ramdisk 失败" "Failed to add kernelsu.ko to ramdisk"
        cd "$work_dir" || true
        rm -rf "$tmp_dir"
        return 1
    fi

    # Step 6: Repack boot image
    if ! magiskboot repack boot.img > /dev/null 2>&1; then
        error "magiskboot 重打包失败" "magiskboot repack failed"
        cd "$work_dir" || true
        rm -rf "$tmp_dir"
        return 1
    fi

    # Step 7: Move new image to target location
    if [[ -f "${tmp_dir}/new-boot.img" ]]; then
        mv -f "${tmp_dir}/new-boot.img" "$target_img"
        green "KernelSU 注入成功: ${img_name}" "KernelSU injected successfully: ${img_name}"
    else
        error "重打包后的镜像不存在" "Repacked image not found"
        cd "$work_dir" || true
        rm -rf "$tmp_dir"
        return 1
    fi

    cd "$work_dir" || true
    rm -rf "$tmp_dir"
    return 0
}

# Patch vbmeta.img to disable AVB verification
# Usage: patch_vbmeta <vbmeta_img_path>
patch_vbmeta() {
    local vbmeta_img="$1"
    local AVB_MAGIC="AVB0"
    local FLAGS_OFFSET=123
    local FLAGS_TO_SET=$'\x01'

    if [[ ! -f "$vbmeta_img" ]]; then
        yellow "vbmeta.img 不存在，跳过修补" "vbmeta.img not found, skipping patch"
        return 0
    fi

    blue "修补 vbmeta.img (禁用 AVB)..." "Patching vbmeta.img (Disabling AVB)..."

    # Check AVB magic header
    local magic
    magic=$(xxd -l 4 -p "$vbmeta_img" 2>/dev/null || od -A n -N 4 -t x1 "$vbmeta_img" 2>/dev/null | tr -d ' \n')

    if [[ "$magic" != "41564230" ]]; then  # 41564230 = "AVB0" in hex
        yellow "无效的 AVB 魔法头，跳过: $vbmeta_img" "Invalid AVB magic header, skipping: $vbmeta_img"
        return 0
    fi

    # Patch at offset 123 to set flag 0x01 (Android 16 base builds compatibility)
    if printf '\x01' | dd of="$vbmeta_img" bs=1 seek=123 count=1 conv=notrunc 2>/dev/null; then
        green "vbmeta.img 修补成功" "vbmeta.img patched successfully"
        return 0
    else
        yellow "vbmeta.img 修补失败" "Failed to patch vbmeta.img"
        return 1
    fi
}

# ============================================================
# GitHub Release asset downloads (kept in sync with the online COS16 branch).
# ============================================================

export REPO_OWNER="${REPO_OWNER:-toraidl}"
export REPO_NAME="${REPO_NAME:-coloros_port}"
export RELEASE_TAG="${RELEASE_TAG:-assets}"

# Check if GitHub CLI is installed
check_gh_cli() {
    if ! command -v gh > /dev/null 2>&1; then
        yellow "未找到 GitHub CLI (gh)。" "GitHub CLI (gh) not found."
        return 1
    fi
    return 0
}

# Generate asset name for GitHub Release (based on tools/upload_assets.sh logic)
generate_asset_name() {
    local file_path="$1"
    local dir_path
    dir_path=$(dirname "$file_path")
    local filename
    filename=$(basename "$file_path")
    local asset_name=""

    if [[ "$dir_path" == *"devices/"* ]]; then
        # Extract first level directory name under devices/ as prefix
        local prefix
        prefix=$(echo "$dir_path" | sed 's/.*devices\///' | cut -d'/' -f1)
        asset_name="${prefix}_${filename}"
    elif [[ "$dir_path" == *"assets"* ]]; then
        asset_name="assets_${filename}"
    else
        asset_name="$filename"
    fi

    echo "$asset_name"
}

# Download specified asset from GitHub Release
download_from_release() {
    local file_path="$1"

    if [[ ! -f "$file_path" ]]; then
        local asset_name
        asset_name=$(generate_asset_name "$file_path")
        local download_url="https://github.com/${REPO_OWNER}/${REPO_NAME}/releases/download/${RELEASE_TAG}/${asset_name}"

        blue "尝试从 GitHub Release 下载: $file_path" "Attempting download from GitHub Release: $file_path"
        blue "     GitHub Asset Name: $asset_name" "GitHub Asset Name: $asset_name"
        blue "     Download URL: $download_url" "Download URL: $download_url"

        mkdir -p "$(dirname "$file_path")"

        # Try using GitHub CLI first
        if check_gh_cli; then
            if gh release download "$RELEASE_TAG" --repo "$REPO_OWNER/$REPO_NAME" --pattern "$asset_name" --dir "$(dirname "$file_path")" 2>/dev/null; then
                local downloaded_file
                downloaded_file=$(find "$(dirname "$file_path")" -name "$asset_name" -type f 2>/dev/null | head -n1)
                if [[ -n "$downloaded_file" && "$downloaded_file" != "$file_path" ]]; then
                    mv "$downloaded_file" "$file_path"
                fi
                if [[ -f "$file_path" ]]; then
                    blue "通过 GitHub CLI 成功下载: $file_path" "Successfully downloaded via GitHub CLI: $file_path"
                    return 0
                fi
            fi
            yellow "GitHub CLI 下载失败，尝试直接下载..." "GitHub CLI download failed, trying direct download..."
        fi

        # If GitHub CLI unavailable or fails, use curl for direct download
        if curl -L --fail -o "$file_path.tmp" "$download_url"; then
            mv "$file_path.tmp" "$file_path"
            blue "直接下载成功: $file_path" "Direct download successful: $file_path"
            return 0
        else
            rm -f "$file_path.tmp"
            error "下载失败: $file_path (URL: $download_url)" "Download failed: $file_path (URL: $download_url)"
            return 1
        fi
    else
        green "文件已存在，跳过下载: $file_path" "File already exists, skipping download: $file_path"
    fi
}

# Quick check function to download file if it's missing from GitHub Release (only when not exists locally)
ensure_resource_available() {
    local resource_path="$1"

    if [[ ! -f "$resource_path" ]]; then
        yellow "本地缺失资源: $resource_path，正在尝试下载..." "Resource missing locally: $resource_path, attempting download..."
        if download_from_release "$resource_path"; then
            return 0
        else
            error "错误: 无法获取所需资源 $resource_path" "Error: Could not acquire required resource $resource_path"
            error "请手动放置文件或上传到 GitHub Release" "Please place file manually or upload to GitHub Release"
            return 1
        fi
    else
        green "资源已存在: $resource_path" "Resource exists: $resource_path"
        return 0
    fi
}

# Insert the optional Oplus identity manager entry into the decoded Settings
# preference XML.  The helper is deliberately self-contained so the online
# repository keeps its historical single-script layout; when the target XML or
# marker preference is absent it is a no-op rather than a build blocker.
patch_oplus_identity_settings_entry() {
    local settings_xml="${1:-}"
    [[ -f "${settings_xml}" ]] || return 0
    grep -q 'android:key="oplus_identity_manager"' "${settings_xml}" && return 0
    grep -q 'android:key="oplus_google_settings"' "${settings_xml}" || return 0

    SETTINGS_XML_PATH="${settings_xml}" python3 - <<'PY'
from pathlib import Path
import os
import re

path = Path(os.environ["SETTINGS_XML_PATH"])
text = path.read_text(encoding="utf-8")
tag = "com.oplus.settings.widget.preference.SettingsSimpleJumpPreference"
pattern = re.compile(
    rf"(<{re.escape(tag)}\b[^>]*\bandroid:key=\"oplus_google_settings\"[^>]*(?:/>|>))",
    re.DOTALL,
)
match = pattern.search(text)
if match is None:
    raise SystemExit("target Oplus Google Settings preference element not found")

insert_at = match.end()
opening = match.group(1)
if not opening.rstrip().endswith("/>"):
    closing = f"</{tag}>"
    closing_at = text.find(closing, match.end())
    if closing_at < 0:
        raise SystemExit("target Oplus Google Settings preference is not closed")
    insert_at = closing_at + len(closing)

newline = "\r\n" if "\r\n" in text else "\n"
insertion = newline.join(
    (
        "        <com.oplus.settings.widget.preference.SettingsSimpleJumpPreference "
        'android:layout="@layout/coui_preference" '
        'android:title="Oplus 身份管理" '
        'android:key="oplus_identity_manager" '
        'android:order="3260" '
        'settings:layoutCategory="no_icon_and_summary">',
        '            <intent android:targetPackage="com.oplus.identitymanager" '
        'android:targetClass="com.oplus.identitymanager.MainActivity" />',
        "        </com.oplus.settings.widget.preference.SettingsSimpleJumpPreference>",
    )
)
path.write_text(text[:insert_at] + newline + insertion + text[insert_at:], encoding="utf-8", newline="")
PY
}

# The two legacy patch entry points are kept as explicit, fail-safe shims.  A
# caller that still requests them gets a clear status and the modern helper
# names remain available for all current device definitions.
fix_oldfaceunlock() {
    yellow "旧版人脸解锁补丁接口已停用，请使用显式 face-unlock 资源" \
        "Legacy face-unlock patch entry point is disabled; use an explicit face-unlock resource"
    return 1
}

patch_smartsidecar() {
    yellow "旧版 SmartSideBar 补丁接口已停用，请使用设备资源" \
        "Legacy SmartSideBar patch entry point is disabled; use a device resource"
    return 1
}

# Optional Oplus identity/PIF resources. The source tree deliberately stays
# outside the public checkout (large generated APK/tool inputs are downloaded
# from the release asset store when available), but these hooks make the
# optimized pipeline consume them when a maintainer supplies them.
install_oplus_identity_pif_assets() {
    local source_root="devices/common/oplus_identity_pif/ROM"
    local image_root="build/portrom/images"
    [[ -d "${source_root}" ]] || return 0

    local source_file relative target
    while IFS= read -r -d '' source_file; do
        relative="${source_file#"${source_root}/"}"
        target="${image_root}/${relative}"
        mkdir -p "$(dirname "${target}")" || return 1
        if [[ -x "${source_file}" ]]; then
            install -m 0755 "${source_file}" "${target}" || return 1
        else
            install -m 0644 "${source_file}" "${target}" || return 1
        fi
    done < <(find "${source_root}" -type f \( -path '*/system/bin/*' -o -path '*/system/etc/init/*' \) -print0)
}

install_property_compat_policy() {
    local source=""
    local candidate
    for candidate in \
        "devices/${base_product_device:-}/property_compat.json" \
        "devices/common/property_compat.json" \
        "resources/property_compat.json"; do
        if [[ -f "${candidate}" ]]; then
            source="${candidate}"
            break
        fi
    done
    [[ -n "${source}" ]] || return 0
    python3 -m json.tool "${source}" >/dev/null 2>&1 || {
        error "property_compat.json 格式无效: ${source}" \
            "Invalid property_compat.json syntax: ${source}"
        return 1
    }
    local destination="build/portrom/images/system_ext/etc/oplus/property_compat.json"
    mkdir -p "$(dirname "${destination}")" || return 1
    install -m 0644 "${source}" "${destination}" || return 1
    blue "已安装属性兼容策略: ${source}" \
        "Installed property compatibility policy: ${source}"
}

ensure_android_ext_shared_library() {
    local image_root="build/portrom/images"
    local target="${image_root}/my_bigball/non_overlay/app/GoogleExtShared/GoogleExtShared.apk"
    local source=""
    local candidate
    [[ -d "${image_root}/my_bigball" ]] || return 0
    if [[ ! -f "${target}" ]]; then
        for candidate in \
            "${image_root}/my_product/non_overlay/app/GoogleExtShared/GoogleExtShared.apk" \
            "build/baserom/images/my_product/non_overlay/app/GoogleExtShared/GoogleExtShared.apk"; do
            if [[ -f "${candidate}" ]]; then
                source="${candidate}"
                break
            fi
        done
        [[ -n "${source}" ]] || return 0
        mkdir -p "$(dirname "${target}")" || return 1
        mv -f -- "${source}" "${target}" || return 1
    fi

    local contexts="${image_root}/config/my_bigball_file_contexts"
    local fs_config="${image_root}/config/my_bigball_fs_config"
    if [[ -f "${contexts}" ]] && ! grep -qF '/my_bigball/non_overlay/app/GoogleExtShared' "${contexts}"; then
        printf '%s\tu:object_r:system_file:s0\n' \
            '/my_bigball/non_overlay/app/GoogleExtShared(/.*)?' >> "${contexts}"
    fi
    if [[ -f "${fs_config}" ]] && ! grep -qF 'my_bigball/non_overlay/app/GoogleExtShared' "${fs_config}"; then
        printf '%s\t0 0 755\n' 'my_bigball/non_overlay/app/GoogleExtShared' >> "${fs_config}"
    fi
}

ensure_oplus_camera_unit_sdk_permission() {
    local image_root="build/portrom/images"
    local overlay_jar="${image_root}/my_product/product_overlay/framework/com.oplus.camera.unit.sdk.jar"
    local product_jar="${image_root}/product/framework/com.oplus.camera.unit.sdk.jar"
    if [[ ! -f "${overlay_jar}" && ! -f "${product_jar}" ]]; then
        return 0
    fi

    local perm_dir
    for perm_dir in \
        "${image_root}/system/system/etc/permissions" \
        "${image_root}/system_ext/etc/permissions" \
        "${image_root}/product/etc/permissions" \
        "${image_root}/my_product/etc/permissions" \
        "${image_root}/my_product/product_overlay/etc/permissions" \
        "${image_root}/my_stock/etc/permissions"; do
        [[ -d "${perm_dir}" ]] || continue
        if grep -R -q 'name="com\.oplus\.camera\.unit\.sdk"' "${perm_dir}" 2>/dev/null; then
            return 0
        fi
    done

    local target_xml="${image_root}/my_product/etc/permissions/com.oplus.camera.unit.sdk.xml"
    mkdir -p "$(dirname "${target_xml}")" || return 1
    cat <<'EOF' > "${target_xml}"
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <library name="com.oplus.camera.unit.sdk"
        file="/product/framework/com.oplus.camera.unit.sdk.jar" />
</permissions>
EOF
    chmod 0644 "${target_xml}" 2>/dev/null || true

    local contexts="${image_root}/config/my_product_file_contexts"
    local fs_config="${image_root}/config/my_product_fs_config"
    if [[ -f "${contexts}" ]] && ! grep -qF '/my_product/etc/permissions/com\.oplus\.camera\.unit\.sdk\.xml' "${contexts}"; then
        printf '%s u:object_r:system_file:s0\n' \
            '/my_product/etc/permissions/com\.oplus\.camera\.unit\.sdk\.xml' >> "${contexts}"
    fi
    if [[ -f "${fs_config}" ]] && ! grep -qF 'my_product/etc/permissions/com.oplus.camera.unit.sdk.xml' "${fs_config}"; then
        printf '%s 0 0 0644\n' 'my_product/etc/permissions/com.oplus.camera.unit.sdk.xml' >> "${fs_config}"
    fi
    blue "已补充 OplusCamera unit SDK 共享库权限声明" \
        "Installed OplusCamera unit SDK shared-library permission XML"
}

_port::restore_stock_oplus_camera() {
    local base_images="build/baserom/images"
    local port_images="build/portrom/images"
    [[ -d "${base_images}" && -d "${port_images}" ]] || return 0

    local base_camera_apk=""
    local search_part
    for search_part in my_product my_stock product system_ext system vendor odm; do
        [[ -d "${base_images}/${search_part}" ]] || continue
        base_camera_apk="$(find "${base_images}/${search_part}" -type f -name 'OplusCamera.apk' -print -quit 2>/dev/null)"
        [[ -n "${base_camera_apk}" ]] && break
    done

    if [[ -z "${base_camera_apk}" && -s "${base_images}/my_stock.img" && ! -d "${base_images}/my_stock" ]]; then
        if type extract_partition >/dev/null 2>&1; then
            extract_partition "${base_images}/my_stock.img" "${base_images}" || return 1
            if [[ -d "${base_images}/my_stock" ]]; then
                : > "${base_images}/my_stock/.unpacked.done"
                base_camera_apk="$(find "${base_images}/my_stock" -type f -name 'OplusCamera.apk' -print -quit 2>/dev/null)"
            fi
        fi
    fi

    if [[ -z "${base_camera_apk}" ]]; then
        base_camera_apk="$(find "${base_images}" -type f -name 'OplusCamera.apk' -print -quit 2>/dev/null)"
    fi

    [[ -f "${base_camera_apk}" ]] || return 0

    local base_camera_dir
    base_camera_dir="$(dirname "${base_camera_apk}")"
    local rel_camera_dir="${base_camera_dir#${base_images}/}"
    local target_camera_dir="${port_images}/${rel_camera_dir}"
    local target_part="${rel_camera_dir%%/*}"
    if [[ ! -d "${port_images}/${target_part}" ]]; then
        rel_camera_dir="my_product/app/OplusCamera"
        target_camera_dir="${port_images}/${rel_camera_dir}"
    fi

    blue "恢复原厂相机 OplusCamera (${rel_camera_dir})" \
        "Restoring stock OplusCamera (${rel_camera_dir})"

    # Purge any donor OplusCamera directories across all partitions so donor
    # APKs or overlays cannot shadow the stock OplusCamera.
    find "${port_images}" -type d -name 'OplusCamera' -exec rm -rf -- {} + 2>/dev/null || true

    mkdir -p "${target_camera_dir}" || return 1
    cp -rf -- "${base_camera_dir}"/. "${target_camera_dir}/" || return 1

    if [[ -d "${base_images}/my_product/etc/camera" ]]; then
        mkdir -p "${port_images}/my_product/etc/camera" || return 1
        cp -rf -- "${base_images}/my_product/etc/camera"/. "${port_images}/my_product/etc/camera/" || return 1
    fi

    # Replace donor camera framework JARs/overlays with the stock ones.
    if [[ -d "${port_images}/my_product/product_overlay/framework" ]]; then
        rm -rf -- "${port_images}/my_product/product_overlay/framework"/com.oplus.camera.*.jar
        find "${port_images}/my_product/product_overlay/framework" -type f -name 'com.oplus.camera.*' -delete 2>/dev/null || true
    fi
    if [[ -d "${base_images}/my_product/product_overlay" ]]; then
        mkdir -p "${port_images}/my_product/product_overlay" || return 1
        cp -rf -- "${base_images}/my_product/product_overlay"/. "${port_images}/my_product/product_overlay/" || return 1
    fi
    if [[ -d "${port_images}/product/framework" ]]; then
        find "${port_images}/product/framework" -maxdepth 1 -type f -name 'com.oplus.camera.*' -delete 2>/dev/null || true
    fi
    if [[ -d "${base_images}/product/framework" ]]; then
        mkdir -p "${port_images}/product/framework" || return 1
        find "${base_images}/product/framework" -maxdepth 1 -type f -name 'com.oplus.camera.*' \
            -exec cp -f -- {} "${port_images}/product/framework/" \; || return 1
    fi

    if [[ -d "${base_images}/my_product/etc/permissions" ]]; then
        mkdir -p "${port_images}/my_product/etc/permissions" || return 1
        find "${base_images}/my_product/etc/permissions" -maxdepth 1 -type f \
            \( -name '*camera*.xml' -o -name '*unit.sdk*.xml' \) \
            -exec cp -f -- {} "${port_images}/my_product/etc/permissions/" \; || return 1
    fi

    ensure_oplus_camera_unit_sdk_permission || return 1
}

# Android 17 ports that retain a Qualcomm/Oplus HIDL IMS declaration need the
# VNDK-30-compatible IMS APK.  Select it only for HIDL-only manifests; an AIDL
# declaration or a missing release asset leaves the donor stack untouched.
_port::vintf_ims_hal_matches() {
    local manifest="${1:-}"
    local expected_format="${2:-}"
    [[ -f "${manifest}" ]] || return 1
    awk -v expected_format="${expected_format}" '
        BEGIN { RS="</hal>"; found=0 }
        {
            block=tolower($0)
            format_token="<hal[^>]*format[[:space:]]*=[[:space:]]*\"" expected_format "\""
            if (block ~ format_token &&
                (block ~ /<name>[[:space:]]*vendor\.qti\.hardware\.radio\.ims[[:space:]]*<\/name>/ ||
                 block ~ /<name>[[:space:]]*vendor\.oplus\.hardware\.ims[[:space:]]*<\/name>/ ||
                 block ~ /iimsradio/ || block ~ /ioplusimsradio/)) found=1
        }
        END { exit(found ? 0 : 1) }
    ' "${manifest}"
}

_port::patch_ims_stack_for_vndk30() {
    [[ "${port_android_version:-}" == 17 ]] || return 0
    local image_root="build/portrom/images"
    local ims_patch="${work_dir:-${PWD}}/devices/common/ims-hidl-android17.apk"
    local vintf_root manifest target
    local -a vintf_roots=(
        "${image_root}/vendor/etc/vintf"
        "${image_root}/odm/etc/vintf"
    )
    local -a hidl_manifests=()
    local -a aidl_manifests=()
    local -a stale_oat=(
        "priv-app/ims/oat/arm64/ims.odex"
        "priv-app/ims/oat/arm64/ims.vdex"
        "priv-app/qcrilmsgtunnel/oat/arm64/qcrilmsgtunnel.odex"
        "priv-app/qcrilmsgtunnel/oat/arm64/qcrilmsgtunnel.vdex"
        "app/QtiTelephonyService/oat/arm64/QtiTelephonyService.odex"
        "app/QtiTelephonyService/oat/arm64/QtiTelephonyService.vdex"
        "framework/oat/arm64/qcrilhook.odex"
        "framework/oat/arm64/qcrilhook.odex.fsv_meta"
        "framework/oat/arm64/qcrilhook.vdex"
        "framework/oat/arm64/qcrilhook.vdex.fsv_meta"
    )

    [[ -f "${ims_patch}" ]] || return 0
    for vintf_root in "${vintf_roots[@]}"; do
        [[ -d "${vintf_root}" ]] || continue
        while IFS= read -r -d '' manifest; do
            _port::vintf_ims_hal_matches "${manifest}" hidl && hidl_manifests+=("${manifest}")
            _port::vintf_ims_hal_matches "${manifest}" aidl && aidl_manifests+=("${manifest}")
        done < <(find "${vintf_root}" -type f -name '*.xml' ! -iname '*compatibility*' -print0 2>/dev/null)
    done
    (( ${#hidl_manifests[@]} > 0 && ${#aidl_manifests[@]} == 0 )) || return 0

    target="${image_root}/system_ext/priv-app/ims/ims.apk"
    mkdir -p "$(dirname "${target}")" || return 1
    cp -p -- "${ims_patch}" "${target}" || return 1
    for manifest in "${stale_oat[@]}"; do
        rm -f -- "${image_root}/system_ext/${manifest}" || return 1
    done
    blue "已启用 Qualcomm HIDL IMS 兼容包并清理旧 oat" \
        "Enabled the Qualcomm HIDL IMS compatibility APK and removed stale oat files"
}

_port::selinux_find_compiler() {
    local candidate
    for candidate in \
        "${work_dir:-${PWD}}/tools/host/secilc-3.11" \
        "${work_dir:-${PWD}}/secilc"; do
        [[ -x "${candidate}" ]] && { printf '%s\n' "${candidate}"; return 0; }
    done
    command -v secilc 2>/dev/null || return 1
}

_port::selinux_policy_version() {
    local file="build/portrom/images/vendor/etc/selinux/plat_sepolicy_vers.txt"
    local value="30.0"
    [[ -f "${file}" ]] && value=$(tr -d '[:space:]' < "${file}")
    [[ "${value}" =~ ^[0-9]+\.[0-9]+$ ]] || return 1
    printf '%s\n' "${value}"
}

# Rebuild an ODM precompiled split policy from the extracted framework/vendor
# CIL set.  Callers append only type-checked rules before invoking this helper;
# when no compatible secilc is available, retaining the donor precompiled blob
# is safer than aborting a whole otherwise-valid port.
_port::selinux_compile_split_policy() {
    local output="$1"
    local vendor_policy="$2"
    local vendor_public="$3"
    local system_ext_policy="$4"
    local product_policy="$5"
    local policy_version="$6"
    local system_cil="build/portrom/images/system/system/etc/selinux/plat_sepolicy.cil"
    local system_map_dir="build/portrom/images/system/system/etc/selinux/mapping"
    local vendor_dir="build/portrom/images/vendor/etc/selinux"
    local system_ext_dir="build/portrom/images/system_ext/etc/selinux"
    local product_dir="build/portrom/images/product/etc/selinux"
    local odm_cil="build/portrom/images/odm/etc/selinux/odm_sepolicy.cil"
    local -a inputs=("${system_cil}" "${system_map_dir}/${policy_version}.cil" "${vendor_policy}")
    [[ -f "${vendor_public}" ]] && inputs+=("${vendor_public}")
    [[ -f "${system_map_dir}/${policy_version}.compat.cil" ]] && inputs+=("${system_map_dir}/${policy_version}.compat.cil")
    [[ -f "${system_ext_policy}" ]] && inputs+=("${system_ext_policy}")
    [[ -f "${system_ext_dir}/mapping/${policy_version}.cil" ]] && inputs+=("${system_ext_dir}/mapping/${policy_version}.cil")
    [[ -f "${product_policy}" ]] && inputs+=("${product_policy}")
    [[ -f "${product_dir}/mapping/${policy_version}.cil" ]] && inputs+=("${product_dir}/mapping/${policy_version}.cil")
    [[ -f "${odm_cil}" ]] && inputs+=("${odm_cil}")
    local compiler
    compiler="$(_port::selinux_find_compiler)" || return 2
    "${compiler}" -m -M true -G -N -c "${policy_version%%.*}" \
        -o "${output}" -f /dev/null "${inputs[@]}"
}

_port::patch_performance_sepolicy() {
    case "${port_android_version:-}" in 15|16|17) ;; *) return 0 ;; esac
    case "${base_device_family:-}" in OPSM8250|OPSM8350) ;; *) return 0 ;; esac

    local image_root="build/portrom/images"
    local vendor_dir="${image_root}/vendor/etc/selinux"
    local system_ext_dir="${image_root}/system_ext/etc/selinux"
    local product_dir="${image_root}/product/etc/selinux"
    local odm_dir="${image_root}/odm/etc/selinux"
    local vendor_cil="${vendor_dir}/vendor_sepolicy.cil"
    local vendor_debug_cil="${vendor_dir}/vendor_sepolicy_debug.cil"
    local system_ext_cil="${system_ext_dir}/system_ext_sepolicy.cil"
    local system_ext_debug_cil="${system_ext_dir}/system_ext_sepolicy_debug.cil"
    local product_cil="${product_dir}/product_sepolicy.cil"
    local product_debug_cil="${product_dir}/product_sepolicy_debug.cil"
    local vendor_public="${vendor_dir}/plat_pub_versioned.cil"
    local vendor_public_debug="${vendor_dir}/plat_pub_versioned_debug.cil"
    [[ -f "${vendor_cil}" && -f "${vendor_debug_cil}" ]] || return 0
    grep -qE '^\(type hal_oplus_performance_aidl\)$' "${vendor_cil}" || return 0
    grep -qE '^\(type hal_oplus_performance_aidl_service\)$' "${vendor_cil}" || return 0
    grep -qE '^\(type hal_oplus_performance_aidl\)$' "${vendor_debug_cil}" || return 0
    grep -qE '^\(type hal_oplus_performance_aidl_service\)$' "${vendor_debug_cil}" || return 0

    local -a rules=(
        '(allow oplus_phonemanager_app hal_oplus_performance_aidl_service (service_manager (find)))'
        '(allow oplus_phonemanager_app hal_oplus_performance_aidl (binder (call transfer)))'
        '(allow hal_oplus_performance_aidl oplus_phonemanager_app (binder (transfer)))'
        '(allow oplus_phonemanager_app hal_oplus_performance_aidl (fd (use)))'
    )
    local target rule
    # Only add the dedicated-domain relationship when the domain exists in
    # both policy variants.  Android 17 still receives the radio compatibility
    # rules below even when a donor uses generic priv_app for PhoneManager.
    local domain_prod=false domain_debug=false candidate
    for candidate in "${system_ext_cil}" "${product_cil}" "${vendor_public}"; do
        [[ -f "${candidate}" ]] && grep -qE '^\(type oplus_phonemanager_app\)$' "${candidate}" && domain_prod=true
    done
    for candidate in "${system_ext_debug_cil}" "${product_debug_cil}" "${vendor_public_debug}"; do
        [[ -f "${candidate}" ]] && grep -qE '^\(type oplus_phonemanager_app\)$' "${candidate}" && domain_debug=true
    done
    if [[ "${domain_prod}" == true && "${domain_debug}" == true ]]; then
        for target in "${vendor_cil}" "${vendor_debug_cil}"; do
            for rule in "${rules[@]}"; do
                grep -qF -- "${rule}" "${target}" || printf '%s\n' "${rule}" >> "${target}" || return 1
            done
        done
    fi

    if [[ "${port_android_version}" == 17 ]]; then
        local -a radio_rules=(
            '(allow rild system_prop (file (read getattr map open)))'
            '(allow rild oplus_nw_exported_system_prop (file (read getattr map open)))'
            '(allow rild system_oplus_radio_prop (file (read getattr map open)))'
            '(allow rild vendor_ims_prop (property_service (set)))'
            '(allow rild vendor_ims_prop (file (read getattr map open)))'
            '(allow rild system_data_root_file (dir (write add_name remove_name search getattr open)))'
            '(allow rild system_data_root_file (file (write create getattr open)))'
            '(allow rild cache_file (dir (read write add_name remove_name search getattr open)))'
            '(allow rild cache_file (file (read write create getattr open)))'
            '(allow rild cache_file (lnk_file (read getattr open)))'
        )
        for target in "${vendor_cil}" "${vendor_debug_cil}"; do
            for rule in "${radio_rules[@]}"; do
                grep -qF -- "${rule}" "${target}" || printf '%s\n' "${rule}" >> "${target}" || return 1
            done
        done
    fi

    local policy_version compiler prod_tmp debug_tmp
    policy_version="$(_port::selinux_policy_version)" || return 0
    compiler="$(_port::selinux_find_compiler 2>/dev/null)" || {
        yellow "未找到兼容 secilc，保留 donor 预编译策略" "Compatible secilc unavailable; keeping donor precompiled policy"
        return 0
    }
    mkdir -p "${odm_dir}" || return 1
    prod_tmp=$(mktemp "${odm_dir}/.precompiled_sepolicy.XXXXXX") || return 1
    debug_tmp=$(mktemp "${odm_dir}/.precompiled_sepolicy_debug.XXXXXX") || { rm -f "${prod_tmp}"; return 1; }
    if ! "${compiler}" -m -M true -G -N -c "${policy_version%%.*}" \
        -o "${prod_tmp}" -f /dev/null \
        "${image_root}/system/system/etc/selinux/plat_sepolicy.cil" \
        "${image_root}/system/system/etc/selinux/mapping/${policy_version}.cil" \
        "${vendor_cil}" "${vendor_public}" "${system_ext_cil}" "${product_cil}" \
        "${image_root}/odm/etc/selinux/odm_sepolicy.cil" 2>/dev/null; then
        rm -f "${prod_tmp}" "${debug_tmp}"
        yellow "性能策略预编译失败，保留 donor 策略" "Performance policy precompile failed; keeping donor policy"
        return 0
    fi
    if ! "${compiler}" -m -M true -G -N -c "${policy_version%%.*}" \
        -o "${debug_tmp}" -f /dev/null \
        "${image_root}/system/system/etc/selinux/plat_sepolicy.cil" \
        "${image_root}/system/system/etc/selinux/mapping/${policy_version}.cil" \
        "${vendor_debug_cil}" "${vendor_public_debug}" "${system_ext_debug_cil}" "${product_debug_cil}" \
        "${image_root}/odm/etc/selinux/odm_sepolicy.cil" 2>/dev/null; then
        rm -f "${prod_tmp}" "${debug_tmp}"
        yellow "性能 debug 策略预编译失败，保留 donor 策略" "Performance debug policy precompile failed; keeping donor policy"
        return 0
    fi
    mv -f "${prod_tmp}" "${odm_dir}/precompiled_sepolicy" || return 1
    mv -f "${debug_tmp}" "${odm_dir}/precompiled_sepolicy_debug" || return 1
}

_port::patch_display_panel_sepolicy() {
    [[ "${base_product_device:-}" == OP4E5D ]] || return 0
    case "${port_android_version:-}" in 15|16|17) ;; *) return 0 ;; esac
    local image_root="build/portrom/images"
    local vendor_dir="${image_root}/vendor/etc/selinux"
    local vendor_cil="${vendor_dir}/vendor_sepolicy.cil"
    local vendor_debug_cil="${vendor_dir}/vendor_sepolicy_debug.cil"
    [[ -f "${vendor_cil}" && -f "${vendor_debug_cil}" ]] || return 0
    grep -qE '^\(type oplus_hal_displaypanelfeature\)$' "${vendor_cil}" || return 0
    grep -qE '^\(type vendor_qdisplay_service\)$' "${vendor_cil}" || return 0
    grep -qE '^\(type hal_graphics_composer_default\)$' "${vendor_cil}" || return 0

    local -a rules=(
        '(allow oplus_hal_displaypanelfeature vendor_qdisplay_service (service_manager (find)))'
        '(allow oplus_hal_displaypanelfeature hal_graphics_composer_default (binder (call)))'
    )
    local target rule
    for target in "${vendor_cil}" "${vendor_debug_cil}"; do
        for rule in "${rules[@]}"; do
            grep -qF -- "${rule}" "${target}" || printf '%s\n' "${rule}" >> "${target}" || return 1
        done
    done

    local policy_version compiler prod_tmp debug_tmp
    policy_version="$(_port::selinux_policy_version)" || return 0
    compiler="$(_port::selinux_find_compiler 2>/dev/null)" || return 0
    local odm_dir="${image_root}/odm/etc/selinux"
    mkdir -p "${odm_dir}" || return 1
    prod_tmp=$(mktemp "${odm_dir}/.precompiled_sepolicy.XXXXXX") || return 1
    debug_tmp=$(mktemp "${odm_dir}/.precompiled_sepolicy_debug.XXXXXX") || { rm -f "${prod_tmp}"; return 1; }
    if ! _port::selinux_compile_split_policy "${prod_tmp}" "${vendor_cil}" \
        "${vendor_dir}/plat_pub_versioned.cil" \
        "${image_root}/system_ext/etc/selinux/system_ext_sepolicy.cil" \
        "${image_root}/product/etc/selinux/product_sepolicy.cil" "${policy_version}" || \
       ! _port::selinux_compile_split_policy "${debug_tmp}" "${vendor_debug_cil}" \
        "${vendor_dir}/plat_pub_versioned_debug.cil" \
        "${image_root}/system_ext/etc/selinux/system_ext_sepolicy_debug.cil" \
        "${image_root}/product/etc/selinux/product_sepolicy_debug.cil" "${policy_version}"; then
        rm -f "${prod_tmp}" "${debug_tmp}"
        return 0
    fi
    mv -f "${prod_tmp}" "${odm_dir}/precompiled_sepolicy" || return 1
    mv -f "${debug_tmp}" "${odm_dir}/precompiled_sepolicy_debug" || return 1
}

# Android 16/17 frameworks enable the netlink_xperm policy capability, so every
# NETLINK_ROUTE message now needs the generic "nlmsg" permission plus an allowx
# range.  Legacy vendor domains only carry nlmsg_read/nlmsg_write and are denied
# at boot (netmgrd, oplus_dump_netcfg).  A few Oplus vendor HALs also miss
# socket/device permissions that the newer framework exercises.  Every rule is
# type-gated, appended idempotently, and applied when init compiles the split
# policy at boot (the port always changes plat_sepolicy, so the ODM
# precompiled blob hash no longer matches).
_port::patch_legacy_vendor_sepolicy() {
    [[ "${PORT_DISABLE_LEGACY_SEPOLICY_FIX:-false}" == true ]] && return 0
    case "${port_android_version:-}" in 16|17) ;; *) return 0 ;; esac
    local base_ver="${base_android_version:-}"
    if [[ "${base_ver}" =~ ^[0-9]+$ ]] && (( base_ver >= port_android_version )); then
        return 0
    fi

    local image_root="${work_dir:-.}/build/portrom/images"
    local plat_cil="${image_root}/system/system/etc/selinux/plat_sepolicy.cil"
    local vendor_dir="${image_root}/vendor/etc/selinux"
    local system_ext_dir="${image_root}/system_ext/etc/selinux"
    [[ -f "${plat_cil}" && -f "${vendor_dir}/vendor_sepolicy.cil" ]] || return 0
    # Only meaningful when the framework policy knows the generic nlmsg perm.
    local have_nlmsg=false
    grep -Eq '^\(class netlink_route_socket \([^)]*[[:space:]]nlmsg[[:space:]]*\)\)' "${plat_cil}" && have_nlmsg=true

    _legacy_sepolicy_has_type() {
        local type_name="$1" file
        for file in "${vendor_dir}/vendor_sepolicy.cil" \
            "${system_ext_dir}/system_ext_sepolicy.cil" "${plat_cil}"; do
            [[ -f "${file}" ]] && grep -qE "^\\(type ${type_name}\\)$" "${file}" && return 0
        done
        return 1
    }

    _legacy_sepolicy_append() {
        local rule target
        local base_cil="$1"; shift
        for target in "${base_cil}.cil" "${base_cil}_debug.cil"; do
            [[ -f "${target}" ]] || continue
            for rule in "$@"; do
                grep -qxF -- "${rule}" "${target}" || printf '%s\n' "${rule}" >> "${target}" || return 1
            done
        done
    }

    local added=0
    if [[ "${have_nlmsg}" == true ]] && _legacy_sepolicy_has_type vendor_netmgrd; then
        _legacy_sepolicy_append "${vendor_dir}/vendor_sepolicy" \
            '(allow vendor_netmgrd self (netlink_route_socket (nlmsg)))' \
            '(allowx vendor_netmgrd self (nlmsg netlink_route_socket ((range 0x10 0x7a))))' || return 1
        added=1
    fi
    if [[ "${have_nlmsg}" == true ]] && _legacy_sepolicy_has_type oplus_dump_netcfg \
        && [[ -f "${system_ext_dir}/system_ext_sepolicy.cil" ]]; then
        # 0x1e (RTM_GETNEIGH) stays excluded, matching the platform's
        # neighbour-table privacy restrictions.
        _legacy_sepolicy_append "${system_ext_dir}/system_ext_sepolicy" \
            '(allow oplus_dump_netcfg self (netlink_route_socket (nlmsg)))' \
            '(allowx oplus_dump_netcfg self (nlmsg netlink_route_socket ((range 0x10 0x1d) (range 0x1f 0x7a))))' || return 1
        added=1
    fi
    if _legacy_sepolicy_has_type hal_cryptoeng_oplus \
        && grep -qE '^\(class qipcrtr_socket[[:space:]]' "${plat_cil}"; then
        _legacy_sepolicy_append "${vendor_dir}/vendor_sepolicy" \
            '(allow hal_cryptoeng_oplus self (qipcrtr_socket (create read write getattr setattr lock append bind connect getopt setopt shutdown)))' || return 1
        added=1
    fi
    if _legacy_sepolicy_has_type hal_urcc_default && _legacy_sepolicy_has_type vendor_latency_device; then
        _legacy_sepolicy_append "${vendor_dir}/vendor_sepolicy" \
            '(allow hal_urcc_default vendor_latency_device (chr_file (open read write getattr ioctl)))' || return 1
        added=1
    fi
    if _legacy_sepolicy_has_type criticallog && _legacy_sepolicy_has_type hal_project_oplus_aidl; then
        _legacy_sepolicy_append "${vendor_dir}/vendor_sepolicy" \
            '(allow criticallog hal_project_oplus_aidl (binder (call)))' || return 1
        added=1
    fi
    if _legacy_sepolicy_has_type occe_create && _legacy_sepolicy_has_type servicemanager; then
        _legacy_sepolicy_append "${vendor_dir}/vendor_sepolicy" \
            '(allow occe_create servicemanager (binder (call)))' || return 1
        added=1
    fi
    if _legacy_sepolicy_has_type rild && _legacy_sepolicy_has_type system_app; then
        _legacy_sepolicy_append "${vendor_dir}/vendor_sepolicy" \
            '(allow rild system_app (binder (call)))' || return 1
        added=1
    fi
    if _legacy_sepolicy_has_type hal_oplus_rpmh_aidl_default && _legacy_sepolicy_has_type vndbinder_device; then
        _legacy_sepolicy_append "${vendor_dir}/vendor_sepolicy" \
            '(allow hal_oplus_rpmh_aidl_default vndbinder_device (chr_file (ioctl read write getattr lock append map open)))' || return 1
        added=1
    fi
    unset -f _legacy_sepolicy_has_type _legacy_sepolicy_append
    if (( added )); then
        green "已为旧 vendor 补充 Android 16/17 SELinux 兼容规则" \
            "Added Android 16/17 SELinux compatibility rules for the legacy vendor"
        (
            cd "${work_dir:-.}" || exit 0
            local rel_root="build/portrom/images"
            local odm_dir="${rel_root}/odm/etc/selinux"
            local policy_version compiler prod_tmp debug_tmp
            compiler="$(_port::selinux_find_compiler 2>/dev/null)" || exit 0
            policy_version="$(_port::selinux_policy_version 2>/dev/null)" || exit 0
            mkdir -p "${odm_dir}" || exit 0
            prod_tmp=$(mktemp "${odm_dir}/.precompiled_sepolicy.XXXXXX") || exit 0
            debug_tmp=$(mktemp "${odm_dir}/.precompiled_sepolicy_debug.XXXXXX") || { rm -f "${prod_tmp}"; exit 0; }
            if ! _port::selinux_compile_split_policy "${prod_tmp}" \
                "${rel_root}/vendor/etc/selinux/vendor_sepolicy.cil" \
                "${rel_root}/vendor/etc/selinux/plat_pub_versioned.cil" \
                "${rel_root}/system_ext/etc/selinux/system_ext_sepolicy.cil" \
                "${rel_root}/product/etc/selinux/product_sepolicy.cil" \
                "${policy_version}" 2>/dev/null || \
               ! _port::selinux_compile_split_policy "${debug_tmp}" \
                "${rel_root}/vendor/etc/selinux/vendor_sepolicy_debug.cil" \
                "${rel_root}/vendor/etc/selinux/plat_pub_versioned_debug.cil" \
                "${rel_root}/system_ext/etc/selinux/system_ext_sepolicy_debug.cil" \
                "${rel_root}/product/etc/selinux/product_sepolicy_debug.cil" \
                "${policy_version}" 2>/dev/null; then
                rm -f "${prod_tmp}" "${debug_tmp}"
                exit 0
            fi
            mv -f "${prod_tmp}" "${odm_dir}/precompiled_sepolicy" || rm -f "${prod_tmp}" "${debug_tmp}"
            mv -f "${debug_tmp}" "${odm_dir}/precompiled_sepolicy_debug" || rm -f "${debug_tmp}"
        ) || true
    fi
    return 0
}

# Disable or guard legacy init services and hooks that fail on enforcing
# cross-version ports (e.g., debug su shells, missing container rootfs, or
# unbacked Qualcomm virtualization services).
_port::patch_legacy_init_services() {
    [[ "${PORT_DISABLE_LEGACY_INIT_FIX:-false}" == true ]] && return 0
    case "${port_android_version:-}" in 16|17) ;; *) return 0 ;; esac
    local base_ver="${base_android_version:-}"
    if [[ "${base_ver}" =~ ^[0-9]+$ ]] && (( base_ver >= port_android_version )); then
        return 0
    fi

    local image_root="${work_dir:-.}/build/portrom/images"
    local init_rc="${image_root}/system/system/etc/init/hw/init.rc"
    local a2l_sh="${image_root}/system/system/bin/a2lrootfs.sh"
    local init_target_rc="${image_root}/vendor/etc/init/hw/init.target.rc"
    local changed=0 tmp=""

    if [[ -f "${init_rc}" ]] && grep -Eq '^[[:space:]]*exec_start[[:space:]]+dump_storaged_appio([[:space:]]|$)' "${init_rc}"; then
        tmp=$(mktemp "${init_rc}.XXXXXX") || return 1
        if awk '
            /^[[:space:]]*exec_start[[:space:]]+dump_storaged_appio([[:space:]]|$)/ {
                match($0, /^[[:space:]]*/)
                indent = substr($0, 1, RLENGTH)
                rest = substr($0, RLENGTH + 1)
                print indent "# Disabled for enforcing port builds: " rest
                next
            }
            { print }
        ' "${init_rc}" > "${tmp}"; then
            chmod --reference="${init_rc}" "${tmp}" 2>/dev/null || true
            mv -f -- "${tmp}" "${init_rc}" || { rm -f -- "${tmp}"; return 1; }
            changed=1
        else
            rm -f -- "${tmp}"
            return 1
        fi
    fi

    if [[ -f "${a2l_sh}" ]] && grep -Eq '^[[:space:]]*set_timezone[[:space:]]*\(\)' "${a2l_sh}" \
        && ! grep -Fq '# Guard: skip container timezone setup when a2lrootfs is absent' "${a2l_sh}"; then
        tmp=$(mktemp "${a2l_sh}.XXXXXX") || return 1
        if python3 - "${a2l_sh}" "${tmp}" <<'PY'
import re
import sys

src, dst = sys.argv[1], sys.argv[2]
with open(src, 'r', encoding='utf-8', errors='surrogateescape') as f:
    lines = f.readlines()

guard = [
    '    # Guard: skip container timezone setup when a2lrootfs is absent\n',
    '    if [ ! -f "$rootfs/usrimg" ] && [ ! -d "$rootfs/usr/share/zoneinfo" ]; then\n',
    '        return 0\n',
    '    fi\n',
]

out = []
inserted = False
i = 0
while i < len(lines):
    line = lines[i]
    out.append(line)
    if not inserted:
        m = re.match(r'^\s*set_timezone\s*\(\)\s*(\{)?\s*$', line)
        if m:
            if m.group(1):
                out.extend(guard)
                inserted = True
            else:
                j = i + 1
                while j < len(lines):
                    out.append(lines[j])
                    if lines[j].strip().startswith('{'):
                        out.extend(guard)
                        inserted = True
                        i = j
                        break
                    j += 1
    i += 1

if not inserted:
    sys.exit(2)

with open(dst, 'w', encoding='utf-8', errors='surrogateescape') as f:
    f.writelines(out)
PY
        then
            chmod --reference="${a2l_sh}" "${tmp}" 2>/dev/null || true
            mv -f -- "${tmp}" "${a2l_sh}" || { rm -f -- "${tmp}"; return 1; }
            changed=1
        else
            rm -f -- "${tmp}"
            return 1
        fi
    fi

    if [[ -f "${init_target_rc}" ]] \
        && grep -Eq '^[[:space:]]*(enable|start)[[:space:]]+vendor\.qvirtmgr([[:space:]]|$)' "${init_target_rc}" \
        && ! grep -rq 'vendor\.qti\.qvirt' "${image_root}/vendor/etc/vintf" 2>/dev/null; then
        tmp=$(mktemp "${init_target_rc}.XXXXXX") || return 1
        if awk '
            /^[[:space:]]*(enable|start)[[:space:]]+vendor\.qvirtmgr([[:space:]]|$)/ {
                match($0, /^[[:space:]]*/)
                indent = substr($0, 1, RLENGTH)
                rest = substr($0, RLENGTH + 1)
                print indent "# Disabled: vendor lacks vendor.qti.qvirt backend: " rest
                next
            }
            { print }
        ' "${init_target_rc}" > "${tmp}"; then
            chmod --reference="${init_target_rc}" "${tmp}" 2>/dev/null || true
            mv -f -- "${tmp}" "${init_target_rc}" || { rm -f -- "${tmp}"; return 1; }
            changed=1
        else
            rm -f -- "${tmp}"
            return 1
        fi
    fi

    if (( changed )); then
        green "已修复旧 vendor 兼容 init 服务配置" \
            "Patched legacy vendor incompatible init services"
    fi
    return 0
}
_port::postdata_badging_lines() {
    local apk="$1"
    "${PORT_POSTDATA_AAPT2}" dump badging "${apk}" 2>/dev/null \
        | sed -n -e '/^package: /p' -e '/^overlay: /p' \
            -e '/^sdkVersion:/p' -e '/^targetSdkVersion:/p'
}

_port::postdata_wifi_bool_true() {
    local apk="$1"
    "${PORT_POSTDATA_AAPT2}" dump resources "${apk}" 2>/dev/null | awk '
        /bool\/config_wifiChannelUtilizationOverrideEnabled/ { seen = 1; next }
        seen && /^[[:space:]]*resource / { exit }
        seen && /^[[:space:]]*\(\)[[:space:]]+true[[:space:]]*$/ { found = 1; exit }
        END { exit(found ? 0 : 1) }
    '
}

_port::postdata_backup_once() {
    local source_file="$1"
    local backup_file="$2"

    [[ -f "${source_file}" ]] || return 0
    if [[ ! -e "${backup_file}" ]]; then
        mkdir -p "$(dirname "${backup_file}")" || return 1
        cp -p -- "${source_file}" "${backup_file}" || return 1
    fi
}

a17_patch_vendor_context_file() {
    local a17_contexts_file="$1"
    local a17_backup_file="$2"
    local a17_tmp_file="${a17_contexts_file}.a17.$$"

    [[ -f "${a17_contexts_file}" ]] || return 2
    if [[ ! -e "${a17_backup_file}" ]]; then
        mkdir -p "$(dirname "${a17_backup_file}")" || return 1
        cp -p -- "${a17_contexts_file}" "${a17_backup_file}" || return 1
    fi

    # Keep explicit overlay APK entries compatible with Android 17's
    # vendor_overlay_file type.  The recursive rule below covers any other
    # vendor overlay files introduced by the port.
    if ! awk '
        BEGIN {
            count = split("FrameworksResTarget_Vendor SecureElementResTarget_Vendor WifiResMainlineTarget WifiResMainlineTarget_spf WifiResTarget WifiResTarget_spf", names, " ");
        }
        {
            for (i = 1; i <= count; ++i) {
                if (index($0, "/vendor/overlay/" names[i]) == 1)
                    sub(/u:object_r:vendor_file:s0[[:space:]]*$/, "u:object_r:vendor_overlay_file:s0");
            }
            print;
        }
    ' "${a17_contexts_file}" > "${a17_tmp_file}"; then
        rm -f -- "${a17_tmp_file}"
        return 1
    fi
    mv -f -- "${a17_tmp_file}" "${a17_contexts_file}" || {
        rm -f -- "${a17_tmp_file}"
        return 1
    }

    grep -Fq '/vendor/overlay(/.*)? u:object_r:vendor_overlay_file:s0' "${a17_contexts_file}" || \
        printf '%s\n' '/vendor/overlay(/.*)? u:object_r:vendor_overlay_file:s0' >> "${a17_contexts_file}" || return 1
    grep -Eq '^/dev/ion[[:space:]]' "${a17_contexts_file}" || \
        printf '%s\n' '/dev/ion u:object_r:ion_device:s0' >> "${a17_contexts_file}" || return 1
    grep -Fq '/vendor/overlay(/.*)? u:object_r:vendor_overlay_file:s0' "${a17_contexts_file}" && \
        grep -Eq '^/dev/ion[[:space:]]+u:object_r:ion_device:s0$' "${a17_contexts_file}"
}

_port::postdata_patch_selinux_context_file() {
    local contexts_file="$1"
    local temp_file

    [[ -f "${contexts_file}" ]] || return 1
    temp_file="${contexts_file}.postdata.$$"

    # The old vendor file-contexts generated by the base ROM explicitly label
    # several overlay APKs as vendor_file.  Android 17's zygote and
    # secure_element domains require vendor_overlay_file instead.  Match by
    # basename so both escaped (\.apk) and unescaped input formats work.
    awk '
        BEGIN {
            count = split("FrameworksResTarget_Vendor SecureElementResTarget_Vendor WifiResMainlineTarget WifiResMainlineTarget_spf WifiResTarget WifiResTarget_spf", names, " ");
        }
        {
            for (i = 1; i <= count; ++i) {
                if (index($0, "/vendor/overlay/" names[i]) == 1)
                    sub(/u:object_r:vendor_file:s0[[:space:]]*$/, "u:object_r:vendor_overlay_file:s0");
            }
            print;
        }
    ' "${contexts_file}" > "${temp_file}" || {
        rm -f -- "${temp_file}"
        return 1
    }
    mv -f -- "${temp_file}" "${contexts_file}" || return 1

    # A vendor-specific recursive rule is needed when the platform
    # plat_file_contexts is not consulted for this mixed-ROM vendor tree.
    if ! grep -Fq '/vendor/overlay(/.*)?' "${contexts_file}"; then
        printf '/vendor/overlay(/.*)? u:object_r:vendor_overlay_file:s0\n' >> "${contexts_file}" || return 1
    fi
    if ! grep -Eq '^/dev/ion[[:space:]]' "${contexts_file}"; then
        printf '/dev/ion u:object_r:ion_device:s0\n' >> "${contexts_file}" || return 1
    fi
}

_port::postdata_patch_selinux_contexts() {
    local images_root="$1"
    local backup_root="$2"
    local config_contexts="${images_root}/config/vendor_file_contexts"
    local runtime_contexts="${images_root}/vendor/etc/selinux/vendor_file_contexts"

    if [[ ! -f "${config_contexts}" ]]; then
        error "缺少 vendor_file_contexts，无法修复 EROFS 标签: ${config_contexts}" \
            "vendor_file_contexts is missing; cannot fix EROFS labels: ${config_contexts}"
        return 1
    fi
    _port::postdata_backup_once "${config_contexts}" \
        "${backup_root}/originals/selinux/config_vendor_file_contexts" || return 1
    _port::postdata_patch_selinux_context_file "${config_contexts}" || return 1

    # This file is consumed by later restorecon operations.  Some vendor
    # packages omit it because the platform copy normally supplies the rules;
    # keep that omission non-fatal while still fixing it when present.
    if [[ -f "${runtime_contexts}" ]]; then
        _port::postdata_backup_once "${runtime_contexts}" \
            "${backup_root}/originals/selinux/vendor_file_contexts" || return 1
        _port::postdata_patch_selinux_context_file "${runtime_contexts}" || return 1
    else
        yellow "未找到运行时 vendor_file_contexts，跳过运行时标签补丁" \
            "Runtime vendor_file_contexts is absent; skipping runtime label patch"
    fi
    green "Android 17 SELinux 标签已修复（vendor overlay、/dev/ion）" \
        "Android 17 SELinux labels fixed (vendor overlays and /dev/ion)"
}

_port::postdata_install_omapi_manifest() {
    local images_root="$1"
    local backup_root="$2"
    local source_file="devices/common/android17_compat/odm/etc/vintf/manifest/secure_element_omapi_service.xml"
    local target_file="${images_root}/odm/etc/vintf/manifest/secure_element_omapi_service.xml"

    if [[ ! -f "${source_file}" ]]; then
        error "缺少 Android 17 OMAPI VINTF 片段: ${source_file}" \
            "Android 17 OMAPI VINTF fragment is missing: ${source_file}"
        return 1
    fi
    mkdir -p "$(dirname "${target_file}")" || return 1
    if cmp -s "${source_file}" "${target_file}"; then
        green "android.se.omapi VINTF 声明已存在，保留当前文件" \
            "android.se.omapi VINTF declaration is already present"
        return 0
    fi
    _port::postdata_backup_once "${target_file}" \
        "${backup_root}/originals/odm/etc/vintf/manifest/secure_element_omapi_service.xml" || return 1
    cp -p -- "${source_file}" "${target_file}" || return 1
    if ! grep -Eq '<name>android\.se\.omapi</name>|<name>ISecureElementService</name>|<instance>default</instance>' \
        "${target_file}"; then
        error "安装后的 OMAPI VINTF 片段校验失败" \
            "Installed OMAPI VINTF fragment failed validation"
        return 1
    fi
    green "已补齐 android.se.omapi/ISecureElementService VINTF 声明" \
        "Added android.se.omapi/ISecureElementService VINTF declaration"
}

_port::postdata_disable_incompatible_loc_sys_service() {
    local images_root="$1"
    local backup_root="$2"
    local rc_file="${images_root}/system_ext/etc/init/loc_sys_service.rc"
    local temp_file

    [[ -f "${rc_file}" ]] || {
        yellow "未找到 loc_sys_service.rc，跳过旧 vendor GNSS AIDL 客户端修复" \
            "loc_sys_service.rc is absent; skipping the legacy-vendor GNSS AIDL client fix"
        return 0
    }

    # Android 17's loc_sys_service is only a client of the Qualcomm AIDL
    # extension vendor.qti.gnss.ILocAidlGnss/default.  The reused Android 11
    # vendor supplies the older HIDL services (ILocHidlGnss/gnss_vendor)
    # instead.  Leaving this client enabled makes servicemanager retry a
    # missing lazy service forever, once per second.  Keep the legacy HIDL
    # gnss_service untouched and disable only this optional A17 client.
    if ! grep -Eq '^[[:space:]]+disabled[[:space:]]*$' "${rc_file}" \
        || grep -Eq '^[[:space:]]*start[[:space:]]+loc_sys_service[[:space:]]*$' "${rc_file}" \
        || grep -Eq '^on[[:space:]]+early-boot[[:space:]]*$' "${rc_file}"; then
        _port::postdata_backup_once "${rc_file}" \
            "${backup_root}/originals/system_ext/etc/init/loc_sys_service.rc" || return 1
        temp_file="${rc_file}.postdata.$$"
        awk '
            /^service[[:space:]]+loc_sys_service[[:space:]]/ {
                print
                in_service = 1
                next
            }
            in_service && /^[[:space:]]+disabled[[:space:]]*$/ {
                have_disabled = 1
                print
                next
            }
            in_service && /^[[:space:]]+class[[:space:]]+main[[:space:]]*$/ {
                print
                if (!have_disabled) {
                    print "    disabled"
                    have_disabled = 1
                }
                next
            }
            /^[[:space:]]*on[[:space:]]+early-boot[[:space:]]*$/ {
                print "# Disabled: Android 11 vendor has no Qualcomm GNSS AIDL backend."
                next
            }
            /^[[:space:]]+start[[:space:]]+loc_sys_service[[:space:]]*$/ {
                print "# Disabled: loc_sys_service requires vendor.qti.gnss.ILocAidlGnss/default."
                next
            }
            { print }
            END { exit(have_disabled ? 0 : 1) }
        ' "${rc_file}" > "${temp_file}" || {
            rm -f -- "${temp_file}"
            error "无法禁用不兼容的 loc_sys_service" \
                "Could not disable the incompatible loc_sys_service"
            return 1
        }
        mv -f -- "${temp_file}" "${rc_file}" || return 1
    fi

    if ! grep -Eq '^[[:space:]]+disabled[[:space:]]*$' "${rc_file}" \
        || grep -Eq '^[[:space:]]*start[[:space:]]+loc_sys_service[[:space:]]*$' "${rc_file}" \
        || grep -Eq '^on[[:space:]]+early-boot[[:space:]]*$' "${rc_file}"; then
        error "loc_sys_service 禁用校验失败" \
            "loc_sys_service disable validation failed"
        return 1
    fi
    green "已禁用依赖 AIDL GNSS 的 loc_sys_service，保留旧 HIDL GNSS" \
        "Disabled the AIDL-dependent loc_sys_service; legacy HIDL GNSS remains enabled"
}

_port::postdata_patch_framework_vintf_compat() {
    local images_root="$1"
    local backup_root="$2"
    local matrix_dir="${images_root}/system/system/etc/vintf"
    local fcm5_target="${matrix_dir}/compatibility_matrix.5.xml"
    local device_matrix="${matrix_dir}/compatibility_matrix.device.xml"
    local system_ext_manifest="${images_root}/system_ext/etc/vintf/manifest.xml"
    local fcm5_source=""
    local candidate
    local temp_file
    local need_memtrack=0
    local need_gnss=0
    local -a fcm5_candidates=(
        "devices/common/android17_compat/system/etc/vintf/compatibility_matrix.5.xml"
        "build/ColorOS17_PLK110_17.0.0.1/extracted/system/system/etc/vintf/compatibility_matrix.5.xml"
        "build/portrom_16.0.8/images/system/system/etc/vintf/compatibility_matrix.5.xml"
    )

    [[ -d "${matrix_dir}" ]] || {
        error "缺少 framework VINTF 目录: ${matrix_dir}" \
            "Framework VINTF directory is missing: ${matrix_dir}"
        return 1
    }
    [[ -f "${device_matrix}" ]] || {
        error "缺少 device compatibility matrix: ${device_matrix}" \
            "Device compatibility matrix is missing: ${device_matrix}"
        return 1
    }

    # Android 11 vendor advertises target-level/FCM 5.  Android 17 no longer
    # installs compatibility_matrix.5.xml by default, so VintfObject rejects
    # the vendor before ActivityTaskManager can consider the build consistent.
    if [[ -f "${fcm5_target}" ]]; then
        if ! grep -Eq '<compatibility-matrix[^>]*level="5"' "${fcm5_target}"; then
            error "现有 compatibility_matrix.5.xml 不是 FCM 5 矩阵" \
                "Existing compatibility_matrix.5.xml is not an FCM 5 matrix"
            return 1
        fi
    else
        for candidate in "${fcm5_candidates[@]}"; do
            if [[ -f "${candidate}" ]] && \
                grep -Eq '<compatibility-matrix[^>]*level="5"' "${candidate}"; then
                fcm5_source="${candidate}"
                break
            fi
        done
        if [[ -z "${fcm5_source}" ]]; then
            error "找不到可信的 FCM 5 compatibility matrix 来源" \
                "Could not find a trusted FCM 5 compatibility matrix source"
            return 1
        fi
        _port::postdata_backup_once "${fcm5_target}" \
            "${backup_root}/originals/system/system/etc/vintf/compatibility_matrix.5.xml" || return 1
        mkdir -p "${matrix_dir}" || return 1
        cp -p -- "${fcm5_source}" "${fcm5_target}" || return 1
        if ! grep -Eq '<compatibility-matrix[^>]*level="5"' "${fcm5_target}"; then
            error "安装后的 FCM 5 compatibility matrix 校验失败" \
                "Installed FCM 5 compatibility matrix failed validation"
            return 1
        fi
        green "已补齐 FCM 5 framework compatibility matrix" \
            "Installed the FCM 5 framework compatibility matrix"
    fi

    # The reused vendor boots a 4.19.325 kernel.  A stock V17 FCM 5 matrix
    # only lists the Android R 5.4 kernel, so accepting FCM 5 alone is not
    # enough: VintfObject still rejects the build at boot.  Keep this narrow
    # 4.19.110 requirement alongside the stock entry; the running 4.19.325
    # kernel satisfies it.
    if ! grep -Fq '<kernel version="4.19.110" level="5"/>' "${fcm5_target}"; then
        _port::postdata_backup_once "${fcm5_target}" \
            "${backup_root}/originals/system/system/etc/vintf/compatibility_matrix.5.xml" || return 1
        temp_file="${fcm5_target}.postdata.$$"
        awk '
            !inserted && /<compatibility-matrix[^>]*level="5"/ {
                print
                print "    <!-- The reused Android 11 vendor boots a 4.19.325 kernel. -->"
                print "    <kernel version=\"4.19.110\" level=\"5\"/>"
                inserted = 1
                next
            }
            { print }
            END { exit(inserted ? 0 : 1) }
        ' "${fcm5_target}" > "${temp_file}" || {
            rm -f -- "${temp_file}"
            error "无法在 FCM 5 matrix 中加入 4.19 内核兼容项" \
                "Could not add the 4.19 kernel compatibility entry to FCM 5"
            return 1
        }
        mv -f -- "${temp_file}" "${fcm5_target}" || return 1
    fi

    # The V17 framework matrix omitted the policy version used by this Android
    # 11 vendor.  Keep all newer entries and add only the compatible 30.0 line.
    if ! grep -Fq '<sepolicy-version>30.0</sepolicy-version>' "${device_matrix}"; then
        _port::postdata_backup_once "${device_matrix}" \
            "${backup_root}/originals/system/system/etc/vintf/compatibility_matrix.device.xml" || return 1
        temp_file="${device_matrix}.postdata.$$"
        awk '
            {
                print
                if (!inserted && index($0, "<kernel-sepolicy-version>30</kernel-sepolicy-version>")) {
                    print "        <sepolicy-version>30.0</sepolicy-version>"
                    inserted = 1
                }
            }
            END { exit(inserted ? 0 : 1) }
        ' "${device_matrix}" > "${temp_file}" || {
            rm -f -- "${temp_file}"
            error "无法在 framework matrix 中加入 sepolicy 30.0" \
                "Could not add sepolicy 30.0 to the framework matrix"
            return 1
        }
        mv -f -- "${temp_file}" "${device_matrix}" || return 1
    fi

    [[ -f "${system_ext_manifest}" ]] || {
        error "缺少 system_ext framework manifest: ${system_ext_manifest}" \
            "system_ext framework manifest is missing: ${system_ext_manifest}"
        return 1
    }
    if ! awk '
        /<vendor-ndk>/ { in_ndk = 1 }
        in_ndk && /<version>30<\/version>/ { found = 1 }
        in_ndk && /<\/vendor-ndk>/ { in_ndk = 0 }
        END { exit(found ? 0 : 1) }
    ' "${system_ext_manifest}"; then
        _port::postdata_backup_once "${system_ext_manifest}" \
            "${backup_root}/originals/system_ext/etc/vintf/manifest.xml" || return 1
        temp_file="${system_ext_manifest}.postdata.$$"
        awk '
            !inserted && index($0, "<vendor-ndk>") {
                print "    <vendor-ndk>"
                print "        <version>30</version>"
                print "    </vendor-ndk>"
                inserted = 1
            }
            { print }
            END { exit(inserted ? 0 : 1) }
        ' "${system_ext_manifest}" > "${temp_file}" || {
            rm -f -- "${temp_file}"
            error "无法在 system_ext manifest 中加入 vendor-ndk 30" \
                "Could not add vendor-ndk 30 to the system_ext manifest"
            return 1
        }
        mv -f -- "${temp_file}" "${system_ext_manifest}" || return 1
    fi

    # The reused Android 11 vendor manifest still exposes these HIDL HALs.
    # They are harmless compatibility declarations; the running services stay
    # supplied by the vendor image and are not replaced by an AIDL stub.
    grep -Fq '<name>android.hardware.memtrack</name>' "${device_matrix}" || need_memtrack=1
    grep -Fq '<name>ILocHidlGnss</name>' "${device_matrix}" || need_gnss=1
    if [[ "${need_memtrack}" -eq 1 || "${need_gnss}" -eq 1 ]]; then
        _port::postdata_backup_once "${device_matrix}" \
            "${backup_root}/originals/system/system/etc/vintf/compatibility_matrix.device.xml" || return 1
        temp_file="${device_matrix}.postdata.$$"
        awk -v add_memtrack="${need_memtrack}" -v add_gnss="${need_gnss}" '
            {
                print
                if (!inserted && index($0, "<name>vendor.qti.esepowermanager</name>")) {
                    in_anchor = 1
                }
                if (in_anchor && !inserted && index($0, "</hal>")) {
                    if (add_memtrack == 1) {
                        print "    <hal format=\"hidl\" optional=\"true\">"
                        print "        <name>android.hardware.memtrack</name>"
                        print "        <version>1.0</version>"
                        print "        <interface>"
                        print "            <name>IMemtrack</name>"
                        print "            <instance>default</instance>"
                        print "        </interface>"
                        print "    </hal>"
                    }
                    if (add_gnss == 1) {
                        print "    <hal format=\"hidl\">"
                        print "        <name>vendor.qti.gnss</name>"
                        print "        <version>1.0-2</version>"
                        print "        <version>2.0-1</version>"
                        print "        <version>3.0</version>"
                        print "        <version>4.0-3</version>"
                        print "        <interface>"
                        print "            <name>ILocHidlGnss</name>"
                        print "            <instance>gnss_vendor</instance>"
                        print "        </interface>"
                        print "    </hal>"
                    }
                    inserted = 1
                }
            }
            END { exit(inserted ? 0 : 1) }
        ' "${device_matrix}" > "${temp_file}" || {
            rm -f -- "${temp_file}"
            error "无法在 device compatibility matrix 中加入旧 HAL 兼容项" \
                "Could not add legacy HAL compatibility entries to the device matrix"
            return 1
        }
        mv -f -- "${temp_file}" "${device_matrix}" || return 1
    fi

    if ! grep -Fq '<kernel version="4.19.110" level="5"/>' "${fcm5_target}" \
        || ! grep -Fq '<sepolicy-version>30.0</sepolicy-version>' "${device_matrix}" \
        || ! grep -Fq '<name>android.hardware.memtrack</name>' "${device_matrix}" \
        || ! grep -Fq '<name>ILocHidlGnss</name>' "${device_matrix}"; then
        error "framework VINTF 兼容项最终校验失败" \
            "Final framework VINTF compatibility validation failed"
        return 1
    fi
    green "已加入 Android 11 vendor 的 FCM5/VNDK30 与旧 HAL 兼容项" \
        "Added FCM5/VNDK30 and legacy HAL compatibility for the Android 11 vendor"
}

_port::postdata_patch_nfc_defaults() {
    local images_root="$1"
    local backup_root="$2"
    local prop_file="${images_root}/my_product/build.prop"
    local temp_file

    if [[ ! -f "${prop_file}" ]]; then
        yellow "缺少 my_product/build.prop，跳过 NFC 默认值修复" \
            "my_product/build.prop is missing; skipping NFC default properties"
        return 0
    fi

    _port::postdata_backup_once "${prop_file}" \
        "${backup_root}/originals/my_product/build.prop" || return 1
    temp_file="${prop_file}.postdata.$$"
    awk '
        /^persist\.nfc\.smartcard\.recorder\.enable=/ {
            if (!smartcard_seen++) print "persist.nfc.smartcard.recorder.enable=false"
            next
        }
        /^persist\.nfc\.vendor_debug_enabled=/ {
            if (!vendor_seen++) print "persist.nfc.vendor_debug_enabled=false"
            next
        }
        /^persist\.nfc\.snoop_log_mode=/ {
            if (!snoop_seen++) print "persist.nfc.snoop_log_mode=filtered"
            next
        }
        { print }
        END {
            if (!smartcard_seen) print "persist.nfc.smartcard.recorder.enable=false"
            if (!vendor_seen) print "persist.nfc.vendor_debug_enabled=false"
            if (!snoop_seen) print "persist.nfc.snoop_log_mode=filtered"
        }
    ' "${prop_file}" > "${temp_file}" || {
        rm -f -- "${temp_file}"
        return 1
    }
    mv -f -- "${temp_file}" "${prop_file}" || return 1

    if [[ "$(grep -cFx 'persist.nfc.smartcard.recorder.enable=false' "${prop_file}")" -ne 1 ]] \
        || [[ "$(grep -cFx 'persist.nfc.vendor_debug_enabled=false' "${prop_file}")" -ne 1 ]] \
        || [[ "$(grep -cFx 'persist.nfc.snoop_log_mode=filtered' "${prop_file}")" -ne 1 ]]; then
        error "NFC 默认属性最终校验失败" "Final NFC default property validation failed"
        return 1
    fi
    green "已关闭 NFC 调试/智能卡记录默认值" \
        "Disabled NFC debug and smart-card recording by default"
}

_port::postdata_install_vendor_ueventd_compat() {
    local images_root="$1"
    local backup_root="$2"
    local target_file="${images_root}/vendor/etc/ueventd.rc"
    local legacy_file="${images_root}/vendor/ueventd.rc"
    local target_size=0

    # Android 17's system/etc/ueventd.rc imports /vendor/etc/ueventd.rc.
    # The SM8250 Android 11 vendor keeps the actual rules at /vendor/ueventd.rc
    # instead, so without this tiny bridge all legacy /dev permissions and
    # firmware_directories rules are silently skipped by ueventd.
    if [[ ! -f "${legacy_file}" ]]; then
        yellow "缺少 legacy vendor/ueventd.rc，跳过 ueventd 兼容桥" \
            "Legacy vendor/ueventd.rc is missing; skipping the ueventd bridge"
        return 0
    fi

    if [[ -f "${target_file}" ]]; then
        if grep -Eq '^[[:space:]]*import[[:space:]]+/vendor/ueventd\.rc[[:space:]]*$' \
            "${target_file}"; then
            green "vendor ueventd 兼容桥已存在" \
                "Vendor ueventd compatibility bridge already exists"
            return 0
        fi
        target_size="$(port_file_size_bytes "${target_file}" 2>/dev/null || printf '0')"
        # Do not replace a complete modern vendor ueventd file.  Only replace
        # the old empty/short stub; a full file already contains its own rules.
        if [[ "${target_size}" -gt 1024 ]]; then
            yellow "保留现有完整 vendor/etc/ueventd.rc（${target_size} bytes）" \
                "Keeping existing complete vendor/etc/ueventd.rc (${target_size} bytes)"
            return 0
        fi
    fi

    _port::postdata_backup_once "${target_file}" \
        "${backup_root}/originals/vendor/etc/ueventd.rc" || return 1
    mkdir -p "$(dirname "${target_file}")" || return 1
    printf '%s\n' \
        '# Android 17 reads vendor uevent rules from /vendor/etc/ueventd.rc.' \
        '# Import the legacy vendor layout used by this Android 11 device image.' \
        'import /vendor/ueventd.rc' > "${target_file}" || return 1
    chmod 0644 "${target_file}" || return 1
    if ! grep -Eq '^import /vendor/ueventd\.rc$' "${target_file}"; then
        error "vendor ueventd 兼容桥写入失败" \
            "Failed to install vendor ueventd compatibility bridge"
        return 1
    fi
    green "已补齐 vendor/etc/ueventd.rc → /vendor/ueventd.rc 兼容桥" \
        "Added vendor/etc/ueventd.rc -> /vendor/ueventd.rc compatibility bridge"
}

_port::postdata_map_dir() {
    local root="$1"
    local partition="$2"
    local candidate

    case "${partition}" in
        system)
            for candidate in \
                "${root}/system/system/etc/selinux/mapping" \
                "${root}/system/etc/selinux/mapping" \
                "${root}/system" \
                "${root}/etc/selinux/mapping" \
                "${root}"; do
                [[ -d "${candidate}" ]] && { printf '%s\n' "${candidate}"; return 0; }
            done
            ;;
        system_ext|product)
            for candidate in \
                "${root}/${partition}/etc/selinux/mapping" \
                "${root}/${partition}" \
                "${root}/etc/selinux/mapping"; do
                [[ -d "${candidate}" ]] && { printf '%s\n' "${candidate}"; return 0; }
            done
            ;;
    esac
    return 1
}

_port::postdata_map_file_valid() {
    local file="$1"
    [[ -s "${file}" ]] || return 1
    grep -Eq '^\((type|typeattribute|typeattributeset|expandtypeattribute|roletype|allow|neverallow)[[:space:]]' "${file}"
}

_port::postdata_map_pair_valid() {
    local dir="$1"
    _port::postdata_map_file_valid "${dir}/30.0.cil" \
        && _port::postdata_map_file_valid "${dir}/30.0.compat.cil"
}

_port::postdata_map_source_root() {
    local explicit_source="${PORT_SELINUX_MAP_SOURCE:-}"
    local candidate
    local system_dir
    local system_ext_dir
    local product_dir

    if [[ -n "${explicit_source}" ]]; then
        system_dir="$(_port::postdata_map_dir "${explicit_source}" system 2>/dev/null || true)"
        system_ext_dir="$(_port::postdata_map_dir "${explicit_source}" system_ext 2>/dev/null || true)"
        product_dir="$(_port::postdata_map_dir "${explicit_source}" product 2>/dev/null || true)"
        if [[ -n "${system_dir}" ]] && _port::postdata_map_pair_valid "${system_dir}" \
            && [[ -n "${system_ext_dir}" && -f "${system_ext_dir}/30.0.cil" ]] \
            && [[ -n "${product_dir}" && -f "${product_dir}/30.0.cil" ]]; then
            printf '%s\n' "${explicit_source}"
            return 0
        fi
        return 1
    fi

    # The common mapping is the local default; it belongs in a separately
    # provenance-reviewed device resource bundle. Workspace locations below
    # are only migration fallbacks. Never rename the Android 17 31.0 mapping
    # to 30.0 or guess the ABI from an unverified A17 system policy.
    local -a candidates=(
        "devices/common/selinux_mapping/android11_vendor"
    )
    shopt -s nullglob
    candidates+=(devices/common/selinux_mapping/android16)
    candidates+=(devices/*/selinux_mapping/android16)
    shopt -u nullglob

    for candidate in "${candidates[@]}"; do
        system_dir="$(_port::postdata_map_dir "${candidate}" system 2>/dev/null || true)"
        system_ext_dir="$(_port::postdata_map_dir "${candidate}" system_ext 2>/dev/null || true)"
        product_dir="$(_port::postdata_map_dir "${candidate}" product 2>/dev/null || true)"
        if [[ -n "${system_dir}" ]] && _port::postdata_map_pair_valid "${system_dir}" \
            && [[ -n "${system_ext_dir}" && -f "${system_ext_dir}/30.0.cil" ]] \
            && [[ -n "${product_dir}" && -f "${product_dir}/30.0.cil" ]]; then
            printf '%s\n' "${candidate}"
            return 0
        fi
    done
    return 1
}

_port::postdata_install_mapping() {
    local source_root="$1"
    local images_root="$2"
    local backup_root="$3"
    local partition="$4"
    local required="$5"
    local source_dir
    local target_dir
    local name
    local source_file
    local target_file
    local backup_file
    local installed=0
    local file_required

    source_dir="$(_port::postdata_map_dir "${source_root}" "${partition}" 2>/dev/null || true)"
    case "${partition}" in
        system) target_dir="${images_root}/system/system/etc/selinux/mapping" ;;
        system_ext|product) target_dir="${images_root}/${partition}/etc/selinux/mapping" ;;
        *) return 1 ;;
    esac

    for name in 30.0.cil 30.0.compat.cil; do
        file_required="${required}"
        [[ "${name}" == "30.0.compat.cil" && "${partition}" != "system" ]] && file_required="false"
        target_file="${target_dir}/${name}"
        if _port::postdata_map_file_valid "${target_file}"; then
            blue "已存在有效 ${partition}/${name}，保留当前文件" \
                "Keeping existing valid ${partition}/${name}"
            continue
        fi

        source_file="${source_dir}/${name}"
        if [[ -z "${source_dir}" || ! -f "${source_file}" ]] \
            || ! _port::postdata_map_file_valid "${source_file}"; then
            if [[ "${file_required}" == "true" ]]; then
                error "缺少可信 SELinux mapping: ${partition}/${name}" \
                    "Missing trusted SELinux mapping: ${partition}/${name}"
                return 1
            fi
            yellow "来源没有可用 ${partition}/${name}，跳过可选文件" \
                "No usable ${partition}/${name} in source; skipping optional file"
            continue
        fi

        backup_file="${backup_root}/originals/${partition}/${name}"
        _port::postdata_backup_once "${target_file}" "${backup_file}" || return 1
        mkdir -p "${target_dir}" || return 1
        cp -p -- "${source_file}" "${target_file}" || return 1
        if ! _port::postdata_map_file_valid "${target_file}"; then
            error "安装后 SELinux mapping 校验失败: ${target_file}" \
                "SELinux mapping validation failed after install: ${target_file}"
            return 1
        fi
        installed=1
        blue "补齐 ${partition}/${name}（来源 ${source_root}）" \
            "Installed ${partition}/${name} from ${source_root}"
    done

    return 0
}

_port::postdata_prepare_mapping() {
    local images_root="$1"
    local backup_root="$2"
    local source_root

    source_root="$(_port::postdata_map_source_root 2>/dev/null || true)"
    if [[ -z "${source_root}" ]]; then
        error "找不到可信 Android 16/30.0 SELinux mapping 来源" \
            "Could not find a trusted Android 16/30.0 SELinux mapping source"
        return 1
    fi
    blue "使用 SELinux 30.0 mapping 来源: ${source_root}" \
        "Using SELinux 30.0 mapping source: ${source_root}"

    _port::postdata_install_mapping "${source_root}" "${images_root}" "${backup_root}" system true || return 1
    _port::postdata_install_mapping "${source_root}" "${images_root}" "${backup_root}" system_ext true || return 1
    _port::postdata_install_mapping "${source_root}" "${images_root}" "${backup_root}" product true || return 1

    for _postdata_map in \
        "${images_root}/system/system/etc/selinux/mapping/30.0.cil" \
        "${images_root}/system/system/etc/selinux/mapping/30.0.compat.cil"; do
        if ! _port::postdata_map_file_valid "${_postdata_map}"; then
            error "最终 system 30.0 mapping 无效: ${_postdata_map}" \
                "Final system 30.0 mapping is invalid: ${_postdata_map}"
            return 1
        fi
        _postdata_map_hash="$(port_sha256_file "${_postdata_map}")" || return 1
        blue "SELinux mapping SHA-256: ${_postdata_map_hash}" \
            "SELinux mapping SHA-256: ${_postdata_map_hash}"
    done
}

_port::stage_postdata_compat() {
    local images_root="build/portrom/images"
    local backup_root="build/diagnostics/boot-postdata-compat-pipeline"
    local qspm_policy="${images_root}/vendor/etc/seccomp_policy/qspm.policy"
    local wifi_rro="${images_root}/system_ext/overlay/OplusWifiResource.apk"
    local framework_res="${images_root}/system/system/framework/framework-res.apk"
    local oplus_framework_res="${images_root}/system_ext/framework/oplus-framework-res.apk"
    local apkeditor_jar="bin/apktool/APKEditor.jar"
    local aapt2="otatools/bin/aapt2"
    local apksigner="otatools/bin/apksigner"
    local signing_key="otatools/key/testkey.pk8"
    local signing_cert="otatools/key/testkey.x509.pem"
    local private_tmp=""
    local decoded_dir=""
    local unsigned_apk=""
    local signed_apk=""
    local original_meta=""
    local rebuilt_meta=""
    local bool_file=""
    local qspm_tmp=""

    case "${port_android_version:-}" in
        16|17) ;;
        *)
            blue "跳过 Android 16/17 开机后兼容修复（当前 Android ${port_android_version:-unknown}）" \
                "Skipping Android 16/17 post-data compatibility fixes (Android ${port_android_version:-unknown})"
            return 0
            ;;
    esac

    PORT_POSTDATA_AAPT2="${aapt2}"
    export PORT_POSTDATA_AAPT2
    mkdir -p "${backup_root}/originals" || return 1

    # The mapping, VINTF, seccomp, SELinux, and NFC changes
    # are Android-17-only.  Android 16 needs only the isolated Wi-Fi RRO
    # compatibility flag below, so it keeps its original vendor/framework
    # compatibility surface.
    if [[ "${port_android_version:-}" == "17" ]]; then
        _port::postdata_prepare_mapping "${images_root}" "${backup_root}" || return 1

        # These fixes must happen before stage 50 runs fspatch.py/contextpatch.py
        # and repacks the EROFS images.
        _port::postdata_install_omapi_manifest "${images_root}" "${backup_root}" || return 1
        _port::postdata_disable_incompatible_loc_sys_service "${images_root}" "${backup_root}" || return 1
        _port::postdata_patch_framework_vintf_compat "${images_root}" "${backup_root}" || return 1
        _port::postdata_patch_nfc_defaults "${images_root}" "${backup_root}" || return 1
        _port::postdata_install_vendor_ueventd_compat "${images_root}" "${backup_root}" || return 1
        _port::postdata_patch_selinux_contexts "${images_root}" "${backup_root}" || return 1

        # Modify the qspm policy only when the target file exists; its absence
        # means this vendor has no such policy file.
        if [[ -f "${qspm_policy}" ]]; then
            _port::postdata_backup_once "${qspm_policy}" "${backup_root}/originals/qspm.policy" || return 1
            if ! grep -qxF 'renameat2: 1' "${qspm_policy}"; then
                qspm_tmp="${qspm_policy}.postdata.$$"
                if grep -qxF 'renameat: 1' "${qspm_policy}"; then
                    awk '{ print; if ($0 == "renameat: 1") print "renameat2: 1" }' \
                        "${qspm_policy}" > "${qspm_tmp}" || return 1
                else
                    cat "${qspm_policy}" > "${qspm_tmp}" || return 1
                    printf '\nrenameat2: 1\n' >> "${qspm_tmp}"
                fi
                mv -f -- "${qspm_tmp}" "${qspm_policy}" || return 1
            fi
            if [[ "$(grep -cFx 'renameat2: 1' "${qspm_policy}")" -ne 1 ]]; then
                error "qspm.policy 中 renameat2: 1 数量异常" "qspm.policy has an invalid renameat2 rule count"
                return 1
            fi
            green "Android 17 qspm 已放行 renameat2" "Android 17 qspm allows renameat2"
        else
            yellow "未找到 ${qspm_policy}，跳过 qspm 修复" \
                "${qspm_policy} not found; skipping qspm fix"
        fi
    fi

    # The Wi-Fi resource guard is shared by Android 16 and Android 17.  It is
    # intentionally the only compatibility edit applied to Android 16 here.
    if [[ ! -f "${wifi_rro}" ]]; then
        yellow "未找到 OplusWifiResource.apk，跳过 Wi-Fi RRO 修复" \
            "OplusWifiResource.apk not found; skipping Wi-Fi RRO fix"
        return 0
    fi
    if [[ ! -f "${framework_res}" || ! -f "${oplus_framework_res}" ]]; then
        yellow "缺少 Android 17 framework 资源，跳过 Wi-Fi RRO 修复" \
            "Android 17 framework resources are incomplete; skipping Wi-Fi RRO fix"
        return 0
    fi
    for _postdata_tool in "${apkeditor_jar}" "${aapt2}" "${apksigner}" "${signing_key}" "${signing_cert}"; do
        if [[ ! -f "${_postdata_tool}" ]]; then
            error "缺少 Android 17 RRO 工具或签名材料: ${_postdata_tool}" \
                "Missing Android 17 RRO tool or signing material: ${_postdata_tool}"
            return 1
        fi
    done

    _port::postdata_backup_once "${wifi_rro}" "${backup_root}/originals/OplusWifiResource.apk" || return 1
    original_meta="$(_port::postdata_badging_lines "${wifi_rro}")"
    if [[ -z "${original_meta}" ]]; then
        error "无法读取 OplusWifiResource.apk 的 manifest 元数据" \
            "Could not read OplusWifiResource.apk manifest metadata"
        return 1
    fi

    # An already-fixed APK is verified directly to avoid repeated decode and
    # re-sign; keeps the stage idempotent.
    if _port::postdata_wifi_bool_true "${wifi_rro}"; then
        if ! "${apksigner}" verify --verbose "${wifi_rro}" >/dev/null 2>&1; then
            error "现有 OplusWifiResource.apk 签名验证失败" \
                "Existing OplusWifiResource.apk failed signature verification"
            return 1
        fi
        green "OplusWifiResource.apk 已是兼容配置，跳过重编译" \
            "OplusWifiResource.apk already has the compatibility flag"
        return 0
    fi

    private_tmp="$(mktemp -d "${TMPDIR:-/tmp}/postdata-compat.XXXXXX")" || return 1
    (
        trap 'rm -rf -- "${private_tmp}"' EXIT
        decoded_dir="${private_tmp}/OplusWifiResource"
        unsigned_apk="${private_tmp}/OplusWifiResource-unsigned.apk"
        signed_apk="${private_tmp}/OplusWifiResource-signed.apk"

        if ! _port::run_apkeditor "${apkeditor_jar}" d -f -t xml \
            -i "${wifi_rro}" -o "${decoded_dir}" \
            -framework "${framework_res}" -framework "${oplus_framework_res}"; then
            error "使用 APKEditor 解码 OplusWifiResource.apk 失败" \
                "APKEditor failed to decode OplusWifiResource.apk"
            exit 1
        fi

        bool_file="$(grep -R -l --include='bools.xml' 'config_wifiChannelUtilizationOverrideEnabled' \
            "${decoded_dir}" 2>/dev/null | head -n 1)"
        if [[ -z "${bool_file}" ]]; then
            error "RRO 中不存在 config_wifiChannelUtilizationOverrideEnabled" \
                "RRO does not contain config_wifiChannelUtilizationOverrideEnabled"
            exit 1
        fi
        sed -E -i \
            's#(<bool[[:space:]]+name="config_wifiChannelUtilizationOverrideEnabled">)[^<]*(</bool>)#\1true\2#' \
            "${bool_file}"
        if ! grep -Eq '<bool[[:space:]]+name="config_wifiChannelUtilizationOverrideEnabled">true</bool>' "${bool_file}"; then
            error "写入 Wi-Fi channel utilization 兼容值失败" \
                "Failed to set the Wi-Fi channel utilization compatibility value"
            exit 1
        fi

        if ! _port::run_apkeditor "${apkeditor_jar}" b -f \
            -i "${decoded_dir}" -o "${unsigned_apk}" \
            -framework "${framework_res}" -framework "${oplus_framework_res}"; then
            error "使用 APKEditor 重编译 OplusWifiResource.apk 失败" \
                "APKEditor failed to rebuild OplusWifiResource.apk"
            exit 1
        fi
        if ! "${apksigner}" sign --in "${unsigned_apk}" --out "${signed_apk}" \
            --key "${signing_key}" --cert "${signing_cert}" \
            --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true; then
            error "OplusWifiResource.apk 签名失败" "Failed to sign OplusWifiResource.apk"
            exit 1
        fi
        if ! "${apksigner}" verify --verbose "${signed_apk}"; then
            error "重编译后的 OplusWifiResource.apk 签名验证失败" \
                "Rebuilt OplusWifiResource.apk failed signature verification"
            exit 1
        fi
        if ! _port::postdata_wifi_bool_true "${signed_apk}"; then
            error "重编译 APK 的 Wi-Fi 兼容值不是 true" \
                "Rebuilt APK does not contain the Wi-Fi compatibility value"
            exit 1
        fi
        rebuilt_meta="$(_port::postdata_badging_lines "${signed_apk}")"
        if [[ "${original_meta}" != "${rebuilt_meta}" ]]; then
            error "RRO manifest/overlay 元数据发生变化，拒绝替换" \
                "RRO manifest/overlay metadata changed; refusing replacement"
            exit 1
        fi

        chmod --reference="${wifi_rro}" "${signed_apk}" 2>/dev/null || true
        cp -p -- "${signed_apk}" "${wifi_rro}" || exit 1
    ) || return 1
    green "Android 17 OplusWifiResource.apk 修复并签名完成" \
        "Android 17 OplusWifiResource.apk rebuilt and signed"
    return 0
}

_port::patch_apollo_backlight_xml() {
    local image_root="${work_dir:-.}/build/portrom/images"
    local etc_dir="${image_root}/my_product/vendor/etc"
    local port_ver="${port_android_version:-}"
    local base_ver="${base_android_version:-}"
    port_ver="${port_ver%%.*}"
    base_ver="${base_ver%%.*}"

    [[ "${PORT_DISABLE_APOLLO_PCC_FIX:-false}" == "true" ]] && return 0
    [[ "${port_ver}" =~ ^[0-9]+$ ]] && (( port_ver >= 16 )) || return 0
    if [[ "${base_ver}" =~ ^[0-9]+$ ]] && (( base_ver >= port_ver )); then
        return 0
    fi
    [[ -d "${etc_dir}" ]] || return 0

    local -a apollo_files=()
    local prev_nullglob=0
    shopt -q nullglob && prev_nullglob=1
    shopt -s nullglob
    apollo_files=("${etc_dir}"/display_apollo_list*.xml)
    (( prev_nullglob )) || shopt -u nullglob

    [[ ${#apollo_files[@]} -gt 0 ]] || return 0

    # Legacy vendor SDM ApolloService uses synchronous DRM commit when any of
    # the 6 PCC coefficients differs from 1.0, which stalls low backlight levels
    # under Android 16/17 SurfaceFlinger until HBM turns off (unlock black screen).
    # Normalizing the 6 PCC coefficients (columns 3..8) to 1.0 forces direct sysfs
    # panel backlight updates while preserving levels and trailing nit columns.
    python3 - "${apollo_files[@]}" <<'PY'
import os
import re
import shutil
import sys
import tempfile
import xml.etree.ElementTree as ET

block_re = re.compile(r"(<!--.*?-->)|(<Level>)([^<]+)(</Level>)", re.DOTALL)
num_re = re.compile(r"^([ \t]*)([+-]?\d+(?:\.\d+)?)([ \t]*)$")


def patch_file(path: str) -> int:
    with open(path, "rb") as fh:
        raw = fh.read()
    text = raw.decode("utf-8")
    changed_rows = 0

    def repl(match: re.Match) -> str:
        nonlocal changed_rows
        if match.group(1) is not None:
            return match.group(1)
        open_tag, inner, close_tag = match.group(2), match.group(3), match.group(4)
        parts = inner.split(",")
        if len(parts) < 9:
            return match.group(0)
        if not all(parts[idx].strip().isdigit() for idx in range(3)):
            return match.group(0)

        row_changed = False
        for idx in range(3, 9):
            m_num = num_re.match(parts[idx])
            if not m_num:
                return match.group(0)
            lead, val_str, trail = m_num.groups()
            val = float(val_str)
            if abs(val - 1.0) > 1e-9:
                dec_len = len(val_str.split(".", 1)[1]) if "." in val_str else 5
                parts[idx] = f"{lead}1.{'0' * dec_len}{trail}"
                row_changed = True
        if row_changed:
            changed_rows += 1
            return f"{open_tag}{','.join(parts)}{close_tag}"
        return match.group(0)

    updated = block_re.sub(repl, text)
    if changed_rows == 0:
        return 0

    ET.fromstring(updated)
    parent = os.path.dirname(path) or "."
    fd, tmp_path = tempfile.mkstemp(prefix=".apollo_xml.", suffix=".tmp", dir=parent)
    try:
        with os.fdopen(fd, "wb") as out_fh:
            out_fh.write(updated.encode("utf-8"))
        shutil.copymode(path, tmp_path)
        os.replace(tmp_path, path)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise
    return changed_rows


total_changed = 0
for file_path in sys.argv[1:]:
    rows = patch_file(file_path)
    total_changed += rows
    if rows > 0:
        print(f"PATCHED:{os.path.basename(file_path)}:{rows}")
sys.exit(0)
PY
    local rc=$?
    if [[ ${rc} -ne 0 ]]; then
        error "修复 Apollo 背光 XML (display_apollo_list*.xml) 失败" \
            "Failed to normalize Apollo backlight XML (display_apollo_list*.xml)"
        return "${rc}"
    fi
    green "已检查/修复 Apollo 背光 PCC 映射（避免解锁后低亮度黑屏）" \
        "Checked/normalized Apollo backlight PCC tables to prevent low-brightness unlock black screen"
}

_port::register_system_ext_entry() {
    local image_root="$1"
    local rel_path="$2"
    local se_label="$3"
    local uid="${4:-0}"
    local gid="${5:-0}"
    local mode="${6:-0644}"
    local se_contexts="${image_root}/config/system_ext_file_contexts"
    local se_fs_config="${image_root}/config/system_ext_fs_config"
    local escaped_fc="/${rel_path}"
    escaped_fc="${escaped_fc//./\\.}"
    escaped_fc="${escaped_fc//+/\\+}"
    escaped_fc="${escaped_fc//[/\\[}"
    escaped_fc="${escaped_fc//]/\\]}"
    escaped_fc="${escaped_fc//(/\\(}"
    escaped_fc="${escaped_fc//)/\\)}"

    if [[ -f "${se_contexts}" ]] && ! grep -qF "${escaped_fc} " "${se_contexts}"; then
        printf '%s %s\n' "${escaped_fc}" "${se_label}" >> "${se_contexts}"
    fi
    if [[ -f "${se_fs_config}" ]] && ! grep -qF "${rel_path} " "${se_fs_config}"; then
        printf '%s %s %s %s\n' "${rel_path}" "${uid}" "${gid}" "${mode}" >> "${se_fs_config}"
    fi
}

_port::enforce_perf_props() {
    local image_root="$1"
    local logd_lite_enabled="${PORT_LOGD_LITE:-${logd_lite:-true}}"
    local prop_name
    for prop_name in build.prop default.prop; do
        {
            printf 'set-existing ro.surface_flinger.game_default_frame_rate_override=120\n'
            printf 'set-existing debug.oplus.systrace_enhance=false\n'
            printf 'set-existing dalvik.vm.dex2oat-threads=6\n'
            printf 'set-existing dalvik.vm.boot-dex2oat-threads=8\n'
            printf 'set-existing dalvik.vm.background-dex2oat-threads=4\n'
            printf 'set-existing dalvik.vm.heapmaxfree=16m\n'
            printf 'set-existing debug.sf.oplus_display_trace.enable=0\n'
            printf 'set-existing debug.sf.predict_hwc_composition_strategy=1\n'
            printf 'set-existing ro.surface_flinger.use_content_detection_for_refresh_rate=true\n'
            if [[ "${logd_lite_enabled}" == "true" ]]; then
                printf 'set-existing ro.logd.size=64K\n'
                printf 'set-existing ro.logd.size.stats=64K\n'
                printf 'set-existing persist.logd.log.load.on=0\n'
                printf 'set-existing ro.logd.log.load.on=0\n'
                printf 'set-existing persist.logd.flowctrl.on=0\n'
                printf 'set-existing ro.logd.flowctrl.on=0\n'
                printf 'set-existing persist.sys.oplus.bt.cache_hcilog_mode=0\n'
                printf 'set-existing persist.sys.oplus.bt.cache_hcilog_allow_all_devices=0\n'
                printf 'set-existing persist.sys.oplus.bt.diagnose_tool_on=false\n'
                printf 'set-existing persist.sys.oplus.bt.switch_log.enable=false\n'
                printf 'set-existing persist.vendor.service.bt.iot.enablelogging=false\n'
                printf 'set-existing persist.vendor.bt.iotinfo.report.enable=false\n'
                printf 'set-existing persist.bt.iot.enablelogging=false\n'
                printf 'set-existing ro.audio.asyncdump.support=0\n'
            fi
        } | run_prop_tool batch-dir --dir "${image_root}" --name "${prop_name}" --stdin
        local rc=$?
        if [[ ${rc} -eq 127 ]]; then
            local pf
            while IFS= read -r -d '' pf; do
                sed -i -E \
                    -e 's|^ro\.surface_flinger\.game_default_frame_rate_override=.*|ro.surface_flinger.game_default_frame_rate_override=120|' \
                    -e 's|^debug\.oplus\.systrace_enhance=.*|debug.oplus.systrace_enhance=false|' \
                    -e 's|^dalvik\.vm\.dex2oat-threads=.*|dalvik.vm.dex2oat-threads=6|' \
                    -e 's|^dalvik\.vm\.boot-dex2oat-threads=.*|dalvik.vm.boot-dex2oat-threads=8|' \
                    -e 's|^dalvik\.vm\.background-dex2oat-threads=.*|dalvik.vm.background-dex2oat-threads=4|' \
                    -e 's|^dalvik\.vm\.heapmaxfree=.*|dalvik.vm.heapmaxfree=16m|' \
                    -e 's|^debug\.sf\.oplus_display_trace\.enable=.*|debug.sf.oplus_display_trace.enable=0|' \
                    -e 's|^debug\.sf\.predict_hwc_composition_strategy=.*|debug.sf.predict_hwc_composition_strategy=1|' \
                    -e 's|^ro\.surface_flinger\.use_content_detection_for_refresh_rate=.*|ro.surface_flinger.use_content_detection_for_refresh_rate=true|' \
                    "${pf}" || return 1
                if [[ "${logd_lite_enabled}" == "true" ]]; then
                    sed -i -E \
                        -e 's|^ro\.logd\.size=.*|ro.logd.size=64K|' \
                        -e 's|^ro\.logd\.size\.stats=.*|ro.logd.size.stats=64K|' \
                        -e 's|^persist\.logd\.log\.load\.on=.*|persist.logd.log.load.on=0|' \
                        -e 's|^ro\.logd\.log\.load\.on=.*|ro.logd.log.load.on=0|' \
                        -e 's|^persist\.logd\.flowctrl\.on=.*|persist.logd.flowctrl.on=0|' \
                        -e 's|^ro\.logd\.flowctrl\.on=.*|ro.logd.flowctrl.on=0|' \
                        -e 's|^persist\.sys\.oplus\.bt\.cache_hcilog_mode=.*|persist.sys.oplus.bt.cache_hcilog_mode=0|' \
                        -e 's|^persist\.sys\.oplus\.bt\.cache_hcilog_allow_all_devices=.*|persist.sys.oplus.bt.cache_hcilog_allow_all_devices=0|' \
                        -e 's|^persist\.sys\.oplus\.bt\.diagnose_tool_on=.*|persist.sys.oplus.bt.diagnose_tool_on=false|' \
                        -e 's|^persist\.sys\.oplus\.bt\.switch_log\.enable=.*|persist.sys.oplus.bt.switch_log.enable=false|' \
                        -e 's|^persist\.vendor\.service\.bt\.iot\.enablelogging=.*|persist.vendor.service.bt.iot.enablelogging=false|' \
                        -e 's|^persist\.vendor\.bt\.iotinfo\.report\.enable=.*|persist.vendor.bt.iotinfo.report.enable=false|' \
                        -e 's|^persist\.bt\.iot\.enablelogging=.*|persist.bt.iot.enablelogging=false|' \
                        -e 's|^ro\.audio\.asyncdump\.support=.*|ro.audio.asyncdump.support=0|' \
                        "${pf}" || return 1
                fi
            done < <(find "${image_root}" -type f -name "${prop_name}" -print0 2>/dev/null)
        elif [[ ${rc} -ne 0 ]]; then
            return "${rc}"
        fi
    done

    local my_prod_prop="${image_root}/my_product/build.prop"
    if [[ -f "${my_prod_prop}" ]]; then
        local kv k v
        for kv in \
            "dalvik.vm.dex2oat-threads=6" \
            "dalvik.vm.boot-dex2oat-threads=8" \
            "dalvik.vm.background-dex2oat-threads=4" \
            "debug.sf.oplus_display_trace.enable=0" \
            "debug.sf.predict_hwc_composition_strategy=1" \
            "ro.surface_flinger.use_content_detection_for_refresh_rate=true"; do
            k="${kv%%=*}"
            v="${kv#*=}"
            if grep -q "^${k}=" "${my_prod_prop}"; then
                sed -i "s|^${k}=.*|${k}=${v}|" "${my_prod_prop}" || return 1
            else
                printf '%s=%s\n' "${k}" "${v}" >> "${my_prod_prop}" || return 1
            fi
        done
    fi

    if [[ "${logd_lite_enabled}" == "true" ]]; then
        local bruce_prop="${image_root}/my_product/etc/bruce/build.prop"
        if [[ -d "${image_root}/my_product/etc/bruce" || -f "${bruce_prop}" ]]; then
            mkdir -p "$(dirname "${bruce_prop}")" || return 1
            local kv k v
            for kv in \
                "ro.logd.size=64K" \
                "ro.logd.size.stats=64K" \
                "persist.logd.log.load.on=0" \
                "ro.logd.log.load.on=0" \
                "persist.logd.flowctrl.on=0" \
                "ro.logd.flowctrl.on=0"; do
                k="${kv%%=*}"
                v="${kv#*=}"
                if [[ -f "${bruce_prop}" ]] && grep -q "^${k}=" "${bruce_prop}"; then
                    sed -i "s|^${k}=.*|${k}=${v}|" "${bruce_prop}" || return 1
                else
                    printf '%s=%s\n' "${k}" "${v}" >> "${bruce_prop}" || return 1
                fi
            done
        fi
    fi
}

_port::stage_ui_boot_dexopt() {
    local image_root="$1"
    local enabled="${PORT_UI_BOOT_DEXOPT:-${ui_boot_dexopt:-true}}"
    local sh_rel="system_ext/bin/coloros_port_ui_dexopt.sh"
    local rc_rel="system_ext/etc/init/coloros_port_ui_dexopt.rc"
    local sh_file="${image_root}/${sh_rel}"
    local rc_file="${image_root}/${rc_rel}"

    if [[ "${enabled}" != "true" ]]; then
        rm -f -- "${sh_file}" "${rc_file}"
        return 0
    fi
    [[ -d "${image_root}/system_ext/etc" ]] || return 0

    mkdir -p "$(dirname "${sh_file}")" "$(dirname "${rc_file}")" || return 1
    cat <<'EOF' > "${sh_file}"
#!/system/bin/sh
# Compile core UI packages once after first boot when left in verify/run-from-apk/extract.
# OplusLauncher ships a tiny (~4.4 KB) baseline.prof and SystemUI's secondary dex stays in
# verify mode under bg-dexopt, so compile both to speed once per (versionCode, apkSize) pair.
for pkg in com.android.launcher com.android.systemui; do
    /system/bin/pm path "${pkg}" >/dev/null 2>&1 || continue
    stamp="/data/local/tmp/.coloros_port_${pkg}_speed_stamp"
    p_apk="$(/system/bin/pm path "${pkg}" 2>/dev/null | head -n1 | sed 's/^package://')"
    p_ver="$(/system/bin/dumpsys package "${pkg}" 2>/dev/null | grep -m1 'versionCode=' | sed 's/.*versionCode=//;s/ .*//')"
    p_sz="$(stat -c %s "${p_apk}" 2>/dev/null || echo 0)"
    p_cur="${p_ver}_${p_sz}_speed"
    p_prev="$(cat "${stamp}" 2>/dev/null || true)"
    if [ "${p_cur}" != "${p_prev}" ]; then
        if /system/bin/cmd package compile -m speed -f "${pkg}" >/dev/null 2>&1; then
            printf '%s\n' "${p_cur}" > "${stamp}" 2>/dev/null || true
        fi
    fi
done

for pkg in \
    com.android.settings \
    com.oplus.battery \
    com.coloros.gallery3d \
    com.oplus.aod \
    com.oplus.wallpapers \
    com.google.android.inputmethod.latin; do
    /system/bin/pm path "${pkg}" >/dev/null 2>&1 || continue
    status="$(/system/bin/dumpsys package "${pkg}" 2>/dev/null | grep -m1 'status=' || true)"
    case "${status}" in
        *status=run-from-apk*|*status=verify*|*status=extract*)
            /system/bin/cmd package compile -m speed-profile -f "${pkg}" >/dev/null 2>&1 || true
            after="$(/system/bin/dumpsys package "${pkg}" 2>/dev/null | grep -m1 'status=' || true)"
            case "${after}" in
                *status=run-from-apk*|*status=verify*|*status=extract*)
                    /system/bin/cmd package compile -m speed -f "${pkg}" >/dev/null 2>&1 || true
                    ;;
            esac
            ;;
    esac
done
EOF
    chmod 0755 "${sh_file}" 2>/dev/null || true

    cat <<'EOF' > "${rc_file}"
service coloros_port_ui_dexopt /system/bin/sh /system_ext/bin/coloros_port_ui_dexopt.sh
    class late_start
    user root
    group root
    seclabel u:r:ksu:s0
    disabled
    oneshot

on property:sys.boot_completed=1 && property:sys.user.0.ce_available=true
    start coloros_port_ui_dexopt
EOF
    chmod 0644 "${rc_file}" 2>/dev/null || true

    _port::register_system_ext_entry "${image_root}" "${sh_rel}" "u:object_r:system_file:s0" 0 2000 0755
    _port::register_system_ext_entry "${image_root}" "${rc_rel}" "u:object_r:system_file:s0" 0 0 0644

    # Since coloros_port_ui_dexopt compiles OplusLauncher to speed in /data/dalvik-cache,
    # purge its stale prebuilt oat directory to reclaim system_ext space.
    local launcher_apk="${image_root}/system_ext/priv-app/OplusLauncher/OplusLauncher.apk"
    if [[ -f "${launcher_apk}" ]]; then
        _port::purge_stale_oat "${launcher_apk}"
    fi
}

_port::stage_rom_optimizations() {
    local image_root="build/portrom/images"
    [[ -d "${image_root}" ]] || return 0

    # Ensure OplusCamera's shared library XML is declared whenever its JAR exists.
    ensure_oplus_camera_unit_sdk_permission || return 1

    # Ensure higher-priority partition props (system/vendor build.prop, default.prop)
    # cannot override our 120Hz game frame-rate default or systrace disablement.
    _port::enforce_perf_props "${image_root}" || return 1

    # Stage optional first-boot UI AOT compilation when SystemUI/OplusLauncher lack oat.
    _port::stage_ui_boot_dexopt "${image_root}" || return 1

    # Opt-in safe asset optimization for OplusLauncher.apk (requires bin/optimize_launcher.py
    # and signature-check bypass or re-signing with the ROM platform key).
    if [[ "${PORT_OPTIMIZE_LAUNCHER_APK:-false}" == "true" && -f "${work_dir}/bin/optimize_launcher.py" ]]; then
        local _ol_apk="${image_root}/system_ext/priv-app/OplusLauncher/OplusLauncher.apk"
        if [[ -f "${_ol_apk}" ]]; then
            local _ol_tmp="${_ol_apk}.opt.tmp"
            local _ol_region="cn"
            [[ "${regionmark:-CN}" != "CN" ]] && _ol_region="global"
            if python3 "${work_dir}/bin/optimize_launcher.py" "${_ol_apk}" -o "${_ol_tmp}" --region "${_ol_region}"; then
                _port::install_patched_artifact move "${_ol_tmp}" "${_ol_apk}" || return 1
                green "优化 OplusLauncher.apk 完成" "Optimized OplusLauncher.apk (region=${_ol_region})"
            else
                rm -f -- "${_ol_tmp}"
                yellow "OplusLauncher.apk 优化跳过" "OplusLauncher.apk optimization skipped"
            fi
        fi
    fi

    # Opt-in safe asset optimization + 16KB .so alignment for SystemUI.apk
    if [[ "${PORT_OPTIMIZE_SYSTEMUI_APK:-false}" == "true" && -f "${work_dir}/bin/optimize_systemui.py" ]]; then
        local _su_apk="${image_root}/system_ext/priv-app/SystemUI/SystemUI.apk"
        if [[ -f "${_su_apk}" ]]; then
            local _su_tmp="${_su_apk}.opt.tmp"
            if python3 "${work_dir}/bin/optimize_systemui.py" "${_su_apk}" -o "${_su_tmp}"; then
                _port::install_patched_artifact move "${_su_tmp}" "${_su_apk}" || return 1
                green "优化 SystemUI.apk 完成" "Optimized SystemUI.apk (16KB .so aligned)"
            else
                rm -f -- "${_su_tmp}"
                yellow "SystemUI.apk 优化跳过" "SystemUI.apk optimization skipped"
            fi
        fi
    fi

    # Match Oplus USAP intent in system build.prop to avoid disabled USAP pool.
    local sys_prop="${image_root}/system/system/build.prop"
    if [[ -f "${sys_prop}" ]] && grep -q '^dalvik\.vm\.usap_pool_enabled=' "${sys_prop}"; then
        run_prop_tool batch --file "${sys_prop}" --set-existing "dalvik.vm.usap_pool_enabled=true"
        local _usap_rc=$?
        if [[ ${_usap_rc} -eq 127 ]]; then
            sed -i 's|^dalvik\.vm\.usap_pool_enabled=.*|dalvik.vm.usap_pool_enabled=true|' "${sys_prop}" || return 1
        elif [[ ${_usap_rc} -ne 0 ]]; then
            return "${_usap_rc}"
        fi
    fi

    # Install SELinux-safe init tuning plus companion post-boot tuning script
    # (delayed 5s so Oplus post-boot daemons do not clobber uclamp/VM/I/O values).
    if [[ -d "${image_root}/system_ext/etc" ]]; then
        local init_dir="${image_root}/system_ext/etc/init"
        local bin_dir="${image_root}/system_ext/bin"
        local rc_file="${init_dir}/coloros_port_tuning.rc"
        local sh_file="${bin_dir}/coloros_port_tuning.sh"
        mkdir -p "${init_dir}" "${bin_dir}" || return 1
        cat <<'EOF' > "${sh_file}"
#!/system/bin/sh
# ColorOS Port delayed post-boot runtime tuning (uclamp, dynamic I/O, VM/sched, display trace).
write_val() {
    [ -w "$1" ] && printf '%s\n' "$2" > "$1" 2>/dev/null || true
}

apply_tuning() {
    # uclamp UI boost & background clamping
    write_val /dev/cpuctl/top-app/cpu.uclamp.min 10
    write_val /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 1
    for grp in display systemui touch; do
        write_val "/dev/cpuctl/${grp}/cpu.uclamp.min" 15
        write_val "/dev/cpuctl/${grp}/cpu.uclamp.latency_sensitive" 1
    done
    write_val /dev/cpuctl/foreground/cpu.uclamp.min 5
    write_val /dev/cpuctl/background/cpu.uclamp.max 40
    write_val /dev/cpuctl/dex2oat/cpu.uclamp.max 50

    # Dynamic block device I/O tuning (all dm-* and sd* queues)
    for q in /sys/block/dm-*/queue /sys/block/sd*/queue; do
        [ -d "${q}" ] || continue
        if [ -f "${q}/scheduler" ] && grep -q 'ssg' "${q}/scheduler" 2>/dev/null; then
            write_val "${q}/scheduler" ssg
        fi
        write_val "${q}/read_ahead_kb" 128
        write_val "${q}/iostats" 0
    done

    # VM & scheduler sysctls
    write_val /proc/sys/vm/swappiness 60
    # Align oplus_bsp_zram_opt overrides (defaults: 200 / th1=70 / th2=90 on RMX3300).
    write_val /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness 80
    write_val /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness_threshold1 60
    write_val /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness_threshold2 80
    write_val /proc/sys/vm/page-cluster 0
    write_val /proc/sys/vm/vfs_cache_pressure 80
    write_val /proc/sys/vm/dirty_background_ratio 5
    write_val /proc/sys/vm/dirty_ratio 15
    write_val /proc/sys/vm/stat_interval 10
    write_val /proc/sys/vm/compaction_proactiveness 0
    write_val /proc/sys/vm/watermark_scale_factor 10
    write_val /proc/sys/kernel/sched_schedstats 0
    write_val /dev/memcg/apps/memory.swappiness 60
    write_val /dev/memcg/system/memory.swappiness 50

    # Disable Oplus SurfaceFlinger display tracing
    [ -x /system/bin/setprop ] && /system/bin/setprop debug.sf.oplus_display_trace.enable 0 2>/dev/null || true

    # Zero-visual-loss OplusLauncher smoothness props (verified on RMX3300 ColorOS 17)
    if [ -x /system/bin/setprop ]; then
        /system/bin/setprop persist.sys.oplus.iconsurface_reuse true 2>/dev/null || true
        /system/bin/setprop debug.launcher.jank_tracker false 2>/dev/null || true
        /system/bin/setprop persist.oplus.launcher.stackv2.verbose_log false 2>/dev/null || true
        # Zero-visual-loss SystemUI shader cache & log reduction (audited on RMX3300 SystemUI 17.99.02)
        /system/bin/setprop persist.debug.post.effect.runtime_shader_use_cached true 2>/dev/null || true
        /system/bin/setprop persist.sys.janktracker.enable false 2>/dev/null || true
        /system/bin/setprop persist.sys.lumalog.enable false 2>/dev/null || true
        /system/bin/setprop persist.debug.mc_log_stack false 2>/dev/null || true
        /system/bin/setprop persist.debug.volume.bg_blur_log false 2>/dev/null || true
    fi

    # Place com.android.systemui in /dev/cpuctl/systemui (uclamp.min=15) instead of leaving it
    # stuck in /foreground (uclamp.min=5), and boost its UI/RenderThread/wmshell nice values.
    # Note: Android's OomAdjuster/AMS may later move SystemUI back to /top-app or reset nice;
    # per-task uclampset -m 154 preserves the latency floor across cgroup moves.
    sysui_pid="$(pidof com.android.systemui 2>/dev/null || true)"
    if [ -n "${sysui_pid}" ]; then
        write_val /dev/cpuctl/systemui/cgroup.procs "${sysui_pid}"
        set_exact_nice() {
            local tid="$1" target="$2" cur delta
            # Parse past the last ')' in /proc/.../stat so comm names containing spaces do not shift field indices.
            cur="$(awk '{s=$0; sub(/.*\) /, "", s); split(s, f, " "); print f[17]}' "/proc/${sysui_pid}/task/${tid}/stat" 2>/dev/null || true)"
            case "${cur}" in
                ''|*[!0-9-]*) return 0 ;;
            esac
            delta=$((target - cur))
            [ "${delta}" -ne 0 ] && renice -n "${delta}" -p "${tid}" >/dev/null 2>&1 || true
        }
        set_exact_nice "${sysui_pid}" -10
        for tid in $(ls "/proc/${sysui_pid}/task/" 2>/dev/null); do
            comm="$(cat "/proc/${sysui_pid}/task/${tid}/comm" 2>/dev/null || true)"
            case "${comm}" in
                ndroid.systemui)
                    [ -x /system/bin/uclampset ] && /system/bin/uclampset -m 154 -p "${tid}" >/dev/null 2>&1 || true
                    ;;
                RenderThread)
                    set_exact_nice "${tid}" -10
                    [ -x /system/bin/uclampset ] && /system/bin/uclampset -m 154 -p "${tid}" >/dev/null 2>&1 || true
                    ;;
                wmshell.main)
                    set_exact_nice "${tid}" -8
                    [ -x /system/bin/uclampset ] && /system/bin/uclampset -m 154 -p "${tid}" >/dev/null 2>&1 || true
                    ;;
            esac
        done
    fi
}

sleep 5
apply_tuning
# Re-apply after late vendor post-boot scripts (e.g. init.kernel.post_boot-taro.sh)
sleep 10
apply_tuning
EOF
        chmod 0755 "${sh_file}" 2>/dev/null || true

        cat <<'EOF' > "${rc_file}"
# ColorOS Port runtime VM, uclamp, and device-mapper readahead tuning
service coloros_port_tuning /system/bin/sh /system_ext/bin/coloros_port_tuning.sh
    class late_start
    user root
    group root
    seclabel u:r:ksu:s0
    disabled
    oneshot

on property:sys.boot_completed=1
    write /dev/memcg/apps/memory.swappiness 60
    write /dev/memcg/system/memory.swappiness 50
    write /proc/sys/vm/swappiness 60
    write /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness 80
    write /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness_threshold1 60
    write /sys/module/oplus_bsp_zram_opt/parameters/vm_swappiness_threshold2 80
    write /proc/sys/vm/vfs_cache_pressure 80
    write /proc/sys/vm/page-cluster 0
    write /proc/sys/vm/dirty_background_ratio 5
    write /proc/sys/vm/dirty_ratio 15
    write /proc/sys/vm/stat_interval 10
    write /proc/sys/vm/compaction_proactiveness 0
    write /proc/sys/vm/watermark_scale_factor 10
    write /proc/sys/kernel/sched_schedstats 0
    write /dev/cpuctl/top-app/cpu.uclamp.min 10
    write /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 1
    write /dev/cpuctl/display/cpu.uclamp.min 15
    write /dev/cpuctl/display/cpu.uclamp.latency_sensitive 1
    write /dev/cpuctl/systemui/cpu.uclamp.min 15
    write /dev/cpuctl/systemui/cpu.uclamp.latency_sensitive 1
    write /dev/cpuctl/touch/cpu.uclamp.min 15
    write /dev/cpuctl/touch/cpu.uclamp.latency_sensitive 1
    write /dev/cpuctl/foreground/cpu.uclamp.min 5
    write /dev/cpuctl/background/cpu.uclamp.max 40
    write /dev/cpuctl/dex2oat/cpu.uclamp.max 50
    write /sys/block/dm-0/queue/read_ahead_kb 128
    write /sys/block/dm-1/queue/read_ahead_kb 128
    write /sys/block/dm-2/queue/read_ahead_kb 128
    write /sys/block/dm-3/queue/read_ahead_kb 128
    write /sys/block/dm-4/queue/read_ahead_kb 128
    write /sys/block/dm-5/queue/read_ahead_kb 128
    write /sys/block/dm-6/queue/read_ahead_kb 128
    write /sys/block/dm-7/queue/read_ahead_kb 128
    write /sys/block/dm-8/queue/read_ahead_kb 128
    write /sys/block/dm-9/queue/read_ahead_kb 128
    write /sys/block/dm-10/queue/read_ahead_kb 128
    write /sys/block/dm-11/queue/read_ahead_kb 128
    write /sys/block/dm-12/queue/read_ahead_kb 128
    write /sys/block/dm-13/queue/read_ahead_kb 128
    write /sys/block/dm-14/queue/read_ahead_kb 128
    write /sys/block/dm-15/queue/read_ahead_kb 128
    write /sys/block/dm-16/queue/read_ahead_kb 128
    write /sys/block/dm-17/queue/read_ahead_kb 128
    setprop debug.sf.oplus_display_trace.enable 0
    setprop persist.sys.oplus.iconsurface_reuse true
    setprop debug.launcher.jank_tracker false
    setprop persist.oplus.launcher.stackv2.verbose_log false
    setprop persist.debug.post.effect.runtime_shader_use_cached true
    setprop persist.sys.janktracker.enable false
    setprop persist.sys.lumalog.enable false
    setprop persist.debug.mc_log_stack false
    setprop persist.debug.volume.bg_blur_log false
    start coloros_port_tuning
EOF
        chmod 0644 "${rc_file}" 2>/dev/null || true

        _port::register_system_ext_entry "${image_root}" \
            "system_ext/bin/coloros_port_tuning.sh" \
            "u:object_r:system_file:s0" 0 2000 0755
        _port::register_system_ext_entry "${image_root}" \
            "system_ext/etc/init/coloros_port_tuning.rc" \
            "u:object_r:system_file:s0" 0 0 0644
    fi

    # Reduce excessive 256KB/512KB/1024KB readahead and BFQ overhead on UFS/userdata
    # inside vendor post-boot scripts when vendor image is unpacked.
    local post_boot
    for post_boot in "${image_root}/vendor/bin"/init.kernel.post_boot-*.sh; do
        [[ -f "${post_boot}" ]] || continue
        grep -q 'configure_read_ahead_kb_values' "${post_boot}" || continue
        grep -qF '# coloros_port_io_tuning' "${post_boot}" && continue
        awk '
            /^function configure_read_ahead_kb_values/ || /^configure_read_ahead_kb_values\(\)/ {
                in_fn = 1
            }
            in_fn && /ra_kb=(256|512|1024)/ {
                gsub(/ra_kb=(256|512|1024)/, "ra_kb=128")
            }
            in_fn && /^\}/ {
                print "    # coloros_port_io_tuning"
                print "    for sdq in /sys/block/sd*/queue; do"
                print "        [ -d \"$sdq\" ] || continue"
                print "        echo 128 > \"$sdq/read_ahead_kb\" 2>/dev/null"
                print "        if [ -f \"$sdq/scheduler\" ] && grep -q ssg \"$sdq/scheduler\" 2>/dev/null; then"
                print "            echo ssg > \"$sdq/scheduler\" 2>/dev/null"
                print "        else"
                print "            echo none > \"$sdq/scheduler\" 2>/dev/null || echo mq-deadline > \"$sdq/scheduler\" 2>/dev/null"
                print "        fi"
                print "        echo 0 > \"$sdq/iostats\" 2>/dev/null"
                print "    done"
                print "    [ -w /proc/sys/vm/watermark_scale_factor ] && echo 10 > /proc/sys/vm/watermark_scale_factor 2>/dev/null"
                in_fn = 0
            }
            { print }
        ' "${post_boot}" > "${post_boot}.tmp" && mv -f -- "${post_boot}.tmp" "${post_boot}" || return 1
        chmod 0755 "${post_boot}" 2>/dev/null || true
    done

    blue "已应用 ROM I/O、VM 与 USAP 启动优化" \
        "Applied ROM I/O, VM, and USAP boot optimizations"
}

_port::download_valid_apk() {
    local url="$1"
    local dest="$2"
    local min_bytes="${3:-65536}"
    local tmp_file="${dest}.tmp.$$"
    local ua="Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"

    mkdir -p "$(dirname "${dest}")" || return 1
    rm -f -- "${tmp_file}"

    if ! curl -fsSL -A "${ua}" --connect-timeout 15 --speed-limit 8192 --speed-time 25 --max-time 120 --retry 2 --retry-delay 2 -o "${tmp_file}" -- "${url}"; then
        rm -f -- "${tmp_file}"
        return 1
    fi

    local actual_size
    actual_size="$(wc -c < "${tmp_file}" 2>/dev/null || printf '0')"
    if [[ ! "${actual_size}" =~ ^[0-9]+$ ]] || (( actual_size < min_bytes )); then
        rm -f -- "${tmp_file}"
        return 1
    fi

    if command -v unzip >/dev/null 2>&1; then
        if ! unzip -tq "${tmp_file}" >/dev/null 2>&1; then
            rm -f -- "${tmp_file}"
            return 1
        fi
        if ! unzip -Z1 "${tmp_file}" 2>/dev/null | grep -qx 'AndroidManifest\.xml'; then
            rm -f -- "${tmp_file}"
            return 1
        fi
    fi

    mv -f -- "${tmp_file}" "${dest}" || { rm -f -- "${tmp_file}"; return 1; }
    return 0
}

_port::resolve_aptoide_apk_url() {
    local pkg="$1"
    local expected_rank="${2:-TRUSTED}"
    local api_url="https://ws75.aptoide.com/api/7/app/get/package_name=${pkg}"
    local ua="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    local tmp_json
    tmp_json="$(mktemp)" || return 1
    if ! curl -fsSL -A "${ua}" --connect-timeout 15 --max-time 30 -o "${tmp_json}" -- "${api_url}" 2>/dev/null; then
        rm -f -- "${tmp_json}"
        return 1
    fi
    local resolved=""
    resolved="$(python3 - "${tmp_json}" "${pkg}" "${expected_rank}" <<'PY'
import json, sys
json_path, pkg, expected_rank = sys.argv[1:4]
try:
    with open(json_path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
    meta = data["nodes"]["meta"]["data"]
    if meta.get("package") != pkg:
        raise SystemExit(1)
    f = meta["file"]
    if f.get("splits"):
        raise SystemExit(1)
    rank = (f.get("malware") or {}).get("rank", "")
    if expected_rank and rank != expected_rank:
        raise SystemExit(1)
    path = f.get("path") or f.get("path_alt") or ""
    if path.startswith("https://"):
        print(path)
except Exception:
    raise SystemExit(1)
PY
)"
    rm -f -- "${tmp_json}"
    [[ -n "${resolved}" ]] || return 1
    printf '%s\n' "${resolved}"
}

_port::download_apk_from_mirrors() {
    local dest="$1"
    local min_bytes="$2"
    shift 2
    local mirror_url
    for mirror_url in "$@"; do
        [[ -n "${mirror_url}" ]] || continue
        if _port::download_valid_apk "${mirror_url}" "${dest}" "${min_bytes}"; then
            return 0
        fi
    done
    return 1
}

_port::find_local_preinstall_apk() {
    local root="${work_dir:-.}"
    local candidate matched=""
    for candidate in "$@"; do
        if [[ -f "${root}/${candidate}" ]]; then
            printf '%s\n' "${root}/${candidate}"
            return 0
        fi
        matched="$(find "${root}/${candidate}" -maxdepth 1 -type f -name '*.apk' -print -quit 2>/dev/null)"
        if [[ -n "${matched}" && -f "${matched}" ]]; then
            printf '%s\n' "${matched}"
            return 0
        fi
    done
    return 1
}

_port::install_apk_to_partition() {
    local apk_src="$1"
    local app_name="$2"
    local rel_parent="$3"
    local target_dir="build/portrom/images/${rel_parent}/${app_name}"
    local target_apk="${target_dir}/${app_name}.apk"

    [[ -f "${apk_src}" ]] || return 1
    rm -rf -- "${target_dir}" || return 1
    mkdir -p "${target_dir}" || return 1
    cp -f -- "${apk_src}" "${target_apk}" || return 1
    chmod 0644 "${target_apk}" 2>/dev/null || true

    if command -v unzip >/dev/null 2>&1; then
        if unzip -Z1 "${target_apk}" 2>/dev/null | grep -q '^lib/arm64-v8a/.*\.so$'; then
            mkdir -p "${target_dir}/lib/arm64" || return 1
            unzip -oq -j "${target_apk}" 'lib/arm64-v8a/*.so' -d "${target_dir}/lib/arm64" || return 1
            chmod 0644 "${target_dir}/lib/arm64"/*.so 2>/dev/null || true
        fi
    fi
}

_port::is_valid_ime_apk() {
    local apk_path="$1"
    [[ -f "${apk_path}" ]] || return 1
    command -v python3 >/dev/null 2>&1 || return 1
    python3 - "${apk_path}" <<'PY'
import sys
import zipfile

try:
    with zipfile.ZipFile(sys.argv[1], "r") as zf:
        data = zf.read("AndroidManifest.xml")
except Exception:
    raise SystemExit(1)

if b"android.view.InputMethod" in data or "android.view.InputMethod".encode("utf-16le") in data:
    raise SystemExit(0)
raise SystemExit(1)
PY
}

_port::ensure_phonesky_privapp_permissions() {
    local image_root="build/portrom/images"
    local perm_dir
    for perm_dir in \
        "${image_root}/my_product/etc/permissions" \
        "${image_root}/product/etc/permissions" \
        "${image_root}/system_ext/etc/permissions" \
        "${image_root}/system/system/etc/permissions"; do
        [[ -d "${perm_dir}" ]] || continue
        if grep -R -q 'package="com\.android\.vending"' "${perm_dir}" 2>/dev/null; then
            return 0
        fi
    done

    local target_xml="${image_root}/product/etc/permissions/privapp-permissions-phonesky.xml"
    mkdir -p "$(dirname "${target_xml}")" || return 1
    cat <<'EOF' > "${target_xml}"
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <privapp-permissions package="com.android.vending">
        <permission name="android.permission.ALLOCATE_AGGRESSIVE"/>
        <permission name="android.permission.BACKUP"/>
        <permission name="android.permission.BATTERY_STATS"/>
        <permission name="android.permission.CHANGE_COMPONENT_ENABLED_STATE"/>
        <permission name="android.permission.CHANGE_DEVICE_IDLE_TEMP_WHITELIST"/>
        <permission name="android.permission.CHANGE_OVERLAY_PACKAGES"/>
        <permission name="android.permission.CLEAR_APP_CACHE"/>
        <permission name="android.permission.CONNECTIVITY_INTERNAL"/>
        <permission name="android.permission.DELETE_PACKAGES"/>
        <permission name="android.permission.DUMP"/>
        <permission name="android.permission.FORCE_STOP_PACKAGES"/>
        <permission name="android.permission.GET_ACCOUNTS_PRIVILEGED"/>
        <permission name="android.permission.GET_APP_OPS_STATS"/>
        <permission name="android.permission.INSTALL_PACKAGES"/>
        <permission name="android.permission.INTERACT_ACROSS_USERS"/>
        <permission name="android.permission.LOADER_USAGE_STATS"/>
        <permission name="android.permission.MANAGE_ROLLBACKS"/>
        <permission name="android.permission.MANAGE_USERS"/>
        <permission name="android.permission.PACKAGE_USAGE_STATS"/>
        <permission name="android.permission.PACKAGE_VERIFICATION_AGENT"/>
        <permission name="android.permission.READ_PRIVILEGED_PHONE_STATE"/>
        <permission name="android.permission.READ_RUNTIME_PROFILES"/>
        <permission name="android.permission.REAL_GET_TASKS"/>
        <permission name="android.permission.REBOOT"/>
        <permission name="android.permission.SEND_DEVICE_CUSTOMIZATION_READY"/>
        <permission name="android.permission.SEND_SAFETY_CENTER_UPDATE"/>
        <permission name="android.permission.SET_PREFERRED_APPLICATIONS"/>
        <permission name="android.permission.START_ACTIVITIES_FROM_BACKGROUND"/>
        <permission name="android.permission.STATUS_BAR"/>
        <permission name="android.permission.SUBSTITUTE_NOTIFICATION_APP_NAME"/>
        <permission name="android.permission.UPDATE_DEVICE_STATS"/>
        <permission name="android.permission.WRITE_SECURE_SETTINGS"/>
        <permission name="com.android.permission.USE_INSTALLER_V2"/>
    </privapp-permissions>
</permissions>
EOF
    chmod 0644 "${target_xml}" 2>/dev/null || true
}

_port::ensure_gms_default_permissions() {
    local image_root="build/portrom/images"
    [[ -d "${image_root}/system_ext/etc" ]] || return 0

    local perm_dir xml_file
    for perm_dir in \
        "${image_root}/my_product/etc/default-permissions" \
        "${image_root}/product/etc/default-permissions" \
        "${image_root}/system_ext/etc/default-permissions" \
        "${image_root}/system/system/etc/default-permissions"; do
        [[ -d "${perm_dir}" ]] || continue
        for xml_file in "${perm_dir}"/*.xml; do
            [[ -f "${xml_file}" ]] || continue
            if grep -q 'package="com\.google\.android\.gms"' "${xml_file}" 2>/dev/null \
                && grep -q 'android\.permission\.BLUETOOTH_CONNECT' "${xml_file}" 2>/dev/null; then
                return 0
            fi
        done
    done

    local target_xml="${image_root}/system_ext/etc/default-permissions/default-permissions-coloros-gms.xml"
    mkdir -p "$(dirname "${target_xml}")" || return 1
    cat <<'EOF' > "${target_xml}"
<?xml version="1.0" encoding="utf-8"?>
<exceptions>
    <exception package="com.google.android.gms">
        <permission name="android.permission.BLUETOOTH_CONNECT" fixed="false"/>
        <permission name="android.permission.BLUETOOTH_SCAN" fixed="false"/>
        <permission name="android.permission.BLUETOOTH_ADVERTISE" fixed="false"/>
    </exception>
</exceptions>
EOF
    chmod 0644 "${target_xml}" 2>/dev/null || true
    blue "已写入 GMS 蓝牙默认权限白名单" "Staged GMS Bluetooth default-permissions allowlist"
}

_port::download_apkmirror_apk() {
    local app_key="$1"
    local dest="$2"
    local min_bytes="${3:-65536}"
    local target_sdk="${4:-35}"
    local repo_root="${PORT_PERFORMANCE_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)}"
    local script="${repo_root}/bin/download_apkmirror.py"
    [[ -f "${script}" ]] || return 1
    command -v python3 >/dev/null 2>&1 || return 1
    python3 "${script}" \
        --app "${app_key}" \
        --output "${dest}" \
        --min-bytes "${min_bytes}" \
        --target-sdk "${target_sdk}"
}

_port::install_preinstalled_apps() {
    local image_root="build/portrom/images"
    [[ -d "${image_root}/product" ]] || return 0

    local root="${work_dir:-.}"
    local cache_dir="${root}/assets/preinstall"
    local use_via="${PORT_INSTALL_VIA:-${install_via:-true}}"
    local use_play="${PORT_INSTALL_PLAY_STORE:-${install_play_store:-true}}"
    local use_ksu="${PORT_INSTALL_KERNELSU:-${install_kernelsu:-true}}"
    local use_keyboard="${PORT_INSTALL_KEYBOARD:-${install_keyboard:-false}}"
    local target_sdk="${port_android_sdk:-35}"
    [[ "${target_sdk}" =~ ^[0-9]+$ ]] || target_sdk=35

    if [[ "${use_via}" == "true" ]]; then
        local via_apk=""
        via_apk="$(_port::find_local_preinstall_apk \
            "devices/common/apps/Via" \
            "devices/common/via" \
            "assets/preinstall/Via.apk" 2>/dev/null)" || via_apk=""
        if [[ -z "${via_apk}" ]]; then
            via_apk="${cache_dir}/Via.apk"
            blue "从 APKMirror 下载 Via 浏览器 APK..." "Downloading Via Browser APK from APKMirror..."
            if ! _port::download_apkmirror_apk "via" "${via_apk}" 500000 "${target_sdk}"; then
                yellow "APKMirror 下载 Via 失败，尝试 APKPure、Aptoide 与官方 CDN 镜像..." \
                    "APKMirror Via download failed; trying APKPure, Aptoide, and official CDN mirrors..."
                local via_mirrors=("https://d.apkpure.com/b/APK/mark.via.gp?version=latest")
                local via_aptoide_url=""
                via_aptoide_url="$(_port::resolve_aptoide_apk_url "mark.via.gp" "TRUSTED" 2>/dev/null || true)"
                [[ -n "${via_aptoide_url}" ]] && via_mirrors+=("${via_aptoide_url}")
                via_mirrors+=(
                    "https://res.viayoo.com/v1/via-release.apk"
                    "https://res.viayoo.com/v1/via-release-cn.apk"
                )
                _port::download_apk_from_mirrors "${via_apk}" 500000 "${via_mirrors[@]}" || {
                    error "下载 Via 浏览器失败" "Failed to download Via Browser APK"
                    return 1
                }
            fi
        fi
        _port::install_apk_to_partition "${via_apk}" "Via" "product/app" || return 1
        green "已预装 Via 浏览器" "Preinstalled Via Browser"
    fi

    if [[ "${use_play}" == "true" ]]; then
        local existing_phonesky phonesky_size=0
        existing_phonesky="$(find "${image_root}" -type f -name 'Phonesky.apk' -print -quit 2>/dev/null)"
        if [[ -n "${existing_phonesky}" && -f "${existing_phonesky}" ]]; then
            phonesky_size="$(wc -c < "${existing_phonesky}" 2>/dev/null || printf '0')"
        fi
        if [[ "${phonesky_size}" =~ ^[0-9]+$ ]] && (( phonesky_size > 5000000 )); then
            blue "检测到完整 Google Play 商店，保留现有 Phonesky.apk" \
                "Full Google Play Store already present; keeping existing Phonesky.apk"
        else
            local phonesky_apk=""
            phonesky_apk="$(_port::find_local_preinstall_apk \
                "devices/common/apps/Phonesky" \
                "devices/common/phonesky" \
                "assets/preinstall/Phonesky.apk" 2>/dev/null)" || phonesky_apk=""
            if [[ -z "${phonesky_apk}" ]]; then
                phonesky_apk="${cache_dir}/Phonesky.apk"
                blue "从 APKMirror 下载 Google Play 商店 (Phonesky.apk)..." \
                    "Downloading Google Play Store (Phonesky.apk) from APKMirror..."
                if ! _port::download_apkmirror_apk "phonesky" "${phonesky_apk}" 5000000 "${target_sdk}"; then
                    yellow "APKMirror 下载 Phonesky 失败，尝试 MindTheGapps 与 APKPure..." \
                        "APKMirror Phonesky download failed; trying MindTheGapps and APKPure fallbacks..."
                    local mt_branch mt_branches=""
                    case "${port_android_version:-}" in
                        17) mt_branches="cinnamonbun baklava vic" ;;
                        16) mt_branches="baklava cinnamonbun vic" ;;
                        15) mt_branches="vic baklava upsilon" ;;
                        14) mt_branches="upsilon vic" ;;
                        *) mt_branches="cinnamonbun baklava vic" ;;
                    esac
                    local phonesky_mirrors=()
                    for mt_branch in ${mt_branches}; do
                        phonesky_mirrors+=("https://gitlab.com/MindTheGapps/vendor_gapps/-/raw/${mt_branch}/arm64/proprietary/product/priv-app/Phonesky/Phonesky.apk")
                    done
                    phonesky_mirrors+=("https://d.apkpure.com/b/APK/com.android.vending?version=latest")
                    local phonesky_aptoide_url=""
                    phonesky_aptoide_url="$(_port::resolve_aptoide_apk_url "com.android.vending" "TRUSTED" 2>/dev/null || true)"
                    [[ -n "${phonesky_aptoide_url}" ]] && phonesky_mirrors+=("${phonesky_aptoide_url}")
                    _port::download_apk_from_mirrors "${phonesky_apk}" 5000000 "${phonesky_mirrors[@]}" || {
                        error "下载 Google Play 商店 (Phonesky.apk) 失败" "Failed to download Google Play Store (Phonesky.apk)"
                        return 1
                    }
                fi
            fi

            local stub_dir
            for stub_dir in \
                "${image_root}/my_product/priv-app/GooglePlayServicesUpdater" \
                "${image_root}/product/priv-app/GooglePlayServicesUpdater" \
                "${image_root}/my_stock/priv-app/GooglePlayServicesUpdater" \
                "${image_root}/system/system/priv-app/GooglePlayServicesUpdater" \
                "${image_root}/system_ext/priv-app/GooglePlayServicesUpdater"; do
                [[ -e "${stub_dir}" ]] && rm -rf -- "${stub_dir}"
            done

            _port::install_apk_to_partition "${phonesky_apk}" "Phonesky" "product/priv-app" || return 1
            _port::ensure_phonesky_privapp_permissions || return 1

            local cn_gms_xml="${image_root}/my_product/etc/permissions/oplus_google_cn_gms_features.xml"
            if [[ -f "${cn_gms_xml}" ]] && grep -q 'com\.google\.android\.feature\.services_updater' "${cn_gms_xml}"; then
                sed -i '/com\.google\.android\.feature\.services_updater/d' "${cn_gms_xml}" || return 1
            fi
            green "已预装 Google Play 商店 (Phonesky)" "Preinstalled Google Play Store (Phonesky)"
        fi
    fi

    if [[ "${use_ksu}" == "true" ]]; then
        local ksu_owner="${ksu_repo_owner:-tiann}"
        local ksu_repo="${ksu_repo_name:-KernelSU}"
        local ksu_run_id="${PORT_KSU_MANAGER_RUN_ID:-${ksu_manager_run_id:-44884831714}}"
        local ksu_custom_url="${PORT_KSU_MANAGER_URL:-}"
        local ksu_sha256="${PORT_KSU_MANAGER_SHA256:-${ksu_manager_sha256:-}}"
        local ksu_cache_name="KernelSU.apk"
        if [[ -n "${ksu_run_id}" && "${ksu_run_id}" != "latest" && -z "${ksu_custom_url}" ]]; then
            ksu_cache_name="KernelSU-run-${ksu_run_id}.apk"
        fi

        local ksu_apk=""
        ksu_apk="$(_port::find_local_preinstall_apk \
            "devices/common/apps/KernelSU" \
            "devices/common/kernelsu" \
            "assets/preinstall/${ksu_cache_name}" 2>/dev/null)" || ksu_apk=""
        if [[ -n "${ksu_apk}" && -n "${ksu_sha256}" ]] && ! _port::verify_file_sha256 "${ksu_apk}" "${ksu_sha256}"; then
            if [[ "${ksu_apk}" == "${cache_dir}/"* || "${ksu_apk}" == "assets/preinstall/"* ]]; then
                rm -f -- "${ksu_apk}"
                ksu_apk=""
            else
                return 1
            fi
        fi
        if [[ -z "${ksu_apk}" ]]; then
            mkdir -p "${cache_dir}" || return 1
            ksu_apk="${cache_dir}/${ksu_cache_name}"

            if [[ -n "${ksu_custom_url}" ]]; then
                blue "从自定义链接下载 KernelSU 管理器 APK..." "Downloading KernelSU Manager APK from custom URL..."
                if ! _port::download_valid_apk "${ksu_custom_url}" "${ksu_apk}" 500000; then
                    error "下载 KernelSU 管理器 APK 失败" "Failed to download KernelSU Manager APK"
                    return 1
                fi
            elif [[ -n "${ksu_run_id}" && "${ksu_run_id}" != "latest" ]]; then
                local ksu_zip_tmp ksu_extract_dir ksu_extracted_apk
                ksu_zip_tmp="$(mktemp "${cache_dir}/.ksu_mgr_${ksu_run_id}.XXXXXX.zip")" || return 1
                ksu_extract_dir="$(mktemp -d "${cache_dir}/.ksu_mgr_ext.XXXXXX")" || {
                    rm -f -- "${ksu_zip_tmp}"
                    return 1
                }
                local ksu_artifact_ok=false
                local ksu_nightly_url="https://nightly.link/${ksu_owner}/${ksu_repo}/actions/runs/${ksu_run_id}/manager.zip"
                blue "下载指定版本 KernelSU 管理器 (run ${ksu_run_id})..." "Downloading pinned KernelSU Manager (run ${ksu_run_id})..."
                if curl -fsSL --connect-timeout 15 --max-time 180 --retry 2 --retry-delay 2 -o "${ksu_zip_tmp}" -- "${ksu_nightly_url}" 2>/dev/null \
                    && unzip -oq "${ksu_zip_tmp}" -d "${ksu_extract_dir}" 2>/dev/null; then
                    ksu_extracted_apk="$(find "${ksu_extract_dir}" -type f -name '*.apk' -print -quit 2>/dev/null || true)"
                    if [[ -n "${ksu_extracted_apk}" && -f "${ksu_extracted_apk}" ]]; then
                        local extracted_size
                        extracted_size="$(wc -c < "${ksu_extracted_apk}" 2>/dev/null || printf '0')"
                        if [[ "${extracted_size}" =~ ^[0-9]+$ ]] && (( extracted_size >= 500000 )) \
                            && unzip -tq "${ksu_extracted_apk}" >/dev/null 2>&1 \
                            && unzip -Z1 "${ksu_extracted_apk}" 2>/dev/null | grep -qx 'AndroidManifest\.xml'; then
                            mv -f -- "${ksu_extracted_apk}" "${ksu_apk}" && ksu_artifact_ok=true
                        fi
                    fi
                fi
                rm -rf -- "${ksu_zip_tmp}" "${ksu_extract_dir}"

                if [[ "${ksu_artifact_ok}" != "true" ]]; then
                    yellow "指定 KernelSU Actions 构建 (run ${ksu_run_id}) 下载失败，检查内核发布仓库与最新 Release..." \
                        "Pinned KernelSU Actions artifact (run ${ksu_run_id}) unavailable; checking kernel release repo before falling back to latest release..."
                    ksu_apk="${cache_dir}/KernelSU.apk"
                    local susfs_repo="${PORT_SUSFS_MODULE_REPO:-${susfs_module_repo:-dollbluesvanus0/android_kernel_common_oneplus_sm8450}}"
                    local susfs_owner="${susfs_repo%%/*}"
                    local susfs_name="${susfs_repo#*/}"
                    local susfs_tag="${PORT_KERNEL_RELEASE_TAG:-${kernel_release_tag:-latest}}"
                    [[ "${susfs_tag}" == "local" ]] && susfs_tag="latest"
                    if [[ -n "${susfs_owner}" && -n "${susfs_name}" && "${susfs_owner}" != "${susfs_repo}" ]]; then
                        local susfs_json_tmp susfs_apk_url=""
                        susfs_json_tmp="$(mktemp "${cache_dir}/.ksu_susfs_rel.XXXXXX")" || return 1
                        if _port::fetch_github_latest_release_doc "${susfs_owner}" "${susfs_name}" "${susfs_json_tmp}" "${susfs_tag}"; then
                            susfs_apk_url="$(_port::extract_github_asset_url "${susfs_json_tmp}" "${susfs_owner}" "${susfs_name}" 'KernelSU[^"]*\.apk' 2>/dev/null || true)"
                        fi
                        rm -f -- "${susfs_json_tmp}"
                        if [[ -n "${susfs_apk_url}" ]]; then
                            blue "从 ${susfs_repo} Release 下载 KernelSU 管理器 APK..." \
                                "Downloading KernelSU Manager APK from ${susfs_repo} release..."
                            if _port::download_valid_apk "${susfs_apk_url}" "${ksu_apk}" 500000; then
                                ksu_artifact_ok=true
                            fi
                        fi
                    fi

                    if [[ "${ksu_artifact_ok}" != "true" ]]; then
                        ksu_run_id="latest"
                        local ksu_fallback_cached=""
                        ksu_fallback_cached="$(_port::find_local_preinstall_apk "assets/preinstall/KernelSU.apk" 2>/dev/null || true)"
                        if [[ -n "${ksu_fallback_cached}" && -f "${ksu_fallback_cached}" ]]; then
                            ksu_apk="${ksu_fallback_cached}"
                        fi
                    fi
                fi
            fi

            if [[ -z "${ksu_custom_url}" && ( -z "${ksu_run_id}" || "${ksu_run_id}" == "latest" ) && ! -f "${ksu_apk}" ]]; then
                local json_tmp ksu_apk_url
                json_tmp="$(mktemp "${cache_dir}/.ksu_release.XXXXXX")" || return 1
                if ! _port::fetch_github_latest_release_doc "${ksu_owner}" "${ksu_repo}" "${json_tmp}"; then
                    rm -f -- "${json_tmp}"
                    error "查询 KernelSU 最新发布失败" "Failed to query KernelSU latest release"
                    return 1
                fi
                ksu_apk_url="$(_port::extract_github_asset_url "${json_tmp}" "${ksu_owner}" "${ksu_repo}" 'KernelSU[^"]*\.apk' 2>/dev/null || true)"
                rm -f -- "${json_tmp}"
                if [[ -z "${ksu_apk_url}" ]]; then
                    error "未找到 KernelSU APK 下载链接" "KernelSU APK download URL not found"
                    return 1
                fi
                blue "下载 KernelSU 管理器 APK..." "Downloading KernelSU Manager APK..."
                if ! _port::download_valid_apk "${ksu_apk_url}" "${ksu_apk}" 500000; then
                    error "下载 KernelSU 管理器 APK 失败" "Failed to download KernelSU Manager APK"
                    return 1
                fi
            fi
        fi
        if [[ -n "${ksu_sha256}" ]] && ! _port::verify_file_sha256 "${ksu_apk}" "${ksu_sha256}"; then
            if [[ "${ksu_apk}" == "${cache_dir}/"* || "${ksu_apk}" == "assets/preinstall/"* ]]; then
                rm -f -- "${ksu_apk}"
            fi
            return 1
        fi
        local ksu_preset_dir="${image_root}/system_ext/etc/ksu_preset"
        rm -rf -- "${image_root}/product/app/KernelSU"
        mkdir -p "${ksu_preset_dir}" || return 1
        cp -f -- "${ksu_apk}" "${ksu_preset_dir}/KernelSU.apk" || return 1
        chmod 0644 "${ksu_preset_dir}/KernelSU.apk" 2>/dev/null || true
        _port::register_system_ext_entry "${image_root}" "system_ext/etc/ksu_preset" "u:object_r:system_file:s0" 0 0 0755
        _port::register_system_ext_entry "${image_root}" "system_ext/etc/ksu_preset/KernelSU.apk" "u:object_r:system_file:s0" 0 0 0644
        _port::stage_kernelsu_data_installer "${image_root}" "true" || return 1
        green "已预置 KernelSU 管理器 (user-app 安装包)" "Staged KernelSU Manager for one-time user-app install"
    else
        rm -rf -- "${image_root}/product/app/KernelSU" "${image_root}/system_ext/etc/ksu_preset/KernelSU.apk"
        _port::stage_kernelsu_data_installer "${image_root}" "false" || return 1
    fi

    if [[ "${use_keyboard}" == "true" ]]; then
        local existing_gboard="" gboard_size=0 candidate_kb candidate_size=0
        while IFS= read -r -d '' candidate_kb; do
            candidate_size="$(wc -c < "${candidate_kb}" 2>/dev/null || printf '0')"
            if [[ "${candidate_size}" =~ ^[0-9]+$ ]] && (( candidate_size > gboard_size )); then
                gboard_size="${candidate_size}"
                existing_gboard="${candidate_kb}"
            fi
        done < <(find "${image_root}" -type f \( -name 'LatinImeGoogle*.apk' -o -name 'Gboard*.apk' \) -print0 2>/dev/null)

        if [[ "${gboard_size}" =~ ^[0-9]+$ ]] && (( gboard_size > 5000000 )) && _port::is_valid_ime_apk "${existing_gboard}"; then
            blue "检测到完整 Gboard 输入法，保留现有 ${existing_gboard##*/}" \
                "Full Gboard already present; keeping existing ${existing_gboard##*/}"
            rm -rf -- "${image_root}/my_product/app/SogouInput_U_Product" "${image_root}/product/app/SogouInput_U_Product"
        else
            local kb_apk=""
            local kb_custom_url="${PORT_KEYBOARD_URL:-}"
            kb_apk="$(_port::find_local_preinstall_apk \
                "devices/common/apps/Gboard" \
                "devices/common/apps/Keyboard" \
                "devices/common/gboard" \
                "devices/common/keyboard" \
                "assets/preinstall/Gboard.apk" \
                "assets/preinstall/Keyboard.apk" 2>/dev/null)" || kb_apk=""
            if [[ -z "${kb_apk}" ]]; then
                mkdir -p "${cache_dir}" || return 1
                kb_apk="${cache_dir}/Gboard.apk"
                if [[ -f "${kb_apk}" ]] && ! _port::is_valid_ime_apk "${kb_apk}"; then
                    yellow "缓存的 Gboard.apk 无效（缺少 InputMethod 服务），重新下载" \
                        "Cached Gboard.apk is invalid (missing InputMethod service); re-downloading"
                    rm -f -- "${kb_apk}"
                fi
                if [[ ! -f "${kb_apk}" ]]; then
                    if [[ -n "${kb_custom_url}" ]]; then
                        blue "从自定义链接下载 Gboard 键盘 APK..." "Downloading Gboard APK from custom URL..."
                        if ! _port::download_valid_apk "${kb_custom_url}" "${kb_apk}" 5000000 || ! _port::is_valid_ime_apk "${kb_apk}"; then
                            rm -f -- "${kb_apk}"
                        fi
                    else
                        local kb_release_url="${PORT_KEYBOARD_RELEASE_URL:-https://github.com/dollbluesvanus0/coloros_port/releases/download/preinstalled-apps/Gboard.apk}"
                        blue "从 GitHub Release 下载 Gboard 键盘 APK..." "Downloading Gboard APK from GitHub Release..."
                        if ! _port::download_valid_apk "${kb_release_url}" "${kb_apk}" 5000000 || ! _port::is_valid_ime_apk "${kb_apk}"; then
                            rm -f -- "${kb_apk}"
                            blue "从 APKMirror 下载 Gboard 键盘 APK..." "Downloading Gboard APK from APKMirror..."
                            if ! _port::download_apkmirror_apk "gboard" "${kb_apk}" 5000000 "${target_sdk}" || ! _port::is_valid_ime_apk "${kb_apk}"; then
                                rm -f -- "${kb_apk}"
                                yellow "APKMirror 下载 Gboard 失败，尝试 APKPure..." \
                                    "APKMirror Gboard download failed; trying APKPure..."
                                if ! _port::download_apk_from_mirrors "${kb_apk}" 5000000 "https://d.apkpure.com/b/APK/com.google.android.inputmethod.latin?version=latest" || ! _port::is_valid_ime_apk "${kb_apk}"; then
                                    if [[ -f "${kb_apk}" ]]; then
                                        yellow "下载的 Gboard APK 无效（缺少 InputMethod 服务），已丢弃" \
                                            "Downloaded Gboard APK is invalid (missing InputMethod service); discarding"
                                    fi
                                    rm -f -- "${kb_apk}"
                                fi
                            fi
                        fi
                    fi
                fi
            fi
            if [[ -f "${kb_apk}" ]]; then
                _port::install_apk_to_partition "${kb_apk}" "Gboard" "product/app" || return 1
                rm -rf -- "${image_root}/my_product/app/SogouInput_U_Product" "${image_root}/product/app/SogouInput_U_Product"
                green "已预装 Gboard 并移除 SogouInput_U_Product" "Preinstalled Gboard and removed SogouInput_U_Product"
            else
                yellow "未能下载 Gboard，保留 SogouInput_U_Product 以免缺少输入法" \
                    "Gboard download unavailable; keeping SogouInput_U_Product"
            fi
        fi
    fi
}

_port::stage_kernelsu_data_installer() {
    local image_root="$1"
    local enabled="${2:-false}"
    local sh_rel="system_ext/bin/coloros_port_ksu_install.sh"
    local rc_rel="system_ext/etc/init/coloros_port_ksu_install.rc"
    local sh_file="${image_root}/${sh_rel}"
    local rc_file="${image_root}/${rc_rel}"

    if [[ "${enabled}" != "true" ]]; then
        rm -f -- "${sh_file}" "${rc_file}"
        return 0
    fi
    [[ -d "${image_root}/system_ext/etc" ]] || return 0

    mkdir -p "$(dirname "${sh_file}")" "$(dirname "${rc_file}")" || return 1
    cat <<'EOF' > "${sh_file}"
#!/system/bin/sh
# Install KernelSU Manager once as a user app under /data/app/<pkg>-*/base.apk
# so KernelSU throne_tracker authenticates it while keeping /product/app clean
# and allowing the user to hide or uninstall it afterwards.
KSU_APK="/system_ext/etc/ksu_preset/KernelSU.apk"
MARKER="/data/local/tmp/.coloros_port_ksu_installed"
[ -f "${KSU_APK}" ] || exit 0
[ "$(/system/bin/getprop persist.sys.coloros_port.ksu_installed 2>/dev/null)" = "1" ] && exit 0
[ -f "${MARKER}" ] && exit 0

case "$(/system/bin/pm path me.weishu.kernelsu 2>/dev/null)" in
    *:/data/app/*)
        /system/bin/setprop persist.sys.coloros_port.ksu_installed 1 >/dev/null 2>&1 || true
        touch "${MARKER}" 2>/dev/null || true
        exit 0
        ;;
esac

for _attempt in 1 2 3; do
    if /system/bin/pm install -r -d "${KSU_APK}" >/dev/null 2>&1; then
        /system/bin/setprop persist.sys.coloros_port.ksu_installed 1 >/dev/null 2>&1 || true
        touch "${MARKER}" 2>/dev/null || true
        exit 0
    fi
    sleep 3
done
EOF
    chmod 0755 "${sh_file}" 2>/dev/null || true

    cat <<'EOF' > "${rc_file}"
service coloros_port_ksu_install /system/bin/sh /system_ext/bin/coloros_port_ksu_install.sh
    class late_start
    user root
    group root
    seclabel u:r:ksu:s0
    disabled
    oneshot

on property:sys.boot_completed=1 && property:sys.user.0.ce_available=true
    start coloros_port_ksu_install
EOF
    chmod 0644 "${rc_file}" 2>/dev/null || true

    _port::register_system_ext_entry "${image_root}" "${sh_rel}" "u:object_r:system_file:s0" 0 2000 0755
    _port::register_system_ext_entry "${image_root}" "${rc_rel}" "u:object_r:system_file:s0" 0 0 0644
}
_port::stage_patch_teesim() {
    local src="devices/common/oplus_identity_teesim"
    local out="build/portrom/images"
    local teesim_root="$out/system/system/oplus/teesim"
    local root="${work_dir:-.}"
    local payload_zip="${src}/payload.zip"

    if [[ ! -f "${payload_zip}" && -n "${PORT_TEESIM_PAYLOAD_URL:-}" ]]; then
        local cached_payload="${root}/assets/preinstall/teesim-payload.zip"
        mkdir -p "$(dirname "${cached_payload}")" || return 1
        blue "下载 TEESimulator payload.zip..." "Downloading TEESimulator payload.zip..."
        if curl -fsSL --connect-timeout 15 --max-time 180 --retry 2 --retry-delay 2 \
            -o "${cached_payload}" -- "${PORT_TEESIM_PAYLOAD_URL}" 2>/dev/null \
            && unzip -tq "${cached_payload}" >/dev/null 2>&1; then
            payload_zip="${cached_payload}"
        else
            rm -f -- "${cached_payload}"
            yellow "TEESimulator payload 下载失败，跳过原生集成" \
                "TEESimulator payload download failed; skipping native integration"
            return 0
        fi
    fi

    # The native payload is not built by the ROM pipeline itself.  It is
    # produced by the reference Gradle/CMake build (see
    # work/teesim-port/README.md) and copied here as an opaque zip so the
    # ROM tree stays reproducible without a Rust/NDK toolchain.
    if [[ ! -f "${payload_zip}" ]]; then
        yellow "TEE simulator payload not found; skipping native integration" \
            "TEE simulator payload not found; skipping native integration"
        return 0
    fi

    local payload
    payload=$(mktemp -d "${TMPDIR:-/tmp}/teesim-payload.XXXXXX")
    trap 'rm -rf -- "${payload}"' RETURN
    unzip -qo "${payload_zip}" -d "${payload}"

    local arch="arm64-v8a"
    if [[ ! -d "${payload}/${arch}" ]]; then
        yellow "TEE simulator payload has no ${arch} tree" \
            "TEE simulator payload has no ${arch} tree"
        return 0
    fi

    local sys="$out/system/system"
    local bin="$sys/bin"
    local lib="$sys/lib64"
    local etc="$sys/etc"
    local rc="$etc/init"
    mkdir -p "${bin}" "${lib}" "${etc}/init" "${teesim_root}"

    # The ROM daemon starts only when the user (or the port defaults) enables
    # the property.  Persist it in every build.prop so the mode survives
    # reboots without depending on a KernelSU module.
    for prop in "${out}/product/etc/build.prop" \
                "${out}/system/system/build.prop" \
                "${out}/system_ext/etc/build.prop"; do
        if [[ -f "${prop}" ]]; then
            grep -q "^persist.sys.oplus_teesim.enable=" "${prop}" \
                || printf 'persist.sys.oplus_teesim.enable=true\n' >> "${prop}"
        fi
    done

    # Native interceptor, injector and the daemon launcher.  The Injector
    # class resolves $moduleDir/<abi>/inject and /libteesim_keymint.so, so the
    # payload keeps the reference <abi>/ layout under /system/oplus/teesim.
    # Merge into the ABI directory when the stage is resumed.  `cp -a
    # src dest` would create a nested arm64-v8a/arm64-v8a tree on the second
    # pass, leaving stale duplicate payload entries in fs_config.
    mkdir -p "${teesim_root}/${arch}"
    cp -a "${payload}/${arch}/." "${teesim_root}/${arch}/"
    # EROFS honours system_fs_config over the host mode bits.  The source zip
    # carries executable bits for the injector and UDS helper, but an older
    # materialised fs_config in a resumed build may pin them to 0644; normalize
    # the entries below before stage 50 runs fspatch/mkfs.
    local system_fs_config="${out}/config/system_fs_config"
    if [[ -f "${system_fs_config}" ]]; then
        for executable in \
            "system/system/oplus/teesim/${arch}/inject" \
            "system/system/oplus/teesim/${arch}/teesim-uds"; do
            if grep -qE "^${executable}[[:space:]]" "${system_fs_config}"; then
                sed -i -E "s|^${executable}[[:space:]].*|${executable} 0 0 0755|" "${system_fs_config}"
            else
                printf '%s 0 0 0755\n' "${executable}" >> "${system_fs_config}"
            fi
        done
    fi
    # keystore2's default linker namespace only admits system library paths.
    # Keep the canonical payload under /system/oplus for the WebUI/diagnostic
    # view, and mirror the API 31+ interceptor to /system/lib64 where
    # android_dlopen_ext can resolve it after FD transfer.
    install -m 0644 "${payload}/${arch}/libteesim_keymint.so" \
        "${lib}/libteesim_keymint.so"
    # The daemon dlopens libteesim_logcat.so into its own process; the
    # app_process linker namespace only searches /system/lib64 etc., not
    # /system/oplus/teesim/<abi>.  Mirror the library to the standard path so
    # System.loadLibrary resolves it without namespace changes.
    install -m 0644 "${payload}/${arch}/libteesim_logcat.so" \
        "${lib}/libteesim_logcat.so"
    install -m 0755 "${payload}/${arch}/teesim-uds" \
        "${bin}/oplus-teesim-uds"

    # The control daemon is a dex launched by app_process.  It is kept next
    # to the launcher script rather than in an APK so the boot service can
    # exec it without PackageManager involvement.
    if [[ -f "${payload}/classes.dex" ]]; then
        install -m 0644 "${payload}/classes.dex" \
            "${teesim_root}/classes.dex"
    fi

    # Default config: the daemon reads profiles from /data/adb/teesim.  Seed
    # the same default used by the reference module so GMS/Play Store are
    # covered on first boot.
    if [[ -f "${payload}/config.default.json" ]]; then
        install -m 0644 "${payload}/config.default.json" \
            "${etc}/oplus-teesim-config.json"
    fi

    # Optional user-supplied keybox.xml (never committed to git; supplied via
    # PORT_PI_KEYBOX_PATH or local gitignored keybox.xml).
    local keybox_src=""
    if [[ -n "${PORT_PI_KEYBOX_PATH:-}" && -s "${PORT_PI_KEYBOX_PATH}" ]]; then
        keybox_src="${PORT_PI_KEYBOX_PATH}"
    elif [[ -s "${src}/keybox.xml" ]]; then
        keybox_src="${src}/keybox.xml"
    fi
    if [[ -n "${keybox_src}" ]]; then
        install -m 0600 "${keybox_src}" "${etc}/oplus-teesim-keybox.xml"
        if [[ -f "${system_fs_config}" ]]; then
            local kb_fs="system/system/etc/oplus-teesim-keybox.xml"
            if grep -qE "^${kb_fs}[[:space:]]" "${system_fs_config}"; then
                sed -i -E "s|^${kb_fs}[[:space:]].*|${kb_fs} 0 0 0600|" "${system_fs_config}"
            else
                printf '%s 0 0 0600\n' "${kb_fs}" >> "${system_fs_config}"
            fi
        fi
    else
        rm -f -- "${etc}/oplus-teesim-keybox.xml"
    fi

    # A small launcher that behaves like the reference module's module/daemon:
    # it seeds /data/adb/teesim on first boot and execs app_process with the
    # dex path and payload root.
    cat > "${bin}/oplus-teesim-daemon" <<'EOF'
#!/system/bin/sh
# Launches the TEE simulator control daemon (see stage 475).
case "$(getprop persist.sys.oplus_teesim.enable)" in
    true|1) ;;
    *) echo "teesim: disabled via persist.sys.oplus_teesim.enable" >&2; exit 0 ;;
esac
mkdir -p /data/adb/teesim 2>/dev/null || true
chmod 0700 /data/adb/teesim 2>/dev/null || true
if [ ! -f /data/adb/teesim/config.json ] && [ -f /system/etc/oplus-teesim-config.json ]; then
    cp -f /system/etc/oplus-teesim-config.json /data/adb/teesim/config.json 2>/dev/null || true
    chmod 0600 /data/adb/teesim/config.json 2>/dev/null || true
fi
if [ ! -f /data/adb/teesim/keybox.xml ] && [ -f /system/etc/oplus-teesim-keybox.xml ]; then
    cp -f /system/etc/oplus-teesim-keybox.xml /data/adb/teesim/keybox.xml 2>/dev/null || true
    chmod 0600 /data/adb/teesim/keybox.xml 2>/dev/null || true
fi
ROOT=/system/oplus/teesim
if [ ! -f "$ROOT/classes.dex" ]; then
  echo "teesim: classes.dex missing under $ROOT" >&2
  exit 1
fi
# init services run with an empty environment.  app_process needs the boot
# image paths (BOOTCLASSPATH etc.) to load framework classes such as the
# BouncyCastle provider; without them framework class init fails with an
# opaque NPE at App.main.  announce the standard paths explicitly.
ANDROID_ROOT=/system
ANDROID_DATA=/data
ANDROID_STORAGE=/storage
ANDROID_ART_ROOT=/apex/com.android.art
ANDROID_I18N_ROOT=/apex/com.android.i18n
ANDROID_TZDATA_ROOT=/apex/com.android.tzdata
BOOTCLASSPATH=/apex/com.android.art/javalib/core-oj.jar:/apex/com.android.art/javalib/core-libart.jar:/apex/com.android.art/javalib/okhttp.jar:/apex/com.android.art/javalib/bouncycastle.jar:/apex/com.android.art/javalib/apache-xml.jar:/system/framework/framework.jar:/system/framework/framework-graphics.jar:/system/framework/framework-location.jar:/system/framework/ext.jar:/system/framework/telephony-common.jar:/system/framework/voip-common.jar:/system/framework/ims-common.jar:/system/framework/framework-ondeviceintelligence-platform.jar:/system/framework/framework-nfc.jar:/system/framework/tcmiface.jar:/system/framework/qcom.fmradio.jar:/system/framework/QPerformance.jar:/system/framework/UxPerformance.jar:/system/framework/WfdCommon.jar:/system/framework/oplus-framework.jar:/system/framework/subsystem-framework.jar:/apex/com.android.i18n/javalib/core-icu4j.jar:/apex/com.android.adservices/javalib/framework-adservices.jar:/apex/com.android.adservices/javalib/framework-sdksandbox.jar:/apex/com.android.appsearch/javalib/framework-appsearch.jar:/apex/com.android.configinfrastructure/javalib/framework-configinfrastructure.jar:/apex/com.android.conscrypt/javalib/conscrypt.jar:/apex/com.android.crashrecovery/javalib/framework-crashrecovery.jar:/apex/com.android.devicelock/javalib/framework-devicelock.jar:/apex/com.android.healthfitness/javalib/framework-healthfitness.jar:/apex/com.android.ipsec/javalib/android.net.ipsec.ike.jar:/apex/com.android.media/javalib/updatable-media.jar:/apex/com.android.mediaprovider/javalib/framework-mediaprovider.jar:/apex/com.android.mediaprovider/javalib/framework-pdf.jar:/apex/com.android.mediaprovider/javalib/framework-pdf-v.jar:/apex/com.android.mediaprovider/javalib/framework-photopicker.jar:/apex/com.android.ondevicepersonalization/javalib/framework-ondevicepersonalization.jar:/apex/com.android.os.statsd/javalib/framework-statsd.jar:/apex/com.android.permission/javalib/framework-permission.jar:/apex/com.android.permission/javalib/framework-permission-s.jar:/apex/com.android.profiling/javalib/framework-profiling.jar:/apex/com.android.scheduling/javalib/framework-scheduling.jar:/apex/com.android.sdkext/javalib/framework-sdkextensions.jar:/apex/com.android.tethering/javalib/framework-connectivity.jar:/apex/com.android.tethering/javalib/framework-connectivity-b.jar:/apex/com.android.tethering/javalib/framework-connectivity-t.jar:/apex/com.android.tethering/javalib/framework-tethering.jar:/apex/com.android.uwb/javalib/framework-ranging.jar:/apex/com.android.uwb/javalib/framework-uwb.jar:/apex/com.android.virt/javalib/framework-virtualization.jar:/apex/com.android.wifi/javalib/framework-wifi.jar
DEX2OATBOOTCLASSPATH=/apex/com.android.art/javalib/core-oj.jar:/apex/com.android.art/javalib/core-libart.jar:/apex/com.android.art/javalib/okhttp.jar:/apex/com.android.art/javalib/bouncycastle.jar:/apex/com.android.art/javalib/apache-xml.jar:/system/framework/framework.jar:/system/framework/framework-graphics.jar:/system/framework/framework-location.jar:/system/framework/ext.jar:/system/framework/telephony-common.jar:/system/framework/voip-common.jar:/system/framework/ims-common.jar:/system/framework/framework-ondeviceintelligence-platform.jar:/system/framework/framework-nfc.jar:/system/framework/tcmiface.jar:/system/framework/qcom.fmradio.jar:/system/framework/QPerformance.jar:/system/framework/UxPerformance.jar:/system/framework/WfdCommon.jar:/system/framework/oplus-framework.jar:/system/framework/subsystem-framework.jar:/apex/com.android.i18n/javalib/core-icu4j.jar
export ANDROID_ROOT ANDROID_DATA ANDROID_STORAGE ANDROID_ART_ROOT ANDROID_I18N_ROOT ANDROID_TZDATA_ROOT BOOTCLASSPATH DEX2OATBOOTCLASSPATH
exec /system/bin/app_process -Djava.class.path="$ROOT/classes.dex" "$ROOT" \
  --nice-name=teesim org.matrix.teesim.App "$ROOT"
EOF
    chmod 0755 "${bin}/oplus-teesim-daemon"

    # SELinux policy for the injected library and control socket.  The
    # keystore2 domain already exists in the platform policy; the extra
    # rules mirror the reference module's sepolicy.rule but are written as
    # CIL additions to the port policy so they survive a port build.
    local plat_cil="${out}/system/system/etc/selinux/plat_sepolicy.cil"
    if [[ -f "${plat_cil}" ]]; then
        _port::teesim_append_cil "${plat_cil}" || return 1
    fi
    # ColorOS labels /data/format_unclear and related public data under the
    # system_ext policy.  Keep that one allow in system_ext rather than
    # referencing a system_ext type from plat (split-policy compilation rejects
    # that direction on Android 15+).
    local system_ext_cil="${out}/system_ext/etc/selinux/system_ext_sepolicy.cil"
    if [[ -f "${system_ext_cil}" ]]; then
        _port::teesim_append_system_ext_cil "${system_ext_cil}" || return 1
    fi

    # stage 50 reuses the precompiled policy shipped in odm when its
    # framework-input hash files match.  A resumed/materialised tree can
    # retain hashes from the donor image, so keep the copies in odm aligned
    # with the framework partitions that are actually flashed.  This is only
    # a hash-file synchronization; the policy binaries themselves are rebuilt
    # by the normal policy repack step after this stage.
    local hash_src hash_dst
    for hash_src in \
        "${out}/system/system/etc/selinux/plat_sepolicy_and_mapping.sha256" \
        "${out}/system_ext/etc/selinux/system_ext_sepolicy_and_mapping.sha256" \
        "${out}/product/etc/selinux/product_sepolicy_and_mapping.sha256" \
        "${out}/system_ext/etc/selinux/plat_sepolicy_and_mapping_debug.sha256" \
        "${out}/system_ext/etc/selinux/system_ext_sepolicy_and_mapping_debug.sha256" \
        "${out}/product/etc/selinux/product_sepolicy_and_mapping_debug.sha256"; do
        [[ -f "${hash_src}" ]] || continue
        case "${hash_src}" in
            */plat_sepolicy_and_mapping.sha256)
                hash_dst="${out}/odm/etc/selinux/precompiled_sepolicy.plat_sepolicy_and_mapping.sha256" ;;
            */system_ext_sepolicy_and_mapping.sha256)
                hash_dst="${out}/odm/etc/selinux/precompiled_sepolicy.system_ext_sepolicy_and_mapping.sha256" ;;
            */product_sepolicy_and_mapping.sha256)
                hash_dst="${out}/odm/etc/selinux/precompiled_sepolicy.product_sepolicy_and_mapping.sha256" ;;
            */plat_sepolicy_and_mapping_debug.sha256)
                hash_dst="${out}/odm/etc/selinux/precompiled_sepolicy_debug.plat_sepolicy_and_mapping.sha256" ;;
            */system_ext_sepolicy_and_mapping_debug.sha256)
                hash_dst="${out}/odm/etc/selinux/precompiled_sepolicy_debug.system_ext_sepolicy_and_mapping.sha256" ;;
            */product_sepolicy_and_mapping_debug.sha256)
                hash_dst="${out}/odm/etc/selinux/precompiled_sepolicy_debug.product_sepolicy_and_mapping.sha256" ;;
            *) continue ;;
        esac
        [[ -f "${hash_dst}" ]] && cp -f "${hash_src}" "${hash_dst}"
    done

    # File contexts.  The EROFS config file uses doubled paths
    # (/system/system/...) because mkfs mounts the tree at system/; the
    # runtime plat_file_contexts uses single paths.  Keep both in sync so
    # restorecon cannot undo the su_exec label on the daemon.
    local image_contexts="${out}/config/system_file_contexts"
    local runtime_contexts="${out}/system/system/etc/selinux/plat_file_contexts"
    for spec in "config:${image_contexts}:/system/system" \
                "runtime:${runtime_contexts}:/system"; do
        local spec_rest="${spec#*:}"
        local ctx_file="${spec_rest%%:*}"
        local ctx_prefix="${spec_rest##*:}"
        [[ -f "${ctx_file}" ]] || continue
        for entry in \
            "${ctx_prefix}/bin/oplus-teesim-uds" \
            "${ctx_prefix}/oplus/teesim(/.*)?" \
            "${ctx_prefix}/etc/oplus-teesim-config.json" \
            "${ctx_prefix}/etc/oplus-teesim-keybox.xml"; do
            if ! grep -Fq "${entry}" "${ctx_file}"; then
                printf '%s u:object_r:system_file:s0\n' "${entry}" \
                    >> "${ctx_file}"
            fi
        done
        # The daemon transitions into its dedicated domain; SELinux entrypoint
        # requires the executable itself to carry the matching exec type.
        local daemon_path="${ctx_prefix}/bin/oplus-teesim-daemon"
        if grep -Fq "${daemon_path} u:object_r:su_exec:s0" "${ctx_file}"; then
            sed -i \
                "s#${daemon_path} u:object_r:su_exec:s0#${daemon_path} u:object_r:oplus_teesim_daemon_exec:s0#" \
                "${ctx_file}"
        elif ! grep -Fq "${daemon_path}" "${ctx_file}"; then
            printf '%s u:object_r:oplus_teesim_daemon_exec:s0\n' "${daemon_path}" \
                >> "${ctx_file}"
        fi
    done

    # Launch once keystore2 is up.  The daemon is a root service that
    # harvests attestation, injects the interceptor into keystore2, and
    # pushes the resolved profile over the control socket.  It is disabled by
    # default: an explicit property enables it so a stock port boots
    # unchanged and the user opts into TEE simulation.
    cat > "${rc}/oplus_teesim.rc" <<'EOF'
service oplus_teesim /system/bin/oplus-teesim-daemon
    class main
    user root
    group root
    seclabel u:r:oplus_teesim_daemon:s0
    disabled

on property:sys.boot_completed=1
    start oplus_teesim
EOF

    blue "TEE simulator native payload installed" \
        "TEE simulator native payload installed"
}

_port::resolve_ksu_module_zip() {
    local label="$1"
    local local_glob="$2"
    local repo_slug="$3"
    local asset_regex="$4"
    local cache_name="$5"
    local release_tag="${6:-}"
    local root="${work_dir:-.}"
    local preset_src="${root}/devices/common/ksu_preset"
    local cache_dir="${root}/assets/preinstall"
    local candidate=""

    if [[ -d "${preset_src}" ]]; then
        candidate="$(find "${preset_src}" -maxdepth 1 -type f -name "${local_glob}" | sort | head -n1)"
        if [[ -n "${candidate}" && -f "${candidate}" ]] && unzip -tq "${candidate}" >/dev/null 2>&1; then
            printf '%s\n' "${candidate}"
            return 0
        fi
    fi

    local cached_zip="${cache_dir}/${cache_name}"
    if [[ -n "${release_tag}" && "${release_tag}" != "latest" && "${release_tag}" != "local" ]]; then
        local safe_tag="${release_tag//[^A-Za-z0-9._-]/_}"
        if [[ "${cache_name}" == *.zip ]]; then
            cached_zip="${cache_dir}/${cache_name%.zip}-${safe_tag}.zip"
        else
            cached_zip="${cache_dir}/${cache_name}-${safe_tag}"
        fi
    fi
    if [[ -f "${cached_zip}" ]] && unzip -tq "${cached_zip}" >/dev/null 2>&1; then
        printf '%s\n' "${cached_zip}"
        return 0
    fi
    if [[ "${release_tag}" == "local" ]]; then
        yellow "本地未找到 ${label} 模块 (${local_glob})，且已配置为仅本地模式" \
            "Local ${label} module (${local_glob}) not found and release tag is set to local" >&2
        return 1
    fi

    local host_kind="github"
    local clean_slug="${repo_slug}"
    if [[ "${repo_slug}" == gitlab:* ]]; then
        host_kind="gitlab"
        clean_slug="${repo_slug#gitlab:}"
    fi
    local owner="${clean_slug%%/*}"
    local repo="${clean_slug#*/}"
    if [[ -z "${owner}" || -z "${repo}" || "${owner}" == "${clean_slug}" ]]; then
        yellow "无效的 KSU 模块仓库配置 (${label}): ${repo_slug}" \
            "Invalid KSU module repo (${label}): ${repo_slug}" >&2
        return 1
    fi

    mkdir -p "${cache_dir}" || return 1
    local doc_tmp dl_url=""
    doc_tmp="$(mktemp "${cache_dir}/.mod_release.XXXXXX")" || return 1
    if [[ "${host_kind}" == "gitlab" ]]; then
        local gl_url="https://gitlab.com/api/v4/projects/${owner}%2F${repo}/releases"
        if curl -fsSL --connect-timeout 15 --max-time 60 --retry 2 --retry-delay 2 -o "${doc_tmp}" -- "${gl_url}" 2>/dev/null; then
            dl_url="$(grep -oE "https://gitlab\.com/[^\"]*${asset_regex}" "${doc_tmp}" 2>/dev/null | head -n1 || true)"
        fi
    elif _port::fetch_github_latest_release_doc "${owner}" "${repo}" "${doc_tmp}" "${release_tag}"; then
        dl_url="$(_port::extract_github_asset_url "${doc_tmp}" "${owner}" "${repo}" "${asset_regex}" 2>/dev/null || true)"
    fi
    rm -f -- "${doc_tmp}"

    if [[ -z "${dl_url}" ]]; then
        yellow "未找到 ${label} 模块发布包 (${repo_slug})" \
            "Release asset not found for ${label} module (${repo_slug})" >&2
        return 1
    fi

    blue "下载 ${label} KSU 模块..." "Downloading ${label} KSU module..." >&2
    if curl -fsSL --connect-timeout 15 --max-time 180 --retry 2 --retry-delay 2 \
        -o "${cached_zip}" -- "${dl_url}" 2>/dev/null \
        && unzip -tq "${cached_zip}" >/dev/null 2>&1; then
        printf '%s\n' "${cached_zip}"
        return 0
    fi

    rm -f -- "${cached_zip}"
    yellow "下载 ${label} 模块失败: ${dl_url}" "Failed to download ${label} module: ${dl_url}" >&2
    return 1
}

_port::stage_play_integrity_preset() {
    local image_root="${1:-build/portrom/images}"
    local enabled="${PORT_ENABLE_PI_PRESET:-${enable_play_integrity_preset:-true}}"
    local preset_rel="system_ext/etc/ksu_preset/modules"
    local sh_rel="system_ext/bin/coloros_port_pi_init.sh"
    local rc_rel="system_ext/etc/init/coloros_port_pi_init.rc"
    local preset_dir="${image_root}/${preset_rel}"
    local sh_file="${image_root}/${sh_rel}"
    local rc_file="${image_root}/${rc_rel}"

    if [[ "${enabled}" != "true" ]]; then
        rm -rf -- "${preset_dir}" "${sh_file}" "${rc_file}"
        return 0
    fi
    [[ -d "${image_root}/system_ext/etc" ]] || return 0

    local susfs_repo="${PORT_SUSFS_MODULE_REPO:-${susfs_module_repo:-dollbluesvanus0/android_kernel_common_oneplus_sm8450}}"
    local zygisk_repo_slug="${PORT_ZYGISK_REPO:-${zygisk_repo:-${PORT_REZYGISK_REPO:-Dr-TSNG/ZygiskNext}}}"
    local pif_repo_slug="${PORT_PIF_REPO:-${pif_repo:-gitlab:Evokerr/AlwaysStrong}}"
    local kernel_tag="${PORT_KERNEL_RELEASE_TAG:-${kernel_release_tag:-latest}}"
    local strict="${PORT_PI_STRICT:-false}"

    rm -rf -- "${preset_dir}"
    mkdir -p "${preset_dir}" "$(dirname "${sh_file}")" "$(dirname "${rc_file}")" || return 1

    local staged_count=0
    local staged_zips=()
    local spec mod_zip mod_tag
    for spec in \
        "susfs4ksu|ksu_module_susfs*.zip|${susfs_repo}|ksu_module_susfs[^\"]*\\.zip|ksu_module_susfs.zip" \
        "ZygiskNext|Zygisk-Next*.zip|${zygisk_repo_slug}|Zygisk-Next-[^\"]*-release\\.zip|ZygiskNext.zip" \
        "AlwaysStrong|AlwaysStrong*.zip|${pif_repo_slug}|AlwaysStrong-v[0-9.]+\\.zip|AlwaysStrong.zip"; do
        IFS='|' read -r mod_label mod_glob mod_repo mod_regex mod_cache <<< "${spec}"
        mod_zip=""
        mod_tag=""
        if [[ "${mod_repo}" == "${susfs_repo}" ]]; then
            mod_tag="${kernel_tag}"
        fi
        if ! mod_zip="$(_port::resolve_ksu_module_zip "${mod_label}" "${mod_glob}" "${mod_repo}" "${mod_regex}" "${mod_cache}" "${mod_tag}")"; then
            if [[ "${strict}" == "true" ]]; then
                return 1
            fi
            continue
        fi

        local mod_id=""
        mod_id="$(unzip -p "${mod_zip}" module.prop 2>/dev/null | sed -n 's/^id=//p' | tr -d '\r\n' | head -n1)"
        mod_id="${mod_id//[^A-Za-z0-9._-]/_}"
        [[ -n "${mod_id}" ]] || mod_id="${mod_label}"

        cp -f -- "${mod_zip}" "${preset_dir}/${mod_id}.zip" || return 1
        chmod 0644 "${preset_dir}/${mod_id}.zip" 2>/dev/null || true
        staged_zips+=("${preset_rel}/${mod_id}.zip")
        staged_count=$((staged_count + 1))
    done

    if (( staged_count == 0 )); then
        rm -rf -- "${preset_dir}" "${sh_file}" "${rc_file}"
        rmdir "${image_root}/system_ext/etc/ksu_preset" 2>/dev/null || true
        yellow "未成功部署任何 Play Integrity 预设模块，跳过初始化脚本注册" \
            "No Play Integrity preset modules were staged; skipping init script registration"
        return 0
    fi

    _port::register_system_ext_entry "${image_root}" "system_ext/etc/ksu_preset" "u:object_r:system_file:s0" 0 0 0755
    _port::register_system_ext_entry "${image_root}" "${preset_rel}" "u:object_r:system_file:s0" 0 0 0755

    local rel_entry
    for rel_entry in "${staged_zips[@]}"; do
        _port::register_system_ext_entry "${image_root}" "${rel_entry}" "u:object_r:system_file:s0" 0 0 0644
    done

    cat <<'EOF' > "${sh_file}"
#!/system/bin/sh
# Install bundled KernelSU Play Integrity modules once via ksud module install
# so each module's customize.sh runs cleanly (e.g. ksu_susfs bin, Zygisk Next, AlwaysStrong).
MARKER="/data/adb/.coloros_port_pi_inited"
LOG_FILE="/data/adb/coloros_port_pi_init.log"
PRESET_DIR="/system_ext/etc/ksu_preset/modules"
MODULES_DIR="/data/adb/modules"

log() {
    printf '[coloros_port_pi_init] %s\n' "$*" >> "${LOG_FILE}" 2>/dev/null || true
}

[ -f "${MARKER}" ] && exit 0
[ -d "${PRESET_DIR}" ] || exit 0
[ -d /data/adb ] || mkdir -p /data/adb || exit 0

KSUD=""
_wait=0
while [ "${_wait}" -lt 30 ]; do
    for _cand in /data/adb/ksud /data/adb/ksu/bin/ksud; do
        if [ -x "${_cand}" ]; then
            KSUD="${_cand}"
            break
        fi
    done
    [ -n "${KSUD}" ] && break
    sleep 3
    _wait=$((_wait + 3))
done

if [ -z "${KSUD}" ]; then
    log "ksud not found yet; skipping marker to retry on next boot"
    exit 0
fi

if ! mkdir -p "${MODULES_DIR}" 2>>"${LOG_FILE}"; then
    log "ERROR: failed to create ${MODULES_DIR}"
    exit 1
fi
chmod 0755 /data/adb "${MODULES_DIR}" 2>/dev/null || true

failed=0
for mod_zip in "${PRESET_DIR}"/*.zip; do
    [ -f "${mod_zip}" ] || continue
    mod_base="${mod_zip##*/}"
    mod_id="${mod_base%.zip}"
    mod_dst="${MODULES_DIR}/${mod_id}"
    if [ ! -d "${mod_dst}" ]; then
        if "${KSUD}" module install "${mod_zip}" >> "${LOG_FILE}" 2>&1; then
            log "installed ${mod_id} via ksud"
        else
            log "ERROR: failed to install ${mod_id} from ${mod_zip}"
            failed=$((failed + 1))
            continue
        fi
    else
        log "kept existing ${mod_id}"
    fi
done

if [ -d /system/oplus/teesim ] || [ -d /data/adb/modules/tricky_store ] || [ -d /data/adb/tricky_store ]; then
    for pif_dir in "${MODULES_DIR}"/*; do
        [ -d "${pif_dir}" ] || continue
        for pif_cfg in "${pif_dir}/custom.pif.prop" "${pif_dir}/pif.prop"; do
            if [ -f "${pif_cfg}" ]; then
                if grep -q '^spoofProvider=' "${pif_cfg}" 2>/dev/null; then
                    sed -i 's/^spoofProvider=.*/spoofProvider=0/' "${pif_cfg}" 2>/dev/null || true
                else
                    printf '\nspoofProvider=0\n' >> "${pif_cfg}" 2>/dev/null || true
                fi
            fi
        done
        if [ -f "${pif_dir}/custom.pif.json" ]; then
            sed -i 's/"spoofProvider"[[:space:]]*:[[:space:]]*true/"spoofProvider": false/g; s/"spoofProvider"[[:space:]]*:[[:space:]]*"1"/"spoofProvider": "0"/g' \
                "${pif_dir}/custom.pif.json" 2>/dev/null || true
        fi
    done
fi

restorecon -R /data/adb >/dev/null 2>&1 || true
if [ "${failed}" -eq 0 ]; then
    if touch "${MARKER}" 2>>"${LOG_FILE}"; then
        log "completed successfully"
    else
        log "ERROR: failed to write marker ${MARKER}"
    fi
else
    log "ERROR: ${failed} module(s) failed to install; marker not written"
fi
EOF
    chmod 0755 "${sh_file}" 2>/dev/null || true

    cat <<'EOF' > "${rc_file}"
service coloros_port_pi_init /system/bin/sh /system_ext/bin/coloros_port_pi_init.sh
    class late_start
    user root
    group root
    seclabel u:r:ksu:s0
    disabled
    oneshot

on property:sys.boot_completed=1 && property:sys.user.0.ce_available=true
    start coloros_port_pi_init
EOF
    chmod 0644 "${rc_file}" 2>/dev/null || true

    _port::register_system_ext_entry "${image_root}" "${sh_rel}" "u:object_r:system_file:s0" 0 2000 0755
    _port::register_system_ext_entry "${image_root}" "${rc_rel}" "u:object_r:system_file:s0" 0 0 0644
    green "已部署 Play Integrity 预设模块 (${staged_count} 个)" \
        "Staged Play Integrity KSU preset (${staged_count} module(s))"
}

# Append a small CIL block to the platform policy.  Re-running this stage is
# idempotent because the block carries a unique marker comment.
_port::teesim_append_cil() {
    local cil_file="$1"
    if grep -Fq "oplus_teesim" "${cil_file}"; then
        # The stage can be re-entered against an already materialised output
        # tree (for example when only the payload changed).  Preserve the type
        # declarations above, but backfill rules added in later revisions.
        local rule
        for rule in \
            '(allow oplus_teesim_daemon apex_art_data_file (file (execute)))' \
            '(allow oplus_teesim_daemon keystore_service (service_manager (find)))' \
            '(allow oplus_teesim_daemon package_service (service_manager (find)))' \
            '(allow oplus_teesim_daemon display_service (service_manager (find)))' \
            '(allow oplus_teesim_daemon activity_service (service_manager (find)))' \
            '(allow oplus_teesim_daemon settings_service (service_manager (find)))' \
            '(allow oplus_teesim_daemon user_service (service_manager (find)))' \
            '(allow oplus_teesim_daemon statsdw_socket (sock_file (write)))' \
            '(allow oplus_teesim_daemon keystore (process (ptrace getattr getpgid sigchld sigkill sigstop signal)))' \
            '(allow oplus_teesim_daemon proc (dir (search getattr open read)))' \
            '(allow oplus_teesim_daemon keystore (dir (search getattr open read)))' \
            '(allow oplus_teesim_daemon keystore (file (read getattr map open)))' \
            '(allow oplus_teesim_daemon keystore (unix_dgram_socket (sendto)))' \
            '(allow oplus_teesim_daemon self (capability (sys_ptrace)))' \
            '(allow oplus_teesim_daemon self (unix_dgram_socket (create bind connect sendto recvfrom read write getattr setattr getopt setopt shutdown)))' \
            '(allow oplus_teesim_daemon adb_data_file (dir (add_name setattr)))'; do
            grep -Fq "${rule}" "${cil_file}" || printf '%s\n' "${rule}" >> "${cil_file}"
        done
        return 0
    fi
    cat >> "${cil_file}" <<'EOF'

; ---- oplus TEE simulator (stage 475) ----
; Dedicated daemon domain, modelled on oplus_identity_updater so init can
; transition into it.  The daemon runs app_process and needs the same platform
; access a system helper has, plus the control-socket/keystore relationships.
(type oplus_teesim_daemon)
(roletype object_r oplus_teesim_daemon)
(type oplus_teesim_daemon_exec)
(roletype object_r oplus_teesim_daemon_exec)
(allow init oplus_teesim_daemon (process (transition)))
(allow init oplus_teesim_daemon (process2 (nosuid_transition)))
(allow init oplus_teesim_daemon_exec (file (read getattr map execute open)))
(allow oplus_teesim_daemon oplus_teesim_daemon_exec (file (entrypoint open read execute execute_no_trans getattr map)))
(allow init oplus_teesim_daemon (process (noatsecure rlimitinh siginh dyntransition)))
(typetransition init oplus_teesim_daemon_exec process oplus_teesim_daemon)

; app_process and standard shell/toolbox executables.
(allow oplus_teesim_daemon zygote_exec (file (read execute open execute_no_trans map getattr)))
(allow oplus_teesim_daemon shell_exec (file (read execute open execute_no_trans map)))
(allow oplus_teesim_daemon toolbox_exec (file (read execute open execute_no_trans map)))
(allow oplus_teesim_daemon system_file (dir (search getattr open read)))
(allow oplus_teesim_daemon system_file (file (read open getattr map execute execute_no_trans)))
(allow oplus_teesim_daemon property_type (file (read open getattr map)))

; Data dir, bridge config and log files.
(allow oplus_teesim_daemon adb_data_file (dir (read search getattr open write create rename remove_name)))
(allow oplus_teesim_daemon adb_data_file (file (read write create getattr setattr open unlink rename map)))
(allow oplus_teesim_daemon adb_data_file (sock_file (read write open getattr setattr create unlink)))
(allow oplus_teesim_daemon system_data_file (dir (read search getattr open)))
(allow oplus_teesim_daemon apex_module_data_file (dir (read search getattr open)))
(allow oplus_teesim_daemon apex_module_data_file (file (read open getattr map)))
(allow oplus_teesim_daemon apex_art_data_file (dir (read search getattr open)))
(allow oplus_teesim_daemon apex_art_data_file (file (read open getattr map execute)))
(allow oplus_teesim_daemon apex_info_file (file (read getattr map open)))
(allow oplus_teesim_daemon servicemanager (binder (call transfer)))
(allow servicemanager oplus_teesim_daemon (binder (transfer)))
(allow oplus_teesim_daemon default_android_service (service_manager (find)))
(allow oplus_teesim_daemon system_server (binder (call transfer)))
(allow system_server oplus_teesim_daemon (binder (transfer)))
(allow oplus_teesim_daemon self (capability (dac_read_search dac_override chown fowner fsetid setgid setuid)))

; Control socket to the legacy keystore daemon.
(allow oplus_teesim_daemon keystore (unix_stream_socket (connectto)))
(allow oplus_teesim_daemon keystore_data_file (dir (search getattr open)))
(allow oplus_teesim_daemon keystore_data_file (sock_file (read write open getattr)))
(allow oplus_teesim_daemon self (unix_stream_socket (connectto)))

; Log reader via liblog; settings command for the identity bridge.
(allow oplus_teesim_daemon logd (unix_stream_socket (connectto)))
(allow oplus_teesim_daemon logdr_socket (sock_file (write)))
(allow oplus_teesim_daemon system_prop (file (read getattr map open)))
(allow oplus_teesim_daemon keystore_service (service_manager (find)))
(allow oplus_teesim_daemon package_service (service_manager (find)))
(allow oplus_teesim_daemon display_service (service_manager (find)))
(allow oplus_teesim_daemon activity_service (service_manager (find)))
(allow oplus_teesim_daemon settings_service (service_manager (find)))
(allow oplus_teesim_daemon user_service (service_manager (find)))
(allow oplus_teesim_daemon statsdw_socket (sock_file (write)))
(allow oplus_teesim_daemon keystore (process (ptrace getattr getpgid sigchld sigkill sigstop signal)))
(allow oplus_teesim_daemon proc (dir (search getattr open read)))
(allow oplus_teesim_daemon keystore (dir (search getattr open read)))
(allow oplus_teesim_daemon keystore (file (read getattr map open)))
(allow oplus_teesim_daemon keystore (unix_dgram_socket (sendto)))
(allow oplus_teesim_daemon self (capability (sys_ptrace)))
(allow oplus_teesim_daemon self (unix_dgram_socket (create bind connect sendto recvfrom read write getattr setattr getopt setopt shutdown)))
(allow oplus_teesim_daemon adb_data_file (dir (add_name setattr)))

; keystore binds the control socket; crash_dump ptrace is the injector.
(allow keystore self (unix_stream_socket (connectto)))
(allow keystore keystore_data_file (dir (getattr search)))
(allow keystore keystore_data_file (sock_file (read write open getattr setattr create unlink)))
(allow keystore oplus_teesim_daemon (unix_stream_socket (connectto)))
(allow crash_dump keystore (process (ptrace sigchld sigkill sigstop signal getattr getpgid)))
(allow keystore adb_data_file (file (read map getattr open)))
(typeattributeset domain (oplus_teesim_daemon))
(typeattributeset file_type (oplus_teesim_daemon_exec))
(typeattributeset exec_type (oplus_teesim_daemon_exec))
(typeattributeset system_file_type (oplus_teesim_daemon_exec))
EOF
}

# Rules for types declared by system_ext policy.  Keep this separate from the
# platform block because split sepolicy does not permit plat CIL to reference
# a system_ext-private type such as oplus_public_data_file.
_port::teesim_append_system_ext_cil() {
    local cil_file="$1"
    if grep -Fq "oplus TEE simulator system_ext additions" "${cil_file}"; then
        return 0
    fi
    cat >> "${cil_file}" <<'EOF'

; ---- oplus TEE simulator system_ext additions (stage 475) ----
(allow oplus_teesim_daemon oplus_public_data_file (dir (search getattr open read)))
EOF
}

_port::patch_apk_services() {
    local target="${work_dir}/build/portrom/images/system/system/framework/services.jar"
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local cache_file="${cache_dir}/services.jar"
    local tmp_sub="${work_dir}/tmp/apk_services"

    if [[ ! -f "${target}" ]]; then
        return 0
    fi
    if [[ -f "${cache_file}" ]]; then
        blue "复制已经处理过的services.jar"
        _port::install_patched_artifact copy "${cache_file}" "${target}" || return 1
        return 0
    fi
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -rf -- "${target}" "${tmp_sub}/services.jar" || return 1

    if run_dex_patcher patch-services --file "${tmp_sub}/services.jar" \
        --output "${cache_file}.new.jar" --require && \
       unzip -tq "${cache_file}.new.jar" >/dev/null 2>&1; then
        blue "使用 dex-patcher 直接修补 services.jar" "Patched services.jar via dex-patcher"
        mv -f -- "${cache_file}.new.jar" "${cache_file}" || return 1
        _port::install_patched_artifact copy "${cache_file}" "${target}" || return 1
        return 0
    fi
    rm -f -- "${cache_file}.new.jar"

    mkdir -p "${tmp_sub}/services" || return 1
    _port::run_apkeditor bin/apktool/APKEditor.jar d -f -i "${tmp_sub}/services.jar" -o "${tmp_sub}/services" || return 1

    local smalis=("ScanPackageUtils")
    local methods=("--assertMinSignatureSchemeIsValid")
    local i smali method target_file single_method
    for (( i=0; i<${#smalis[@]}; i++ )); do
        smali="${smalis[i]}"
        method="${methods[i]}"
        target_file=$(find "${tmp_sub}/services" -type f -name "${smali}.smali" -print -quit)
        if [[ -f "${target_file}" ]]; then
            for single_method in ${method}; do
                run_patchmethod "${target_file}" "${single_method}" && echo "${target_file} patched successfully"
            done
        fi
    done

    local target_method='getMinimumSignatureSchemeVersionForTargetSdk'
    local smali_file method_line register_number move_result_end_line replace_with_command
    while IFS= read -r smali_file; do
        [[ -f "${smali_file}" ]] || continue
        method_line=$(grep -n "${target_method}" "${smali_file}" | cut -d ':' -f 1)
        register_number=$(tail -n +"${method_line}" "${smali_file}" | grep -m 1 "move-result" | tr -dc '0-9')
        move_result_end_line=$(awk -v ML="${method_line}" 'NR>=ML && /move-result /{print NR; exit}' "${smali_file}")
        replace_with_command="const/4 v${register_number}, 0x0"
        { sed -i "${method_line},${move_result_end_line}d" "${smali_file}" && sed -i "${method_line}i\\${replace_with_command}" "${smali_file}"; } && \
            blue "${smali_file}  修改成功" "${smali_file} patched"
    done < <(find "${tmp_sub}/services/smali/"*/com/android/server/pm/ "${tmp_sub}/services/smali/"*/com/android/server/pm/pkg/parsing/ -maxdepth 1 -type f -name "*.smali" -exec grep -H "${target_method}" {} \; 2>/dev/null | cut -d ':' -f 1)

    local ALLOW_NON_PRELOADS_SYSTEM_SHAREDUIDS='ALLOW_NON_PRELOADS_SYSTEM_SHAREDUIDS'
    local match_line line_number reg
    while IFS= read -r smali_file; do
        match_line=$(grep -n "sput-boolean .*${ALLOW_NON_PRELOADS_SYSTEM_SHAREDUIDS}" "${smali_file}" | head -n 1)
        if [[ -n "${match_line}" ]]; then
            line_number=$(echo "${match_line}" | cut -d ':' -f 1)
            reg=$(echo "${match_line}" | sed -n 's/.*sput-boolean \([^,]*\),.*/\1/p')
            sed -i "${line_number}i\\    const/4 ${reg}, 0x1" "${smali_file}"
        fi
    done < <(find "${tmp_sub}/services/" -type f -name "ReconcilePackageUtils.smali")

    _port::run_apkeditor bin/apktool/APKEditor.jar b -f -i "${tmp_sub}/services" -o "${cache_file}" || return 1
    _port::install_patched_artifact copy "${cache_file}" "${target}" || return 1
}

_port::patch_apk_framework() {
    local target="${work_dir}/build/portrom/images/system/system/framework/framework.jar"
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local cache_file="${cache_dir}/framework.jar"
    local tmp_sub="${work_dir}/tmp/apk_framework"
    local patch_file="${work_dir}/devices/common/0001-core-framework-Introduce-OplusPropsHookUtils-V6.patch"

    if [[ ! -f "${target}" ]]; then
        return 0
    fi
    if [[ -f "${cache_file}" ]]; then
        blue "复制已经处理过的framework.jar"
        _port::install_patched_artifact copy "${cache_file}" "${target}" || return 1
        return 0
    fi
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -rf -- "${target}" "${tmp_sub}/framework.jar" || return 1

    if [[ ! -f "${patch_file}" ]] && \
       run_dex_patcher patch-apk-protection --file "${tmp_sub}/framework.jar" \
           --output "${cache_file}.new.jar" --require && \
       unzip -tq "${cache_file}.new.jar" >/dev/null 2>&1; then
        blue "应用 APK Protection 补丁到 framework.jar (dex-patcher)" "Applying APK Protection patch to framework.jar (dex-patcher)"
        mv -f -- "${cache_file}.new.jar" "${cache_file}" || return 1
        _port::install_patched_artifact copy "${cache_file}" "${target}" || return 1
        return 0
    fi
    rm -f -- "${cache_file}.new.jar"

    _port::run_apkeditor bin/apktool/APKEditor.jar d -f -i "${tmp_sub}/framework.jar" -o "${tmp_sub}/framework" -no-dex-debug || return 1
    if [[ -f "${patch_file}" ]]; then
        (
            cd "${tmp_sub}/framework" || exit 1
            [[ -d .git ]] && rm -rf .git
            git init >/dev/null 2>&1
            git config user.name "patchuser"
            git config user.email "patchuser@example.com"
            git add . > /dev/null 2>&1
            git commit -m "Initial smali source" > /dev/null 2>&1
            echo "🔧 应用 patch 文件 0001-core-framework-Introduce-OplusPropsHookUtils-V6.patch ..."
            git apply "${patch_file}" && echo "✅ Patch 应用成功" || echo "❌ Patch 应用失败"
        )
    fi
    blue "应用 APK Protection 补丁到 framework.jar" "Applying APK Protection patch to framework.jar"
    run_patch_apk_protection "${tmp_sub}/framework" || return 1
    _port::run_apkeditor bin/apktool/APKEditor.jar b -f -i "${tmp_sub}/framework" -o "${cache_file}" || return 1
    _port::install_patched_artifact copy "${cache_file}" "${target}" || return 1
}

_port::patch_apk_oplus_services() {
    local targetOplusService
    targetOplusService=$(find "${work_dir}/build/portrom/images/" -type f -name "oplus-services.jar" -print -quit)
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local oplus_service_cache="${cache_dir}/oplus-services.jar"
    local tmp_sub="${work_dir}/tmp/apk_oplus_services"

    if [[ "${port_android_version}" == 17 ]]; then
        oplus_service_cache="${cache_dir}/oplus-services-cos17-engineer-v1.jar"
        if [[ ! -f "${targetOplusService}" ]]; then
            error "缺少 oplus-services.jar" "COS17 engineer patch requires oplus-services.jar"
            return 1
        fi
    fi
    [[ -f "${targetOplusService}" ]] || return 0
    if [[ -f "${oplus_service_cache}" ]]; then
        _port::install_patched_artifact copy "${oplus_service_cache}" "${targetOplusService}" || return 1
        return 0
    fi

    blue "Removing GSM Restriction"
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -p -- "${targetOplusService}" "${tmp_sub}/oplus-services.jar.bak" || return 1
    local -a dex_batch_args=(--stub "OplusBgSceneManager::isGmsRestricted=false")
    if [[ "${port_android_version}" == 17 ]]; then
        dex_batch_args+=(--require-stub "OplusEngineerFwService::onBootPhase(I)V=void")
    fi
    if run_dex_patcher batch --file "${tmp_sub}/oplus-services.jar.bak" \
        --output "${oplus_service_cache}.new.jar" "${dex_batch_args[@]}" && \
       unzip -tq "${oplus_service_cache}.new.jar" >/dev/null 2>&1; then
        mv -f -- "${oplus_service_cache}.new.jar" "${oplus_service_cache}" || return 1
        _port::install_patched_artifact copy "${oplus_service_cache}" "${targetOplusService}" || return 1
        return 0
    fi
    rm -f -- "${oplus_service_cache}.new.jar"

    _port::run_apkeditor bin/apktool/APKEditor.jar d -f -i "${targetOplusService}" -o "${tmp_sub}/OplusService" || return 1
    local targetSmali
    targetSmali=$(find "${tmp_sub}/OplusService" -type f -name "OplusBgSceneManager.smali" -print -quit)
    if [[ -n "${targetSmali}" ]]; then
        run_patchmethod "${targetSmali}" "-isGmsRestricted" || return 1
    fi
    if [[ "${port_android_version}" == 17 ]]; then
        run_patch_cos17_engineer "${tmp_sub}/OplusService" || return 1
    fi
    _port::run_apkeditor bin/apktool/APKEditor.jar b -f -i "${tmp_sub}/OplusService" -o "${oplus_service_cache}.new.jar" || return 1
    unzip -tq "${oplus_service_cache}.new.jar" >/dev/null 2>&1 || return 1
    mv -f -- "${oplus_service_cache}.new.jar" "${oplus_service_cache}" || return 1
    _port::install_patched_artifact copy "${oplus_service_cache}" "${targetOplusService}" || return 1
}

_port::patch_apk_HeyTapSpeechAssist() {
    local -a _ai_assistants=()
    local _ai_assistant=""
    while IFS= read -r _ai_assistant; do
        [[ -n "${_ai_assistant}" ]] && _ai_assistants[${#_ai_assistants[@]}]="${_ai_assistant}"
    done < <(find "${work_dir}/build/portrom/images/" -type f -name 'HeyTapSpeechAssist.apk' 2>/dev/null)
    if [[ ${#_ai_assistants[@]} -gt 1 ]]; then
        error "找到多个 HeyTapSpeechAssist.apk，无法确定修补目标: ${_ai_assistants[*]}" \
            "Found multiple HeyTapSpeechAssist.apk files; refusing an ambiguous patch"
        return 1
    fi
    [[ ${#_ai_assistants[@]} -eq 1 ]] || return 0
    local targetAICallAssistant="${_ai_assistants[0]}"
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local cache_file="${cache_dir}/HeyTapSpeechAssist.apk"
    local tmp_sub="${work_dir}/tmp/apk_HeyTapSpeechAssist"

    if [[ -f "${cache_file}" ]]; then
        blue "复制已经处理过的HeyTapSpeechAssist.apk"
        _port::install_patched_artifact copy "${cache_file}" "${targetAICallAssistant}" || return 1
        return 0
    fi

    blue "Unlock AI Call"
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -p -- "${targetAICallAssistant}" "${tmp_sub}/HeyTapSpeechAssist.apk.bak" || return 1

    if run_dex_patcher batch --file "${tmp_sub}/HeyTapSpeechAssist.apk.bak" \
        --output "${cache_file}.new.apk" \
        --stub "AiCallCommonBean::getSupportAiCall=true" \
        --replace-sget "Landroid/os/Build;->MODEL=PLG110" && \
       unzip -tq "${cache_file}.new.apk" >/dev/null 2>&1; then
        blue "使用 dex-patcher 直接修补 HeyTapSpeechAssist.apk" "Patched HeyTapSpeechAssist.apk via dex-patcher"
        mv -f -- "${cache_file}.new.apk" "${cache_file}" || return 1
        _port::install_patched_artifact copy "${cache_file}" "${targetAICallAssistant}" || return 1
        return 0
    fi
    rm -f -- "${cache_file}.new.apk"

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetAICallAssistant}" "${tmp_sub}/HeyTapSpeechAssist" \
        --artifact HeyTapSpeechAssist.apk "${fw_args[@]}" || return 1
    local targetSmali
    targetSmali=$(find "${tmp_sub}/HeyTapSpeechAssist" -type f -name 'AiCallCommonBean.smali' -print -quit)
    if [[ -n "${targetSmali}" ]]; then
        run_patchmethod_v2 "${targetSmali}" getSupportAiCall -return true || return 1
    fi
    find "${tmp_sub}/HeyTapSpeechAssist" -type f -name '*.smali' -exec \
        sed -i 's/sget-object \([vp][0-9]\+\), Landroid\/os\/Build;->MODEL:Ljava\/lang\/String;/const-string \1, "PLG110"/g' {} +
    apk_build "${tmp_sub}/HeyTapSpeechAssist" "${cache_file}" \
        --artifact HeyTapSpeechAssist.apk "${fw_args[@]}" || return 1
    _port::install_patched_artifact copy "${cache_file}" "${targetAICallAssistant}" || return 1
}

_port::patch_apk_AIUnit() {
    local targetAIUnit
    targetAIUnit=$(find "${work_dir}/build/portrom/images/" -type f -name "AIUnit.apk" -print -quit)
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local cache_file="${cache_dir}/AIUnit.apk"
    local tmp_sub="${work_dir}/tmp/apk_AIUnit"

    if [[ -z "${targetAIUnit}" ]]; then
        yellow "未找到 AIUnit.apk，跳过高端 AI 功能补丁" "AIUnit.apk not found; skipping AI feature patch"
        return 0
    fi
    if [[ -f "${cache_file}" ]]; then
        blue "复制已经处理过的AIUnit.apk"
        _port::install_patched_artifact copy "${cache_file}" "${targetAIUnit}" || return 1
        return 0
    fi
    [[ -f "${targetAIUnit}" ]] || return 0

    local -a EXTENDED_MODELS=("PJF110" "PEEM00" "PEDM00" "LE2120" "LE2121" "LE2123" "KB2000" "KB2001" "KB2005" "KB2003" "LE2110" "LE2111" "LE2112" "LE2113" "IN2010" "IN2011" "IN2012" "IN2013" "IN2020" "IN2021" "IN2022" "IN2023")
    local MODEL=PLG110
    [[ "${regionmark}" != CN ]] && MODEL=CPH2745

    blue "Unlock High-End AI features, Device Model: ${MODEL}"
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -p -- "${targetAIUnit}" "${tmp_sub}/AIUnit.apk.bak" || return 1

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetAIUnit}" "${tmp_sub}/AIUnit" --artifact AIUnit.apk "${fw_args[@]}" || return 1
    find "${tmp_sub}/AIUnit" -type f -name "*.smali" -exec sed -i "s/sget-object \([vp][0-9]\+\), Landroid\/os\/Build;->MODEL:Ljava\/lang\/String;/const-string \1, \"${MODEL}\"/g" {} +
    local targetSmali
    targetSmali=$(find "${tmp_sub}/AIUnit" -type f -name "UnitConfig.smali" -print -quit)
    if [[ -n "${targetSmali}" ]]; then
        run_patchmethod_v2 "${targetSmali}" isAllWhiteConditionMatch || return 1
        run_patchmethod_v2 "${targetSmali}" isWhiteConditionsMatch || return 1
        run_patchmethod_v2 "${targetSmali}" isSupport || return 1
    fi

    local unit_config_list
    unit_config_list=$(find "${tmp_sub}/AIUnit" -type f -name "unit_config_list.json" -print -quit)
    if [[ -n "${unit_config_list}" ]]; then
        jq --arg models_str "${EXTENDED_MODELS[*]}" '
            ($models_str | split(" ")) as $new_models
            | map(
                if has("whiteModels") and (.whiteModels | type) == "string" then
                    .whiteModels as $current |
                    if $current == "" then
                        .whiteModels = ($new_models | join(","))
                    else
                        ($current | split(",")) as $existing_models |
                        ($new_models | map(select(. as $m | $existing_models | index($m) == null))) as $unique_models |
                        if ($unique_models | length) > 0 then
                            .whiteModels = $current + "," + ($unique_models | join(","))
                        else . end
                    end
                else . end
                | if has("minAndroidApi") then .minAndroidApi = 30 else . end
            )
        ' "${unit_config_list}" > "${unit_config_list}.bak" && mv -f -- "${unit_config_list}.bak" "${unit_config_list}" || return 1
    fi
    apk_build "${tmp_sub}/AIUnit" "${cache_file}" --artifact AIUnit.apk "${fw_args[@]}" || return 1
    _port::install_patched_artifact copy "${cache_file}" "${targetAIUnit}" || return 1
}

_port::patch_apk_OppoGallery2() {
    local targetGallery
    targetGallery=$(find "${work_dir}/build/portrom/images/" -type f -name "OppoGallery2.apk" -print -quit)
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local cache_file="${cache_dir}/OppoGallery2.apk"
    local tmp_sub="${work_dir}/tmp/apk_OppoGallery2"

    [[ -f "${targetGallery}" ]] || return 0
    if [[ -f "${cache_file}" ]]; then
        blue "复制已经处理过的OppoGallery2"
        _port::install_patched_artifact copy "${cache_file}" "${targetGallery}" || return 1
        return 0
    fi

    blue "Unlock AI Editor"
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -p -- "${targetGallery}" "${tmp_sub}/OppoGallery2.apk.bak" || return 1

    if run_dex_patcher hook-move-result --file "${tmp_sub}/OppoGallery2.apk.bak" \
        --output "${cache_file}.new.apk" --string "ro.product.first_api_level" --value 0x22 --require && \
       unzip -tq "${cache_file}.new.apk" >/dev/null 2>&1; then
        blue "使用 dex-patcher 直接修补 OppoGallery2.apk" "Patched OppoGallery2.apk via dex-patcher"
        mv -f -- "${cache_file}.new.apk" "${cache_file}" || return 1
        _port::install_patched_artifact copy "${cache_file}" "${targetGallery}" || return 1
        return 0
    fi
    rm -f -- "${cache_file}.new.apk"

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetGallery}" "${tmp_sub}/Gallery" --artifact OppoGallery2.apk "${fw_args[@]}" || return 1
    run_patchmethod_v2 -d "${tmp_sub}/Gallery" -k 'const-string.*"ro.product.first_api_level"' -hook '     const/16 reg, 0x22' || return 1
    apk_build "${tmp_sub}/Gallery" "${cache_file}" --artifact OppoGallery2.apk "${fw_args[@]}" || return 1
    _port::install_patched_artifact copy "${cache_file}" "${targetGallery}" || return 1
}

_port::patch_apk_Battery() {
    local targetBattery
    targetBattery=$(find "${work_dir}/build/portrom/images/" -type f -name "Battery.apk" -print -quit)
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local cache_file="${cache_dir}/Battery.apk"
    local tmp_sub="${work_dir}/tmp/apk_Battery"

    [[ -f "${targetBattery}" ]] || return 0
    if [[ -f "${cache_file}" ]]; then
        blue "复制已经处理过的Battery"
        _port::install_patched_artifact copy "${cache_file}" "${targetBattery}" || return 1
        return 0
    fi

    blue "Patch Battery Health Maximum capacity"
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -p -- "${targetBattery}" "${tmp_sub}/Battery.apk.bak" || return 1

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetBattery}" "${tmp_sub}/Battery" --artifact Battery.apk "${fw_args[@]}" || return 1
    local battery_apk_method
    battery_apk_method=$(find "${tmp_sub}/Battery" -type f -name '*.smali' -exec grep -l 'getUIsohValue' {} \; -print -quit)
    if [[ -n "${battery_apk_method}" ]]; then
        run_patchmethod_v2 -d "${tmp_sub}/Battery/" -k getUIsohValue -m devices/common/patch_battery_soh.txt || return 1
        apk_build "${tmp_sub}/Battery" "${cache_file}" --artifact Battery.apk "${fw_args[@]}" || return 1
        _port::install_patched_artifact copy "${cache_file}" "${targetBattery}" || return 1
    else
        yellow "Battery.apk 未包含 getUIsohValue，跳过应用层 SOH patch" \
            "Battery.apk has no getUIsohValue; skipping app-level SOH patch"
    fi
}

_port::patch_apk_Settings() {
    local targetSettings
    targetSettings=$(find "${work_dir}/build/portrom/images/" -type f -name "Settings.apk" -print -quit)
    local tmp_sub="${work_dir}/tmp/apk_Settings"

    [[ -f "${targetSettings}" ]] || return 0
    blue "Charging info in Settings"
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" || return 1
    cp -p -- "${targetSettings}" "${tmp_sub}/Settings.apk.bak" || return 1

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetSettings}" "${tmp_sub}/Settings" --artifact Settings.apk "${fw_args[@]}" || return 1
    patch_oplus_identity_settings_entry "$(find "${tmp_sub}/Settings" -path '*/res/xml/system_settings_preference.xml' -print -quit)"
    local targetSmali
    targetSmali=$(find "${tmp_sub}/Settings" -type f -name "DeviceChargeInfoController.smali" -print -quit)
    if [[ -n "${targetSmali}" ]]; then
        run_patchmethod_v2 "${targetSmali}" isPreferenceSupport || return 1
    fi
    apk_build "${tmp_sub}/Settings" "${targetSettings}" --artifact Settings.apk "${fw_args[@]}" || return 1
}

_port::patch_apk_OplusLauncher() {
    local targetOplusLauncher
    targetOplusLauncher=$(find "${work_dir}/build/portrom/images/" -type f -name "OplusLauncher.apk" -print -quit)
    local tmp_sub="${work_dir}/tmp/apk_OplusLauncher"

    [[ -f "${targetOplusLauncher}" && "${base_product_first_api_level:-0}" -gt 34 ]] || return 0
    blue "解锁运存显示"
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" || return 1
    cp -rf -- "${targetOplusLauncher}" "${tmp_sub}/OplusLauncher.apk.bak" || return 1

    if run_dex_patcher stub-method --file "${tmp_sub}/OplusLauncher.apk.bak" \
        --output "${tmp_sub}/OplusLauncher.apk.new" \
        --class "com/oplus/basecommon/util/SystemPropertiesHelper" \
        --method "getFirstApiLevel" --return-int 34 --require && \
       unzip -tq "${tmp_sub}/OplusLauncher.apk.new" >/dev/null 2>&1; then
        blue "使用 dex-patcher 直接修补 OplusLauncher.apk" "Patched OplusLauncher.apk via dex-patcher"
        _port::install_patched_artifact move "${tmp_sub}/OplusLauncher.apk.new" "${targetOplusLauncher}" || return 1
        return 0
    fi
    rm -f -- "${tmp_sub}/OplusLauncher.apk.new"

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetOplusLauncher}" "${tmp_sub}/OplusLauncher" --artifact OplusLauncher.apk "${fw_args[@]}" || return 1
    local targetSmali
    targetSmali=$(find "${tmp_sub}/OplusLauncher" -type f -path "*/com/oplus/basecommon/util/SystemPropertiesHelper.smali" -print -quit)
    if [[ -n "${targetSmali}" ]]; then
        run_patchmethod_v2 "${targetSmali}" getFirstApiLevel ".locals 1\n\tconst/16 v0, 0x22\n\treturn v0" || return 1
    fi
    apk_build "${tmp_sub}/OplusLauncher" "${targetOplusLauncher}" --artifact OplusLauncher.apk "${fw_args[@]}" || return 1
}

_port::patch_apk_SystemUI() {
    local targetSystemUI
    targetSystemUI=$(find "${work_dir}/build/portrom/images/" -type f -name "SystemUI.apk" -print -quit)
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local cache_file="${cache_dir}/SystemUI.apk"
    local tmp_sub="${work_dir}/tmp/apk_SystemUI"

    [[ -f "${targetSystemUI}" ]] || return 0
    if [[ -f "${cache_file}" ]]; then
        blue "复制已经处理过的SystemUI.apk"
        _port::install_patched_artifact copy "${cache_file}" "${targetSystemUI}" || return 1
        return 0
    fi

    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -rf -- "${targetSystemUI}" "${tmp_sub}/SystemUI.apk.bak" || return 1
    blue "解锁全景全屏AOD"

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetSystemUI}" "${tmp_sub}/SystemUI" --artifact SystemUI.apk "${fw_args[@]}" || return 1

    local targetSmoothTransitionControllerSmali
    targetSmoothTransitionControllerSmali=$(find "${tmp_sub}/SystemUI" -type f -name "SmoothTransitionController.smali" -print -quit)
    if [[ -n "${targetSmoothTransitionControllerSmali}" ]]; then
        run_patchmethod_v2 "${targetSmoothTransitionControllerSmali}" setPanoramicStatusForApplication || return 1
        run_patchmethod_v2 "${targetSmoothTransitionControllerSmali}" setPanoramicSupportAllDayForApplication || return 1
    fi

    local targetAODDisplayUtilSmali
    targetAODDisplayUtilSmali=$(find "${tmp_sub}/SystemUI" -type f -name "AODDisplayUtil.smali" -print -quit)
    if [[ -n "${targetAODDisplayUtilSmali}" ]]; then
        run_patchmethod_v2 "${targetAODDisplayUtilSmali}" isPanoramicProcessTypeNotSupportAllDay -return false || return 1
        run_patchmethod_v2 "${targetAODDisplayUtilSmali}" isPanoramicProcessTypeInEnergySaveSituation -return false || return 1
    fi
    if [[ "${base_product_first_api_level:-0}" -gt 34 ]]; then
        local targetStatusBarFeatureOptionSmali
        targetStatusBarFeatureOptionSmali=$(find "${tmp_sub}/SystemUI" -type f -name "StatusBarFeatureOption.smali" -print -quit)
        if [[ -n "${targetStatusBarFeatureOptionSmali}" ]]; then
            run_patchmethod_v2 "${targetStatusBarFeatureOptionSmali}" isChargeVoocSpecialColorShow -return true || return 1
        fi
    fi
    if [[ "${regionmark}" != "CN" ]]; then
        local targetSmali
        targetSmali=$(find "${tmp_sub}/SystemUI" -type f -name "FeatureOption.smali" -print -quit)
        if [[ -n "${targetSmali}" ]]; then
            run_patchmethod_v2 "${targetSmali}" isSupportMyDevice || return 1
        fi
    fi
    local style_xml_file
    while IFS= read -r style_xml_file; do
        sed -i "s/style\/null/7f1403f6/g" "${style_xml_file}"
    done < <(find "${tmp_sub}/SystemUI" -name "styles.xml")

    apk_build "${tmp_sub}/SystemUI" "${cache_file}" --artifact SystemUI.apk "${fw_args[@]}" || return 1
    _port::install_patched_artifact copy "${cache_file}" "${targetSystemUI}" || return 1
}

_port::patch_apk_Aod() {
    local targetAOD
    targetAOD=$(find "${work_dir}/build/portrom/images/" -type f -name "Aod.apk" -print -quit)
    local tmp_sub="${work_dir}/tmp/apk_Aod"

    [[ -f "${targetAOD}" && "${base_product_first_api_level:-0}" -le 35 ]] || return 0
    blue "强制开启老机型AOD全天候息屏功能"
    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" || return 1
    cp -rf -- "${targetAOD}" "${tmp_sub}/Aod.apk.bak" || return 1

    local -a batch_args=(
        --stub "com/oplus/aod/util/CommonUtils::isSupportFullAod=true"
        --stub "com/oplus/aod/util/SettingsUtils::getKeyAodAllDaySupportSettings=true"
    )
    [[ "${port_android_version:-0}" -ge 16 ]] && batch_args+=(--inspiration-aod-gate --optional-aod-gate)

    if run_dex_patcher batch --file "${tmp_sub}/Aod.apk.bak" \
        --output "${tmp_sub}/Aod.apk.new" "${batch_args[@]}" && \
       unzip -tq "${tmp_sub}/Aod.apk.new" >/dev/null 2>&1; then
        blue "使用 dex-patcher 直接修补 Aod.apk" "Patched Aod.apk via dex-patcher"
        _port::install_patched_artifact move "${tmp_sub}/Aod.apk.new" "${targetAOD}" || return 1
        return 0
    fi
    rm -f -- "${tmp_sub}/Aod.apk.new"

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetAOD}" "${tmp_sub}/Aod" --artifact Aod.apk "${fw_args[@]}" || return 1
    local targetCommonUtilsSmali targetSettingsSmali
    targetCommonUtilsSmali=$(find "${tmp_sub}/Aod" -type f -path "*/com/oplus/aod/util/CommonUtils.smali" -print -quit)
    targetSettingsSmali=$(find "${tmp_sub}/Aod" -type f -path "*/com/oplus/aod/util/SettingsUtils.smali" -print -quit)
    if [[ -n "${targetCommonUtilsSmali}" ]]; then
        run_patchmethod_v2 "${targetCommonUtilsSmali}" isSupportFullAod -return true || return 1
        if [[ "${port_android_version:-0}" -ge 16 ]] && \
           grep -qF 'oplus_keyguard_workshop_aod_support' "${targetCommonUtilsSmali}"; then
            run_patch_inspiration_aod_gate "${targetCommonUtilsSmali}" || return 1
        fi
    fi
    if [[ -n "${targetSettingsSmali}" ]]; then
        run_patchmethod_v2 "${targetSettingsSmali}" getKeyAodAllDaySupportSettings -return true || return 1
    fi
    apk_build "${tmp_sub}/Aod" "${targetAOD}" --artifact Aod.apk "${fw_args[@]}" || return 1
}

_port::patch_apk_Wallpapers() {
    local targetWallpapers
    targetWallpapers=$(find "${work_dir}/build/portrom/images/" -type f -name "Wallpapers.apk" -print -quit)
    local cache_dir="${work_dir}/build/${app_patch_folder}/patched"
    local cache_file="${cache_dir}/Wallpapers.apk"
    local tmp_sub="${work_dir}/tmp/apk_Wallpapers"

    if [[ ! -f "${targetWallpapers}" || "${port_android_version:-0}" -lt 16 ]] || \
       ! grep -aFq 'oplus_keyguard_workshop_aod_support' "${targetWallpapers}"; then
        return 0
    fi

    rm -rf -- "${tmp_sub}"
    mkdir -p "${tmp_sub}" "${cache_dir}" || return 1
    cp -p -- "${targetWallpapers}" "${tmp_sub}/Wallpapers.apk.bak" || return 1

    if run_dex_patcher patch-inspiration-aod-gate --file "${tmp_sub}/Wallpapers.apk.bak" \
        --output "${cache_file}.new.apk" && \
       unzip -tq "${cache_file}.new.apk" >/dev/null 2>&1; then
        blue "使用 dex-patcher 直接修补 Wallpapers.apk" "Patched Wallpapers.apk via dex-patcher"
        mv -f -- "${cache_file}.new.apk" "${cache_file}" || return 1
        _port::install_patched_artifact copy "${cache_file}" "${targetWallpapers}" || return 1
        return 0
    fi
    rm -f -- "${cache_file}.new.apk"

    local -a fw_args=()
    [[ -n "${PORT_FRAMEWORK_RES:-}" && -f "${PORT_FRAMEWORK_RES}" ]] && fw_args=(-framework "${PORT_FRAMEWORK_RES}")
    apk_decode "${targetWallpapers}" "${tmp_sub}/Wallpapers" --backend apktool --artifact Wallpapers.apk -r "${fw_args[@]}" || return 1
    local targetWallpapersGateSmali
    targetWallpapersGateSmali=$(find "${tmp_sub}/Wallpapers" -type f -path '*/com/oplus/wallpapers/rely/utils/m$z.smali' -print -quit)
    if [[ -n "${targetWallpapersGateSmali}" ]] && \
       grep -qF 'oplus_keyguard_workshop_aod_support' "${targetWallpapersGateSmali}"; then
        run_patch_inspiration_aod_gate "${targetWallpapersGateSmali}" || return 1
        apk_build "${tmp_sub}/Wallpapers" "${cache_file}" \
            --backend apktool --artifact Wallpapers.apk --copy-original "${fw_args[@]}" || return 1
        _port::install_patched_artifact copy "${cache_file}" "${targetWallpapers}" || return 1
    else
        yellow "Wallpapers.apk 未找到可识别的灵感AOD门控，保留原文件" \
            "Wallpapers.apk has no recognizable inspiration-AOD gate; keeping its original logic"
    fi
}

_port::patch_apk_worker() {
    local target="$1"
    case "${target}" in
        services)           _port::patch_apk_services ;;
        framework)          _port::patch_apk_framework ;;
        oplus_services)     _port::patch_apk_oplus_services ;;
        HeyTapSpeechAssist) _port::patch_apk_HeyTapSpeechAssist ;;
        AIUnit)             _port::patch_apk_AIUnit ;;
        OppoGallery2)       _port::patch_apk_OppoGallery2 ;;
        Battery)            _port::patch_apk_Battery ;;
        Settings)           _port::patch_apk_Settings ;;
        OplusLauncher)      _port::patch_apk_OplusLauncher ;;
        SystemUI)           _port::patch_apk_SystemUI ;;
        Aod)                _port::patch_apk_Aod ;;
        Wallpapers)         _port::patch_apk_Wallpapers ;;
        *)
            error "未知 APK 修补目标: ${target}" "Unknown APK patch target: ${target}"
            return 1
            ;;
    esac
}

_port::generate_map_file() {
    local partname="$1"
    local root_dir="${work_dir:-$(pwd)}"
    local images_dir="${PORT_OTA_IMAGES_DIR:-${root_dir}/out/target/product/${base_product_device:-unknown}/IMAGES}"
    local img="${images_dir}/${partname}.img"
    local map="${images_dir}/${partname}.map"
    local map_gen="${root_dir}/otatools/bin/map_file_generator"
    [[ -f "${img}" && -x "${map_gen}" ]] || return 1
    LD_LIBRARY_PATH="${root_dir}/otatools/lib64${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}" \
        "${map_gen}" "${img}" "${map}"
}

_port::read_target_prop() {
    local target_files="$1"
    local key="$2"
    local default_val="${3:-}"
    local prop_file value=""
    for prop_file in \
        "${target_files}/SYSTEM/build.prop" \
        "${target_files}/MY_MANIFEST/build.prop" \
        "${target_files}/PRODUCT/build.prop" \
        "${target_files}/SYSTEM_EXT/build.prop" \
        "${target_files}/VENDOR/build.prop"; do
        [[ -f "${prop_file}" ]] || continue
        value="$(grep -m1 -E "^${key}=" "${prop_file}" 2>/dev/null | cut -d'=' -f2- | tr -d '\r\n')"
        if [[ -n "${value}" ]]; then
            printf '%s\n' "${value}"
            return 0
        fi
    done
    printf '%s\n' "${default_val}"
}

_port::resolve_ota_pre_device() {
    local detected="${1:-}"
    if [[ -n "${PORT_OTA_PRE_DEVICE:-}" ]]; then
        printf '%s\n' "${PORT_OTA_PRE_DEVICE}"
        return 0
    fi
    case "${detected}" in
        # Accept all Realme GT 2 Pro (RMX3300 CN / RMX3301 Global/EU/IN/RU) stock and
        # custom recovery (OrangeFox/TWRP/Lineage) identifiers. AOSP install.cpp splits
        # pre-device on '|', and TWRP/OrangeFox split on '[,|]'.
        RE547F|RED8ACL1|RMX3300|RMX3301|ferrarri|ferrari)
            printf 'RED8ACL1|RE547F|RMX3300|RMX3301|ferrarri|ferrari\n'
            ;;
        *) printf '%s\n' "${detected}" ;;
    esac
}

_port::write_ota_metadata() {
    local target_files="$1"
    local metadata_out="$2"
    local post_build post_incremental post_sdk post_spl post_ts pre_device
    post_build="$(_port::read_target_prop "${target_files}" "ro.build.fingerprint" "${target_display_id:-unknown}")"
    post_incremental="$(_port::read_target_prop "${target_files}" "ro.build.version.incremental" "${port_rom_version:-0}")"
    post_sdk="$(_port::read_target_prop "${target_files}" "ro.build.version.sdk" "${port_android_sdk:-35}")"
    post_spl="$(_port::read_target_prop "${target_files}" "ro.build.version.security_patch" "${portrom_version_security_patch:-}")"
    post_ts="$(_port::read_target_prop "${target_files}" "ro.build.date.utc" "$(date +%s)")"
    pre_device="$(_port::read_target_prop "${target_files}" "ro.product.device" "${base_product_device:-unknown}")"
    pre_device="$(_port::resolve_ota_pre_device "${pre_device}")"

    mkdir -p -- "$(dirname -- "${metadata_out}")" || return 1
    {
        printf 'ota-required-cache=0\n'
        printf 'ota-type=AB\n'
        printf 'post-build=%s\n' "${post_build}"
        printf 'post-build-incremental=%s\n' "${post_incremental}"
        printf 'post-sdk-level=%s\n' "${post_sdk}"
        [[ -n "${post_spl}" ]] && printf 'post-security-patch-level=%s\n' "${post_spl}"
        printf 'post-timestamp=%s\n' "${post_ts}"
        printf 'pre-device=%s\n' "${pre_device}"
    } > "${metadata_out}"
}

_port::sign_ota_zip() {
    local unsigned_zip="$1"
    local out_zip="$2"
    local root_dir="${work_dir:-$(pwd)}"
    local signapk_jar="${root_dir}/otatools/framework/signapk.jar"
    local lib64="${root_dir}/otatools/lib64"
    local cert="${root_dir}/otatools/key/testkey.x509.pem"
    local key="${root_dir}/otatools/key/testkey.pk8"

    [[ -f "${unsigned_zip}" && -f "${signapk_jar}" && -f "${cert}" && -f "${key}" ]] || return 1
    command -v java >/dev/null 2>&1 || return 1
    mkdir -p -- "$(dirname -- "${out_zip}")" || return 1
    rm -f -- "${out_zip}"
    LD_LIBRARY_PATH="${lib64}${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}" \
        java -Xmx2048m "-Djava.library.path=${lib64}" -jar "${signapk_jar}" -w "${cert}" "${key}" "${unsigned_zip}" "${out_zip}" || {
        rm -f -- "${out_zip}"
        return 1
    }
    [[ -s "${out_zip}" ]]
}

_port::package_and_sign_ota_zip() {
    local stage_dir="$1"
    local out_zip="$2"
    local unsigned_zip="${out_zip}.unsigned.zip"

    command -v zip >/dev/null 2>&1 || return 1
    mkdir -p -- "$(dirname -- "${out_zip}")" || return 1
    rm -f -- "${unsigned_zip}" "${out_zip}"
    (
        cd "${stage_dir}" || exit 1
        zip -0 -r -q "${unsigned_zip}" .
    ) || { rm -f -- "${unsigned_zip}"; return 1; }

    _port::sign_ota_zip "${unsigned_zip}" "${out_zip}"
    local rc=$?
    rm -f -- "${unsigned_zip}"
    return "${rc}"
}

_port::build_ab_ota_rust() {
    local target_files="$1"
    local out_zip="$2"
    if [[ "${PORT_DISABLE_PAYLOAD_GEN:-false}" == "true" ]]; then
        return 127
    fi
    if ! _port::resolve_rust_bin payload-gen >/dev/null 2>&1 && \
       ! _port::resolve_rust_bin coloros-tools >/dev/null 2>&1; then
        return 127
    fi

    local root_dir="${work_dir:-$(pwd)}"
    local key_pk8="${root_dir}/otatools/key/testkey.pk8"
    local cert_pem="${root_dir}/otatools/key/testkey.x509.pem"
    local signapk_jar="${root_dir}/otatools/framework/signapk.jar"
    local ab_list="${target_files}/META/ab_partitions.txt"
    local dyn_info="${target_files}/META/dynamic_partitions_info.txt"
    local apex_info="${target_files}/META/apex_info.pb"
    local care_map="${target_files}/META/care_map.pb"
    local comp="${PORT_PAYLOAD_COMPRESSION:-${payload_compression:-fast-xz}}"

    [[ -f "${key_pk8}" && -f "${cert_pem}" && -f "${signapk_jar}" && -f "${ab_list}" ]] || return 127
    command -v java >/dev/null 2>&1 || return 127

    local part img_path part_csv=""
    while IFS= read -r part; do
        part="${part#"${part%%[![:space:]]*}"}"
        part="${part%"${part##*[![:space:]]}"}"
        [[ -n "${part}" ]] || continue
        img_path="${target_files}/IMAGES/${part}.img"
        [[ -f "${img_path}" ]] || continue
        part_csv="${part_csv:+${part_csv},}${part}"
    done < "${ab_list}"
    [[ -n "${part_csv}" ]] || return 1

    local stage_dir
    mkdir -p -- "${root_dir}/tmp" || return 1
    stage_dir="$(mktemp -d "${root_dir}/tmp/ota-rust.XXXXXX")" || return 1
    local unsigned_zip="${out_zip}.unsigned.zip"
    (
        trap 'rm -rf -- "${stage_dir}" "${unsigned_zip}"' EXIT
        local metadata_file="${stage_dir}/metadata"
        local cpus
        cpus="$(port_cpu_count)"

        _port::write_ota_metadata "${target_files}" "${metadata_file}" || exit 1

        local -a pg_args=(
            "generate"
            "--images-dir" "${target_files}/IMAGES"
            "--partitions" "${part_csv}"
            "--private-key" "${key_pk8}"
            "--compression" "${comp}"
            "--major-version" "2"
            "--minor-version" "0"
            "--threads" "${cpus}"
            "--ota-zip" "${unsigned_zip}"
            "--metadata-file" "${metadata_file}"
        )
        [[ -f "${dyn_info}" ]] && pg_args+=("--dynamic-partitions-info" "${dyn_info}")
        [[ -f "${apex_info}" ]] && pg_args+=("--apex-info" "${apex_info}")
        [[ -f "${care_map}" ]] && pg_args+=("--care-map" "${care_map}")

        blue "使用 Rust payload-gen 生成 A/B OTA (${comp}, ${cpus} 线程)" \
             "Building A/B OTA via Rust payload-gen (${comp}, ${cpus} thread(s))"
        run_payload_gen "${pg_args[@]}"
        local rc=$?
        if [[ ${rc} -ne 0 ]]; then
            exit "${rc}"
        fi
        rm -f -- "${metadata_file}"
        _port::sign_ota_zip "${unsigned_zip}" "${out_zip}" || exit 1
    )
}

_port::build_ab_ota_delta() {
    local target_files="$1"
    local out_zip="$2"
    local root_dir="${work_dir:-$(pwd)}"
    local dg_bin="${root_dir}/otatools/bin/delta_generator"
    local key_pk8="${root_dir}/otatools/key/testkey.pk8"
    local cert_pem="${root_dir}/otatools/key/testkey.x509.pem"
    local signapk_jar="${root_dir}/otatools/framework/signapk.jar"
    local ab_list="${target_files}/META/ab_partitions.txt"
    local dyn_info="${target_files}/META/dynamic_partitions_info.txt"
    local apex_info="${target_files}/META/apex_info.pb"

    [[ -x "${dg_bin}" && -f "${key_pk8}" && -f "${cert_pem}" && -f "${signapk_jar}" && -f "${ab_list}" ]] || return 127
    command -v openssl >/dev/null 2>&1 || return 127
    command -v zip >/dev/null 2>&1 || return 127
    command -v java >/dev/null 2>&1 || return 127

    local part img_path map_path
    local partition_names="" new_partitions="" new_mapfiles=""
    while IFS= read -r part; do
        part="${part#"${part%%[![:space:]]*}"}"
        part="${part%"${part##*[![:space:]]}"}"
        [[ -n "${part}" ]] || continue
        img_path="${target_files}/IMAGES/${part}.img"
        [[ -f "${img_path}" ]] || continue
        map_path="${target_files}/IMAGES/${part}.map"
        if [[ -n "${partition_names}" ]]; then
            partition_names+=":"
            new_partitions+=":"
            new_mapfiles+=":"
        fi
        partition_names+="${part}"
        new_partitions+="${img_path}"
        [[ -s "${map_path}" ]] && new_mapfiles+="${map_path}"
    done < "${ab_list}"
    [[ -n "${partition_names}" ]] || return 1

    local stage_dir
    mkdir -p -- "${root_dir}/tmp" || return 1
    stage_dir="$(mktemp -d "${root_dir}/tmp/ota-delta.XXXXXX")" || return 1
    (
        trap 'rm -rf -- "${stage_dir}"' EXIT
        local key_pem="${stage_dir}/testkey.pem"
        local unsigned_payload="${stage_dir}/payload.unsigned.bin"
        local payload_bin="${stage_dir}/payload.bin"
        local payload_props="${stage_dir}/payload_properties.txt"
        local payload_hash="${stage_dir}/payload.hash"
        local metadata_hash="${stage_dir}/metadata.hash"
        local payload_sig="${stage_dir}/payload.sig"
        local metadata_sig="${stage_dir}/metadata.sig"
        local cpus
        cpus="$(port_cpu_count)"

        # testkey.pk8 matches testkey.x509.pem; convert DER PKCS#8 for openssl pkeyutl.
        openssl pkcs8 -inform DER -nocrypt -in "${key_pk8}" -out "${key_pem}" || exit 1

        blue "使用 delta_generator 直出 A/B OTA (${cpus} 线程)" \
             "Building A/B OTA via direct delta_generator (${cpus} thread(s))"

        export LD_LIBRARY_PATH="${root_dir}/otatools/lib64${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
        local -a dg_args=(
            "--out_file=${unsigned_payload}"
            "--partition_names=${partition_names}"
            "--new_partitions=${new_partitions}"
            "--new_mapfiles=${new_mapfiles}"
            "--major_version=2"
            "--max_threads=${cpus}"
        )
        [[ -f "${dyn_info}" ]] && dg_args+=("--dynamic_partition_info_file=${dyn_info}")
        [[ -f "${apex_info}" ]] && dg_args+=("--apex_info_file=${apex_info}")

        "${dg_bin}" "${dg_args[@]}" || exit 1
        "${dg_bin}" \
            "--in_file=${unsigned_payload}" \
            "--signature_size=256" \
            "--out_hash_file=${payload_hash}" \
            "--out_metadata_hash_file=${metadata_hash}" || exit 1
        openssl pkeyutl -sign -inkey "${key_pem}" -pkeyopt digest:sha256 \
            -in "${payload_hash}" -out "${payload_sig}" || exit 1
        openssl pkeyutl -sign -inkey "${key_pem}" -pkeyopt digest:sha256 \
            -in "${metadata_hash}" -out "${metadata_sig}" || exit 1
        "${dg_bin}" \
            "--in_file=${unsigned_payload}" \
            "--signature_size=256" \
            "--payload_signature_file=${payload_sig}" \
            "--metadata_signature_file=${metadata_sig}" \
            "--out_file=${payload_bin}" || exit 1
        rm -f -- "${key_pem}" "${unsigned_payload}" "${payload_hash}" "${metadata_hash}" "${payload_sig}" "${metadata_sig}"
        "${dg_bin}" \
            "--in_file=${payload_bin}" \
            "--properties_file=${payload_props}" || exit 1

        _port::write_ota_metadata "${target_files}" "${stage_dir}/META-INF/com/android/metadata" || exit 1
        _port::package_and_sign_ota_zip "${stage_dir}" "${out_zip}" || exit 1
    )
}

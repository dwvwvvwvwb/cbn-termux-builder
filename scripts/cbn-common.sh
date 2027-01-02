#!/data/data/com.termux/files/usr/bin/bash

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

: "${SCRIPT_DIR:?SCRIPT_DIR must be set before sourcing cbn-common.sh}"
CBN_LOCALES_DIR="${CBN_LOCALES_DIR:-$SCRIPT_DIR/../locales}"
CBN_LANG_CONF="${CBN_LANG_CONF:-$HOME/.config/cbn-termux-builder/lang}"
CBN_BASE_REPO="${CBN_BASE_REPO:-cataclysmbn/Cataclysm-BN}"

# Normalize any language tag to an existing .po basename, or "en".
normalize_lang() {
    local want="$1"
    want="${want%%.*}"      # zh_CN.UTF-8 -> zh_CN
    want="${want//-/_}"     # zh-CN -> zh_CN

    [ -z "$want" ] && { printf 'en'; return; }

    # 1. Exact match
    if [ -f "$CBN_LOCALES_DIR/$want.po" ]; then
        printf '%s' "$want"
        return
    fi

    # 2. English is the source language; return en directly (no en_*.po)
    local base="${want%%_*}"
    [ "$base" = "en" ] && { printf 'en'; return; }

    # 3. Primary-language match: zh_TW -> first zh_*.po
    local f first=""
    for f in "$CBN_LOCALES_DIR/$base"_*.po "$CBN_LOCALES_DIR/$base.po"; do
        [ -f "$f" ] || continue
        first="$(basename "$f" .po)"
        break
    done
    if [ -n "$first" ]; then
        printf '%s' "$first"
        return
    fi

    # 4. Nothing found -> en
    printf 'en'
}

# Decision Chain
CBN_LANG="${CBN_LANG:-}"

if [ -z "$CBN_LANG" ] && [ -f "$CBN_LANG_CONF" ]; then
    CBN_LANG="$(tr -d '[:space:]' < "$CBN_LANG_CONF")"
fi

if [ -z "$CBN_LANG" ] && command -v getprop &>/dev/null; then
    CBN_LANG="$(getprop persist.sys.locale 2>/dev/null)"
fi

[ -z "$CBN_LANG" ] && CBN_LANG="${LANG:-}"

CBN_LANG="$(normalize_lang "$CBN_LANG")"

# Termux/Bionic has no zh_CN locale and gettext is a no-op there;
# the hand-written .po parser is a necessary workaround. Do not "optimize" to gettext.
get_txt() {
    local msgid="$1"
    shift
    local po_file="$CBN_LOCALES_DIR/${CBN_LANG}.po"
    local result=""

    if [ "$CBN_LANG" = "en" ] || [ ! -f "$po_file" ]; then
        result="$msgid"
    else
        result=$(CBN_MSGID="$msgid" awk '
            BEGIN { RS = ""; FS = "\n"; target = ENVIRON["CBN_MSGID"] }
            function unescape(s,   out,i,n,c,c2) {
                out = ""; n = length(s)
                for (i = 1; i <= n; i++) {
                    c = substr(s, i, 1)
                    if (c == "\\" && i < n) {
                        i++; c2 = substr(s, i, 1)
                        if      (c2 == "n")  out = out "\n"
                        else if (c2 == "t")  out = out "\t"
                        else if (c2 == "\"") out = out "\""
                        else if (c2 == "\\") out = out "\\"
                        else                 out = out c2
                    } else out = out c
                }
                return out
            }
            function unquote(s) { sub(/^"/, "", s); sub(/"$/, "", s); return s }
            {
                id = ""; str = ""; mode = 0
                for (i = 1; i <= NF; i++) {
                    line = $i
                    if (line ~ /^msgid /)       { mode = 1; id  = unquote(substr(line, 7)) }
                    else if (line ~ /^msgstr /) { mode = 2; str = unquote(substr(line, 8)) }
                    else if (line ~ /^"/) {
                        if      (mode == 1) id  = id  unquote(line)
                        else if (mode == 2) str = str unquote(line)
                    }
                }
                if (unescape(id) == target) { print unescape(str); exit }
            }
        ' "$po_file")
        [ -z "$result" ] && result="$msgid"
    fi

    if [ $# -gt 0 ]; then
        # shellcheck disable=SC2059
        printf "$result" "$@"
    else
        printf '%s' "$result"
    fi
}

TXT_INFO="$(get_txt "Info")"
TXT_WARN="$(get_txt "Warning")"
TXT_ERROR="$(get_txt "Error")"
TXT_STEP="$(get_txt "Step")"

log_info()  { _log "${GREEN}[${TXT_INFO}]${NC}"   "$@"; }
log_warn()  { _log "${YELLOW}[${TXT_WARN}]${NC}"  "$@"; }
log_error() { _log "${RED}[${TXT_ERROR}]${NC}"    "$@"; }
log_step()  { _log "${BLUE}[${TXT_STEP}]${NC}"    "$@"; }

_log() {
    local _prefix="$1"; shift
    local _msgid="$1";  shift
    local _txt
    _txt="$(get_txt "$_msgid")"
    if [ $# -gt 0 ]; then
        # shellcheck disable=SC2059
        _txt="$(printf "$_txt" "$@")"
    fi
    echo -e "${_prefix} ${_txt}"
}

# Pull a token out of `pass show` output. Two layouts are understood:
#   1. the plain pass one: the secret on the first line, metadata below
#   2. "key=value" pairs, e.g. username=... / password=..., in any order
# Anything that looks like "key=value" is never taken as the secret itself.
pass_show_token() {
    local entry="$1" out tok

    out="$(pass show "$entry" 2>/dev/null)" || return 1
    [ -n "$out" ] || return 1

    tok="$(printf '%s\n' "$out" \
        | sed -n 's/^[[:space:]]*password[[:space:]]*=[[:space:]]*//p' \
        | head -n1 | tr -d '[:space:]')"

    if [ -z "$tok" ]; then
        tok="$(printf '%s\n' "$out" \
            | awk 'NF && $0 !~ /^[[:space:]]*[A-Za-z0-9_.-]+[[:space:]]*=/ {print; exit}' \
            | tr -d '[:space:]')"
    fi

    [ -n "$tok" ] || return 1
    printf '%s' "$tok"
}

# Pass entries tried in order when GITHUB_TOKEN_PASS_ENTRY is unset:
#   github_token    - this project's own convention
#   Git/github.com  - where setup-keychain-pass.sh (and the git-credential-pass
#                     helper it installs) stores GitHub credentials
PASS_TOKEN_ENTRY_DEFAULTS="github_token Git/github.com"

# Resolve GITHUB_TOKEN: explicit env var wins; otherwise try `pass`.
# GITHUB_TOKEN_PASS_ENTRY may list several entry names, whitespace-separated;
# the first one that yields a token wins.
# Silent no-op when pass is missing, no entry exists, or decryption is cancelled.
resolve_github_token() {
    [ -n "${GITHUB_TOKEN:-}" ] && return 0
    command -v pass &>/dev/null || return 0
    local entries entry tok=""
    entries="${GITHUB_TOKEN_PASS_ENTRY:-$PASS_TOKEN_ENTRY_DEFAULTS}"
    for entry in $entries; do
        tok="$(pass_show_token "$entry" || true)"
        if [ -n "$tok" ]; then
            GITHUB_TOKEN="$tok"
            log_info "Loaded GITHUB_TOKEN from pass entry '%s'" "$entry"
            return 0
        fi
    done
    return 0
}

# Probe GitHub SSH for a repo slug. BatchMode=yes so it never blocks on a
# passphrase prompt; callers wanting SSH should ssh-add their key first.
github_ssh_usable() {
    local slug="${1:-$CBN_BASE_REPO}"
    command -v ssh &>/dev/null || return 1
    command -v git &>/dev/null || return 1
    GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new" \
        git ls-remote "git@github.com:${slug}.git" HEAD >/dev/null 2>&1
}

ANDROID_HOME="${ANDROID_HOME:-$HOME/android-sdk}"

# ---------------------------------------------------------------------------
# SDK components
#
# Upstream CBN sets override_compileSdkVersion=33 in android/gradle.properties.
# AGP 7.4.2's default build-tools is 30.0.3, but that version's aapt2 predates
# the --source-path flag, which AGP 7.4.2 always passes to `aapt2 compile`
# (upstream CI runs on x86_64 and gets a matching aapt2 from Maven; Maven has
# no Termux-compatible build). The aarch64 SDK here therefore uses build-tools
# 37.0.0, whose statically linked aapt2 supports --source-path. The platform
# stays at 33.
#
# The SDK base is HomuHomu833/android-sdk-custom tag 37.0.0 (aarch64 tools,
# statically linked for Android), which ships build-tools 37.0.0 and
# platform-tools. The official platform-33 zip supplies platforms/android-33
# (android.jar is architecture-independent); its archive unpacks to android-13/.
# ---------------------------------------------------------------------------
CBN_PLATFORM_VERSION="33"
CBN_BUILD_TOOLS_VERSION="37.0.0"
CBN_SDK_URL="https://github.com/HomuHomu833/android-sdk-custom/releases/download/37.0.0/android-sdk-aarch64-linux-android.tar.xz"
CBN_SDK_SHA256="b484e5bfe51f22dca25b93286151cea5256177debdafc28b9e3977d88857cb98"
CBN_PLATFORM_URL="https://dl.google.com/android/repository/platform-33_r02.zip"
CBN_PLATFORM_SHA256="f851b13fe89f8510a1250df5e8593e86176b2428f4f3cbe0e304a85818c07bc8"

# ---------------------------------------------------------------------------
# NDK selection
#
#   r27 (default)  - the exact NDK upstream CBN's workflows pin (27.2.12479018,
#                    clang 18). The aarch64 musl static build from
#                    HomuHomu833/android-ndk-custom (tag r27).
#   r28b           - aarch64 musl static NDK (clang 19, 28.1.13356709) from
#                    the same HomuHomu833/android-ndk-custom build.
#   r30            - lzhiyong's current aarch64 NDK (clang 21), the only build
#                    still published upstream. Builds noticeably faster on some
#                    heavy TUs. Its host tools link dynamically against bionic
#                    (/system/bin/linker64), so they run on Android/Termux only.
#   r29            - lzhiyong's previous aarch64 NDK (clang 21). lzhiyong
#                    deleted the asset when r30 shipped; a mirror is available
#                    from dwvwvvwvwb/android-ndk-aarch64.
#
# Any choice can be overridden with CBN_NDK_TARBALL (local archive),
# CBN_NDK_URL (mirror) and CBN_NDK_SHA256 (empty string disables the check).
#
# Pick one with `--ndk <choice>` on the command line or CBN_NDK=<choice> in
# the environment. The per-command option parsers do not need to handle it:
# the scan below runs before they do.
# ---------------------------------------------------------------------------
CBN_NDK="${CBN_NDK:-r27}"

_ndk_prev=""
for _ndk_arg in "$@"; do
    [ "$_ndk_prev" = "--ndk" ] && CBN_NDK="$_ndk_arg"
    _ndk_prev="$_ndk_arg"
done
unset _ndk_prev _ndk_arg

# Keep an explicit ANDROID_NDK_HOME even when set_ndk runs more than once.
_NDK_HOME_OVERRIDE="${ANDROID_NDK_HOME:-}"

# set_ndk <choice> fills NDK_VERSION, NDK_PKG_DIRNAME, NDK_URL, NDK_SHA256 and
# ANDROID_NDK_HOME. NDK install location under the SDK: $ANDROID_HOME/ndk/<ver>;
# local.properties omits ndk.dir and Gradle resolves it via override_ndkVersion.
set_ndk() {
    case "$1" in
        r28b|28|mine)
            CBN_NDK="r28b"
            NDK_VERSION="28.1.13356709"
            NDK_PKG_DIRNAME="android-ndk-r28b"
            # The asset lives under the r28 release tag; like r27c this is an
            # aarch64 musl static build (host tools in prebuilt/linux-arm64,
            # with linux-x86_64 symlinked to it).
            NDK_URL="https://github.com/HomuHomu833/android-ndk-custom/releases/download/r28/android-ndk-r28b-aarch64-linux-musl.tar.xz"
            NDK_SHA256="8f5b2bbd56485a765ec06a484d1fe04f12370203d44633b31fce6a51bbdd6f3c"
            ;;
        r30|30)
            CBN_NDK="r30"
            NDK_VERSION="30.0.16248370"
            NDK_PKG_DIRNAME="android-ndk-r30"
            NDK_URL="https://github.com/lzhiyong/termux-ndk/releases/download/android-ndk/android-ndk-r30-aarch64.tar.xz"
            NDK_SHA256="b72c72f94583c5b4e717c82b383fe9daae60fd9fa76f50cc4e51ccc1c2d4c336"
            ;;
        r29|29|lzy|lzhiyong)
            CBN_NDK="r29"
            NDK_VERSION="29.0.14206865"
            NDK_PKG_DIRNAME="android-ndk-r29"
            # lzhiyong deleted this asset when r30 shipped; this is the
            # unofficial mirror releasing the identical archive (same sha256).
            NDK_URL="https://github.com/dwvwvvwvwb/android-ndk-aarch64/releases/download/r29-aarch64-archive/android-ndk-r29-aarch64.tar.xz"
            NDK_SHA256="02e10e4ddfe8deaeb0bd0cf29d04c981ed5bc8a5d6b560ebb9e7661f472d684b"
            ;;
        r27|27|27.2|upstream)
            CBN_NDK="r27"
            NDK_VERSION="27.2.12479018"
            NDK_PKG_DIRNAME="android-ndk-r27c"
            # This is what Cataclysm-BN's CI pins. The asset lives under the
            # r27 release tag; the aarch64 musl static host tools need no
            # extra libc on Termux.
            NDK_URL="https://github.com/HomuHomu833/android-ndk-custom/releases/download/r27/android-ndk-r27c-aarch64-linux-musl.tar.xz"
            NDK_SHA256="89c876c49c8e1ad667f254040f36151056e65597597e9e96376a30e63741831f"
            ;;
        *)
            log_error "Unknown NDK choice: %s (valid: r27, r28b, r29, r30)" "$1"
            return 1
            ;;
    esac

    # Explicit caller overrides win over the built-in defaults. Use ${VAR+x}
    # so that CBN_NDK_SHA256= (empty) really means "skip the checksum".
    if [ "${CBN_NDK_URL+x}" = x ]; then NDK_URL="$CBN_NDK_URL"; fi
    if [ "${CBN_NDK_SHA256+x}" = x ]; then NDK_SHA256="$CBN_NDK_SHA256"; fi
    NDK_LOCAL_TARBALL="${CBN_NDK_TARBALL:-}"
    # Make a relative path absolute now, before any subcommand changes cwd.
    if [ -n "$NDK_LOCAL_TARBALL" ]; then
        case "$NDK_LOCAL_TARBALL" in
            /*) ;;
            *) NDK_LOCAL_TARBALL="$PWD/$NDK_LOCAL_TARBALL" ;;
        esac
    fi

    if [ -n "$_NDK_HOME_OVERRIDE" ]; then
        ANDROID_NDK_HOME="$_NDK_HOME_OVERRIDE"
    else
        ANDROID_NDK_HOME="$ANDROID_HOME/ndk/$NDK_VERSION"
    fi
    return 0
}

set_ndk "$CBN_NDK" || exit 1

BUILD_LOGS_DIR="${BUILD_LOGS_DIR:-$HOME/.cbn_build_logs}"
mkdir -p "$BUILD_LOGS_DIR"

clean_old_logs() {
    find "$BUILD_LOGS_DIR" -name "build_android_*.log" -type f -mtime +30 -delete 2>/dev/null || true
}

retry_command() {
    local max_retries=3
    local retry=0
    local cmd="$1"
    shift
    while [ $retry -lt $max_retries ]; do
        if eval "$cmd" "$@"; then
            return 0
        else
            retry=$((retry + 1))
            if [ $retry -lt $max_retries ]; then
                log_warn "Command failed, retrying %s/%s ..." "$retry" "$max_retries"
                sleep 3
            fi
        fi
    done
    return 1
}

download_with_retry() {
    local url="$1"
    local output="$2"
    local max_retries=3
    local retry=0
    while [ $retry -lt $max_retries ]; do
        if curl -L -C - --retry 3 -o "$output" "$url"; then
            return 0
        else
            retry=$((retry + 1))
            log_warn "Download failed, retrying %s/%s ..." "$retry" "$max_retries"
            sleep 3
        fi
    done
    return 1
}

verify_checksum_and_retry() {
    local file="$1"
    local expected_sha256="$2"
    local url="$3"
    local max_retries=3
    local retry=0

    while [ $retry -lt $max_retries ]; do
        if [ ! -f "$file" ]; then
            log_info "File does not exist, downloading..."
            if ! download_with_retry "$url" "$file"; then
                log_warn "Download failed, retry %s/%s" "$((retry+1))" "$max_retries"
                retry=$((retry + 1))
                continue
            fi
        fi

        log_info "Verifying SHA256..."
        if echo "$expected_sha256  $file" | sha256sum -c - 2>/dev/null; then
            return 0
        else
            log_warn "SHA256 mismatch, deleting corrupted file..."
            rm -f "$file"
            retry=$((retry + 1))
            if [ $retry -lt $max_retries ]; then
                log_info "Re-downloading (%s/%s)..." "$retry" "$max_retries"
            fi
        fi
    done
    return 1
}

# True when aapt2 accepts --source-path, which AGP 7.4.2 always passes to
# `aapt2 compile`. build-tools 30.0.3's aapt2 predates the flag.
aapt2_supports_source_path() {
    local aapt2="$1"
    [ -x "$aapt2" ] || return 1
    "$aapt2" compile --help 2>&1 | grep -q -- '--source-path'
}

# Make sure the SDK has a build-tools aapt2 usable by AGP 7.4.2. A fresh SDK
# base already carries 37.0.0; an older SDK that only has 30.0.3 (whose aapt2
# rejects --source-path) fetches the Homu 37.0.0 archive and extracts just the
# build-tools directory.
ensure_sdk_build_tools() {
    local build_tools_dir="$ANDROID_HOME/build-tools"
    if [ -d "$build_tools_dir" ]; then
        local d
        for d in "$build_tools_dir"/*/; do
            if aapt2_supports_source_path "${d}aapt2"; then
                return 0
            fi
        done
    fi
    local bt_dir="$build_tools_dir/$CBN_BUILD_TOOLS_VERSION"
    log_info "Installing Android SDK Build-Tools %s..." "$CBN_BUILD_TOOLS_VERSION"
    local sdk_file="sdk.tar.xz"
    if ! verify_checksum_and_retry "$sdk_file" "$CBN_SDK_SHA256" "$CBN_SDK_URL"; then
        log_error "SDK download or checksum failed"
        return 1
    fi
    local tmp_dir
    tmp_dir=$(mktemp -d "$ANDROID_HOME/.sdk-extract.XXXXXX") || return 1
    if ! tar -xf "$sdk_file" -C "$tmp_dir" "android-sdk/build-tools/$CBN_BUILD_TOOLS_VERSION"; then
        rm -rf "$tmp_dir"
        log_error "SDK extraction failed: build-tools directory not found"
        return 1
    fi
    mkdir -p "$ANDROID_HOME/build-tools"
    rm -rf "$bt_dir"
    mv "$tmp_dir/android-sdk/build-tools/$CBN_BUILD_TOOLS_VERSION" "$bt_dir"
    rm -rf "$tmp_dir" "$sdk_file"
}

# Make sure platform 33 is installed. The zip is architecture-independent, so
# the official Google archive works unchanged on Termux.
ensure_sdk_platform() {
    local pdir="$ANDROID_HOME/platforms/android-$CBN_PLATFORM_VERSION"
    if [ -f "$pdir/android.jar" ]; then
        return 0
    fi
    log_info "Downloading Android SDK Platform %s..." "$CBN_PLATFORM_VERSION"
    local zip_file="platform-$CBN_PLATFORM_VERSION.zip"
    if ! verify_checksum_and_retry "$zip_file" "$CBN_PLATFORM_SHA256" "$CBN_PLATFORM_URL"; then
        log_error "SDK download or checksum failed"
        return 1
    fi
    log_info "Extracting Android SDK Platform %s..." "$CBN_PLATFORM_VERSION"
    mkdir -p "$ANDROID_HOME/platforms"
    local tmp_dir
    tmp_dir=$(mktemp -d "$ANDROID_HOME/platforms/.platform-extract.XXXXXX") || return 1
    if ! unzip -q "$zip_file" -d "$tmp_dir"; then
        rm -rf "$tmp_dir"
        log_error "Platform extraction failed"
        return 1
    fi
    local src="" cand
    for cand in "$tmp_dir"/*; do
        if [ -f "$cand/android.jar" ]; then
            src="$cand"
            break
        fi
    done
    if [ -z "$src" ]; then
        rm -rf "$tmp_dir"
        log_error "Platform archive does not contain android.jar"
        return 1
    fi
    rm -rf "$pdir"
    mv "$src" "$pdir"
    rm -rf "$tmp_dir" "$zip_file"
}

# Read the NDK's own Pkg.Revision (e.g. 28.1.13356709)
ndk_revision() {
    local ndk_dir="$1"
    [ -f "$ndk_dir/source.properties" ] || return 1
    sed -n 's/^Pkg\.Revision[[:space:]]*=[[:space:]]*//p' "$ndk_dir/source.properties" \
        | head -n1 | tr -d '[:space:]'
}

fix_ndk_clangpp() {
    local ndk_bin="$1"
    local clangpp="$ndk_bin/clang++"
    if [ -d "$ndk_bin" ]; then
        if [ ! -x "$clangpp" ] || [ ! -s "$clangpp" ]; then
            rm -f "$clangpp"
            ln -s clang "$clangpp"
            log_info "Fixed %s" "$clangpp"
        fi
        chmod +x "$ndk_bin"/*
    fi
}

check_disk_space() {
    local required_mb="${1:-15360}"
    local yes_mode="${2:-false}"
    local available_kb=$(df -k "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')
    if [ -z "$available_kb" ]; then
        log_warn "Cannot determine disk space, skipping check"
        return 0
    fi
    local available_mb=$((available_kb / 1024))
    if [ "$available_mb" -lt "$required_mb" ]; then
        log_warn "Available space %sMB is less than recommended %sMB" "$available_mb" "$required_mb"
        if [ "$yes_mode" = false ]; then
            set +e
            read -p "$(get_txt "Continue anyway?") (y/N) " answer
            local read_ret=$?
            set -e
            if [ $read_ret -ne 0 ]; then
                log_error "Input read failed, exiting"
                exit 1
            fi
            if [[ ! "$answer" =~ ^[Yy]$ ]]; then
                exit 1
            fi
        fi
    fi
}

find_build_tools_version() {
    local build_tools_dir="$ANDROID_HOME/build-tools"
    if [ ! -d "$build_tools_dir" ]; then
        log_error "SDK build-tools directory does not exist: %s" "$build_tools_dir"
        return 1
    fi
    local versions=()
    local d
    for d in "$build_tools_dir"/*/; do
        if [ -f "${d}aapt2" ]; then
            versions+=("$(basename "$d")")
        fi
    done
    if [ ${#versions[@]} -eq 0 ]; then
        log_error "No build-tools directory containing aapt2 found"
        return 1
    fi
    local v
    while IFS= read -r v; do
        if aapt2_supports_source_path "$build_tools_dir/$v/aapt2"; then
            printf "%s\n" "$v"
            return 0
        fi
    done < <(printf "%s\n" "${versions[@]}" | sort -Vr)
    log_error "No build-tools aapt2 supports --source-path (AGP 7.4.2 requires it); rerun setup"
    return 1
}

# Default for CBN's native build parallelism. Unlike a desktop we cannot
# assume lots of memory per core: start from one job per 2 GiB of MemAvailable,
# cap at 4 and at nproc, minimum 1; fall back to 1 when MemAvailable is
# unreadable. Override with CBN_JOBS or --jobs.
default_build_jobs() {
    local n
    n=$(nproc 2>/dev/null || echo 1)
    case "$n" in ''|*[!0-9]*) n=1 ;; esac
    local avail_kb
    avail_kb=$(awk '/^MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || true)
    case "$avail_kb" in
        ''|*[!0-9]*) printf '1\n'; return 0 ;;
    esac
    local by_mem=$((avail_kb / 1024 / 2048))
    [ "$by_mem" -lt 1 ] && by_mem=1
    [ "$by_mem" -lt "$n" ] && n="$by_mem"
    [ "$n" -gt 4 ] && n=4
    [ "$n" -lt 1 ] && n=1
    printf '%s\n' "$n"
}

# Prefer platform 33, which is what upstream CBN's android/gradle.properties
# pins. If only other platforms are installed (e.g. an older SDK with 35/36),
# pick the lowest >= 33 and fall back to the highest available one.
find_platform_version() {
    local platforms_dir="$ANDROID_HOME/platforms"
    if [ ! -d "$platforms_dir" ]; then
        log_error "SDK platforms directory does not exist: %s" "$platforms_dir"
        return 1
    fi
    if [ -f "$platforms_dir/android-$CBN_PLATFORM_VERSION/android.jar" ]; then
        printf "%s\n" "$CBN_PLATFORM_VERSION"
        return 0
    fi
    local versions=()
    for d in "$platforms_dir"/android-*/; do
        if [ -f "${d}android.jar" ]; then
            versions+=("$(basename "$d" | sed 's/android-//')")
        fi
    done
    if [ ${#versions[@]} -eq 0 ]; then
        log_error "No valid platform directory found"
        return 1
    fi
    local sorted chosen
    sorted=$(printf "%s\n" "${versions[@]}" | sort -n)
    chosen=$(printf '%s\n' "$sorted" | awk '$1 + 0 >= 33 { print; exit }')
    [ -n "$chosen" ] || chosen=$(printf '%s\n' "$sorted" | tail -1)
    printf '%s\n' "$chosen"
}

# Setup symlinks for cmake and ninja required by SDK.
# 3.22.1 is only AGP 7.4.2's default CMake directory (and CBN's jni/CMakeLists
# requires >= 3.22), so linking Termux's current cmake there is enough; there
# is no need to match an actual CMake 3.22.1 binary.
setup_cmake_ninja_symlinks() {
    local sdk_cmake_dir="$ANDROID_HOME/cmake"
    local target_version="3.22.1"
    local target_bin_dir="$sdk_cmake_dir/$target_version/bin"

    # Check if cmake and ninja are available in Termux
    if ! command -v cmake &>/dev/null; then
        log_error "cmake is not installed, please run: pkg install cmake"
        return 1
    fi
    if ! command -v ninja &>/dev/null; then
        log_error "ninja is not installed, please run: pkg install ninja"
        return 1
    fi

    mkdir -p "$target_bin_dir"

    # Create symbolic links (overwrite if exist)
    ln -sf "$(command -v cmake)" "$target_bin_dir/cmake"
    ln -sf "$(command -v ninja)" "$target_bin_dir/ninja"

    log_info "Created cmake/ninja symlinks for SDK at: %s" "$target_bin_dir"
}

# Send a Termux:API notification. No-op if termux-notification is missing.
# Usage: send_notification <title> <content> [file_to_share]
send_notification() {
    local title content
    title="$(get_txt "$1")"
    content="$(get_txt "$2")"
    local file_path="${3:-}"
    if [ "${NOTIFY:-true}" = "true" ] && command -v termux-notification &>/dev/null; then
        if [ -n "$file_path" ] && [ -f "$file_path" ] && command -v termux-share &>/dev/null; then
            local safe_path
            safe_path=$(echo "$file_path" | sed 's/"/\\"/g')
            termux-notification --title "$title" --content "$content" --priority high \
                --action "termux-share \"$safe_path\""
        else
            termux-notification --title "$title" --content "$content" --priority high
        fi
    fi
}

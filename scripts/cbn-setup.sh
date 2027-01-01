#!/data/data/com.termux/files/usr/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/cbn-common.sh"

# NDK_SHA256 / NDK_URL / NDK_VERSION / ANDROID_NDK_HOME come from
# set_ndk() in cbn-common.sh (choice: --ndk r27|r28b|r29|r30, default r27).
# SDK URLs, checksums and the preferred platform/build-tools versions live in
# cbn-common.sh as well.

YES_MODE=false
while [ $# -gt 0 ]; do
    case "$1" in
        --yes|-y)
            YES_MODE=true
            shift
            ;;
        --ndk)
            shift
            if [ $# -gt 0 ]; then shift; fi
            ;;
        *)
            shift
            ;;
    esac
done

check_disk_space 15360 "$YES_MODE"

log_step "Updating package list..."
retry_command "pkg update -y" || {
    log_error "Failed to update package list, check network"
    exit 1
}

log_step "Installing required packages..."
# glslang is needed for Cataclysm-BN's HLSL compute shaders: Gradle normally
# invokes shadercross, but Termux has no shadercross package (and its bundled
# DXC is x86_64 only), so scripts/cbn-shadercross.sh wraps glslangValidator
# to compile HLSL to SPIR-V. python3 is needed by the i18n tooling and by
# upstream helper scripts.
retry_command "pkg install -y" git make clang curl jq xz-utils gettext openjdk-17 coreutils which cmake ninja ccache 7zip unzip zip python glslang || {
    log_error "Failed to install required packages"
    exit 1
}

log_step "Checking NDK and SDK..."

SDK_FILE="sdk.tar.xz"
if [ -n "$ANDROID_HOME" ] && [ -d "$ANDROID_HOME" ] && [ -d "$ANDROID_HOME/build-tools" ]; then
    log_info "SDK already exists %s" "$ANDROID_HOME"
else
    log_info "Downloading SDK..."
    if ! verify_checksum_and_retry "$SDK_FILE" "$CBN_SDK_SHA256" "$CBN_SDK_URL"; then
        log_error "SDK download or checksum failed"
        exit 1
    fi

    log_info "Extracting SDK..."
    target_dir=$(dirname "$ANDROID_HOME")
    tar -xf "$SDK_FILE" -C "$target_dir"
    if [ ! -d "$ANDROID_HOME/build-tools" ]; then
        log_error "SDK extraction failed: build-tools directory not found"
        exit 1
    fi
    rm "$SDK_FILE"
fi

# Upstream CBN compiles against platform 33. AGP 7.4.2 requires an aapt2 that
# accepts --source-path (build-tools 30.0.3's predates the flag), so the SDK's
# build-tools 37.0.0 is used instead; older SDKs without a usable aapt2 are
# upgraded in place, adding only the missing components.
ensure_sdk_build_tools || exit 1
ensure_sdk_platform || exit 1

# The NDK is installed straight into the SDK standard location:
# $ANDROID_HOME/ndk/<version>. local.properties omits ndk.dir; Gradle finds
# the NDK through override_ndkVersion.
#
# The SDK packages used here do NOT bundle an NDK — r27c, r28b, r29, and r30
# all have to be downloaded separately. The differences between them:
#   - r27 (HomuHomu833, musl static): binaries under prebuilt/linux-arm64,
#     with linux-x86_64 symlinked to it (and the CMake toolchain picks
#     linux-arm64 on an aarch64 host).
#   - r28b (HomuHomu833, musl static): binaries under prebuilt/linux-arm64,
#     with linux-x86_64 symlinked to it.
#   - r30 (lzhiyong): binaries under prebuilt/linux-x86_64 (clang 21).
#   - r29 (lzhiyong, deleted upstream): only ships prebuilt/linux-aarch64.
NDK_FILE="ndk.tar.xz"
# True only when NDK_FILE is the downloaded temp copy, which we delete after
# unpacking. A caller-supplied archive is read in place and never removed.
NDK_FILE_TEMP=false

# An extracted NDK always carries source.properties; ndk-build is present in the
# official layout but not guaranteed in every repack, so accept either.
ndk_installed() {
    [ -f "$1/ndk-build" ] || [ -f "$1/source.properties" ]
}

if ndk_installed "$ANDROID_NDK_HOME"; then
    log_info "NDK already exists %s" "$ANDROID_NDK_HOME"
else
    if [ -n "$NDK_LOCAL_TARBALL" ]; then
        if [ ! -f "$NDK_LOCAL_TARBALL" ]; then
            log_error "NDK archive not found: %s" "$NDK_LOCAL_TARBALL"
            exit 1
        fi
        log_info "Using local NDK archive %s" "$NDK_LOCAL_TARBALL"
        NDK_FILE="$NDK_LOCAL_TARBALL"
        if [ -n "$NDK_SHA256" ]; then
            if ! echo "$NDK_SHA256  $NDK_FILE" | sha256sum -c - >/dev/null 2>&1; then
                log_error "NDK checksum mismatch: %s" "$NDK_LOCAL_TARBALL"
                exit 1
            fi
        else
            log_warn "CBN_NDK_SHA256 not set, skipping checksum for the local archive"
        fi
    elif [ -z "$NDK_URL" ]; then
        log_error "NDK %s has no download URL; upstream no longer publishes it" "$CBN_NDK"
        log_error "Put the archive in place with CBN_NDK_TARBALL=/path/to.tar.xz,"
        log_error "or set CBN_NDK_URL to a mirror, or drop the unpacked NDK into %s" "$ANDROID_NDK_HOME"
        exit 1
    else
        log_info "Downloading NDK %s..." "$CBN_NDK"
        NDK_FILE_TEMP=true
        if ! verify_checksum_and_retry "$NDK_FILE" "$NDK_SHA256" "$NDK_URL"; then
            log_error "NDK download or checksum failed"
            exit 1
        fi
    fi

    log_info "Extracting NDK..."
    ndk_parent="$(dirname "$ANDROID_NDK_HOME")"
    mkdir -p "$ndk_parent"
    rm -rf "$ANDROID_NDK_HOME"

    # The archive unpacks to $NDK_PKG_DIRNAME; rename it to the version dir inside ndk/
    # (same-filesystem rename, no extra copy). If a repack uses a different top
    # directory name, fall back to the only directory that looks like an NDK.
    tar -xf "$NDK_FILE" -C "$ndk_parent"
    ndk_src="$ndk_parent/$NDK_PKG_DIRNAME"
    if ! ndk_installed "$ndk_src"; then
        for cand in "$ndk_parent"/*; do
            [ -d "$cand" ] || continue
            if ndk_installed "$cand"; then
                ndk_src="$cand"
                log_warn "Archive top dir is %s, not %s" "$(basename "$cand")" "$NDK_PKG_DIRNAME"
                break
            fi
        done
    fi
    if ! ndk_installed "$ndk_src"; then
        log_error "NDK extraction failed: no NDK found under %s" "$ndk_parent"
        exit 1
    fi
    if [ "$ndk_src" != "$ANDROID_NDK_HOME" ]; then
        mv "$ndk_src" "$ANDROID_NDK_HOME"
    fi
    [ "$NDK_FILE_TEMP" = true ] && rm -f "$NDK_FILE"

    ndk_prebuilt="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt"
    ndk_host_bin=""
    for host_tag in linux-x86_64 linux-aarch64 linux-arm64; do
        if [ -d "$ndk_prebuilt/$host_tag/bin" ]; then
            ndk_host_bin="$ndk_prebuilt/$host_tag/bin"
            break
        fi
    done
    if [ -n "$ndk_host_bin" ]; then
        fix_ndk_clangpp "$ndk_host_bin"
    else
        log_warn "No toolchain host dir under %s" "$ndk_prebuilt"
    fi

    ndk_rev="$(ndk_revision "$ANDROID_NDK_HOME" || true)"
    if [ -n "$ndk_rev" ] && [ "$ndk_rev" != "$NDK_VERSION" ]; then
        log_warn "NDK Pkg.Revision is %s but expected %s" "$ndk_rev" "$NDK_VERSION"
        log_warn "Gradle's override_ndkVersion will not find it; update NDK_VERSION"
    fi
fi

setup_cmake_ninja_symlinks
log_info "Environment setup complete!"

#!/data/data/com.termux/files/usr/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/cbn-common.sh"

HELP_EN='Usage: ./cbn.sh [command] [options]

Commands:
  setup [--yes]              Install system dependencies, NDK, and SDK.
  config [--yes] [tag]       Configure project (tag: latest, nightly, experimental, or a specific tag).
  build [--clean] [--yes]    Build APK (--clean cleans before build).
  patch [--yes] [tag]        Patch built APK with official libmain.so + libc++_shared.so.
  all [--yes] [tag] [--patch] Run setup, config, build (--patch: also patch).
  clean                      Only clean build artifacts.
  lang [zh_CN|en]            Set or show the UI language.
  help                       Show this help.

Options:
  --ndk r27|r28b|r29|r30     NDK choice. r27 (default) matches upstream CBN CI
                             (27.2.12479018, clang 18, aarch64 musl static
                             tools); r28b is 28.1.13356709 (clang 19) from the
                             same aarch64 musl static build;
                             r29 is clang 21 from a mirror; r30 is the current
                             lzhiyong build (clang 21, Android-only).
  --jobs N                   Native build parallelism for config/all (default:
                             from available RAM, capped at 4).

Tags:
  latest                     Latest stable release (vX.Y.Z), default.
  nightly                    Newest dated nightly tag (YYYY-MM-DD).
  experimental               Current main branch (experimental flavor).

Environment:
  WORK_DIR        Source directory (default: ~/Cataclysm-BN)
  BUILD_VARIANT   release or debug (default: release)
  NOTIFY          true/false (default: true)
  CBN_NDK         NDK choice, same as --ndk (default: r27)
  CBN_NDK_TARBALL  Local NDK archive to use instead of downloading
  CBN_NDK_URL     Mirror URL for the NDK archive
  CBN_NDK_SHA256  Checksum for that archive (empty = skip verification)
  CBN_JOBS        Native build parallelism, written to local.properties j
  CBN_GRADLE_XMX  Gradle JVM heap cap (default: 1024m)
  CBN_NICE        nice level for Gradle/native processes (default: 19, 0 disables)
  CBN_OPT_LEVEL   Native optimization level (default: O1; Os matches upstream
                  -Os, O0 minimizes compile/link memory)
  CBN_LANG        UI language: en/zh_CN (default: auto-detect)
  CBN_SHADERCROSS Real shadercross executable to use instead of the glslang shim
  GITHUB_TOKEN    Optional GitHub Personal Access Token
  LIBS_REPO       Repo holding extracted official libs (default: dwvwvvwvwb/cbn-termux-builder)

Examples:
  ./cbn.sh all --yes latest
  ./cbn.sh all --yes experimental
  ./cbn.sh all --yes latest --ndk r30
  ./cbn.sh all --yes latest --patch
  ./cbn.sh patch --yes
  ./cbn.sh config --yes v0.14.0
  ./cbn.sh build --clean
  ./cbn.sh clean
  ./cbn.sh lang zh_CN'

show_help() {
    printf '%s\n' "$(get_txt "$HELP_EN")"
}

YES_FLAG=""
PATCH_FLAG=false
ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --yes|-y)
            YES_FLAG="--yes"
            shift
            ;;
        --patch)
            # all is build-only by default; the lib swap is opt-in (see below)
            PATCH_FLAG=true
            shift
            ;;
        --ndk)
            if [ $# -ge 2 ]; then
                export CBN_NDK="$2"
                shift 2
            else
                log_error "Missing value for --ndk (expected: r27, r28b, r29, r30)"
                exit 1
            fi
            ;;
        *)
            ARGS+=("$1")
            shift
            ;;
    esac
done
set -- "${ARGS[@]}"

case "$1" in
    setup)
        shift
        "$SCRIPT_DIR/cbn-setup.sh" $YES_FLAG "$@"
        ;;
    config)
        shift
        "$SCRIPT_DIR/cbn-config.sh" $YES_FLAG "$@"
        ;;
    build)
        shift
        "$SCRIPT_DIR/cbn-build.sh" "$@" $YES_FLAG
        ;;
    patch)
        shift
        "$SCRIPT_DIR/cbn-patch.sh" $YES_FLAG "$@"
        ;;
    all)
        shift
        "$SCRIPT_DIR/cbn-setup.sh" $YES_FLAG
        "$SCRIPT_DIR/cbn-config.sh" $YES_FLAG "$@"
        "$SCRIPT_DIR/cbn-build.sh" $YES_FLAG
        # cbn-patch.sh is not part of the normal pipeline: it exists for the
        # next case where swapping libmain.so / libc++_shared.so is a useful
        # stopgap, so it runs only when asked for.
        if [ "$PATCH_FLAG" = true ]; then
            "$SCRIPT_DIR/cbn-patch.sh" $YES_FLAG "$@"
        fi
        ;;
    clean)
        shift
        "$SCRIPT_DIR/cbn-build.sh" --clean-only
        ;;
    lang)
        shift
        case "${1:-}" in
            "")
                log_info "Current: %s" "$CBN_LANG"
                log_info "Available:"
                for f in "$CBN_LOCALES_DIR"/*.po; do
                    [ -f "$f" ] || continue
                    echo "  $(basename "$f" .po)"
                done
                log_info "  en  (built-in, no .po needed)"
                ;;
            *)
                if [ "$1" = "en" ] || [ -f "$CBN_LOCALES_DIR/$1.po" ]; then
                    mkdir -p "$(dirname "$CBN_LANG_CONF")"
                    echo "$1" > "$CBN_LANG_CONF"
                    log_info "Language set to %s" "$1"
                else
                    log_error "Language '%s' not available." "$1"
                    log_info "Run '%s lang' to list available languages." "$0"
                    exit 1
                fi
                ;;
        esac
        ;;
    help|--help|-h)
        show_help
        ;;
    *)
        show_help
        exit 1
        ;;
esac

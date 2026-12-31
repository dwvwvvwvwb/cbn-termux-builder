#!/data/data/com.termux/files/usr/bin/bash
# Minimal shadercross-compatible shim for Termux.
#
# Cataclysm-BN's Gradle build calls:
#   shadercross <input.hlsl> -s hlsl -d spirv -t <vertex|fragment|compute> -o <out.spv>
# SDL_shadercross requires the DirectXShaderCompiler, whose Linux binaries are
# x86_64-only and therefore unusable on Termux. glslang's HLSL front-end
# produces compatible SPIR-V for the shaders Cataclysm-BN ships, so this
# wrapper translates the small shadercross CLI subset used by the build.
#
# Set CBN_SHADERCROSS to a real shadercross binary to bypass this script.
set -euo pipefail

input=""
dest=""
stage=""
src_lang=""
dst_lang=""

while [ $# -gt 0 ]; do
    case "$1" in
        -s)
            [ $# -ge 2 ] || { echo "shadercross shim: missing value for -s" >&2; exit 2; }
            src_lang="$2"; shift 2 ;;
        -d)
            [ $# -ge 2 ] || { echo "shadercross shim: missing value for -d" >&2; exit 2; }
            dst_lang="$2"; shift 2 ;;
        -t)
            [ $# -ge 2 ] || { echo "shadercross shim: missing value for -t" >&2; exit 2; }
            stage="$2"; shift 2 ;;
        -o)
            [ $# -ge 2 ] || { echo "shadercross shim: missing value for -o" >&2; exit 2; }
            dest="$2"; shift 2 ;;
        -*)
            echo "shadercross shim: unsupported option: $1" >&2
            exit 2 ;;
        *)
            [ -z "$input" ] || { echo "shadercross shim: unexpected argument: $1" >&2; exit 2; }
            input="$1"; shift ;;
    esac
done

if [ -z "$input" ] || [ -z "$dest" ]; then
    echo "shadercross shim: usage: shadercross <input> -s hlsl -d spirv -t <stage> -o <output>" >&2
    exit 2
fi
if [ -z "$src_lang" ]; then src_lang="hlsl"; fi
if [ -z "$dst_lang" ]; then dst_lang="spirv"; fi

if [ "$src_lang" != "hlsl" ] || [ "$dst_lang" != "spirv" ]; then
    echo "shadercross shim: only hlsl -> spirv is supported (got $src_lang -> $dst_lang); set CBN_SHADERCROSS to a real shadercross binary" >&2
    exit 2
fi

case "$stage" in
    vertex)   glsl_stage="vert" ;;
    fragment) glsl_stage="frag" ;;
    compute)  glsl_stage="comp" ;;
    *)
        echo "shadercross shim: unknown stage: ${stage:-<empty>}" >&2
        exit 2 ;;
esac

glslang=""
for cand in glslangValidator glslang; do
    if command -v "$cand" >/dev/null 2>&1; then
        glslang="$cand"
        break
    fi
done
if [ -z "$glslang" ]; then
    echo "shadercross shim: glslangValidator not found; run 'pkg install glslang'" >&2
    exit 1
fi

# DXC (used by shadercross) emits SPIR-V 1.0 by default; match that and keep
# the entry point named "main", which Cataclysm-BN's GPU code expects.
exec "$glslang" -D -V --target-env vulkan1.0 -S "$glsl_stage" -e main -o "$dest" "$input"

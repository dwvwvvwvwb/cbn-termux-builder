# CBN Termux Builder (English)

**Language / 语言:** [简体中文](README.zh.md) · English

Build the Cataclysm: Bright Nights (CBN) Android client on an Android phone via Termux with a single command, producing an Android APK.

The script handles everything automatically: installing dependencies, downloading the NDK/SDK, fetching the source, configuring the environment, building the APK, and retrying on failure.

## Features

- **One-command setup** – Paste one command in a fresh Termux; the bootstrap installs `git` if missing, clones the builder, and runs the full build.
- **Source management** – Fetches Cataclysm-BN at `latest` (newest stable release `vX.Y.Z`), `nightly` (newest `YYYY-MM-DD` tag), `experimental` (current `main` branch), or any specific tag.
- **Flavor-aware build** – Builds CBN's `stable` flavor for release/nightly tags and the `experimental` flavor for `experimental`, matching upstream CI.
- **Auto-configuration** – Writes `local.properties` with the NDK version and compileSdk 33, matching upstream CBN (the builder installs Google's official Platform 33).
- **Selectable NDK** – `--ndk r27` (default, upstream CBN CI's exact `27.2.12479018`, clang 18, aarch64 musl static tools), `r28b` (`28.1.13356709`, clang 19, from the same aarch64 musl static build), `r29` (clang 21, from a mirror) or `r30` (lzhiyong's current build, clang 21, about 15% faster in a full build).
- **Shader compilation on Termux** – CBN's Android build compiles HLSL shaders with `shadercross`. Termux has no `shadercross` package (and its DXC binary is x86_64-only), so the builder ships a small `shadercross`-compatible wrapper backed by `glslang` (installed by `setup`). Set `CBN_SHADERCROSS` if you have a real binary.
- **Translations without touching the checkout** – The builder precompiles `lang/po/*.po` into `lang/mo` with `msgfmt` and passes `-Plocalize=false`, so Gradle does not run `update_pot.sh` (which needs `xgettext` and dirties tracked files). Upstream only ships a placeholder in `lang/po` (translations are pulled from Transifex for releases via `just pull-po`), so a plain clone builds English-only; drop `.po` files into `lang/po` and they are compiled automatically.
- **Installable by default** – If you have no `android/keystore.properties`, the APK is signed with CBN's public PR debug key (`android/app/pr-debug.keystore`), the same key upstream CI uses for pull-request artifacts.
- **Retry and auto-repair** – Retries failed builds, and clears stale `android/app/.cxx` CMake state after source updates (undefined symbols / removed sources).
- **APK validation** – Rejects empty or sub-1MB invalid APKs.
- **Optional notifications** – Sends a notification via Termux:API when the build finishes.
- **Localized UI** – English and Simplified Chinese (plus the `cat_CN` easter egg), switchable at runtime.
- **Customizable** – Configure the source directory, build variant, notifications, and language via environment variables.
- **Existing checkout reuse** – If `~/cbn-termux-builder` is already a clone of this repository, `install.sh` reuses it as-is without pulling.
- **SSH-preferred clone** – `config` probes GitHub SSH first and clones Cataclysm-BN over `git@github.com:...` when the key is already in `ssh-agent`; otherwise falls back to HTTPS.
- **Automatic token lookup** – If `pass` is installed and a `github_token` entry exists, `config` and `patch` load it automatically; `export GITHUB_TOKEN` is only needed if you prefer to keep the token elsewhere.

## Requirements

- An Android device (6GB+ RAM recommended, 15GB+ free storage)
- Termux (the [F-Droid version](https://f-droid.org/packages/com.termux) is recommended)
- A stable network connection (~340MB NDK/SDK download on first run, plus Gradle/AGP dependencies)

## Quick Start

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/dwvwvvwvwb/cbn-termux-builder/main/install.sh)"
```

That's it. The bootstrap will install git if missing, clone or reuse the builder, then run `./scripts/cbn.sh all --yes latest`.

If the fork lives under another GitHub account, override the bootstrap URL source:

```bash
CBN_REPO_URL=https://github.com/<you>/cbn-termux-builder.git bash install.sh
```

If you prefer to inspect the bootstrap first:

```bash
curl -fsSL https://raw.githubusercontent.com/dwvwvvwvwb/cbn-termux-builder/main/install.sh -o install.sh
less install.sh
bash install.sh
```

You can pass any subcommand or options through the bootstrap:

```bash
# Build the current experimental branch
bash -c "$(curl -fsSL .../install.sh)" all --yes experimental

# Build a specific stable tag
bash -c "$(curl -fsSL .../install.sh)" all --yes v0.14.0

# Install dependencies only
bash -c "$(curl -fsSL .../install.sh)" setup --yes
```

On success, the APK is located under `~/Cataclysm-BN/android/app/build/outputs/apk/` (for example `stable/release/cataclysmbn-v0.14.0-arm64-v8a-release.apk`).

## Usage

```
./cbn.sh [command] [options]

Commands:
  setup [--yes]              Install system dependencies, NDK, and SDK (first run)
  config [--yes] [tag]       Configure the project (tag: latest, nightly, experimental, or vX.Y.Z)
  build [--clean] [--yes]    Build the APK (--clean cleans first)
  patch [--yes] [tag]        Patch the built APK with the official libmain.so + libc++_shared.so
  all [--yes] [tag] [--patch] Run setup, config, and build (--patch also runs patch)
  clean                      Remove build artifacts only
  lang [zh_CN|en]            Set or show the UI language
  help                       Show help

Options:
  --ndk r27|r28b|r29|r30     NDK choice: r27 (default, upstream CBN CI's 27.2,
                             clang 18, aarch64 musl static), r28b (28.1.13356709,
                             clang 19, same musl static build), r29 (clang 21,
                             from a mirror)
                             or r30 (lzhiyong's build, clang 21, Android-only)

Tags:
  latest                     Latest stable release (vX.Y.Z) — default
  nightly                    Newest dated nightly tag (YYYY-MM-DD)
  experimental               Current main branch (experimental flavor)

Environment variables:
  WORK_DIR        Source directory (default: ~/Cataclysm-BN)
  BUILD_VARIANT   Build variant: release/debug (default: release)
  NOTIFY          Send notifications: true/false (default: true)
  EXT_HOOK        Run ext/ext-hook.sh after build (MacroDroid signal): true/false (default: false)
  CBN_NDK         NDK choice, same as --ndk (default: r27)
  CBN_NDK_TARBALL Local NDK archive to use instead of downloading
  CBN_NDK_URL     Mirror URL for the NDK archive
  CBN_NDK_SHA256  Checksum for that archive (empty = skip verification)
  CBN_LANG        UI language: en/zh_CN (default: auto-detect)
  CBN_SHADERCROSS Real shadercross executable to use instead of the glslang shim
  CBN_BASE_REPO   Upstream repo slug (default: cataclysmbn/Cataclysm-BN)
  GITHUB_TOKEN    Optional GitHub Personal Access Token (see "GitHub Token" below)
```

Note: `latest` resolves through the GitHub Releases API (`/releases/latest`), `nightly` reads GitHub's tags Atom feed (the 10 newest tags, ~12 KB, no API rate limit) and falls back to `git ls-remote` if the feed changes, and `experimental` tracks `main`.

## Language

The UI is localized via a single `locales/zh_CN.po` file in the main branch. On first run the language is resolved in this order:

1. `CBN_LANG` environment variable
2. `~/.config/cbn-termux-builder/lang` (written by `./cbn.sh lang ...`)
3. `getprop persist.sys.locale` (Android / Termux)
4. `LANG` prefix (standard Linux)
5. `en`

Available languages are discovered from `locales/*.po`. Drop a new `.po` file there to add a language; no code changes needed.

### Maintaining translations

`setup` already installs Python, so translators do not need to install anything extra. Then:

```bash
# Extract msgids from source, merge with existing translations, write back to .po
./scripts/i18n.sh extract zh_CN

# Check: missing / untranslated / obsolete / duplicates / format errors /
# printf specifier mismatches
./scripts/i18n.sh check

# Translation progress
./scripts/i18n.sh stats

# Create a new language (all msgids with empty msgstr)
./scripts/i18n.sh init ja

# List all msgids found in source
./scripts/i18n.sh list

# Find hardcoded English echo that bypasses log_*/get_txt
./scripts/i18n.sh lint
```

Typical workflow: edit the text in a `.sh` file → extract → translate the new msgstr entries → check until green.

### Logging and translation conventions

Log functions auto-translate and format, so new code does not need to wrap `get_txt` by hand:

```bash
log_info "Build succeeded!"
log_warn "Retry %s/%s" "$r" "$m"
send_notification "CBN Build Complete" "APK generated" "$apk"
```

· Always use `%s` placeholders for variables; never splice `$VAR` into the msgid string.
· A translation must keep the msgid's `%s` order (bash printf has no positional form).
· `./scripts/i18n.sh check` verifies printf conversion types match between msgid and msgstr.
· `./scripts/i18n.sh lint` reports hardcoded English `echo` that bypasses `log_*` / `get_txt`.

Switch persistently:

```bash
./cbn.sh lang zh_CN
./cbn.sh lang en
```

Or per run:

```bash
CBN_LANG=zh_CN ./cbn.sh all --yes latest
```

## Examples

```bash
# Interactive build of the latest stable release
./cbn.sh all latest

# Build the newest nightly
./cbn.sh all --yes nightly

# Build the current experimental branch
./cbn.sh all --yes experimental

# Non-interactive build of a specific tag
./cbn.sh all --yes v0.14.0

# Configure only (switch to the current main branch)
./cbn.sh config experimental

# Build a debug variant without notifications
BUILD_VARIANT=debug NOTIFY=false ./cbn.sh build

# Use lzhiyong's r30 (clang 21, Android-only)
./cbn.sh all --yes latest --ndk r30

# r27 is the default (upstream CI's NDK 27.2); switch to r28b (clang 19) instead
./cbn.sh all --yes latest --ndk r28b

# r29 (mirror) — override the URL if you have your own copy
./cbn.sh all --yes latest --ndk r29

# Use a real shadercross binary instead of the glslang wrapper
CBN_SHADERCROSS=~/bin/shadercross ./cbn.sh all --yes latest
```

## Patching (official libmain.so)

The self-built `libmain.so` is usually fine, so the patch step is **optional and off by default**. The `patch` subcommand downloads the pre-extracted official `libmain.so` and `libc++_shared.so` from this repository's releases, replaces them in your built APK, re-signs it, and produces an installable `.apk`.

The `Extract official Android libs` workflow handles the artifacts. It is **manual only** (`workflow_dispatch`, no cron): it takes an official tag (empty = latest stable release), extracts the two `.so` files from `cbn-android-x64-<tag>.apk`, packs them into a 7z archive, and publishes it to this repository's releases under the same tag.

```bash
# Normal pipeline: setup -> config -> build
./cbn.sh all --yes latest

# Same, plus the optional patch step
./cbn.sh all --yes latest --patch

# Patch only (APK already built)
./cbn.sh patch --yes

# Patch a specific tag
./cbn.sh patch --yes --tag v0.14.0
```

Output: `~/.cbn_patch_cache/cbn-termux-patched-<tag>.apk`

Install directly:

```bash
termux-open ~/.cbn_patch_cache/cbn-termux-patched-<tag>.apk
```

### Environment variables (patch)

| Variable | Default | Description |
|---|---|---|
| `LIBS_REPO` | `dwvwvvwvwb/cbn-termux-builder` | Repository holding the extracted `.so` files |
| `LIBS_ARCH` | `arm64` | Cataclysm-BN official Android builds are `arm64-v8a` only |
| `PATCH_CACHE_DIR` | `~/.cbn_patch_cache` | Cache directory for downloads and intermediates |
| `GITHUB_TOKEN_PASS_ENTRY` | `github_token Git/github.com` | `pass` entry names to try, whitespace-separated; first hit wins |

### Prerequisites

- `./cbn.sh build` has been run and an APK exists under `~/Cataclysm-BN/android/app/build/outputs/apk/`;
- For signing, `~/Cataclysm-BN/android/keystore.properties` must exist and `apksigner` must be available (otherwise the output APK is unsigned).

## GitHub Token (Recommended)

If `pass` is installed and a `github_token` entry exists, `config` and `patch` load it automatically — no need to `export GITHUB_TOKEN`. By default it tries `github_token`, then `Git/github.com` — the entry that `setup-keychain-pass.sh` writes for its `git-credential-pass` helper. Set `GITHUB_TOKEN_PASS_ENTRY` to a whitespace-separated list to change the lookup order.

```bash
pass insert -m Git/github.com     # username=... / password=github_pat_...
./cbn.sh config --yes latest      # found automatically
```

When TAG=latest, the script queries the GitHub Releases API for the newest stable release. This endpoint works anonymously, but the rate limits differ significantly:

| Mode | Rate limit | Notes |
|---|---|---|
| With `GITHUB_TOKEN` | 5000 requests/hour | Per token |
| Anonymous | 60 requests/hour | Per IP; shared IPs (VPS, CI runners, proxy pools) are easily rate-limited |

If you hit a mysterious 403 while resolving `latest`, it is almost always anonymous rate limiting. Setting a token avoids it:

```bash
export GITHUB_TOKEN=ghp_xxxxxxxxxxxxxxxxxxxx
./cbn.sh all --yes latest
```

· Classic token: the `repo` scope is enough (public repos may work without it, but including it is safer).
· Fine-grained token: select `cataclysmbn/Cataclysm-BN` and grant Contents: Read.
· Without a token the script still works; it warns about the lower limit and continues anonymously.

## Signing the APK (Optional)

Without `android/keystore.properties`, the builder signs the release APK with CBN's public PR debug key (`android/app/pr-debug.keystore`) via a temporary `keystore.properties`, so the APK is installable right away. That key is public; use your own keystore for anything you intend to keep updating.

To produce an APK signed with your own key, place a `keystore.properties` file in `~/Cataclysm-BN/android/` before building.

Example content:

```
storeFile=release.keystore
storePassword=your_store_password
keyAlias=your_key_alias
keyPassword=your_key_password
```

Paths in `storeFile` are resolved relative to `android/app/`. Gradle reads it automatically and signs the build.

## Speeding Up Subsequent Builds with ccache

ccache is installed automatically and enabled by default during builds (CBN's Gradle build picks up `ccache` from `PATH`). It caches compilation artifacts and significantly reduces rebuild time.

1. To tune cache behavior (e.g. compression or size limits), set environment variables before running the script:
   ```bash
   export CCACHE_COMPRESS=1          # Enable compression to save space
   export CCACHE_MAXSIZE=5G          # Limit the cache to 5GB
   ```
2. The cache is stored in `~/.ccache` by default. Use `ccache -s` to view stats and `ccache -C` to clear it.
3. Run the build command as usual (e.g. `./cbn.sh all --yes latest`).

## Upstream CI vs the Termux toolchain

Cataclysm-BN's GitHub Actions workflows pin a desktop toolchain that is not shipped for Android/Termux. The builder stays as close as the Termux packages allow:

| Component | Upstream CBN CI | This builder on Termux | Why the difference |
|---|---|---|---|
| NDK | `27.2.12479018` | `27.2.12479018` (r27c, clang 18) | Same version, fetched from the community aarch64 musl static build (`HomuHomu833/android-ndk-custom`, tag `r27`). `r28b`/`r29`/`r30` remain available via `--ndk`. |
| CMake | `3.22.1` | Termux `cmake` (requires >= 3.22) | CBN's `jni/CMakeLists.txt` only requires CMake >= 3.22, and 3.22.1 is merely AGP 7.4.2's default lookup path. `setup` symlinks Termux's `cmake`/`ninja` into `$ANDROID_HOME/cmake/3.22.1/bin`, so there is no need to install an actual CMake 3.22.1. |
| Android Build-Tools | `30.0.3` | `37.0.0` | Google only publishes x86_64 build-tools; `setup` installs the aarch64 static rebuild from `HomuHomu833/android-sdk-custom` (tag `37.0.0`). Upstream CI can use 30.0.3 because AGP 7.4.2 downloads its own aapt2 (7.4.2) from Maven; that binary is x86_64, and 30.0.3's aapt2 rejects the `--source-path` flag AGP always passes. The statically linked aarch64 aapt2 in 37.0.0 supports it. `build` pins `buildToolsVersion` and passes `-Pandroid.aapt2FromMavenOverride` with that aapt2. |
| Android Platform / compileSdk | `33` | `33` | `setup` downloads Google's official `platform-33_r02.zip` (android.jar is architecture-independent). `config` prefers platform 33; if it is absent (older SDKs with only 35/36), it falls back to the lowest installed platform >= 33. |
| JDK | Adoptium 11 | Termux `openjdk-17` | Termux packages JDK 17. AGP 7.4.2 and Gradle 7.5 both support JDK 17. |
| ABI | `arm64-v8a` | `arm64-v8a` | Same as upstream. |

## How It Works

1. **Bootstrap** – `install.sh` installs git if missing, reuses an existing checkout of this repository at `~/cbn-termux-builder` when present (no pull), or shallow-clones it otherwise, then execs into `./scripts/cbn.sh`.
2. **Setup** – Installs git, make, clang, curl, jq, xz-utils, gettext, openjdk-17, coreutils, which, cmake, ninja, ccache, 7zip, unzip, zip, python, and glslang via `pkg`. Downloads and verifies the SDK base (`HomuHomu833/android-sdk-custom` tag `37.0.0`: aarch64 static tools, build-tools 37.0.0 and platform-tools) and Google's official Platform 33 archive. Existing SDKs are upgraded in place: build-tools 37.0.0 is added when no installed aapt2 supports `--source-path`, and platform 33 when missing. The NDK has four sources:

   - **r27 (default)**: upstream CBN CI's exact pin, `27.2.12479018` (clang 18). Downloads `android-ndk-r27c-aarch64-linux-musl.tar.xz` from `HomuHomu833/android-ndk-custom` (tag `r27`), a statically linked aarch64 musl toolchain that runs on Termux, and unpacks it into `$ANDROID_HOME/ndk/27.2.12479018`. Its host tools live under `prebuilt/linux-arm64`, with `linux-x86_64` symlinked to it.
   - **r28b**: `28.1.13356709` (clang 19) from the same `HomuHomu833/android-ndk-custom` project (asset under tag `r28`), statically linked aarch64 musl tools; unpacks into `$ANDROID_HOME/ndk/28.1.13356709`. It is the closest version to r27c that still offers clang 19.
   - **r30**: downloads and verifies `android-ndk-r30-aarch64.tar.xz` from `lzhiyong/termux-ndk` and unpacks it into `$ANDROID_HOME/ndk/30.0.16248370` (clang 21). Its host tools are **dynamically linked against bionic** with the interpreter hardcoded to `/system/bin/linker64`, so they run on Android/Termux but not under proot or on a plain aarch64 Linux.
   - **r29**: lzhiyong deleted the asset when it published r30, so the URL now points at the `dwvwvvwvwb/android-ndk-aarch64` mirror of the identical archive (same SHA256); override with `CBN_NDK_TARBALL`/`CBN_NDK_URL` if needed.

   Gradle resolves the NDK through `override_ndkVersion` instead of the deprecated `ndk.dir`. Creates cmake/ninja symlinks under SDK CMake `3.22.1` (AGP's default lookup path; CBN's JNI CMakeLists requires >= 3.22).
3. **Configure** – Shallow-clones Cataclysm-BN over SSH when `git ls-remote git@github.com:cataclysmbn/Cataclysm-BN.git` succeeds, falling back to HTTPS, and checks out the resolved tag (or `main` for `experimental`). Resolves `GITHUB_TOKEN` from `pass` when unset. Writes `android/local.properties` with `sdk.dir`, `override_ndkVersion`, `override_compileSdkVersion`, and `j`. Records the resolved tag in `~/.config/cbn-termux-builder/last_tag` for the build and patch steps.
4. **Build** – Compiles `lang/po/*.po` into `lang/mo` itself. Temporarily patches `android/app/build.gradle.kts` (Kotlin DSL) to pin `buildToolsVersion` to the newest installed build-tools whose aapt2 supports `--source-path` (37.0.0), redirect CBN's hardcoded `/tmp/sqlite-amalgamation-*.zip` download to `$TMPDIR` (Android has no `/tmp`), and write a small CMake include (`-DCMAKE_PROJECT_INCLUDE=...`) that appends `-g0` and the optimization level (default `-O1`; `CBN_OPT_LEVEL=Os` restores upstream CBN's `-Os`, `O0` minimizes memory) after AGP's RelWithDebInfo flags, appends `-Wl,--threads=1,--no-keep-memory` to the shared link flags, and sets a serial link job pool (`CMAKE_JOB_POOLS=link=1`, `CMAKE_JOB_POOL_LINK=link`). Appending through an include keeps CBN's `-DRELEASE`/`-Os`; overriding `CMAKE_CXX_FLAGS_RELWITHDEBINFO` directly would drop them. Chooses the shader compiler (`CBN_SHADERCROSS`, a real `shadercross` on PATH, or `scripts/cbn-shadercross.sh`, which translates the `shadercross ... -s hlsl -d spirv -t <stage> -o <out>` call into `glslangValidator -D -V --target-env vulkan1.0 -e main`). Runs `./gradlew --no-daemon --max-workers=1 -Dorg.gradle.jvmargs=-Xmx1024m -XX:MaxMetaspaceSize=512m` (under `nice -n 19`; override with `CBN_GRADLE_XMX` and `CBN_NICE=0`) `assembleStableRelease` or `assembleExperimentalRelease` with `-Pandroid.aapt2FromMavenOverride` (the SDK's aarch64 37.0.0 `aapt2`), `-Pabi_arm_32=false -Pabi_arm_64=true`, `-Plocalize=false`, `-Pshadercross`, `-Pversion_header_path`, and (for stable/nightly) `-Poverride_version=<tag>`. The native `j` value in `local.properties` comes from `CBN_JOBS`/`--jobs`, defaulting to one job per 2 GiB of available RAM (at most 4). On success, locates the APK (>1MB), restores the patched checkout files, and sends a notification.

## Troubleshooting

**"Permission denied" for clang++ in the NDK**

The script fixes the symlinks automatically. If the problem persists, delete `$ANDROID_HOME/ndk/28.1.13356709` and rerun `./cbn.sh setup`.

**r27 host tools fail to execute / "Permission denied"**

r27c ships statically linked aarch64 musl binaries; they need an Android/Termux host (not x86_64, not a glibc-only chroot). If the download is interrupted, rerun `./cbn.sh setup` — the archive is re-verified against its SHA256. To use a different r27c archive, pass `CBN_NDK_TARBALL=/path/to.tar.xz` (with `CBN_NDK_SHA256=`) or `CBN_NDK_URL=<mirror>`.

**`CXX5304` and "Found corrupted package.xml" with r30**

Harmless. r30's `package.xml` uses the `repo/common/03` schema, which older AGP versions do not know; AGP falls back to `source.properties`, still resolves the NDK correctly, and the build proceeds normally. To silence it, rename the file — nothing else in Termux reads it:

```bash
mv $ANDROID_HOME/ndk/30.0.16248370/package.xml $ANDROID_HOME/ndk/30.0.16248370/package.xml.bak
```

**Gradle warns that compileSdk is newer than 33**

This only happens when platform 33 is missing (for example, an SDK prepared by an older version of the builder). Run `./cbn.sh setup`; it installs Google's official Platform 33 and `config` will pick 33 like upstream CBN.

**Shader compilation fails / "shadercross executable not found"**

The builder uses `scripts/cbn-shadercross.sh` with `glslang` installed by `setup`. If `glslangValidator` is missing, run `pkg install glslang`. If the shim ever cannot compile a new upstream shader, build a real `shadercross` for Termux and point `CBN_SHADERCROSS=/path/to/shadercross` at it. You can test the shim standalone:

```bash
./scripts/cbn-shadercross.sh ~/Cataclysm-BN/src/shaders/test_compute.hlsl -s hlsl -d spirv -t compute -o /tmp/test.spv
```

**`ld.lld: error: undefined symbol:` after a source update**

A newly added `.cpp` was never picked up by the cached CMake configure, so `build.ninja` does not compile it. After a failed build the script scans the log for this error and repairs in two stages: stage 1 deletes only `CMakeCache.txt`, `*.ninja` and the AGP manifests under `android/app/.cxx` (object files are kept, so usually only the new file is compiled); stage 2 removes `.cxx` entirely. Repaired runs are logged as `build_android_*_autorepairN.log` with `auto-repair` markers in both the file and the terminal, for success and failure alike. Set `AUTO_REPAIR=false` to disable it. Ctrl+C counts as a failure: no retry, the failure notification still fires, the log gets an `[interrupted]` marker, and the script exits 130 (a normal build failure exits 1).

**`ninja: error: ... missing and no known rule to make it` after a source update**

The opposite case: upstream removes or reverts a `.cpp`. The checkout no longer has the file, but the cached `build.ninja` still lists it as an input and ninja aborts before CMake gets a chance to reconfigure. The same auto-repair loop catches this when the ninja error names a file that is gone and no longer tracked by git, then runs the same stage 1 / stage 2 cleanup. A file that git still tracks but that is missing on disk is treated as a broken checkout and is not auto-repaired. To fix it by hand, delete the stale cache and rebuild:

```bash
rm -rf ~/Cataclysm-BN/android/app/.cxx
```

**Using your own NDK archive**

```bash
CBN_NDK_TARBALL=~/android-ndk-r29-aarch64.tar.xz ./cbn.sh setup --ndk r29
# repacked by hand, checksum will not match -> clear it explicitly:
CBN_NDK_TARBALL=~/my-ndk.tar.xz CBN_NDK_SHA256= ./cbn.sh setup --ndk r29
```

**Gradle tries to download build-tools or aapt2 fails**

`setup` installs the aarch64 build-tools 37.0.0 and platform 33. The builder injects `buildToolsVersion` (choosing the newest build-tools whose aapt2 supports `--source-path`) and passes `-Pandroid.aapt2FromMavenOverride` so Gradle uses the SDK's aarch64 `aapt2` instead of downloading x86_64 tools. If no usable build-tools or platform 33 is present, rerun `./cbn.sh setup` — it adds missing components without deleting the existing SDK.

**Wrong Java version**

The script sets `JAVA_HOME` to OpenJDK 17 automatically. If multiple Java installations exist, ensure `java -version` reports OpenJDK 17. Gradle 7.5 used by CBN supports JDK 17.

**Build OOMs or freezes the phone even with `j=1`**

`j` only limits parallel compile jobs. The heavy peaks are a single clang process and the final lld link: AGP configures CMake as RelWithDebInfo, the NDK appends `-g` to every compile, and lld defaults to one thread per CPU core. The builder now appends `-g0` after the NDK's `-g`, links with `-Wl,--threads=1,--no-keep-memory` in a serial link pool, compiles at `-O1` by default (`CBN_OPT_LEVEL=Os` matches upstream's `-Os`; `CBN_OPT_LEVEL=O0` is the smallest), and runs Gradle with `--no-daemon --max-workers=1` and a small heap. For the smallest footprint use `CBN_JOBS=1`, `CBN_OPT_LEVEL=O0`, and `CBN_GRADLE_XMX=768m`; `CBN_NICE` defaults to 19 and `CBN_NICE=0` disables the nice wrapper. Stop any leftover daemon with `cd ~/Cataclysm-BN/android && ./gradlew --stop`. If the phone still freezes, check its total/free RAM (`free -m`) and the last task printed before the hang; `app/.cxx/RelWithDebInfo/*/arm64-v8a/compile_commands.json` in the checkout shows the real compiler flags, and `~/.cbn_build_logs/build_android_*.log` names the failing stage. A single 700 KB source file (`game.cpp`) at `-O2`/`-Os`, or the final lld link, can exceed a 4–6 GB phone's free RAM; `-O0` or a machine with more RAM is then the only option.

**Out of disk space**

Clean old build artifacts and logs: `rm -rf ~/Cataclysm-BN ~/android-sdk ~/.cbn_build_logs/*`. The script checks free space at startup and warns.

**HTTP 403 when fetching the latest tag**

Almost always anonymous rate limiting (60 requests/hour per IP). Set `GITHUB_TOKEN` as described in "GitHub Token" above. `nightly` (Atom feed) and explicit tags do not use the API. The API response body (Bad credentials, API rate limit exceeded, etc.) is printed in the logs to help distinguish authentication failures from rate limiting.

**HTTPS is used even though I have an SSH key**

`config` probes GitHub SSH with `BatchMode=yes`, so it never blocks on a passphrase prompt. Load the key into the agent first: `ssh-add ~/.ssh/id_ed25519`, then rerun `./cbn.sh config`.

## Acknowledgements

· HomuHomu833/android-ndk-custom for the aarch64 musl NDK r27c build (and cyb3rdr4g0n17/AndroidIDEInstaller for pointing to it), and android-sdk-custom for the aarch64 build-tools 37.0.0.
· dwvwvvwvwb for the r29 mirror.
· lzhiyong for the earlier Termux-compatible Android SDK package, and for the aarch64 NDK project.
· The Cataclysm: Bright Nights development team.
· The SDL_shadercross and glslang projects for the shader toolchain.

## License

This project is licensed under the GNU General Public License v3.0 – see the LICENSE file for details.

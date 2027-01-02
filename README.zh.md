# CBN Termux Builder（简体中文）

**Language / 语言:** 简体中文 · [English](README.md)

在 Android 手机上通过 Termux 一条命令构建《Cataclysm: Bright Nights》（CBN）Android 客户端，输出可安装的 APK。

脚本会自动完成全部流程：安装依赖、下载 NDK/SDK、拉取源码、配置环境、构建 APK，失败时自动重试。

## 特性

- **一条命令完成** – 全新 Termux 粘贴一条命令即可；引导脚本会在缺少 `git` 时安装它，克隆本仓库并执行完整构建。
- **源码版本管理** – 支持 `latest`（最新稳定版 `vX.Y.Z`）、`nightly`（最新日期标签 `YYYY-MM-DD`）、`experimental`（当前 `main` 分支）以及任意指定标签。
- **区分 Flavor** – 稳定版/每夜版使用 CBN 的 `stable` flavor，`experimental` 使用 `experimental` flavor，与上游 CI 保持一致。
- **自动配置** – 自动写入 `local.properties`（NDK 版本与 compileSdk 33，与上游 CBN 一致；构建器会安装 Google 官方 Platform 33）。
- **可选 NDK** – `--ndk r27`（默认，与上游 CBN CI 完全一致的 `27.2.12479018`，clang 18，aarch64 musl 静态工具）、`r28b`（`28.1.13356709`，clang 19，同款 aarch64 musl 静态构建）、`r29`（clang 21，镜像下载）或 `r30`（lzhiyong 当前构建，clang 21，完整构建约快 15%）。
- **Termux 上的着色器编译** – CBN 的 Android 构建需要用 `shadercross` 把 HLSL 编译为 SPIR-V。Termux 没有 `shadercross` 包（且其 DXC 仅提供 x86_64 二进制），因此构建器提供一个基于 `glslang` 的 `shadercross` 兼容包装脚本（`setup` 会安装 `glslang`）。如果你有真正的 `shadercross`，可用 `CBN_SHADERCROSS` 指定。
- **不污染工作区的翻译编译** – 构建器自行用 `msgfmt` 把 `lang/po/*.po` 编译到 `lang/mo`，并传 `-Plocalize=false`，避免 Gradle 运行 `update_pot.sh`（需要 `xgettext` 且会改动受版本控制的文件）。上游仓库的 `lang/po` 里只有占位文件（发行版翻译通过 `just pull-po` 从 Transifex 拉取），所以直接克隆后默认只构建英文版；把 `.po` 文件放进 `lang/po` 即会自动编译。
- **默认产出可安装 APK** – 没有 `android/keystore.properties` 时，使用 CBN 上游 CI 给 PR 产物用的公开调试密钥（`android/app/pr-debug.keystore`）临时签名。
- **重试与自动修复** – 构建失败自动重试；源码更新后若出现未定义符号或已删除源文件，自动清理过期的 `android/app/.cxx` CMake 缓存。
- **APK 校验** – 拒绝空文件或小于 1MB 的无效 APK。
- **可选通知** – 构建结束后通过 Termux:API 发送通知。
- **界面本地化** – 简体中文 / English（以及 `cat_CN` 彩蛋），运行时切换。
- **高度可定制** – 可通过环境变量配置源码目录、构建类型、通知与语言。
- **复用已有仓库** – 如果 `~/cbn-termux-builder` 已是本仓库的克隆，`install.sh` 会直接复用而不拉取更新。
- **优先 SSH 克隆** – `config` 会先探测 GitHub SSH，密钥已在 `ssh-agent` 中时通过 `git@github.com:...` 克隆，否则回退 HTTPS。
- **自动读取令牌** – 安装了 `pass` 且存在 `github_token` 条目时会自动读取；也可以自行 `export GITHUB_TOKEN`。

## 环境要求

- Android 设备（建议 6GB+ 内存，15GB+ 可用存储）
- Termux（推荐 [F-Droid 版](https://f-droid.org/packages/com.termux)）
- 稳定的网络连接（首次运行约 340MB NDK/SDK 下载，另加 Gradle/AGP 依赖）

## 快速开始

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/dwvwvvwvwb/cbn-termux-builder/main/install.sh)"
```

就这一条。引导脚本会按需安装 git、克隆或复用构建器，然后执行 `./scripts/cbn.sh all --yes latest`。

如果仓库在你自己的 GitHub 账号下，可通过 `CBN_REPO_URL` 覆盖：

```bash
CBN_REPO_URL=https://github.com/<you>/cbn-termux-builder.git bash install.sh
```

如果希望先检查引导脚本：

```bash
curl -fsSL https://raw.githubusercontent.com/dwvwvvwvwb/cbn-termux-builder/main/install.sh -o install.sh
less install.sh
bash install.sh
```

也可以直接传入任意子命令或参数：

```bash
# 构建当前 experimental 分支
bash -c "$(curl -fsSL .../install.sh)" all --yes experimental

# 构建指定稳定版标签
bash -c "$(curl -fsSL .../install.sh)" all --yes v0.14.0

# 只安装依赖
bash -c "$(curl -fsSL .../install.sh)" setup --yes
```

构建成功后，APK 位于 `~/Cataclysm-BN/android/app/build/outputs/apk/` 下（例如 `stable/release/cataclysmbn-v0.14.0-arm64-v8a-release.apk`）。

## 用法

```
./cbn.sh [command] [options]

命令：
  setup [--yes]              安装系统依赖、NDK 和 SDK（首次运行）
  config [--yes] [tag]       配置项目（tag：latest、nightly、experimental 或具体标签）
  build [--clean] [--yes]    构建 APK（--clean 先执行 clean）
  patch [--yes] [tag]        用官方 libmain.so + libc++_shared.so 修补已构建的 APK
  all [--yes] [tag] [--patch] 依次执行 setup、config、build（--patch 额外执行 patch）
  clean                      仅清理构建产物
  lang [zh_CN|en]            设置或查看界面语言
  help                       显示帮助

选项：
  --ndk r27|r28b|r29|r30     选择 NDK：r27（默认，上游 CBN CI 的 27.2，
                             clang 18，aarch64 musl 静态）、r28b（28.1.13356709，
                             clang 19，同款 musl 静态构建）、r29（clang 21，
                             镜像下载）
                             或 r30（lzhiyong 构建，clang 21，仅 Android）

标签：
  latest                     最新稳定版（vX.Y.Z），默认
  nightly                    最新日期版（YYYY-MM-DD）
  experimental               当前 main 分支（experimental flavor）

环境变量：
  WORK_DIR        源码目录（默认：~/Cataclysm-BN）
  BUILD_VARIANT   构建类型：release/debug（默认：release）
  NOTIFY          是否发送通知：true/false（默认：true）
  EXT_HOOK        构建后运行 ext/ext-hook.sh（MacroDroid 信号）：true/false（默认：false）
  CBN_NDK         NDK 选项，同 --ndk（默认：r27）
  CBN_NDK_TARBALL 使用本地 NDK 压缩包而不是下载
  CBN_NDK_URL     NDK 压缩包镜像地址
  CBN_NDK_SHA256  压缩包校验值（留空则跳过校验）
  CBN_LANG        界面语言：en/zh_CN（默认自动检测）
  CBN_SHADERCROSS 使用真正的 shadercross 可执行文件替代 glslang 包装脚本
  CBN_BASE_REPO   上游仓库 slug（默认：cataclysmbn/Cataclysm-BN）
  GITHUB_TOKEN    可选的 GitHub 个人访问令牌
```

说明：`latest` 通过 GitHub Releases API（`/releases/latest`）解析；`nightly` 读取 GitHub 的 tags Atom 源（最近 10 个标签，约 12 KB，不受 API 限流），源格式变化时回退到 `git ls-remote`；`experimental` 跟踪 `main` 分支。

## 语言

界面通过主分支中的 `locales/zh_CN.po` 实现本地化。首次运行时按以下顺序确定语言：

1. `CBN_LANG` 环境变量
2. `~/.config/cbn-termux-builder/lang`（由 `./cbn.sh lang ...` 写入）
3. `getprop persist.sys.locale`（Android / Termux）
4. `LANG` 前缀（标准 Linux）
5. `en`

可用语言由 `locales/*.po` 自动发现；新增语言只需放入 `.po` 文件，无需改代码。

### 维护翻译

`setup` 已经安装 Python，翻译维护者无需额外安装。常用命令：

```bash
# 从源码提取 msgid，与现有翻译合并后写回 .po
./scripts/i18n.sh extract zh_CN

# 检查：缺失 / 未翻译 / 过期 / 重复 / 格式错误 / printf 占位符不匹配
./scripts/i18n.sh check

# 翻译进度
./scripts/i18n.sh stats

# 新建语言（所有 msgid 的 msgstr 为空）
./scripts/i18n.sh init ja

# 列出源码中的所有 msgid
./scripts/i18n.sh list

# 查找绕过 log_*/get_txt 的硬编码英文 echo
./scripts/i18n.sh lint
```

典型流程：修改 `.sh` 中的文本 → 提取 → 翻译新增的 msgstr 条目 → 检查直到全部通过。

### 日志与翻译约定

日志函数会自动翻译并格式化，新代码无需手动包 `get_txt`：

```bash
log_info "Build succeeded!"
log_warn "Retry %s/%s" "$r" "$m"
send_notification "CBN Build Complete" "APK generated" "$apk"
```

· 变量一律使用 `%s` 占位符，不要把 `$VAR` 拼进 msgid 字符串。
· 翻译必须保持 msgid 中 `%s` 的顺序（bash printf 没有位置参数形式）。
· `./scripts/i18n.sh check` 会检查 msgid 与 msgstr 的 printf 转换类型是否一致。
· `./scripts/i18n.sh lint` 会报告绕过 `log_*` / `get_txt` 的硬编码英文 `echo`。

持久切换语言：

```bash
./cbn.sh lang zh_CN
./cbn.sh lang en
```

或单次运行指定：

```bash
CBN_LANG=zh_CN ./cbn.sh all --yes latest
```

## 示例

```bash
# 交互式构建最新稳定版
./cbn.sh all latest

# 构建最新每夜版
./cbn.sh all --yes nightly

# 构建当前 experimental 分支
./cbn.sh all --yes experimental

# 非交互构建指定标签
./cbn.sh all --yes v0.14.0

# 仅配置（切换到当前 main 分支）
./cbn.sh config experimental

# 构建 debug 变体且不发送通知
BUILD_VARIANT=debug NOTIFY=false ./cbn.sh build

# 使用 lzhiyong 的 r30（clang 21，仅 Android 可用）
./cbn.sh all --yes latest --ndk r30

# r27 是默认值（与上游 CI 一致的 NDK 27.2）；改用 r28b（clang 19）
./cbn.sh all --yes latest --ndk r28b

# r29（镜像下载）；如自备副本可覆盖 URL
./cbn.sh all --yes latest --ndk r29

# 使用真正的 shadercross 替代 glslang 包装脚本
CBN_SHADERCROSS=~/bin/shadercross ./cbn.sh all --yes latest
```

## 修补（官方 libmain.so）

自构建的 `libmain.so` 通常没有问题，因此修补步骤**默认关闭且完全可选**。`patch` 子命令会从本仓库的 Releases 下载预先提取好的官方 `libmain.so` 与 `libc++_shared.so`，替换进你构建的 APK，重新签名并生成可安装的 `.apk`。

`Extract official Android libs` 工作流负责生成这些产物，**仅支持手动触发**（`workflow_dispatch`，没有定时任务）：接收一个官方标签（留空表示最新稳定版），从 `cbn-android-x64-<tag>.apk` 中提取两个 `.so`，打成 7z 包并发布到本仓库同标签的 Release。

```bash
# 常规流程：setup -> config -> build
./cbn.sh all --yes latest

# 同时执行可选的修补
./cbn.sh all --yes latest --patch

# 仅修补（APK 已构建）
./cbn.sh patch --yes

# 修补指定标签
./cbn.sh patch --yes --tag v0.14.0
```

输出：`~/.cbn_patch_cache/cbn-termux-patched-<tag>.apk`

直接安装：

```bash
termux-open ~/.cbn_patch_cache/cbn-termux-patched-<tag>.apk
```

### 环境变量（修补）

| 变量 | 默认值 | 说明 |
|---|---|---|
| `LIBS_REPO` | `dwvwvvwvwb/cbn-termux-builder` | 存放已提取 `.so` 的仓库 |
| `LIBS_ARCH` | `arm64` | CBN 官方 Android 构建只有 `arm64-v8a` |
| `PATCH_CACHE_DIR` | `~/.cbn_patch_cache` | 下载与中间文件缓存目录 |
| `GITHUB_TOKEN_PASS_ENTRY` | `github_token Git/github.com` | 尝试的 `pass` 条目名，空格分隔，命中即用 |

### 前提条件

- 已运行 `./cbn.sh build`，且 `~/Cataclysm-BN/android/app/build/outputs/apk/` 下存在 APK；
- 若要重新签名，需要 `~/Cataclysm-BN/android/keystore.properties` 且 `apksigner` 可用（否则输出未签名 APK）。

## GitHub 令牌（推荐）

如果安装了 `pass` 且存在 `github_token` 条目，`config` 和 `patch` 会自动读取，无需 `export GITHUB_TOKEN`。默认依次尝试 `github_token`、`Git/github.com`（后者是 `setup-keychain-pass.sh` 为其 `git-credential-pass` 助手写入的条目）。可用 `GITHUB_TOKEN_PASS_ENTRY` 设置空格分隔的条目列表改变顺序。

```bash
pass insert -m Git/github.com     # username=... / password=github_pat_...
./cbn.sh config --yes latest      # 自动读取
```

当 TAG=latest 时，脚本会通过 GitHub Releases API 查询最新稳定版。该接口支持匿名访问，但限流差别很大：

| 模式 | 限流 | 说明 |
|---|---|---|
| 带 `GITHUB_TOKEN` | 5000 次/小时 | 按令牌计 |
| 匿名 | 60 次/小时 | 按 IP 计；共享 IP（VPS、CI runner、代理池）很容易被限流 |

解析 `latest` 时若遇到莫名的 403，几乎都是匿名限流。设置令牌即可避免：

```bash
export GITHUB_TOKEN=ghp_xxxxxxxxxxxxxxxxxxxx
./cbn.sh all --yes latest
```

· Classic token：`repo` scope 即可（公开仓库可能不需要，但带上更稳妥）。
· Fine-grained token：选择 `cataclysmbn/Cataclysm-BN`，授予 Contents: Read。
· 没有令牌也能运行，只是会提示限流风险并匿名继续。

## 签名 APK（可选）

没有 `android/keystore.properties` 时，构建器会通过临时的 `keystore.properties` 使用 CBN 公开的 PR 调试密钥（`android/app/pr-debug.keystore`）签名 release APK，因此生成即可安装。该密钥是公开的；如果需要长期升级安装，请换用自己的密钥。

要使用自己的密钥签名，在构建前把 `keystore.properties` 放到 `~/Cataclysm-BN/android/`：

```
storeFile=release.keystore
storePassword=your_store_password
keyAlias=your_key_alias
keyPassword=your_key_password
```

`storeFile` 的相对路径基于 `android/app/` 解析。Gradle 会自动读取并签名。

## 使用 ccache 加速后续构建

ccache 会自动安装并在构建时默认启用（CBN 的 Gradle 构建会从 `PATH` 找到 `ccache`），显著缩短重复构建时间。

1. 如需调整缓存行为（压缩、大小限制等），运行前设置环境变量：
   ```bash
   export CCACHE_COMPRESS=1          # 开启压缩以节省空间
   export CCACHE_MAXSIZE=5G          # 限制缓存为 5GB
   ```
2. 默认缓存位于 `~/.ccache`。用 `ccache -s` 查看统计，用 `ccache -C` 清空。
3. 正常执行构建命令即可（如 `./cbn.sh all --yes latest`）。

## 上游 CI 与 Termux 工具链的差异

Cataclysm-BN 的 GitHub Actions 工作流固定使用一套桌面工具链，Termux 无法原样提供。构建器在 Termux 软件包允许的范围内尽量贴近上游：

| 组件 | 上游 CBN CI | 本构建器在 Termux 上 | 差异原因 |
|---|---|---|---|
| NDK | `27.2.12479018` | `27.2.12479018`（r27c，clang 18） | 版本与上游一致，来自社区 aarch64 musl 静态构建（`HomuHomu833/android-ndk-custom` 的 `r27` 标签）；仍可用 `--ndk` 切到 `r28b`/`r29`/`r30`。 |
| CMake | `3.22.1` | Termux 的 `cmake`（要求 >= 3.22） | CBN 的 `jni/CMakeLists.txt` 只要求 CMake >= 3.22，3.22.1 只是 AGP 7.4.2 默认查找的目录名。`setup` 把 Termux 的 `cmake`/`ninja` 软链接到 `$ANDROID_HOME/cmake/3.22.1/bin`，无需真的安装 CMake 3.22.1。 |
| Android Build-Tools | `30.0.3` | `37.0.0` | Google 只发布 x86_64 的 build-tools；`setup` 安装 `HomuHomu833/android-sdk-custom`（`37.0.0` 标签）重建的 aarch64 静态版。上游 CI 能用 30.0.3，是因为 AGP 7.4.2 会从 Maven 下载配套 aapt2（7.4.2）；那个二进制是 x86_64，而 30.0.3 自带的 aapt2 也不认识 AGP 每次都会传的 `--source-path`。37.0.0 里静态链接的 aarch64 aapt2 支持该选项。`build` 仍会固定 `buildToolsVersion`，并用该 aapt2 覆盖 `-Pandroid.aapt2FromMavenOverride`。 |
| Android Platform / compileSdk | `33` | `33` | `setup` 下载 Google 官方的 `platform-33_r02.zip`（android.jar 与架构无关）。`config` 优先选 platform 33；若缺少（例如旧 SDK 只有 35/36），则回退到已安装的 >=33 最低版本。 |
| JDK | Adoptium 11 | Termux `openjdk-17` | Termux 打包的是 JDK 17；AGP 7.4.2 与 Gradle 7.5 都支持 JDK 17。 |
| ABI | `arm64-v8a` | `arm64-v8a` | 与上游一致。 |

## 工作原理

1. **引导** – `install.sh` 按需安装 git；若 `~/cbn-termux-builder` 已是本仓库的克隆则直接复用（不拉取），否则浅克隆，然后 exec 进入 `./scripts/cbn.sh`。
2. **安装依赖（setup）** – 通过 `pkg` 安装 git、make、clang、curl、jq、xz-utils、gettext、openjdk-17、coreutils、which、cmake、ninja、ccache、7zip、unzip、zip、python、glslang。下载并校验 SDK 基础包（`HomuHomu833/android-sdk-custom` 的 `37.0.0` 标签：aarch64 静态工具，含 build-tools 37.0.0 与 platform-tools）以及 Google 官方 Platform 33 压缩包。已有 SDK 会就地升级：当没有任何已安装的 aapt2 支持 `--source-path` 时补装 build-tools 37.0.0，缺少 platform 33 时补装。NDK 有四种来源：

   - **r27（默认）**：与上游 CBN CI 完全一致的 `27.2.12479018`（clang 18）。从 `HomuHomu833/android-ndk-custom`（`r27` 标签）下载 `android-ndk-r27c-aarch64-linux-musl.tar.xz`——静态链接的 aarch64 musl 工具链，可直接在 Termux 中运行——解包到 `$ANDROID_HOME/ndk/27.2.12479018`。其宿主工具位于 `prebuilt/linux-arm64`，同时有 `linux-x86_64` 软链接指向它。
   - **r28b**：同出自 `HomuHomu833/android-ndk-custom`（资产在 `r28` 标签下）的 `28.1.13356709`（clang 19），静态链接的 aarch64 musl 工具，解包到 `$ANDROID_HOME/ndk/28.1.13356709`；是与 r27c 版本最接近且升级到 clang 19 的选项。
   - **r30**：下载并校验 `lzhiyong/termux-ndk` 的 `android-ndk-r30-aarch64.tar.xz`，解包到 `$ANDROID_HOME/ndk/30.0.16248370`（clang 21）。其宿主工具**动态链接 bionic**，解释器写死为 `/system/bin/linker64`，只能在 Android/Termux 上运行，proot 或普通 aarch64 Linux 无法执行；
   - **r29**：lzhiyong 在发布 r30 时删除了该资源，现在 URL 指向 `dwvwvvwvwb/android-ndk-aarch64` 镜像（同一归档、同一 SHA256）；需要时可用 `CBN_NDK_TARBALL`/`CBN_NDK_URL` 覆盖。

   通过 `override_ndkVersion` 让 Gradle 找到 NDK（不用已废弃的 `ndk.dir`）；并创建 SDK `cmake/3.22.1` 下的 cmake/ninja 软链接（AGP 默认查找路径；CBN 的 JNI CMakeLists 要求 >= 3.22）。
3. **配置（config）** – 先探测 `git ls-remote git@github.com:cataclysmbn/Cataclysm-BN.git`，可用则通过 SSH 浅克隆，否则 HTTPS；检出解析后的标签（`experimental` 则检出 `main`）。需要时从 `pass` 读取 `GITHUB_TOKEN`。写入 `android/local.properties`：`sdk.dir`、`override_ndkVersion`、`override_compileSdkVersion`、`j`。解析后的标签记录在 `~/.config/cbn-termux-builder/last_tag`，供构建和修补步骤使用。
4. **构建（build）** – 自行把 `lang/po/*.po` 编译为 `lang/mo`。临时修改 `android/app/build.gradle.kts`（Kotlin DSL）：把 `buildToolsVersion` 固定为已安装且 aapt2 支持 `--source-path` 的最新 build-tools（37.0.0），把 CBN 硬编码的 `/tmp/sqlite-amalgamation-*.zip` 下载路径改到 `$TMPDIR`（Android 没有 `/tmp`），并写一个小的 CMake include（`-DCMAKE_PROJECT_INCLUDE=...`），在 AGP 的 RelWithDebInfo 参数之后追加 `-g0` 和优化级别（默认 `-O1`；`CBN_OPT_LEVEL=Os` 还原上游 CBN 的 `-Os`，`O0` 最省内存），给共享链接参数追加 `-Wl,--threads=1,--no-keep-memory`，并设置串行链接任务池（`CMAKE_JOB_POOLS=link=1`、`CMAKE_JOB_POOL_LINK=link`）。用 include 追加能保留 CBN 的 `-DRELEASE`/`-Os`；直接覆盖 `CMAKE_CXX_FLAGS_RELWITHDEBINFO` 会把它们丢掉。选择着色器编译器（`CBN_SHADERCROSS`、PATH 中真正的 `shadercross`，或 `scripts/cbn-shadercross.sh`——把 `shadercross ... -s hlsl -d spirv -t <stage> -o <out>` 转成 `glslangValidator -D -V --target-env vulkan1.0 -e main`）。执行 `./gradlew --no-daemon --max-workers=1 -Dorg.gradle.jvmargs=-Xmx1024m -XX:MaxMetaspaceSize=512m`（前面加 `nice -n 19`；可用 `CBN_GRADLE_XMX` 与 `CBN_NICE=0` 调整）`assembleStableRelease` 或 `assembleExperimentalRelease`，附带 `-Pandroid.aapt2FromMavenOverride`（SDK 里 aarch64 的 37.0.0 `aapt2`）、`-Pabi_arm_32=false -Pabi_arm_64=true`、`-Plocalize=false`、`-Pshadercross`、`-Pversion_header_path`，稳定版/每夜版额外传 `-Poverride_version=<tag>`。写入 `local.properties` 的原生 `j` 来自 `CBN_JOBS`/`--jobs`，默认按可用内存每 2 GiB 一个并行（最多 4 个）。成功后定位 >1MB 的 APK，恢复临时修改的文件并发送通知。

## 故障排查

**NDK 里的 clang++ 报 "Permission denied"**

脚本会自动修复软链接。若仍存在，删除 `$ANDROID_HOME/ndk/28.1.13356709` 后重新运行 `./cbn.sh setup`。

**r27 的宿主工具无法执行 / 报 "Permission denied"**

r27c 提供的是静态链接的 aarch64 musl 二进制，需要运行在 Android/Termux 宿主上（不是 x86_64，也不是纯 glibc 的 chroot）。下载中断时重新运行 `./cbn.sh setup` 即可，脚本会按 SHA256 重新校验归档。想换用别的 r27c 归档，可传 `CBN_NDK_TARBALL=/path/to.tar.xz`（同时设 `CBN_NDK_SHA256=`）或 `CBN_NDK_URL=<mirror>`。


**r30 报 `CXX5304` 与 "Found corrupted package.xml"**

无害。r30 的 `package.xml` 使用 `repo/common/03` 架构，旧版 AGP 不认识；AGP 会回退读取 `source.properties`，仍能正确识别 NDK，构建正常继续。介意的话可重命名该文件——Termux 中没有其他程序读取它：

```bash
mv $ANDROID_HOME/ndk/30.0.16248370/package.xml $ANDROID_HOME/ndk/30.0.16248370/package.xml.bak
```

**Gradle 警告 compileSdk 高于 AGP 7.4.2 测试过的 33**

只有缺少 platform 33 时才会出现（例如使用旧版构建器准备过的 SDK）。运行 `./cbn.sh setup` 即可，它会安装 Google 官方 Platform 33，之后 `config` 会像上游 CBN 一样选用 33。

**着色器编译失败 / "shadercross executable not found"**

构建器默认使用 `scripts/cbn-shadercross.sh`，依赖 `setup` 安装的 `glslang`。如果缺少 `glslangValidator`，运行 `pkg install glslang`。若将来上游新增的着色器无法被该包装脚本编译，可在 Termux 上自行构建真正的 `shadercross` 并用 `CBN_SHADERCROSS=/path/to/shadercross` 指定。也可单独测试包装脚本：

```bash
./scripts/cbn-shadercross.sh ~/Cataclysm-BN/src/shaders/test_compute.hlsl -s hlsl -d spirv -t compute -o /tmp/test.spv
```

**源码更新后出现 `ld.lld: error: undefined symbol:`**

新增的 `.cpp` 没有被缓存的 CMake 配置纳入，`build.ninja` 不会编译它。构建失败后脚本会扫描日志并在两个阶段修复：阶段 1 只删除 `android/app/.cxx` 下的 `CMakeCache.txt`、`*.ninja` 和 AGP manifest（保留目标文件，通常只需重编新增文件）；阶段 2 删除整个 `.cxx`。修复过的运行日志名为 `build_android_*_autorepairN.log`，文件与终端都会带 `auto-repair` 标记（成功或失败都会记录）。设置 `AUTO_REPAIR=false` 可关闭。Ctrl+C 也按失败处理：不重试、仍然发送失败通知、日志写入 `[interrupted]` 标记，退出码 130（普通构建失败退出码为 1）。

**源码更新后出现 `ninja: error: ... missing and no known rule to make it`**

这是另一种情况：上游删除或回退了某个 `.cpp`。检出目录已无该文件，但缓存的 `build.ninja` 仍把它当作输入，ninja 在 CMake 重新配置之前就中止。同一套自动修复逻辑会在 ninja 报错指向的文件已不存在且不再被 git 跟踪时触发，并执行相同的阶段 1 / 阶段 2 清理。若文件仍被 git 跟踪但磁盘缺失，则视为检出损坏，不会自动修复。手动修复方法：

```bash
rm -rf ~/Cataclysm-BN/android/app/.cxx
```

**使用自己的 NDK 压缩包**

```bash
CBN_NDK_TARBALL=~/android-ndk-r29-aarch64.tar.xz ./cbn.sh setup --ndk r29
# 自行重新打包后校验值不匹配 → 显式清空：
CBN_NDK_TARBALL=~/my-ndk.tar.xz CBN_NDK_SHA256= ./cbn.sh setup --ndk r29
```

**Gradle 尝试下载 build-tools 或 aapt2 报错**

`setup` 会安装 aarch64 版 build-tools 37.0.0 与 platform 33。构建器注入 `buildToolsVersion`（选用 aapt2 支持 `--source-path` 的最新 build-tools），并传 `-Pandroid.aapt2FromMavenOverride`，让 Gradle 使用 SDK 自带的 aarch64 `aapt2`，避免下载 x86_64 工具。如果没有可用的 build-tools 或缺少 platform 33，重新运行 `./cbn.sh setup` 即可就地补齐，不会删除已有 SDK。

**Java 版本不对**

脚本会自动把 `JAVA_HOME` 指向 OpenJDK 17。若系统存在多个 Java，请确保 `java -version` 显示 OpenJDK 17。CBN 使用的 Gradle 7.5 支持 JDK 17。

**即使 `j=1` 仍然 OOM 或把手机拖到卡死**

`j` 只限制并行编译的任务数，真正的内存峰值来自单个 clang 进程和最后的 lld 链接：AGP 以 RelWithDebInfo 配置 CMake，NDK 又给每次编译无条件加 `-g`，而 lld 默认按 CPU 核数开线程。构建器现在会在 NDK 的 `-g` 之后追加 `-g0`，用串行链接任务池并传 `-Wl,--threads=1,--no-keep-memory`，默认以 `-O1` 编译（`CBN_OPT_LEVEL=Os` 对应上游的 `-Os`，`CBN_OPT_LEVEL=O0` 最省内存），并让 Gradle 以 `--no-daemon --max-workers=1` 加较小堆运行。想把占用压到最低可设 `CBN_JOBS=1`、`CBN_OPT_LEVEL=O0`、`CBN_GRADLE_XMX=768m`；`CBN_NICE` 默认 19，设 `CBN_NICE=0` 可关闭 nice 包装。构建前可用 `cd ~/Cataclysm-BN/android && ./gradlew --stop` 停掉遗留的 daemon。如果仍然卡死，请检查手机总内存/可用内存（`free -m`）以及卡住前最后打印的任务；检出的 `app/.cxx/RelWithDebInfo/*/arm64-v8a/compile_commands.json` 能看到真实编译参数，`~/.cbn_build_logs/build_android_*.log` 会标出失败阶段。单个 700 KB 的源文件（`game.cpp`）在 `-O2`/`-Os` 下或最后的 lld 链接，就可能超过 4–6 GB 手机的可用内存；此时只能降到 `-O0` 或换内存更大的机器构建。

**磁盘空间不足**

清理旧的构建产物与日志：`rm -rf ~/Cataclysm-BN ~/android-sdk ~/.cbn_build_logs/*`。脚本启动时会检查剩余空间并警告。

**解析最新标签时遇到 HTTP 403**

几乎都是匿名限流（每 IP 每小时 60 次）。按上文 "GitHub 令牌" 设置 `GITHUB_TOKEN`。`nightly`（Atom 源）和显式标签不走该 API。日志会打印 API 响应体（Bad credentials、API rate limit exceeded 等），便于区分认证失败与限流。

**已经有 SSH 密钥却仍走 HTTPS**

`config` 使用 `BatchMode=yes` 探测 GitHub SSH，因此不会卡在口令输入上。请先把密钥加入 agent：`ssh-add ~/.ssh/id_ed25519`，然后重新运行 `./cbn.sh config`。

## 致谢

· HomuHomu833：android-ndk-custom 的 aarch64 musl NDK r27c 构建（以及 cyb3rdr4g0n17/AndroidIDEInstaller 提供的线索），android-sdk-custom 的 aarch64 build-tools 37.0.0。
· dwvwvvwvwb：r29 镜像。
· lzhiyong：早期的 Termux 兼容 Android SDK 包及 aarch64 NDK 项目。
· Cataclysm: Bright Nights 开发团队。
· SDL_shadercross 与 glslang 项目提供的着色器工具链。

## 许可协议

本项目采用 GNU General Public License v3.0 许可，详见 LICENSE 文件。

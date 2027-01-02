#!/data/data/com.termux/files/usr/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/cbn-common.sh"

WORK_DIR="${WORK_DIR:-$HOME/Cataclysm-BN}"

YES_MODE=false
TAG=""
while [ $# -gt 0 ]; do
    case "$1" in
        --yes|-y) YES_MODE=true; shift ;;
        --ndk) shift; if [ $# -gt 0 ]; then shift; fi ;;
        --jobs|-j) shift; if [ $# -gt 0 ]; then CBN_JOBS="$1"; shift; fi ;;
        *) [ -z "$TAG" ] && TAG="$1"; shift ;;
    esac
done

[ -z "$TAG" ] && TAG="latest"

# Resolve tag aliases:
#   latest       -> newest stable release tag (vX.Y.Z) from GitHub Releases
#   nightly      -> newest dated nightly tag (YYYY-MM-DD)
#   experimental -> current main branch; built as the experimental flavor
# Any other value is used as a literal git tag.
CLONE_REF="$TAG"

if [ "$TAG" = "nightly" ]; then
    log_step "Fetching latest nightly tag..."
    command -v curl &>/dev/null || { log_error "curl is required"; exit 1; }
    command -v git &>/dev/null || { log_error "git is required"; exit 1; }

    # GitHub's Atom feed lists only the 10 newest tags (newest first), ~12 KB,
    # and is not subject to the REST API's 60 requests/hour anonymous limit.
    # Fall back to listing every ref (~85 KB, one request) if the feed is
    # unreachable or its shape changes.
    nightly_tags="$(curl -fsSL --connect-timeout 15 --max-time 60 \
        "https://github.com/${CBN_BASE_REPO}/tags.atom" 2>/dev/null \
        | grep -oE 'releases/tag/[0-9]{4}-[0-9]{2}-[0-9]{2}' \
        | sed 's#.*/##' | sort -u || true)"
    if [ -z "$nightly_tags" ]; then
        log_warn "Tag feed returned no nightly tags; falling back to git ls-remote"
        nightly_tags="$(git ls-remote --tags --refs "https://github.com/${CBN_BASE_REPO}.git" 2>/dev/null \
            | sed 's#.*refs/tags/##' | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' | sort || true)"
    fi
    TAG="$(printf '%s\n' "$nightly_tags" | tail -n1)"
    if [ -z "$TAG" ]; then
        log_error "Failed to resolve the latest nightly tag"
        exit 1
    fi
    CLONE_REF="$TAG"
    log_info "Latest nightly tag: %s" "$TAG"
elif [ "$TAG" = "experimental" ]; then
    CLONE_REF="main"
    log_info "Building the experimental flavor from branch %s" "$CLONE_REF"
elif [ "$TAG" = "latest" ]; then
    log_step "Fetching latest release tag..."
    command -v curl &>/dev/null || { log_error "curl is required"; exit 1; }
    command -v jq &>/dev/null || { log_error "jq is required"; exit 1; }

    API_URL="https://api.github.com/repos/${CBN_BASE_REPO}/releases/latest"

    resolve_github_token

    # Token is optional: public repos allow anonymous access, but rate limits differ.
    #   With token:    5000 requests/hour (per token)
    #   Without token: 60 requests/hour (per IP), and shared IPs are easily rate-limited
    curl_args=(
        -sS
        -w "\n__CODE__%{http_code}"
        --connect-timeout 15
        --max-time 60
        -H "Accept: application/vnd.github+json"
    )
    if [ -n "${GITHUB_TOKEN:-}" ]; then
        curl_args+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
        log_info "Using GITHUB_TOKEN for authentication"
    else
        log_warn "GITHUB_TOKEN is not set; falling back to anonymous requests"
        log_warn "Anonymous rate limit is only 60 requests/hour (per IP); shared IPs may be rate-limited"
        log_warn "Consider: export GITHUB_TOKEN=ghp_xxx to avoid unexpected 403s"
    fi

    if response=$(curl "${curl_args[@]}" "$API_URL" 2>&1); then
        curl_rc=0
    else
        curl_rc=$?
    fi

    # ===== Network-layer failure: curl exited non-zero, no trustworthy HTTP response =====
    if [ "$curl_rc" -ne 0 ]; then
        case "$curl_rc" in
            6) reason="$(get_txt "DNS resolution failed (bad hostname / DNS unavailable)")" ;;
            7) reason="$(get_txt "TCP connection failed (bad port / firewall / proxy unreachable)")" ;;
            28) reason="$(get_txt "Request timed out (--connect-timeout or --max-time exceeded)")" ;;
            5) reason="$(get_txt "Could not resolve proxy host")" ;;
            35) reason="$(get_txt "TLS/SSL handshake failed (certificate issue)")" ;;
            18) reason="$(get_txt "Transfer interrupted; incomplete data")" ;;
            *) reason="$(get_txt "Other network error")" ;;
        esac
        log_error "Network-layer failure (curl exit code %s): %s" "$curl_rc" "$reason"
        log_error "curl output: %s" "${response}"
        exit 1
    fi

    # ===== HTTP layer: parse status code and body =====
    http_code=$(printf '%s\n' "$response" | sed -n 's/.*__CODE__\([0-9]\{3\}\)$/\1/p')
    body=$(printf '%s' "$response" | sed 's/__CODE__[0-9]\{3\}$//')

    case "$http_code" in
        200)
            latest_tag=$(printf '%s' "$body" | jq -r '.tag_name // empty')
            if [ -z "$latest_tag" ]; then
                log_error "Failed to parse latest tag; API response: %s" "$body"
                exit 1
            fi
            TAG="$latest_tag"
            CLONE_REF="$TAG"
            log_info "Latest tag: %s" "$TAG"
            ;;
        401)
            log_error "GitHub authentication failed (HTTP 401): token is invalid, expired, or revoked"
            log_error "Response: %s" "$body"
            exit 1
            ;;
        403)
            log_error "GitHub API request denied (HTTP 403): insufficient permissions or rate limit exceeded"
            if [ -z "${GITHUB_TOKEN:-}" ]; then
                log_error "Anonymous request: likely the 60/hour limit or shared-IP rate limiting"
                log_error "Suggestion: export GITHUB_TOKEN=ghp_xxx and retry"
            else
                log_error "If rate-limited, check X-RateLimit-Remaining / Retry-After response headers"
            fi
            log_error "Response: %s" "$body"
            exit 1
            ;;
        404)
            log_error "Repository or endpoint not found (HTTP 404): check repo name or token permissions"
            log_error "Response: %s" "$body"
            exit 1
            ;;
        429)
            log_error "Rate limit exceeded (HTTP 429): retry later"
            log_error "Response: %s" "$body"
            exit 1
            ;;
        000)
            # Defensive branch: curl received no HTTP response at all.
            log_error "No HTTP response received (000): network-layer failure; no server-side details available"
            log_error "Check: connectivity / DNS / proxy / firewall / TLS certificates"
            [ -n "$body" ] && log_error "curl output: %s" "$body"
            exit 1
            ;;
        5??)
            log_error "GitHub server error (HTTP %s): retry later" "$http_code"
            log_error "Response: %s" "$body"
            exit 1
            ;;
        *)
            log_error "Unexpected status code (HTTP %s): neither an expected HTTP code nor 000" "${http_code:-empty}"
            [ -n "$body" ] && log_error "Response: %s" "$body"
            exit 1
            ;;
    esac
fi

# Clone or update repository
if [ ! -d "$WORK_DIR" ]; then
    log_info "Cloning %s (shallow)..." "$CLONE_REF"
    if github_ssh_usable "$CBN_BASE_REPO"; then
        log_info "GitHub SSH available; cloning over SSH"
        GIT_SSH_COMMAND="ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10" \
            git clone --depth 1 --branch "$CLONE_REF" \
            "git@github.com:${CBN_BASE_REPO}.git" "$WORK_DIR"
    else
        log_info "GitHub SSH unavailable; cloning over HTTPS"
        log_info "To use SSH next time: ssh-add ~/.ssh/id_ed25519"
        git clone --depth 1 --branch "$CLONE_REF" \
            "https://github.com/${CBN_BASE_REPO}.git" "$WORK_DIR"
    fi
else
    log_info "Updating to %s ..." "$CLONE_REF"
    cd "$WORK_DIR"
    if [ "$TAG" = "experimental" ]; then
        # The experimental flavor tracks the main branch, not a tag.
        if git fetch origin "+refs/heads/main:refs/remotes/origin/main" --depth 1; then
            git checkout --force -B main origin/main
        else
            log_error "Cannot fetch branch main with shallow clone."
            log_error "Please delete '%s' and re-run, or use a full clone manually." "$WORK_DIR"
            exit 1
        fi
    # Try shallow fetch of the tag itself
    elif git fetch origin "+refs/tags/$TAG:refs/tags/$TAG" --depth 1 ; then
        git checkout --force "tags/$TAG"
    # If that fails, try fetching the commit the tag points to
    elif git fetch origin "+refs/tags/$TAG^{}:refs/tags/$TAG" --depth 1 ; then
        git checkout --force "tags/$TAG"
    else
        log_error "Cannot fetch tag %s with shallow clone." "$TAG"
        log_error "Please delete '%s' and re-run, or use a full clone manually." "$WORK_DIR"
        exit 1
    fi
fi

# Configure local.properties
cd "$WORK_DIR/android" || { log_error "android directory missing"; exit 1; }
log_step "Writing local.properties ..."
# Do not write ndk.dir: AGP warns that it is deprecated. setup installs the NDK
# at $ANDROID_HOME/ndk/$NDK_VERSION; Gradle matches it via override_ndkVersion.
# Cataclysm-BN's build.gradle.kts also expects override_compileSdkVersion in
# local.properties (it defaults to 33 upstream, which newer SDKs do not ship).
if [ ! -f "$ANDROID_NDK_HOME/ndk-build" ]; then
    log_warn "NDK not found at %s" "$ANDROID_NDK_HOME"
    log_warn "Run './cbn.sh setup' first, otherwise Gradle will try to download it"
fi
log_info "Using NDK %s (%s)" "$CBN_NDK" "$NDK_VERSION"

# Parallelism for the native build. Cataclysm-BN's build.gradle.kts reads `j`
# from local.properties first, so this value overrides both its
# gradle.properties default and -Pj. Unless CBN_JOBS/--jobs is given, scale
# with currently available RAM instead of CPU count: one job per 2 GiB, at
# most 4 (and at most nproc), minimum 1. Phones usually cannot afford one
# clang per core.
if [ -z "${CBN_JOBS:-}" ]; then
    CBN_JOBS=$(default_build_jobs)
fi
case "$CBN_JOBS" in
    ''|*[!0-9]*) log_error "Invalid jobs value: %s (expected a positive integer)" "$CBN_JOBS"; exit 1 ;;
esac
[ "$CBN_JOBS" -lt 1 ] && CBN_JOBS=1
log_info "Native build parallelism: %s job(s) (override with CBN_JOBS=... or --jobs N)" "$CBN_JOBS"

cat > local.properties <<EOF
j=$CBN_JOBS
sdk.dir=$ANDROID_HOME
override_ndkVersion=$NDK_VERSION
override_compileSdkVersion=$(find_platform_version)
EOF

# Persist the resolved tag so cbn-patch.sh can pick it up
mkdir -p "$(dirname "$HOME/.config/cbn-termux-builder/last_tag")"
echo "$TAG" > "$HOME/.config/cbn-termux-builder/last_tag"

log_info "Project configuration complete!"

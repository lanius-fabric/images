#!/bin/sh
# build.sh [IMAGE]  assembles and pushes the Muse Glimmer 1.5 image; needs crane and gh
# gh needs the write:packages scope: gh auth refresh -s write:packages
set -eu

# vLLM's own Muse Glimmer 1.5 build (tag muse-glimmer-15, 2026-12-21), amd64.
# By digest, because the tag moves. Same base as the Dockerfile; change both together.
BASE=vllm/vllm-openai@sha256:e760a86e1dff59a3d62292d82cc288d695aa5841789623a5ceee746b68649385
# Same pin as the Dockerfile; change both together.
CADDY_VERSION=2.11.9
# GitHub release digest of the linux_amd64 tarball, 2026-12-19.
CADDY_SHA256=5b8cb7faf8726a2028ad96a66e54e6e81e8f361bc6175e5d22bbd997cc5177fb
# Lanius GPU machines are x86.
PLATFORM=linux/amd64
# Links the package to this repo on GitHub.
SOURCE=https://github.com/lanius-fabric/images
IMAGE="${1:-ghcr.io/lanius-fabric/vllm-serve-muse-glimmer:0.1}"

HERE=$(cd "$(dirname "$0")" && pwd)
HELPERS="$HERE/../vllm-serve"
# The label names the commit the image was built from; uncommitted
# changes would make it lie.
[ -z "$(git -C "$HERE" status --porcelain)" ] || { echo "build.sh: commit your changes first" >&2; exit 2; }
REVISION=$(git -C "$HERE" rev-parse HEAD)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

BIN="$WORK/root/usr/local/bin"
mkdir -p "$BIN"
curl -fsSL -o "$WORK/caddy.tar.gz" \
  "https://github.com/caddyserver/caddy/releases/download/v$CADDY_VERSION/caddy_${CADDY_VERSION}_linux_amd64.tar.gz"
echo "$CADDY_SHA256  $WORK/caddy.tar.gz" | shasum -a 256 -c -
tar -xzf "$WORK/caddy.tar.gz" -C "$BIN" caddy
cp "$HELPERS/lanius-serve" "$HERE/lanius-muse-glimmer" "$BIN/"
chmod 0755 "$BIN/caddy" "$BIN/lanius-serve" "$BIN/lanius-muse-glimmer"
LIB="$WORK/root/usr/local/lib/lanius"
mkdir -p "$LIB"
cp "$HELPERS/lanius_guard.py" "$LIB/"
chmod 0755 "$LIB"
chmod 0644 "$LIB/lanius_guard.py"
# Listed one by one, so existing base directories keep their metadata;
# usr/local/lib/lanius is new and gets its own entry.
COPYFILE_DISABLE=1 tar --no-recursion --no-xattrs --no-mac-metadata --uid 0 --gid 0 --uname root --gname root \
  -C "$WORK/root" -cf "$WORK/overlay.tar" \
  usr/local/bin/caddy usr/local/bin/lanius-serve usr/local/bin/lanius-muse-glimmer \
  usr/local/lib/lanius usr/local/lib/lanius/lanius_guard.py
tar -tvf "$WORK/overlay.tar"

# The token stays in the temp dir, removed on exit.
export DOCKER_CONFIG="$WORK/auth"
mkdir -p "$DOCKER_CONFIG"
# In GitHub Actions the workflow token cannot read /user; GITHUB_ACTOR names the login.
printf '%s' "${GH_TOKEN:-$(gh auth token)}" | crane auth login ghcr.io -u "${GITHUB_ACTOR:-$(gh api user --jq .login)}" --password-stdin

# Blobs stream registry to registry; little disk is used.
crane append --platform "$PLATFORM" -b "$BASE" -f "$WORK/overlay.tar" -t "$IMAGE"
# Same env and labels as the Dockerfile; they replace vLLM's own labels.
crane mutate --platform "$PLATFORM" --entrypoint=/usr/local/bin/lanius-muse-glimmer \
  --env VLLM_NO_USAGE_STATS=1 \
  --label "org.opencontainers.image.source=$SOURCE" \
  --label "org.opencontainers.image.url=$SOURCE" \
  --label "org.opencontainers.image.version=${IMAGE##*:}" \
  --label "org.opencontainers.image.revision=$REVISION" \
  --label "org.opencontainers.image.licenses=MIT" \
  -t "$IMAGE" "$IMAGE"

# A leftover base Cmd would become an argument of the helper.
crane config --platform "$PLATFORM" "$IMAGE" | python3 -c '
import json, sys
image = json.load(sys.stdin)
config = image["config"]
print("arch", image["architecture"], "entrypoint", config.get("Entrypoint"), "cmd", config.get("Cmd"))
ok = (image["architecture"] == "amd64" and config.get("Entrypoint") == ["/usr/local/bin/lanius-muse-glimmer"]
      and not config.get("Cmd") and "VLLM_NO_USAGE_STATS=1" in config.get("Env", [])
      and any(e.startswith("CUDA_VERSION=") for e in config.get("Env", [])))
sys.exit(0 if ok else "image config is wrong; do not launch it")
'
echo "pushed $IMAGE (private until made public in the package settings; public cannot be undone)"

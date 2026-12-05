#!/bin/sh
# build.sh [IMAGE]  assembles and pushes the image; needs crane and gh
# gh needs the write:packages scope: gh auth refresh -s write:packages
set -eu

# Same base as the Dockerfile; change both together.
BASE=vllm/vllm-openai:qwen4@sha256:63a160daa7b2c7eac713d2097c6d84d52d4ccf9a935788acdd610a563d39d286
# Same pin as the Dockerfile; change both together.
CLOUDFLARED_VERSION=2026.11.2
# From the GitHub release of that version, 2026-11-26.
CLOUDFLARED_SHA256=56f13335143ec0e22772963290683a84a04114a35ec64cbc794a4d39ff9bb8cf
# Lanius GPU machines are x86.
PLATFORM=linux/amd64
# Links the package to this repo on GitHub.
SOURCE=https://github.com/lanius-fabric/images
IMAGE="${1:-ghcr.io/lanius-fabric/vllm-serve:0.2}"

HERE=$(cd "$(dirname "$0")" && pwd)
# The label names the commit the image was built from; uncommitted
# changes would make it lie.
[ -z "$(git -C "$HERE" status --porcelain)" ] || { echo "build.sh: commit your changes first" >&2; exit 2; }
REVISION=$(git -C "$HERE" rev-parse HEAD)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

BIN="$WORK/root/usr/local/bin"
mkdir -p "$BIN"
curl -fsSL -o "$BIN/cloudflared" \
  "https://github.com/cloudflare/cloudflared/releases/download/$CLOUDFLARED_VERSION/cloudflared-linux-amd64"
echo "$CLOUDFLARED_SHA256  $BIN/cloudflared" | shasum -a 256 -c -
cp "$HERE/lanius-serve" "$HERE/lanius-stream-probe" "$BIN/"
chmod 0755 "$BIN/cloudflared" "$BIN/lanius-serve" "$BIN/lanius-stream-probe"
LIB="$WORK/root/usr/local/lib/lanius"
mkdir -p "$LIB"
cp "$HERE/lanius_guard.py" "$LIB/"
chmod 0755 "$LIB"
chmod 0644 "$LIB/lanius_guard.py"
# Listed one by one, so existing base directories keep their metadata;
# usr/local/lib/lanius is new and gets its own entry.
COPYFILE_DISABLE=1 tar --no-recursion --no-xattrs --no-mac-metadata --uid 0 --gid 0 --uname root --gname root \
  -C "$WORK/root" -cf "$WORK/overlay.tar" \
  usr/local/bin/cloudflared usr/local/bin/lanius-serve usr/local/bin/lanius-stream-probe \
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
crane mutate --platform "$PLATFORM" --entrypoint=/usr/local/bin/lanius-serve \
  --env VLLM_NO_USAGE_STATS=1 \
  --label "org.opencontainers.image.source=$SOURCE" \
  --label "org.opencontainers.image.url=$SOURCE" \
  --label "org.opencontainers.image.version=${IMAGE##*:}" \
  --label "org.opencontainers.image.revision=$REVISION" \
  --label "org.opencontainers.image.licenses=MIT" \
  -t "$IMAGE" "$IMAGE"

# A leftover base Cmd would become lanius-serve's model argument.
crane config --platform "$PLATFORM" "$IMAGE" | python3 -c '
import json, sys
image = json.load(sys.stdin)
config = image["config"]
print("arch", image["architecture"], "entrypoint", config.get("Entrypoint"), "cmd", config.get("Cmd"))
ok = (image["architecture"] == "amd64" and config.get("Entrypoint") == ["/usr/local/bin/lanius-serve"]
      and not config.get("Cmd") and "VLLM_NO_USAGE_STATS=1" in config.get("Env", []))
sys.exit(0 if ok else "image config is wrong; do not launch it")
'
echo "pushed $IMAGE (private until made public in the package settings; public cannot be undone)"

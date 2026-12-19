#!/bin/sh
# build.sh [IMAGE]  assembles and pushes the Mistral 5 image; needs crane, gh and git
# gh needs the write:packages scope: gh auth refresh -s write:packages
#
# Upstream vLLM cannot serve Mistral 5 yet. Mistral's fork changes only
# Python files, so the image is vLLM's nightly at the fork's base commit
# plus one layer: the fork's changed files, mistral_common 2.0.0rc1 and
# the Lanius helpers from ../vllm-serve.
set -eu

# vLLM nightly at 5443de9e, the upstream commit the fork is based on. By
# digest, because nightly tags get pruned.
BASE=vllm/vllm-openai@sha256:8a376df9b113c25d051026706c235a1f1ed68a25336945b176cb1b8bf1e039fc
BASE_COMMIT=5443de9e975463966b139b7d0432f074b3f0cfc2
UPSTREAM_REPO=https://github.com/vllm-project/vllm.git
# mistral/Mistral5-NemoChonk-Preview@16916ca plus its PR #7, which serves
# Nano on SM12x (RTX PRO 6000) through the Hopper paths. The PR head is in
# a contributor's fork, so it is pinned by commit, not by branch.
FORK_REPO=https://github.com/GaetanLepage/Mistral5-NemoChonk-Preview.git
FORK_COMMIT=961a33537c7d7a41c9e11303f4cc7f331a185ec7
# The fork requires mistral_common >= 2.0.0rc1; the base has 1.x.
MISTRAL_COMMON_URL=https://files.pythonhosted.org/packages/41/6d/76733c51da0c8a500041c6b8b1dfa68c79cbec67246db08297d539b6cbed/mistral_common-2.0.0rc1-py3-none-any.whl
MISTRAL_COMMON_SHA256=84121c13c9458ab14a269df717583ebf7da3266c8409d0154efb6aaf2d89e634
# The base's metadata directory; it must go, or two versions are installed.
OLD_MISTRAL_COMMON_DIST_INFO=mistral_common-1.13.1.dist-info
# The base installs packages into the system Python 3.14.
SITE=usr/local/lib/python3.14/dist-packages
PYC_TAG=cpython-314
# Same pin as ../vllm-serve; change all of them together.
CLOUDFLARED_VERSION=2026.11.2
CLOUDFLARED_SHA256=56f13335143ec0e22772963290683a84a04114a35ec64cbc794a4d39ff9bb8cf
# Lanius GPU machines are x86.
PLATFORM=linux/amd64
# Links the package to this repo on GitHub.
SOURCE=https://github.com/lanius-fabric/images
IMAGE="${1:-ghcr.io/lanius-fabric/vllm-serve-mistral5:0.1}"

HERE=$(cd "$(dirname "$0")" && pwd)
HELPERS="$HERE/../vllm-serve"
# The label names the commit the image was built from; uncommitted
# changes would make it lie.
[ -z "$(git -C "$HERE" status --porcelain)" ] || { echo "build.sh: commit your changes first" >&2; exit 2; }
REVISION=$(git -C "$HERE" rev-parse HEAD)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
ROOT="$WORK/root"

# --- The fork's changed files -------------------------------------------
SRC="$WORK/src"
git init -q "$SRC"
git -C "$SRC" fetch -q --depth 1 "$UPSTREAM_REPO" "$BASE_COMMIT"
git -C "$SRC" fetch -q --depth 1 "$FORK_REPO" "$FORK_COMMIT"
git -C "$SRC" diff --no-renames --name-status "$BASE_COMMIT" "$FORK_COMMIT" -- vllm/ > "$WORK/changes"
# A layer adds and replaces files; a deleted file would need a whiteout
# this script does not write.
if grep -v '^[AM]	' "$WORK/changes"; then
  echo "build.sh: the fork deletes or renames files under vllm/; handle them first" >&2; exit 1
fi
cut -f2 "$WORK/changes" > "$WORK/files"
echo "fork: $(grep -c '^A' "$WORK/changes") files added, $(grep -c '^M' "$WORK/changes") replaced"
mkdir -p "$ROOT/$SITE"
git -C "$SRC" archive "$FORK_COMMIT" $(cat "$WORK/files") | tar -x -C "$ROOT/$SITE"
# The base ships compiled bytecode. Remove it for every replaced module, so
# Python cannot run the old code whatever its pyc invalidation mode is.
grep '^M	.*\.py$' "$WORK/changes" | cut -f2 | while read -r f; do
  d=$(dirname "$f")
  m=$(basename "$f" .py)
  mkdir -p "$ROOT/$SITE/$d/__pycache__"
  : > "$ROOT/$SITE/$d/__pycache__/.wh.$m.$PYC_TAG.pyc"
done

# --- mistral_common 2.0.0rc1 --------------------------------------------
curl -fsSL -o "$WORK/mistral_common.whl" "$MISTRAL_COMMON_URL"
echo "$MISTRAL_COMMON_SHA256  $WORK/mistral_common.whl" | shasum -a 256 -c -
unzip -q "$WORK/mistral_common.whl" -d "$ROOT/$SITE"
# Opaque: hides every file of the old package, including its bytecode.
: > "$ROOT/$SITE/mistral_common/.wh..wh..opq"
: > "$ROOT/$SITE/.wh.$OLD_MISTRAL_COMMON_DIST_INFO"

# --- Lanius helpers, as in ../vllm-serve --------------------------------
BIN="$ROOT/usr/local/bin"
mkdir -p "$BIN"
curl -fsSL -o "$BIN/cloudflared" \
  "https://github.com/cloudflare/cloudflared/releases/download/$CLOUDFLARED_VERSION/cloudflared-linux-amd64"
echo "$CLOUDFLARED_SHA256  $BIN/cloudflared" | shasum -a 256 -c -
cp "$HELPERS/lanius-serve" "$HELPERS/lanius-stream-probe" "$BIN/"
LIB="$ROOT/usr/local/lib/lanius"
mkdir -p "$LIB"
cp "$HELPERS/lanius_guard.py" "$LIB/"

find "$ROOT" -type d -exec chmod 0755 {} +
find "$ROOT" -type f -exec chmod 0644 {} +
chmod 0755 "$BIN/cloudflared" "$BIN/lanius-serve" "$BIN/lanius-stream-probe"

# Entries are listed one by one, so base directories above the overlay keep
# their metadata; everything below dist-packages is replaced or new.
(cd "$ROOT" && {
  echo usr/local/bin/cloudflared
  echo usr/local/bin/lanius-serve
  echo usr/local/bin/lanius-stream-probe
  echo usr/local/lib/lanius
  echo usr/local/lib/lanius/lanius_guard.py
  find "$SITE" -mindepth 1 | sort
}) > "$WORK/entries"
COPYFILE_DISABLE=1 tar --no-recursion --no-xattrs --no-mac-metadata --uid 0 --gid 0 --uname root --gname root \
  -C "$ROOT" -cf "$WORK/overlay.tar" -T "$WORK/entries"
echo "overlay: $(wc -l < "$WORK/entries" | tr -d ' ') entries, $(du -h "$WORK/overlay.tar" | cut -f1)"
grep -E '\.wh\.' "$WORK/entries" | grep -v '__pycache__' || true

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
  --label "com.lanius-fabric.vllm-fork=$FORK_REPO@$FORK_COMMIT" \
  -t "$IMAGE" "$IMAGE"

# A leftover base Cmd would become lanius-serve's model argument.
crane config --platform "$PLATFORM" "$IMAGE" | python3 -c '
import json, sys
image = json.load(sys.stdin)
config = image["config"]
env = config.get("Env", [])
print("arch", image["architecture"], "entrypoint", config.get("Entrypoint"), "cmd", config.get("Cmd"))
ok = (image["architecture"] == "amd64" and config.get("Entrypoint") == ["/usr/local/bin/lanius-serve"]
      and not config.get("Cmd") and "VLLM_NO_USAGE_STATS=1" in env
      and any(e.startswith("CUDA_VERSION=") for e in env))
sys.exit(0 if ok else "image config is wrong; do not launch it")
'
echo "pushed $IMAGE (private until made public in the package settings; public cannot be undone)"

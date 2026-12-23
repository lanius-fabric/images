#!/bin/sh
# build.sh [IMAGE]  assembles and pushes the LoRA training image; needs crane, uv and gh
# gh needs the write:packages scope: gh auth refresh -s write:packages
set -eu

# Same base as the Dockerfile and lock.sh; change all three together.
BASE=pytorch/pytorch:2.14.1-cuda13.0-cudnn9-runtime@sha256:3c0b174a1339193a5bcc4b37d737c9f5ca3c4782a2293d3888e4271367eddf44
# The base's Python; wheels are picked for it.
PY=3.12
# Lanius GPU machines are x86.
PLATFORM=linux/amd64
# Links the package to this repo on GitHub.
SOURCE=https://github.com/lanius-fabric/images
IMAGE="${1:-ghcr.io/lanius-fabric/lora-train:0.1}"

case "$IMAGE" in
  *@*) echo "build.sh: IMAGE must be a tagged ref, not a digest: $IMAGE" >&2; exit 2 ;;
  */*:*) ;;
  *) echo "build.sh: IMAGE must include an explicit tag (repo:tag): $IMAGE" >&2; exit 2 ;;
esac
REPO="${IMAGE%:*}"
TAG="${IMAGE##*:}"
[ -n "$TAG" ] || { echo "build.sh: IMAGE tag must not be empty: $IMAGE" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
# The label names the commit the image was built from; uncommitted
# changes would make it lie.
[ -z "$(git -C "$HERE" status --porcelain)" ] || { echo "build.sh: commit your changes first" >&2; exit 2; }
REVISION=$(git -C "$HERE" rev-parse HEAD)
STAGE_REF="${REPO}:staging-${REVISION}-$$"
STAGE_PUSHED=
TAG_PROMOTED=
WORK=$(mktemp -d)
cleanup() {
  if [ -n "$STAGE_PUSHED" ] && [ -z "$TAG_PROMOTED" ]; then
    crane delete "$STAGE_REF" >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# Linux wheels, fetched by hash; nothing is compiled here.
uv pip install -q --target "$WORK/root/opt/lanius/python" \
  --python-platform x86_64-manylinux_2_28 --python-version "$PY" \
  --only-binary :all: --no-deps --require-hashes -r "$HERE/requirements.txt"
# Their shebangs name this host's Python.
rm -rf "$WORK/root/opt/lanius/python/bin"
BIN="$WORK/root/usr/local/bin"
mkdir -p "$BIN"
cp "$HERE/lanius-train" "$BIN/"
chmod 0755 "$BIN/lanius-train"
chmod -R a-s,u=rwX,go=rX "$WORK/root/opt/lanius"
# opt/lanius is new and goes in whole; usr/local/bin keeps the
# base's metadata because only the file is listed.
COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata --uid 0 --gid 0 --uname root --gname root \
  -C "$WORK/root" -cf "$WORK/overlay.tar" usr/local/bin/lanius-train opt/lanius
tar -tvf "$WORK/overlay.tar" | head -5
echo "overlay: $(tar -tf "$WORK/overlay.tar" | wc -l | tr -d ' ') entries, $(du -h "$WORK/overlay.tar" | cut -f1)"

# The token stays in the temp dir, removed on exit.
export DOCKER_CONFIG="$WORK/auth"
mkdir -p "$DOCKER_CONFIG"
# In GitHub Actions the workflow token cannot read /user; GITHUB_ACTOR names the login.
printf '%s' "${GH_TOKEN:-$(gh auth token)}" | crane auth login ghcr.io -u "${GITHUB_ACTOR:-$(gh api user --jq .login)}" --password-stdin

# Refuse to silently overwrite an existing tag (e.g. a published release).
if crane digest --platform "$PLATFORM" "$IMAGE" >/dev/null 2>&1; then
  if [ "${LANIUS_ALLOW_OVERWRITE:-0}" != "1" ]; then
    echo "build.sh: $IMAGE already exists; bump the tag or set LANIUS_ALLOW_OVERWRITE=1" >&2
    exit 2
  fi
fi

# Stage and validate before attaching the target tag so $IMAGE never
# points at an unmutated or broken manifest.
crane append --platform "$PLATFORM" -b "$BASE" -f "$WORK/overlay.tar" -t "$STAGE_REF" >/dev/null
STAGE_PUSHED=1
# Same env and labels as the Dockerfile. The base's Cmd (bash) would
# become lanius-train's argument, so it is cleared.
crane mutate --platform "$PLATFORM" --entrypoint=/usr/local/bin/lanius-train --cmd= \
  --env PYTHONPATH=/opt/lanius/python \
  --env HF_HUB_DISABLE_TELEMETRY=1 \
  --env "LANIUS_TRAIN_VERSION=$TAG" \
  --label "org.opencontainers.image.source=$SOURCE" \
  --label "org.opencontainers.image.url=$SOURCE" \
  --label "org.opencontainers.image.version=$TAG" \
  --label "org.opencontainers.image.revision=$REVISION" \
  --label "org.opencontainers.image.licenses=MIT" \
  -t "$STAGE_REF" "$STAGE_REF" >/dev/null
FINAL_DIGEST=$(crane digest --platform "$PLATFORM" "$STAGE_REF")
case "$FINAL_DIGEST" in
  sha256:*) ;;
  *) echo "build.sh: unexpected digest from crane digest: $FINAL_DIGEST" >&2; exit 1 ;;
esac
FINAL_REF="${REPO}@${FINAL_DIGEST}"

crane config --platform "$PLATFORM" "$FINAL_REF" | python3 - "$TAG" <<'PY'
import json, sys
tag = sys.argv[1]
image = json.load(sys.stdin)
config = image["config"]
print("arch", image["architecture"], "entrypoint", config.get("Entrypoint"), "cmd", config.get("Cmd"))
env = config.get("Env", [])
ok = (image["architecture"] == "amd64" and config.get("Entrypoint") == ["/usr/local/bin/lanius-train"]
      and not any(config.get("Cmd") or []) and "PYTHONPATH=/opt/lanius/python" in env
      and "HF_HUB_DISABLE_TELEMETRY=1" in env
      and f"LANIUS_TRAIN_VERSION={tag}" in env)
sys.exit(0 if ok else "image config is wrong; do not launch it")
PY

# Do not delete $STAGE_REF after tagging: OCI deletes act on the shared digest.
TAG_PROMOTED=1
crane tag "$FINAL_REF" "$TAG"
echo "pushed $IMAGE (staging tag $STAGE_REF points to the same digest; private until made public)"

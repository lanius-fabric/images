# syntax=docker/dockerfile:1
# Describes the image; build.sh assembles the same layer with crane.
# Change both together.

# Mistral's vLLM fork (16916ca) plus its PR #7, which serves Nano on SM12x.
# The fork changes only Python files, so they go over the upstream build.
FROM alpine/git:v2.52.0 AS fork
ARG BASE_COMMIT=5443de9e975463966b139b7d0432f074b3f0cfc2
ARG FORK_REPO=https://github.com/GaetanLepage/Mistral5-NemoChonk-Preview.git
ARG FORK_COMMIT=961a33537c7d7a41c9e11303f4cc7f331a185ec7
WORKDIR /src
RUN git init -q . \
 && git fetch -q --depth 1 https://github.com/vllm-project/vllm.git "$BASE_COMMIT" \
 && git fetch -q --depth 1 "$FORK_REPO" "$FORK_COMMIT" \
 && ! git diff --no-renames --name-status "$BASE_COMMIT" "$FORK_COMMIT" -- vllm/ | grep -v '^[AM]' \
 && mkdir /overlay \
 && git diff --no-renames --name-only "$BASE_COMMIT" "$FORK_COMMIT" -- vllm/ \
    | xargs git archive "$FORK_COMMIT" | tar -x -C /overlay \
 && git diff --no-renames --name-only --diff-filter=M "$BASE_COMMIT" "$FORK_COMMIT" -- 'vllm/*.py' \
    | sed -E 's#(.*)/([^/]*)\.py$#\1/__pycache__/\2.cpython-314.pyc#' > /overlay/stale-pyc

# vLLM nightly at 5443de9e, the fork's upstream base; by digest, because
# nightly tags get pruned.
FROM vllm/vllm-openai@sha256:8a376df9b113c25d051026706c235a1f1ed68a25336945b176cb1b8bf1e039fc

COPY --from=fork /overlay/vllm /usr/local/lib/python3.14/dist-packages/vllm
COPY --from=fork /overlay/stale-pyc /tmp/stale-pyc
# The base ships bytecode; remove it for every replaced module, so Python
# cannot run the old code. The fork needs mistral_common >= 2.0.0rc1.
RUN cd /usr/local/lib/python3.14/dist-packages \
 && xargs rm -f < /tmp/stale-pyc && rm /tmp/stale-pyc \
 && uv pip install --system --no-deps \
    'mistral_common @ https://files.pythonhosted.org/packages/41/6d/76733c51da0c8a500041c6b8b1dfa68c79cbec67246db08297d539b6cbed/mistral_common-2.0.0rc1-py3-none-any.whl#sha256=84121c13c9458ab14a269df717583ebf7da3266c8409d0154efb6aaf2d89e634'

# Newest release on 2026-11-24; amd64 binary, checksum from its GitHub release.
ARG CLOUDFLARED_VERSION=2026.11.2
ADD --chmod=0755 --checksum=sha256:56f13335143ec0e22772963290683a84a04114a35ec64cbc794a4d39ff9bb8cf \
    https://github.com/cloudflare/cloudflared/releases/download/${CLOUDFLARED_VERSION}/cloudflared-linux-amd64 \
    /usr/local/bin/cloudflared

# The helpers are shared with vllm-serve; build with the repo root as context:
#   docker build -f vllm-serve-mistral5/Dockerfile .
COPY --chmod=0755 vllm-serve/lanius-serve vllm-serve/lanius-stream-probe /usr/local/bin/
# On PYTHONPATH only for vLLM, set by lanius-serve.
COPY --chmod=0644 vllm-serve/lanius_guard.py /usr/local/lib/lanius/

# vLLM sends anonymous usage data by default; customer jobs should not.
ENV VLLM_NO_USAGE_STATS=1

# Replaces vLLM's own version, URL and revision labels, which would
# otherwise describe this image as a vLLM release.
ARG VERSION=0.1
ARG REVISION=unknown
LABEL org.opencontainers.image.source=https://github.com/lanius-fabric/images \
      org.opencontainers.image.url=https://github.com/lanius-fabric/images \
      org.opencontainers.image.version=${VERSION} \
      org.opencontainers.image.revision=${REVISION} \
      org.opencontainers.image.licenses=MIT \
      com.lanius-fabric.vllm-fork=https://github.com/GaetanLepage/Mistral5-NemoChonk-Preview.git@961a33537c7d7a41c9e11303f4cc7f331a185ec7

# A Lanius startup script replaces this; command mode passes MODEL and flags as arguments.
ENTRYPOINT ["/usr/local/bin/lanius-serve"]

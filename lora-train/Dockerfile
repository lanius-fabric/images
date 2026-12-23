# syntax=docker/dockerfile:1
# Describes the image; build.sh assembles the same layer with crane.
# Change both together.

# PyTorch on CUDA 13.0, the CUDA of the vLLM images that run on Lanius.
# Same base as build.sh and lock.sh; change all three together.
FROM pytorch/pytorch:2.14.1-cuda13.0-cudnn9-runtime@sha256:3c0b174a1339193a5bcc4b37d737c9f5ca3c4782a2293d3888e4271367eddf44

# Pinned by lock.sh: only what the base lacks, outside the base's own
# packages, so nothing of PyTorch's stack is replaced.
COPY lora-train/requirements.txt /tmp/lanius-requirements.txt
RUN uv pip install --target /opt/lanius/python --only-binary :all: --no-deps --require-hashes \
      -r /tmp/lanius-requirements.txt \
 && rm -rf /opt/lanius/python/bin /tmp/lanius-requirements.txt

COPY --chmod=0755 lora-train/lanius-train /usr/local/bin/

# Shadows the base's older click; everything else is new.
ENV PYTHONPATH=/opt/lanius/python
# Hugging Face libraries send usage data by default; customer jobs should not.
ENV HF_HUB_DISABLE_TELEMETRY=1

ARG VERSION=0.1
ARG REVISION=unknown
ENV LANIUS_TRAIN_VERSION=${VERSION}
LABEL org.opencontainers.image.source=https://github.com/lanius-fabric/images \
      org.opencontainers.image.url=https://github.com/lanius-fabric/images \
      org.opencontainers.image.version=${VERSION} \
      org.opencontainers.image.revision=${REVISION} \
      org.opencontainers.image.licenses=MIT

# A Lanius startup script replaces this; command mode passes flags as arguments.
ENTRYPOINT ["/usr/local/bin/lanius-train"]
CMD []

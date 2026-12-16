# Linux x64 with everything roc-qt needs: GCC, CMake, Qt 6.8.3 and Roc 0.1.0.
#
#     docker build -t roc-qt-dev .devcontainer
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

# Fonts: without any, text has no size in the UI tests. The GL headers: Qt's
# CMake files ask for them.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        ca-certificates curl git rsync \
        g++ cmake ninja-build libgl-dev libegl-dev \
        fontconfig fonts-dejavu-core \
 && rm -rf /var/lib/apt/lists/*

# The same Qt as on Windows, from conda-forge. Debian's has no Fluent style.
ARG MICROMAMBA_VERSION=2.10.0-0
ARG MICROMAMBA_SHA256=701f39c06f8e6a670a0e186c8479b9e5c0502a2f0cda6cef65d83bdd2875e8bd
COPY qt.lock /tmp/qt.lock
RUN curl -fsSL -o /tmp/micromamba "https://github.com/mamba-org/micromamba-releases/releases/download/${MICROMAMBA_VERSION}/micromamba-linux-64" \
 && echo "${MICROMAMBA_SHA256}  /tmp/micromamba" | sha256sum -c - \
 && chmod +x /tmp/micromamba \
 && MAMBA_ROOT_PREFIX=/tmp/mamba /tmp/micromamba create --yes --always-copy --prefix /opt/qt --file /tmp/qt.lock \
 && rm -rf /tmp/micromamba /tmp/mamba /tmp/qt.lock

ARG ROC_VERSION=0.1.0
ARG ROC_SHA256=40f3e43f762dbf18597201739a6f645badcd05edbf9ea353805c5453a9336cfd
RUN curl -fsSL -o /tmp/roc.tar.gz "https://github.com/roc-lang/roc/releases/download/${ROC_VERSION}/roc-linux_x86_64-${ROC_VERSION}.tar.gz" \
 && echo "${ROC_SHA256}  /tmp/roc.tar.gz" | sha256sum -c - \
 && mkdir /opt/roc \
 && tar -xzf /tmp/roc.tar.gz -C /opt/roc --strip-components=1 --no-same-owner \
 && rm /tmp/roc.tar.gz

# The source goes into a volume here, not into a folder shared with Windows;
# get-source.sh fills it. A new volume copies its owner from this folder.
RUN useradd --create-home --shell /bin/bash dev \
 && mkdir -p /workspaces/roc-qt \
 && chown dev:dev /workspaces /workspaces/roc-qt
USER dev
ENV PATH="/workspaces/roc-qt/.devcontainer:/opt/roc:${PATH}" LANG=C.UTF-8 ROC_QT_PREFIX=/opt/qt
WORKDIR /workspaces/roc-qt

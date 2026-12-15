# Linux x64 with everything roc-qt needs: GCC, CMake, Qt 6.8.2 and Roc 0.1.0.
#
#     docker build -t roc-qt-dev .devcontainer
#
# Debian 13, because its own Qt is 6.8, like the one used on Windows.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

# Fonts: without any, text has no size in the UI tests. xcb-cursor: for showing a
# window, which nothing here does by itself.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        ca-certificates curl git rsync \
        g++ cmake ninja-build \
        'qt6-base-dev=6.8.2*' 'qt6-base-private-dev=6.8.2*' \
        'qt6-declarative-dev=6.8.2*' 'qt6-declarative-dev-tools=6.8.2*' \
        'libqt6sql6-sqlite=6.8.2*' \
        qml6-module-qtquick-controls qml6-module-qtquick-layouts \
        qml6-module-qtquick-dialogs qml6-module-qtquick-effects \
        fontconfig fonts-dejavu-core libxcb-cursor0 \
 && rm -rf /var/lib/apt/lists/*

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
ENV PATH="/workspaces/roc-qt/.devcontainer:/opt/roc:${PATH}" LANG=C.UTF-8
WORKDIR /workspaces/roc-qt

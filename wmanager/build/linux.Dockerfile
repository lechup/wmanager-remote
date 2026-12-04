# wmanager remote: the image the Linux build runs in (trial 1, the fork's build). Everything pinned: the base by its
# digest, Rust and Flutter by their checksums, vcpkg by its commit, the bridge's tools by their versions; the versions
# are RustDesk 1.5.3's (its removed .github/workflows/flutter-build.yml and bridge.yml). Ubuntu 22.04: its glibc
# (2.35) runs on Ubuntu 22.04 and later and Debian 12 and later, the Linux computers wmanager starts with.
# The context is the source's root (vcpkg's manifest and overlay ports, the Flutter patch come from it).
FROM ubuntu:22.04@sha256:b000e69a50ff940390233025e7a337fb8469b509e2334fa4d018ac30f3e18cdb

ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8
RUN apt-get update && apt-get install -y --no-install-recommends \
        autoconf automake bison build-essential ca-certificates clang cmake curl file flex g++ gcc git \
        libasound2-dev libayatana-appindicator3-dev libclang-dev libgstreamer-plugins-base1.0-dev \
        libgstreamer1.0-dev libgtk-3-dev libpulse-dev libssl-dev libtool libva-dev libxcb-randr0-dev \
        libxcb-shape0-dev libxcb-xfixes0-dev libxdo-dev libxfixes-dev llvm-dev make nasm ninja-build patch perl \
        pkg-config python3 tar unzip wget xz-utils zip \
    && (apt-get remove -y libopus-dev || true) \
    && rm -rf /var/lib/apt/lists/*

# Rust 1.75.0, RustDesk's (newer ones break its sciter build; the Flutter one keeps it)
ARG RUST=rust-1.75.0-x86_64-unknown-linux-gnu
ARG RUST_SHA256=473978b6f8ff216389f9e89315211c6b683cf95a966196e7914b46e8cf0d74f6
RUN curl -fsSLo /tmp/rust.tar.gz "https://static.rust-lang.org/dist/$RUST.tar.gz" \
    && echo "$RUST_SHA256  /tmp/rust.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/rust.tar.gz -C /tmp && /tmp/$RUST/install.sh --without=rust-docs > /dev/null \
    && rm -rf /tmp/rust.tar.gz /tmp/$RUST
ENV CARGO_HOME=/opt/cargo PATH=/opt/cargo/bin:$PATH
RUN cargo install --locked cargo-expand --version 1.0.95 \
    && cargo install --locked flutter_rust_bridge_codegen --version 1.80.1 --features uuid \
    && rm -rf /opt/cargo/registry /opt/cargo/git

# Flutter 3.24.5 with RustDesk's patch to its dropdown menu
ARG FLUTTER_SHA256=a7c82f551a9eae018e078f6bb186171e5a77920d35a3d75a61d9a593d0a9e4ae
COPY .github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff /tmp/dropdown.diff
RUN curl -fsSLo /tmp/flutter.tar.xz \
        https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.24.5-stable.tar.xz \
    && echo "$FLUTTER_SHA256  /tmp/flutter.tar.xz" | sha256sum -c - \
    && tar -xJf /tmp/flutter.tar.xz -C /opt && rm /tmp/flutter.tar.xz \
    && git config --system --add safe.directory '*' \
    && git -C /opt/flutter apply /tmp/dropdown.diff \
    && /opt/flutter/bin/flutter config --no-analytics --no-cli-animations > /dev/null \
    && /opt/flutter/bin/flutter --disable-analytics > /dev/null \
    && /opt/flutter/bin/flutter precache --linux --no-android --no-ios --no-web > /dev/null
ENV PATH=/opt/flutter/bin:$PATH

# vcpkg at RustDesk's commit, its libraries built from RustDesk's manifest and overlay ports
ARG VCPKG_COMMIT=9e593bb18ea69cc5095e012465dcd675a822ed0d
RUN git clone -q https://github.com/microsoft/vcpkg.git /opt/vcpkg && git -C /opt/vcpkg checkout -q $VCPKG_COMMIT \
    && /opt/vcpkg/bootstrap-vcpkg.sh -disableMetrics > /dev/null
ENV VCPKG_ROOT=/opt/vcpkg VCPKG_DISABLE_METRICS=1
COPY vcpkg.json /opt/manifest/vcpkg.json
COPY res/vcpkg /opt/manifest/res/vcpkg
COPY res/vcpkg-triplets /opt/manifest/res/vcpkg-triplets
RUN cd /opt/manifest && /opt/vcpkg/vcpkg install --triplet x64-linux --x-install-root=/opt/vcpkg/installed \
        > /tmp/vcpkg.txt 2>&1 || { tail -50 /tmp/vcpkg.txt; find /opt/vcpkg/buildtrees -name '*-err.log' \
        -exec tail -20 {} \; ; exit 1; } \
    && rm -rf /opt/vcpkg/buildtrees /opt/vcpkg/downloads /opt/vcpkg/packages /tmp/vcpkg.txt

#!/usr/bin/env bash
# wmanager remote: builds the Linux package from a commit, in the pinned image (trial 1, the fork's build).
# The steps are RustDesk 1.5.3's (its removed flutter-build.yml and bridge.yml): the Flutter bridge generated, the
# Rust library, then Flutter's bundle and the .deb. Built from the commit's own files (git archive, with
# libs/hbb_common at the commit the commit names), in /src, with file times from the commit: twice the same commit
# should give the same bytes, here and on CI.
# Usage: wmanager/build/build-linux.sh <commit> <out-folder>   (needs git, docker)
set -euo pipefail

[[ $# -eq 2 ]] || { echo "usage: $0 <commit> <out-folder>" >&2; exit 2; }
root=$(cd "$(dirname "$0")/../.." && pwd)
commit=$(git -C "$root" rev-parse --verify "$1^{commit}")
out=$(mkdir -p "$2" && cd "$2" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The source: the commit and its hbb_common, nothing of the working tree
git -C "$root" archive --format=tar --prefix=src/ "$commit" | tar -x -C "$work"
hbb=$(git -C "$root" ls-tree "$commit" libs/hbb_common | awk '{print $3}')
git -C "$root/libs/hbb_common" cat-file -e "$hbb^{commit}" 2>/dev/null \
    || { echo "libs/hbb_common at $hbb missing: git submodule update --init" >&2; exit 1; }
git -C "$root/libs/hbb_common" archive --format=tar --prefix=src/libs/hbb_common/ "$hbb" | tar -x -C "$work"
epoch=$(git -C "$root" log -1 --format=%ct "$commit")

image=wmanager-remote-build-linux:$commit
docker build -q -t "$image" -f "$work/src/wmanager/build/linux.Dockerfile" "$work/src" > /dev/null
echo "image $(docker image inspect --format '{{.Id}}' "$image")"

docker run --rm -v "$work/src:/in:ro" -v "$out:/out" -e SOURCE_DATE_EPOCH="$epoch" -e HOST_UID="$(id -u)" \
    -e HOST_GID="$(id -g)" "$image" bash -euo pipefail -c '
cp -a /in /src && cd /src
export CARGO_INCREMENTAL=0
# The build date from SOURCE_DATE_EPOCH, not the clock (hbb_common, a submodule of RustDesk, is patched here)
patch -s -p1 -d libs/hbb_common < wmanager/build/hbb_common-build-date.patch
# The bridge between Rust and Flutter (bridge.yml)
(cd flutter && flutter pub get > /dev/null)
flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output ./flutter/lib/generated_bridge.dart \
    --c-output ./flutter/macos/Runner/bridge_generated.h > /tmp/bridge.txt 2>&1 || { tail -40 /tmp/bridge.txt; exit 1; }
# The library only as a cdylib, then the library and the package (flutter-build.yml, build-rustdesk-linux)
sed -i "s/\[\"cdylib\", \"staticlib\", \"rlib\"\]/[\"cdylib\"]/g" Cargo.toml
# mozjpeg-sys (camera support) takes its assembly files in the directory order, which depends on the file system:
# patched to take them sorted
cargo fetch --locked > /dev/null
patch -s -p1 -d "$(ls -d "$CARGO_HOME"/registry/src/*/mozjpeg-sys-2.2.2)" < wmanager/build/mozjpeg-sys-sorted.patch
cargo build --locked --lib --features hwcodec,flutter,unix-file-copy-paste --release
# The parts that go into the library, to find one that differs between builders: vcpkg libraries, C/C++ archives
# that crates build, the crates compiled
(cd /opt/vcpkg/installed && find . -name "*.a" -print0 | sort -z | xargs -0 sha256sum) > /out/parts-vcpkg.txt
(cd target/release && find build deps -name "*.a" -print0 | sort -z | xargs -0 sha256sum) > /out/parts-archives.txt
(cd target/release/deps && find . -name "*.rlib" -print0 | sort -z | xargs -0 sha256sum) > /out/parts-rlibs.txt
python3 ./build.py --flutter --skip-cargo
cp rustdesk-*.deb /out/
rm -rf /out/bundle && cp -a flutter/build/linux/x64/release/bundle /out/bundle
cd /out && find bundle -type f -print0 | sort -z | xargs -0 sha256sum > bundle.sha256 && sha256sum rustdesk-*.deb > deb.sha256
chown -R "$HOST_UID:$HOST_GID" /out
'
ls -l "$out"/*.deb
cat "$out/deb.sha256"

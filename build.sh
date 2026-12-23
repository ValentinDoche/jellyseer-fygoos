#!/bin/bash
# Build one Seerr package for ARM64 and x86-64, on Linux x86-64 (WSL works):
#   1. fetch the Seerr sources of package/manifest's version (Seerr publishes
#      no binaries), pinned by commit, and add the /app/seerr URL prefix
#      (patches/base-path.patch),
#   2. build them with the Node.js that the package ships,
#   3. install the production dependencies, with the native modules (sharp,
#      sqlite3, bcrypt) of both architectures,
#   4. compile the shared gateway (gateway-fygoos, pinned in src/go.mod),
#   5. pack with fnpack, then fix file modes.
#   FNPACK=/path/to/fnpack ./build.sh   ->  dist/seerr.fpk
# WORK (default .build) can point to a faster disk, e.g. from WSL.
set -e -o pipefail
cd "$(dirname "$0")"
root="$PWD"
FNPACK="${FNPACK:-fnpack}"
FNPACK="$(command -v "$FNPACK" || realpath "$FNPACK")"
[ "$(uname -sm)" = "Linux x86_64" ] || { echo "Build on Linux x86-64 (WSL works)." >&2; exit 1; }

PKG_VERSION="$(sed -n 's/^version=//p' package/manifest)"
VERSION="${PKG_VERSION%-*}"
SEERR_COMMIT=18a90b4ed962cc56abc9087e305da5c18a3c7275 # tag v3.5.2
NODE_VERSION=22.23.5 # the one of Seerr's Dockerfile
# linux-arm64 and linux-x64 .tar.xz, from https://nodejs.org/dist/v<version>/SHASUMS256.txt
NODE_SHA256_ARM64=2babb9eb5264860d540849f4b064a6fbdebcdc323657d9d382ce23d313fd5e09
NODE_SHA256_X64=cdeb8670a0c81f51b4dc4ac61919f9b1ad917b304bf8221eb939570663d240f8
ZIG_VERSION=0.17.1 # compiles sqlite3
ZIG_SHA256=3581863e3cbcfd0fce0efc682ce7e9e93da96668a977791d356a26d2a7e9b17a

CACHE="$root/.cache/$VERSION"
WORK="${WORK:-$root/.build}"
mkdir -p "$CACHE" dist "$WORK"
WORK="$(realpath "$WORK")"
src="$WORK/seerr" deps="$WORK/deps" stage="$WORK/stage"
rm -rf "$src" "$deps" "$stage"
mkdir -p "$src" "$deps" "$stage"

fetch() { # url, file
  [ -f "$CACHE/$2" ] && return 0
  curl -fsSL --retry 3 "$1" -o "$CACHE/$2.part"
  mv "$CACHE/$2.part" "$CACHE/$2"
}
cp -r package/. "$stage/"
app="$stage/app/seerr"
mkdir -p "$stage/app/bin" "$stage/app/licenses" "$app"

# Node.js for both architectures; the x86-64 one also runs the build.
for pair in arm64:arm64 x64:amd64; do
  upstream="${pair%%:*}" arch="${pair##*:}"
  case "$upstream" in arm64) sha256="$NODE_SHA256_ARM64" ;; x64) sha256="$NODE_SHA256_X64" ;; esac
  file="node-v$NODE_VERSION-linux-$upstream.tar.xz"
  fetch "https://nodejs.org/dist/v$NODE_VERSION/$file" "$file"
  echo "$sha256  $CACHE/$file" | sha256sum -c --quiet -
  mkdir -p "$stage/app/node-$arch/bin"
  tar -xJf "$CACHE/$file" -C "$stage/app/node-$arch" --strip-components=1 \
    "${file%.tar.xz}/bin/node" "${file%.tar.xz}/LICENSE"
  mv "$stage/app/node-$arch/LICENSE" "$stage/app/licenses/Node.js-LICENSE"
done
rm -rf "$WORK/node" && mkdir "$WORK/node"
tar -xJf "$CACHE/node-v$NODE_VERSION-linux-x64.tar.xz" -C "$WORK/node" --strip-components=1
export PATH="$WORK/node/bin:$PATH" COREPACK_HOME="$WORK/corepack" COREPACK_ENABLE_DOWNLOAD_PROMPT=0
export CI=true CYPRESS_INSTALL_BINARY=0 HUSKY=0 NEXT_TELEMETRY_DISABLED=1
corepack enable --install-directory "$WORK/node/bin"

# Sources: git checks that the content matches the commit.
git -C "$src" init -q
git -C "$src" fetch -q --depth 1 https://github.com/seerr-team/seerr.git "$SEERR_COMMIT"
git -C "$src" -c advice.detachedHead=false -c core.autocrlf=false checkout -q FETCH_HEAD
[ "$(cd "$src" && node -p 'require("./package.json").version')" = "$VERSION" ] \
  || { echo "SEERR_COMMIT is not Seerr $VERSION" >&2; exit 1; }
git -C "$src" apply --whitespace=nowarn "$root/patches/base-path.patch"
cp "$src/package.json" "$src/pnpm-lock.yaml" "$src/.npmrc" "$deps/"

(cd "$src" && pnpm install --frozen-lockfile && COMMIT_TAG="$SEERR_COMMIT" pnpm build)

# Production dependencies: a flat node_modules (no symlinks in the package),
# prebuilt binaries for both architectures, no install scripts.
(cd "$deps" && pnpm install --prod --frozen-lockfile --ignore-scripts \
  --config.node-linker=hoisted --os=linux --cpu=x64 --cpu=arm64 --libc=glibc)

# sqlite3 is found by the "bindings" module in compiled/<node>/<os>/<cpu>. Its
# prebuilt binaries need glibc 2.38 and FygoOS has an older one: compile the
# same sources with Zig, which targets a chosen glibc for both architectures.
# Options from sqlite3's binding.gyp and deps/sqlite3.gyp.
sqlite="$deps/node_modules/sqlite3"
file="zig-x86_64-linux-$ZIG_VERSION.tar.xz"
fetch "https://ziglang.org/download/$ZIG_VERSION/$file" "$file"
echo "$ZIG_SHA256  $CACHE/$file" | sha256sum -c --quiet -
rm -rf "$WORK/zig" "$WORK/sqlite" && mkdir "$WORK/zig" "$WORK/sqlite"
tar -xJf "$CACHE/$file" -C "$WORK/zig" --strip-components=1
tar -xzf "$sqlite"/deps/sqlite-autoconf-*.tar.gz -C "$WORK/sqlite" --strip-components=1
napi="$(cd "$sqlite" && node -p 'require("node-addon-api").include_dir')"
napi="$(cd "$sqlite" && realpath "$napi")"
options=(-O2 -fPIC -DNDEBUG -D_REENTRANT=1 -DSQLITE_THREADSAFE=1 -DHAVE_USLEEP=1
  -DSQLITE_ENABLE_FTS3 -DSQLITE_ENABLE_FTS4 -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_RTREE
  -DSQLITE_ENABLE_DBSTAT_VTAB=1 -DSQLITE_ENABLE_MATH_FUNCTIONS)
for cpu in arm64 x64; do
  case "$cpu" in arm64) target=aarch64-linux-gnu.2.28 ;; x64) target=x86_64-linux-gnu.2.28 ;; esac
  dir="$sqlite/compiled/$NODE_VERSION/linux/$cpu"
  mkdir -p "$dir"
  "$WORK/zig/zig" cc -target "$target" "${options[@]}" -c "$WORK/sqlite/sqlite3.c" -o "$WORK/sqlite/$cpu.o"
  "$WORK/zig/zig" c++ -target "$target" "${options[@]}" -std=c++17 -shared -s -fvisibility=hidden \
    -DNAPI_VERSION=6 -DNAPI_DISABLE_CPP_EXCEPTIONS=1 -DBUILDING_NODE_EXTENSION \
    -I"$WORK/node/include/node" -I"$napi" -I"$WORK/sqlite" \
    "$sqlite"/src/*.cc "$WORK/sqlite/$cpu.o" -o "$dir/node_sqlite3.node"
done
rm -rf "$WORK/zig" "$WORK/sqlite"
rm -rf "$sqlite/build" "$sqlite/deps" "$sqlite/src"

# What Seerr's Dockerfile leaves out too: build tools, unused icons, maps.
(cd "$deps/node_modules" && rm -rf .bin .pnpm .modules.yaml .pnpm-workspace-state* @next/swc-* @swc/core* \
  ts-node typescript ace-builds/src-noconflict ace-builds/src ace-builds/src-min \
  country-flag-icons/react country-flag-icons/string country-flag-icons/1x1 @heroicons/react/16)
rm -rf "$src/.next/cache" "$src/.next/dev"
find "$deps/node_modules" -name .bin -type d -prune -exec rm -rf {} +
# cmd/main creates these links (see tools/next-links.mjs).
node "$root/tools/next-links.mjs" "$src" "$deps" > "$app/links"
echo "$(wc -l < "$app/links") Next.js links"
mv "$deps/node_modules" "$app/node_modules"
mv "$src/.next" "$src/dist" "$src/public" "$app/"
cp "$src/package.json" "$src/next.config.mjs" "$src/seerr-api.yml" "$app/"
cp "$src/LICENSE" "$stage/app/licenses/Seerr-LICENSE"
echo "{\"commitTag\": \"$SEERR_COMMIT\"}" > "$app/committag.json"
find "$app" -name '*.map' -type f -delete
links="$(find "$app" -type l)"
[ -z "$links" ] || { echo "Symlinks left in the package:" >&2; echo "$links" >&2; exit 1; }
for f in @img/sharp-linux-arm64 @img/sharp-linux-x64 @img/sharp-libvips-linux-arm64 @img/sharp-libvips-linux-x64 \
  bcrypt/prebuilds/linux-arm64 bcrypt/prebuilds/linux-x64; do
  [ -d "$app/node_modules/$f" ] || { echo "Missing native module: $f" >&2; exit 1; }
done

# FygoOS is based on Debian 12: nothing may need a glibc newer than 2.36, or a
# libstdc++ newer than the one of GCC 12 (GLIBCXX_3.4.30 and
# CXXABI_1.3.13, see https://gcc.gnu.org/onlinedocs/libstdc++/manual/abi.html).
while read -r f; do
  need="$(grep -aohE 'GLIBC_2\.[0-9]+' "$f" | sort -uV | tail -n 1 || true)"
  [ "$(printf '%s\nGLIBC_2.36\n' "$need" | sort -V | tail -n 1)" = GLIBC_2.36 ] \
    || { echo "$f needs $need, FygoOS has an older glibc" >&2; exit 1; }
  need="$(grep -aohE 'GLIBCXX_3\.4(\.[0-9]+)?' "$f" | sort -uV | tail -n 1 || true)"
  [ "$(printf '%s\nGLIBCXX_3.4.30\n' "$need" | sort -V | tail -n 1)" = GLIBCXX_3.4.30 ] \
    || { echo "$f needs $need, FygoOS has an older libstdc++" >&2; exit 1; }
  need="$(grep -aohE 'CXXABI_1\.3(\.[0-9]+)?' "$f" | sort -uV | tail -n 1 || true)"
  [ "$(printf '%s\nCXXABI_1.3.13\n' "$need" | sort -V | tail -n 1)" = CXXABI_1.3.13 ] \
    || { echo "$f needs $need, FygoOS has an older libstdc++" >&2; exit 1; }
done < <(find "$stage/app" -type f \( -name '*.node' -o -name '*.so*' -o -name node \))

for arch in arm64 amd64; do
  (cd src && CGO_ENABLED=0 GOOS=linux GOARCH=$arch \
    go build -trimpath -ldflags="-s -w" -o "$stage/app/bin/gateway-$arch" \
    github.com/ValentinDoche/gateway-fygoos/cmd/gateway)
done

(cd "$stage" && "$FNPACK" build --nosign)
mv "$stage"/*.fpk dist/seerr.fpk
python -I tools/fixperms.py dist/seerr.fpk
rm -rf "$src" "$deps" "$stage" "$WORK/node"
echo "Built dist/seerr.fpk (Seerr $VERSION, package $PKG_VERSION)"

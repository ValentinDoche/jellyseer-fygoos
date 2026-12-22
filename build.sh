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
# SHA-256 that GitHub publishes for a release asset.
digest() { # release.json, asset
  python -I - "$1" "$2" <<'PY'
import json, sys
for a in json.load(open(sys.argv[1], encoding="utf-8"))["assets"]:
    if a["name"] == sys.argv[2]:
        print(a["digest"].split(":", 1)[1])
PY
}

cp -r package/. "$stage/"
app="$stage/app/seerr"
mkdir -p "$stage/app/bin" "$stage/app/licenses" "$app"

# Node.js for both architectures; the x86-64 one also runs the build.
fetch "https://nodejs.org/dist/v$NODE_VERSION/SHASUMS256.txt" "node-$NODE_VERSION-SHASUMS256.txt"
for pair in arm64:arm64 x64:amd64; do
  upstream="${pair%%:*}" arch="${pair##*:}"
  file="node-v$NODE_VERSION-linux-$upstream.tar.xz"
  fetch "https://nodejs.org/dist/v$NODE_VERSION/$file" "$file"
  (cd "$CACHE" && grep " $file\$" "node-$NODE_VERSION-SHASUMS256.txt" | sha256sum -c --quiet -)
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

# sqlite3 is found by the "bindings" module in compiled/<node>/<os>/<cpu>.
sqlite="$deps/node_modules/sqlite3"
sqlite_version="$(node -p "require('$sqlite/package.json').version")"
fetch "https://api.github.com/repos/TryGhost/node-sqlite3/releases/tags/v$sqlite_version" "sqlite3-$sqlite_version.json"
for cpu in arm64 x64; do
  file="sqlite3-v$sqlite_version-napi-v6-linux-$cpu.tar.gz"
  fetch "https://github.com/TryGhost/node-sqlite3/releases/download/v$sqlite_version/$file" "$file"
  sum="$(digest "$CACHE/sqlite3-$sqlite_version.json" "$file")"
  [ -n "$sum" ] || { echo "No digest for $file" >&2; exit 1; }
  echo "$sum  $CACHE/$file" | sha256sum -c --quiet -
  dir="$sqlite/compiled/$NODE_VERSION/linux/$cpu"
  mkdir -p "$dir"
  tar -xzf "$CACHE/$file" -C "$dir" --strip-components=2 build/Release/node_sqlite3.node
done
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

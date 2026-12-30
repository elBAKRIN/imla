#!/bin/zsh
# Builds build/Imla.app: the speech engine (tinyasr/, Rust) and the Mac app (app/, Swift).
# يبني build/Imla.app من محرّك الكلام (tinyasr/) وبرنامج الماك (app/).
set -e
cd "${0:A:h}"
export RUSTFLAGS="--remap-path-prefix=$HOME=/home --remap-path-prefix=$PWD=/imla"
(cd tinyasr && cargo build --release --features c-api 2>&1 | tail -1)
app=build/Imla.app
rm -rf "$app" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 -file-prefix-map "$PWD=/imla" -import-objc-header tinyasr/include/tinyasr.h \
  app/Sources/*.swift tinyasr/target/release/libtinyasr.a -o "$app/Contents/MacOS/imla"
strip -x "$app/Contents/MacOS/imla"
cp app/Info.plist "$app/Contents/"
cp -R app/Resources/* app/*.lproj "$app/Contents/Resources/"
[ -f LICENSE ] && cp LICENSE NOTICE "$app/Contents/Resources/"
# With a certificate of your own (SIGN="Apple Development") macOS keeps the permissions after every build.
# بتوقيع ثابت لا يُطلب الإذن من جديد بعد كل بناء.
codesign --force --sign "${SIGN:--}" "$app"

#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
cd "${root}"

mode="${1:---test}"
if (( $# > 1 )) || [[ "$mode" != --test && "$mode" != --release && "$mode" != --ci ]]; then
    print -u2 "Usage: zsh scripts/package.sh [--test|--release|--ci]"
    exit 2
fi

identity="${NOTEMARK_CODESIGN_IDENTITY:-NoteMark Local Development}"
[[ "$identity" != "-" ]] || { print -u2 "Ad hoc signing is forbidden"; exit 1; }
sign_options=(--force --sign "$identity")
if [[ -n "${NOTEMARK_KEYCHAIN_PATH:-}" ]]; then
    [[ -f "$NOTEMARK_KEYCHAIN_PATH" ]] || { print -u2 "Missing signing keychain"; exit 1; }
    sign_options+=(--keychain "$NOTEMARK_KEYCHAIN_PATH")
fi

plist="$root/Resources/Info.plist"
base_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
current_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
[[ "$current_build" =~ '^[0-9]+$' ]] || { print -u2 "Invalid CFBundleVersion"; exit 1; }
next_build=$((current_build + 1))
if [[ "$mode" == --ci ]]; then
    base_version="${NOTEMARK_VERSION:-$base_version}"
    next_build="${NOTEMARK_BUILD_NUMBER:-$next_build}"
fi
[[ "$base_version" =~ '^[0-9]+([.][0-9]+){1,3}$' && "$next_build" =~ '^[0-9]+$' ]] || {
    print -u2 "Invalid version or build number"
    exit 1
}
tag="v$base_version"
if [[ "$mode" == --release && -e "$root/.build/releases/$tag/NoteMark-$tag-macOS.zip" ]]; then
    print -u2 "Release archive already exists for $tag"
    exit 1
fi
if [[ "$mode" != --ci ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $next_build" "$plist"
fi

cache="${root}/.build/cache"
mkdir -p "${cache}" "${root}/.build/clang-cache"
export CLANG_MODULE_CACHE_PATH="${root}/.build/clang-cache"
# The macOS 27 SDK bundled with some Command Line Tools builds can be newer
# than their Swift compiler. An older installed SDK is sufficient for macOS 14+.
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi

build_options=(--disable-sandbox --cache-path "${cache}" -c release)
executables=()
for arch in arm64 x86_64; do
    arch_options=(--triple "${arch}-apple-macosx" --scratch-path "${root}/.build/package-${arch}")
    if [[ "${arch}" == x86_64 ]]; then
        # The app requires macOS 14, so dependencies do not need Swift runtime
        # back-deployment libraries that newer toolchains omit for Intel.
        arch_options+=(-Xswiftc -runtime-compatibility-version -Xswiftc none)
    fi
    swift build "${build_options[@]}" "${arch_options[@]}" --product NoteMark
    bin_dir="$(swift build "${build_options[@]}" "${arch_options[@]}" --show-bin-path)"
    executables+=("${bin_dir}/NoteMark")
done

app="${root}/.build/NoteMark.app"
rm -rf "${app}"
mkdir -p "${app}/Contents/MacOS" "${app}/Contents/Resources"
lipo -create "${executables[@]}" -output "${app}/Contents/MacOS/NoteMark"
architectures="$(lipo -archs "${app}/Contents/MacOS/NoteMark")"
if [[ "${architectures}" != "x86_64 arm64" && "${architectures}" != "arm64 x86_64" ]]; then
    print -u2 "Expected arm64 and x86_64, found: ${architectures}"
    exit 1
fi
cp "${plist}" "${app}/Contents/Info.plist"

bundle_version="${base_version}"
if [[ "${mode}" == "--test" ]]; then
    bundle_version="${base_version}-test"
fi
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $bundle_version" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $next_build" "$app/Contents/Info.plist"

cp -R Resources/en.lproj Resources/zh-Hans.lproj "${app}/Contents/Resources/"
cp Assets/NoteMark.icns "${app}/Contents/Resources/NoteMark.icns"
cp Assets/NoteMark-menu.png "${app}/Contents/Resources/NoteMark-menu.png"
cp Assets/github-mark.svg "${app}/Contents/Resources/github-mark.svg"

codesign "${sign_options[@]}" "$app"
codesign --verify --deep --strict "$app"
signature="$(codesign -dv --verbose=2 "$app" 2>&1)"
authority="$(print -r -- "$signature" | sed -n 's/^Authority=//p' | head -1)"
[[ "$authority" == "$identity" ]] || { print -u2 "Unexpected signing identity"; exit 1; }
requirement="$(codesign -d -r- "$app" 2>&1)"
designated="$(print -r -- "$requirement" | sed -n 's/^designated => //p')"
[[ "$designated" =~ '^identifier "dev[.]notemark[.]app" and certificate leaf = H"[a-fA-F0-9]{40}"$' ]] || {
    print -u2 "Expected a certificate-bound NoteMark designated requirement"
    exit 1
}
codesign --verify --deep --strict -R="$designated" "$app"
print -r -- "Authority=$authority"
print -r -- "$requirement"

if [[ "${mode}" == "--test" ]]; then
    output_dir="${root}/.build/test-packages"
    mkdir -p "${output_dir}"
    stamp="$(date +%Y%m%d%H%M%S)"
    zip_path="${output_dir}/NoteMark-v${bundle_version}-b${next_build}-${stamp}-macOS.zip"
    while [[ -e "${zip_path}" ]]; do
        sleep 1
        stamp="$(date +%Y%m%d%H%M%S)"
        zip_path="${output_dir}/NoteMark-v${bundle_version}-b${next_build}-${stamp}-macOS.zip"
    done
else
    output_dir="$root/.build/releases/$tag"
    mkdir -p "$output_dir"
    zip_path="$output_dir/NoteMark-$tag-macOS.zip"
fi

ditto -c -k --norsrc --noextattr --keepParent "$app" "$zip_path"
unzip -t "$zip_path" >/dev/null
(cd "$output_dir" && shasum -a 256 "${zip_path:t}" > "${zip_path:t}.sha256")
print "Built $bundle_version (build $next_build)"
print "Archive: $zip_path"
print "SHA-256: $zip_path.sha256"

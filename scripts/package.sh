#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
cd "${root}"

mode="${1:---test}"
if [[ "${mode}" == "--prepare" ]]; then
    mode="--release"
fi
if [[ "${mode}" != "--test" && "${mode}" != "--release" && "${mode}" != "--publish" && "${mode}" != "--replace" ]]; then
    print -u2 "Usage: zsh scripts/package.sh [--test|--release|--publish|--replace]"
    exit 2
fi
if (( $# > 1 )); then
    print -u2 "Usage: zsh scripts/package.sh [--test|--release|--publish|--replace]"
    exit 2
fi

plist="${root}/Resources/Info.plist"
base_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${plist}")"
tag="v${base_version}"
public_repo="XingHehy/NoteMark"
public_dir="${NOTEMARK_PUBLIC_REPO_DIR:-${root}/NoteMark-APP}"

# Run release pre-flight checks before bumping CFBundleVersion.
if [[ "${mode}" != "--test" ]]; then
    if [[ "${mode}" == "--release" ]]; then
        planned_zip="${root}/.build/releases/${tag}/NoteMark-${tag}-macOS.zip"
        [[ ! -e "${planned_zip}" ]] || {
            print -u2 "Release archive already exists: ${planned_zip}"
            print -u2 "Use default test mode (zsh scripts/package.sh) for local test builds."
            exit 1
        }
    fi

    [[ -f "${public_dir}/README.md" && -f "${public_dir}/README-en.md" && -f "${public_dir}/CHANGELOG.md" ]] || {
        print -u2 "The public repository needs README.md, README-en.md, and CHANGELOG.md."
        exit 1
    }

    if [[ "${mode}" == "--publish" || "${mode}" == "--replace" ]]; then
        git -C "${public_dir}" rev-parse --verify HEAD >/dev/null || {
            print -u2 "Commit and push the public readmes and CHANGELOG first."
            exit 1
        }
        [[ -z "$(git -C "${public_dir}" status --porcelain --untracked-files=no)" ]] || {
            print -u2 "Commit the public repository's tracked changes first."
            exit 1
        }
        remote="$(git -C "${public_dir}" remote get-url origin)"
        [[ "${remote}" == "https://github.com/${public_repo}.git" ||
           "${remote}" == "git@github.com:${public_repo}.git" ]] || {
            print -u2 "The public repository's origin is not ${public_repo}."
            exit 1
        }
        local_head="$(git -C "${public_dir}" rev-parse HEAD)"
        remote_head="$(git -C "${public_dir}" ls-remote origin refs/heads/main)"
        [[ "${remote_head}" == "${local_head}"$'\t'"refs/heads/main" ]] || {
            print -u2 "Push the public main branch before creating a release."
            exit 1
        }
        if [[ "${mode}" == "--publish" ]]; then
            python3 scripts/replace-release.py --check-missing "${public_repo}" "${tag}"
        fi
    fi
fi

# Auto-increment CFBundleVersion in Resources/Info.plist on every package build.
current_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${plist}")"
[[ "${current_build}" =~ '^[0-9]+$' ]] || {
    print -u2 "Invalid CFBundleVersion in ${plist}: ${current_build}"
    exit 1
}
next_build=$((current_build + 1))
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${next_build}" "${plist}"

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
zsh scripts/build-icon.sh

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
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${bundle_version}" "${app}/Contents/Info.plist"
fi

cp -R Resources/en.lproj Resources/zh-Hans.lproj "${app}/Contents/Resources/"
cp Assets/NoteMark.icns "${app}/Contents/Resources/NoteMark.icns"
cp Assets/NoteMark-menu.png "${app}/Contents/Resources/NoteMark-menu.png"
cp Assets/github-mark.svg "${app}/Contents/Resources/github-mark.svg"

identity="${NOTEMARK_CODESIGN_IDENTITY:-NoteMark Local Development}"
codesign --force --sign "${identity}" "${app}"
codesign --verify --deep --strict "${app}"
signature="$(codesign -dv --verbose=2 "${app}" 2>&1)"
[[ "${signature}" == *"Authority=${identity}"* ]] || {
    print -u2 "Unexpected signing identity."
    exit 1
}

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

    ditto -c -k --norsrc --noextattr --keepParent "${app}" "${zip_path}"
    (cd "${output_dir}" && shasum -a 256 "${zip_path:t}" > "${zip_path:t}.sha256")
    unzip -t "${zip_path}" >/dev/null

    print "Built test app: ${app} (${bundle_version}, build ${next_build})"
    print "Local test package: ${zip_path}"
    print "SHA-256: ${zip_path}.sha256"
    exit 0
fi

asset="NoteMark-${tag}-macOS.zip"
output_dir="${root}/.build/releases/${tag}"
mkdir -p "${output_dir}"
zip_path="${output_dir}/${asset}"
checksum_path="${zip_path}.sha256"

ditto -c -k --norsrc --noextattr --keepParent "${app}" "${zip_path}"
(cd "${output_dir}" && shasum -a 256 "${asset}" > "${asset}.sha256")
unzip -t "${zip_path}" >/dev/null

print "Prepared ${tag} (build ${next_build})"
print "Archive: ${zip_path}"
print "SHA-256: ${checksum_path}"

if [[ "${mode}" == "--publish" ]]; then
    python3 scripts/replace-release.py --create "${public_repo}" "${tag}" \
        "${zip_path}" "${checksum_path}" "${public_dir}/CHANGELOG.md"
fi

if [[ "${mode}" == "--replace" ]]; then
    python3 scripts/replace-release.py "${public_repo}" "${tag}" \
        "${zip_path}" "${checksum_path}" "${public_dir}/CHANGELOG.md"
fi

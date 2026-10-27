#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
cd "${root}"

mode="${1:---prepare}"
if [[ "${mode}" != "--prepare" && "${mode}" != "--publish" && "${mode}" != "--replace" ]]; then
    print -u2 "Usage: zsh scripts/release.sh [--prepare|--publish|--replace]"
    exit 2
fi

if [[ "${mode}" == "--prepare" ]]; then
    planned_version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
    planned_zip="${root}/.build/releases/v${planned_version}/NoteMark-v${planned_version}-macOS.zip"
    [[ ! -e "${planned_zip}" ]] || {
        print -u2 "Release archive already exists: ${planned_zip}"
        print -u2 "Use scripts/package-test.sh for local tests."
        exit 1
    }
fi

public_repo="XingHehy/NoteMark"
public_dir="${NOTEMARK_PUBLIC_REPO_DIR:-${root}/NoteMark-APP}"
[[ -f "${public_dir}/README.md" && -f "${public_dir}/README-en.md" && -f "${public_dir}/CHANGELOG.md" ]] || {
    print -u2 "The public repository needs README.md, README-en.md, and CHANGELOG.md."
    exit 1
}

if [[ "${mode}" == "--publish" || "${mode}" == "--replace" ]]; then
    if [[ "${mode}" == "--publish" ]]; then
        command -v gh >/dev/null || { print -u2 "Install and sign in to GitHub CLI first."; exit 1; }
    fi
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
fi

identity="${NOTEMARK_CODESIGN_IDENTITY:-NoteMark Local Development}"
NOTEMARK_CODESIGN_IDENTITY="${identity}" zsh scripts/build-app.sh

app="${root}/.build/NoteMark.app"
codesign --verify --deep --strict "${app}"
signature="$(codesign -dv --verbose=2 "${app}" 2>&1)"
[[ "${signature}" == *"Authority=${identity}"* ]] || {
    print -u2 "Unexpected signing identity."
    exit 1
}

short_version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "${app}/Contents/Info.plist")"
build_version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "${app}/Contents/Info.plist")"
tag="v${short_version}"
asset="NoteMark-${tag}-macOS.zip"
output_dir="${root}/.build/releases/${tag}"
mkdir -p "${output_dir}"
zip_path="${output_dir}/${asset}"
checksum_path="${zip_path}.sha256"

ditto -c -k --norsrc --noextattr --keepParent "${app}" "${zip_path}"
(cd "${output_dir}" && shasum -a 256 "${asset}" > "${asset}.sha256")
unzip -t "${zip_path}" >/dev/null

print "Prepared ${tag} (build ${build_version})"
print "Archive: ${zip_path}"
print "SHA-256: ${checksum_path}"

if [[ "${mode}" == "--publish" ]]; then
    if gh release view "${tag}" --repo "${public_repo}" >/dev/null 2>&1; then
        print -u2 "Release ${tag} already exists; refusing to overwrite it."
        exit 1
    fi
    gh release create "${tag}" "${zip_path}" "${checksum_path}" \
        --repo "${public_repo}" --title "NoteMark ${tag}" \
        --notes-file "${public_dir}/CHANGELOG.md"
fi

if [[ "${mode}" == "--replace" ]]; then
    python3 scripts/replace-release.py "${public_repo}" "${tag}" \
        "${zip_path}" "${checksum_path}" "${public_dir}/CHANGELOG.md"
fi

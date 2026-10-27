#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
cd "${root}"

identity="${NOTEMARK_CODESIGN_IDENTITY:-NoteMark Local Development}"
NOTEMARK_CODESIGN_IDENTITY="${identity}" zsh scripts/build-app.sh

app="${root}/.build/NoteMark.app"
codesign --verify --deep --strict "${app}"
signature="$(codesign -dv --verbose=2 "${app}" 2>&1)"
[[ "${signature}" == *"Authority=${identity}"* ]] || {
    print -u2 "Unexpected signing identity."
    exit 1
}

output_dir="${root}/.build/test-packages"
mkdir -p "${output_dir}"
stamp="$(date +%Y%m%d%H%M%S)"
zip_path="${output_dir}/NoteMark-v${stamp}-macOS.zip"
while [[ -e "${zip_path}" ]]; do
    sleep 1
    stamp="$(date +%Y%m%d%H%M%S)"
    zip_path="${output_dir}/NoteMark-v${stamp}-macOS.zip"
done

ditto -c -k --norsrc --noextattr --keepParent "${app}" "${zip_path}"
(cd "${output_dir}" && shasum -a 256 "${zip_path:t}" > "${zip_path:t}.sha256")
unzip -t "${zip_path}" >/dev/null

print "Local test package: ${zip_path}"
print "SHA-256: ${zip_path}.sha256"

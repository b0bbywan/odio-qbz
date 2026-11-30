#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Repackage the released qbzd .debs as Arch packages (x86_64, aarch64). Nothing
# is compiled: the binary is the one in the .deb. See the README for why.
#
# Usage: repackage-arch.sh
#
# Writes dist/qbzd-<version>-1-<arch>.pkg.tar.zst. Needs curl, dpkg-deb and
# nfpm.

set -euo pipefail

VERSION=2.1.2
# The assets of the v2.1.2 release. Pinned because the release is not immutable.
declare -A SHA256=(
  [amd64]=39f0ac8287d9ebb535ee829f573852bb8961e1c659a5fad957c950a69a4ac46f
  [arm64]=80be116acb3f3a01c4799c4e9fe358768c7823bc4d8ec723b56cf55f263e5627
)
BASE_URL="https://github.com/b0bbywan/odio-qbz/releases/download/v${VERSION}"

for tool in curl dpkg-deb nfpm; do
  command -v "${tool}" >/dev/null || { echo "error: ${tool} not found in PATH" >&2; exit 1; }
done

cd "$(dirname "$0")/.."
REPO_ROOT="${PWD}"
mkdir -p dist
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

for arch in amd64 arm64; do
  deb="${WORK}/qbzd_${VERSION}_${arch}.deb"
  root="${WORK}/root-${arch}"
  stage="${WORK}/stage-${arch}"

  echo "=== qbzd ${VERSION} → Arch (${arch}) ==="
  curl -fsSL --retry 3 -o "${deb}" "${BASE_URL}/${deb##*/}"
  echo "${SHA256[${arch}]}  ${deb}" | sha256sum -c -
  dpkg-deb -x "${deb}" "${root}"

  # Back to the layout packaging/nfpm.yaml expects from the builder.
  # -p keeps the .deb's whole-second mtimes: nfpm rounds a fractional one in the
  # archive but truncates it in .MTREE, and `pacman -Qkk` reports the mismatch.
  install -pDm755 "${root}/usr/bin/qbzd"                                        "${stage}/qbzd"
  install -pDm644 "${root}/usr/lib/systemd/user/qbzd.service"                   "${stage}/qbzd.service"
  install -pDm644 "${root}/usr/share/bash-completion/completions/qbzd"          "${stage}/completions/qbzd.bash"
  install -pDm644 "${root}/usr/share/zsh/vendor-completions/_qbzd"              "${stage}/completions/qbzd.zsh"
  install -pDm644 "${root}/usr/share/fish/vendor_completions.d/qbzd.fish"       "${stage}/completions/qbzd.fish"
  install -pDm644 "${root}/usr/share/doc/qbzd/README.md"                        "${stage}/README.md"
  install -pDm644 "${root}/usr/share/doc/qbzd/copyright"                        "${stage}/LICENSE"

  # QBZD_LIBC_MIN only appears in the deb override, but nfpm expands them all.
  ( cd "${stage}" \
    && QBZD_ARCH="${arch}" QBZD_VERSION="${VERSION}" QBZD_LIBC_MIN="" \
       nfpm package -f "${REPO_ROOT}/packaging/nfpm.yaml" -p archlinux -t "${REPO_ROOT}/dist/" )
done

ls -lh dist/*.pkg.tar.zst

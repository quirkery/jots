#!/bin/bash
set -euo pipefail

VERSION=${1:-}
SHA256=${2:-}
VERSION_PATTERN='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
SHA256_PATTERN='^[0-9a-f]{64}$'
if [[ ! $VERSION =~ $VERSION_PATTERN || ! $SHA256 =~ $SHA256_PATTERN ]]; then
  echo '用法：bash Source/render-cask.sh X.Y.Z ZIP 的 SHA-256' >&2
  exit 1
fi

cat <<CASK
cask "jots" do
  version "$VERSION"
  sha256 "$SHA256"

  url "https://github.com/quirkery/jots/releases/download/v#{version}/Jots-#{version}-macos-arm64.zip"
  name "Jots"
  name "随手记"
  desc "Menu bar Markdown notes"
  homepage "https://github.com/quirkery/jots"

  depends_on arch: :arm64, macos: :ventura

  app "随手记.app"
end
CASK

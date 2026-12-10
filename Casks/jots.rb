cask "jots" do
  version "0.0.1"
  sha256 "1d2f5603abff3aaf9349d8189d12fae9cd326fe46f7eeb2df191078167ea3490"

  url "https://github.com/quirkery/jots/releases/download/v#{version}/Jots-#{version}-macos-arm64.zip"
  name "Jots"
  name "随手记"
  desc "Menu bar Markdown notes"
  homepage "https://github.com/quirkery/jots"

  depends_on arch: :arm64, macos: :ventura

  app "随手记.app"
end

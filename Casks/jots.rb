cask "jots" do
  version "0.0.2"
  sha256 "19b62f8de9bef66b0c22ac2d66ee816b6d0f9e49923b5715427340ec2a509f98"

  url "https://github.com/quirkery/jots/releases/download/v#{version}/Jots-#{version}-macos-arm64.zip"
  name "Jots"
  name "随手记"
  desc "Menu bar Markdown notes"
  homepage "https://github.com/quirkery/jots"

  depends_on arch: :arm64, macos: :ventura

  app "随手记.app"
end

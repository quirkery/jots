cask "jots" do
  version "0.0.3"
  sha256 "636559b020a6f06193cacbbc3b8666271d116e10aa4c567afb21074e2ada42b9"

  url "https://github.com/quirkery/jots/releases/download/v#{version}/Jots-#{version}-macos-arm64.zip"
  name "Jots"
  name "随手记"
  desc "Menu bar Markdown notes"
  homepage "https://github.com/quirkery/jots"

  depends_on arch: :arm64, macos: :ventura

  app "随手记.app"
end

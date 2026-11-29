cask "navigator" do
  version "1.1.0"
  sha256 "4fab13598467f1db1024dcecff2b60f40f283364c8c39c9049ac19c52472f506"

  url "https://downloads.zsa.io/files/navigator/#{version}/Navigator-#{version}.dmg"
  name "Navigator"
  desc "Companion app for ZSA's Navigator trackpad"
  homepage "https://downloads.zsa.io/navigator/"

  auto_updates true
  depends_on macos: :ventura

  app "Navigator.app"

  uninstall quit: "io.zsa.navigator"

  zap trash: [
    "~/Library/Caches/io.zsa.navigator",
    "~/Library/HTTPStorages/io.zsa.navigator",
    "~/Library/Preferences/io.zsa.navigator.plist",
  ]
end

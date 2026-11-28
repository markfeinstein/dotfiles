cask "mitcad" do
  version "0.75.0"
  sha256 "ab313168cb9fc6b1e91b84a34581f74d99cab27f85ab7a05c9733bb1348d2c92"

  url "https://github.com/mitcad/Mitcad/releases/download/v#{version}/Mitcad-#{version}-macos-arm64.dmg"
  name "MitCad"
  desc "Open-source parametric desktop CAD application"
  homepage "https://mitcad.org/"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Mitcad.app"
end

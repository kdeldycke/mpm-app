# Cask of mpm.app. This file makes the repository a Homebrew tap:
#
#   brew tap kdeldycke/mpm-app https://github.com/kdeldycke/mpm-app
#   brew trust --cask kdeldycke/mpm-app/mpm
#   brew install --cask mpm
#
# The `bump-cask` job of `.github/workflows/release-app.yaml` writes the
# version and the checksum of each release, through `tools/bump_cask.py`.
cask "mpm" do
  version "0.1.1"
  sha256 "9a17262dcdfbf684d6b41b320bc7c335cca5e347c5928aa17944a8c0d9451cf5"

  url "https://github.com/kdeldycke/mpm-app/releases/download/v#{version}/mpm-#{version}.dmg"
  name "mpm"
  desc "Menu bar app to upgrade the outdated packages of every package manager"
  homepage "https://github.com/kdeldycke/mpm-app"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "mpm.app"

  uninstall quit: "com.deldycke.mpm"

  zap trash: [
    "~/Library/Application Support/mpm-app",
    "~/Library/Caches/com.deldycke.mpm",
    "~/Library/HTTPStorages/com.deldycke.mpm",
    "~/Library/Preferences/com.deldycke.mpm.plist",
  ]
end

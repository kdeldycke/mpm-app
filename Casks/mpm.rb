# Cask of mpm.app. This file makes the repository a Homebrew tap:
#
#   brew tap kdeldycke/mpm-app https://github.com/kdeldycke/mpm-app
#   brew trust --cask kdeldycke/mpm-app/mpm
#   brew install --cask mpm
#
# The `bump-cask` job of `.github/workflows/release-app.yaml` writes the
# version and the checksum of each release, through `tools/bump_cask.py`.
cask "mpm" do
  version "0.1.0"
  sha256 "63368c8cbf39ccda501b1a66ce3bb28196d41cd4898a469e63754fcb7d724bd5"

  url "https://github.com/kdeldycke/mpm-app/releases/download/v#{version}/mpm.zip"
  name "mpm"
  desc "Menu bar app to upgrade the outdated packages of every package manager"
  homepage "https://github.com/kdeldycke/mpm-app"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "mpm.app"

  uninstall quit: "com.deldycke.mpm"

  zap trash: [
    "~/Library/Application Support/mpm-app",
    "~/Library/Preferences/com.deldycke.mpm.plist",
  ]
end

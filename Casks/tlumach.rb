# The Homebrew cask of Tlumach. The repository is its tap (Homebrew finds
# casks in Casks/):
#
#   brew tap jlab13/tlumach https://github.com/jlab13/tlumach
#   brew install --cask jlab13/tlumach/tlumach
#
# scripts/release.sh sets version and sha256 on each release.
#
# The app is signed but not notarized (no paid Apple Developer account), so
# Gatekeeper would refuse to open it; postflight clears the quarantine flag
# that the download put on it.
cask "tlumach" do
  version "0.1.0"
  sha256 "e395077accd3010f41779e69c997dba2b0fa259318e60548e10eb7a9ba1ebc14"

  url "https://github.com/jlab13/tlumach/releases/download/v#{version}/Tlumach-#{version}.dmg"
  name "Tlumach"
  desc "Keyboard-first translation panel for the menu bar"
  homepage "https://github.com/jlab13/tlumach"

  depends_on macos: :tahoe

  app "Tlumach.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-dr", "com.apple.quarantine", "{{appdir}}/Tlumach.app"],
        writable_paths: ["Tlumach.app"],
        writable_base:  :appdir
  end

  uninstall quit: "com.jlab13.tlumach"

  zap trash: "~/Library/Preferences/com.jlab13.tlumach.plist"
end

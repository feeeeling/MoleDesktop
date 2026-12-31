cask "moledesktop" do
  version "1.1.1"
  # Updated automatically by scripts/update-cask.sh upon release
  sha256 "8776656e8b22916688ca2798b744660f70cb63398218b79bde45412ad5bb9d4f"

  url "https://github.com/feeeeling/MoleDesktop/releases/download/v#{version}/MoleDesktop-#{version}-arm64.dmg",
      verified: "github.com/feeeeling/MoleDesktop/"
  name "MoleDesktop"
  desc "Native macOS system maintenance, storage, and telemetry workbench with built-in Mole engine"
  homepage "https://github.com/feeeeling/MoleDesktop"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "MoleDesktop.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args:         ["-dr", "com.apple.quarantine", "#{appdir}/MoleDesktop.app"],
                   must_succeed: false
  end

  zap trash: [
    "~/Library/Application Support/MoleDesktop",
    "~/Library/Caches/fit.mole.MoleDesktop",
    "~/Library/Preferences/fit.mole.MoleDesktop.plist",
    "~/Library/Saved Application State/fit.mole.MoleDesktop.savedState",
  ]

  caveats <<~EOS
    MoleDesktop includes a built-in open-source Mole CLI engine (GPL-3.0-or-later)
    so it works immediately out of the box.

    If you also install `brew install mole`, MoleDesktop will automatically prefer
    your system-installed Mole CLI whenever a newer version is available.
  EOS
end

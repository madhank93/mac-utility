cask "macutility" do
  version "0.1"
  sha256 "REPLACE_WITH_SHA256_PRINTED_BY_RELEASE_SH"

  url "https://github.com/madhank93/mac-utility/releases/download/v#{version}/MacUtility-#{version}.zip"
  name "Mac Utility"
  desc "Locks the keyboard and trackpad so they can be cleaned"
  homepage "https://github.com/madhank93/mac-utility"

  depends_on macos: :sonoma

  app "MacUtility.app"

  uninstall quit: "com.madhan.macutility"

  zap trash: [
    "~/Library/Preferences/com.madhan.macutility.plist",
    "~/Library/Saved Application State/com.madhan.macutility.savedState",
  ]

  caveats <<~EOS
    Mac Utility needs Accessibility permission on first launch.
    After uninstalling, remove the grant with:
      tccutil reset Accessibility com.madhan.macutility
  EOS
end

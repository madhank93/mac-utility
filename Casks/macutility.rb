cask "macutility" do
  version "0.1"
  sha256 "REPLACE_WITH_SHA256_PRINTED_BY_RELEASE_SH"

  url "https://github.com/madhank93/mac-utility/releases/download/v#{version}/MacUtility-#{version}.zip"
  name "Mac Utility"
  desc "Locks the keyboard and trackpad so they can be cleaned"
  homepage "https://github.com/madhank93/mac-utility"

  depends_on macos: :sonoma

  app "MacUtility.app"

  zap trash: "~/Library/Preferences/com.madhan.macutility.plist"
end

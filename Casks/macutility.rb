cask "macutility" do
  version "0.1"
  sha256 "REPLACE_WITH_SHA256_PRINTED_BY_RELEASE_SH"

  # OWNER/REPO: replace with the GitHub repository once it exists.
  url "https://github.com/OWNER/REPO/releases/download/v#{version}/MacUtility-#{version}.zip"
  name "Mac Utility"
  desc "Locks the keyboard and trackpad so they can be cleaned"
  homepage "https://github.com/OWNER/REPO"

  depends_on macos: :sonoma

  app "MacUtility.app"

  zap trash: "~/Library/Preferences/com.madhan.macutility.plist"
end

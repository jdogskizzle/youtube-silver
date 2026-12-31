# Silver

A personal YouTube client for iPhone and Mac with native screens, tabs, ad blocking,
SponsorBlock, DeArrow and Return YouTube Dislike. Requires iOS 15 or macOS 13.

## How it works

Feeds, search, the watch screen and the player controls are native. Behind them
is one YouTube web page, kept loaded and showing only the video. It makes the
data requests and plays the video, so YouTube's own player still handles
playback checks and reports watch history.

Tabs share that one player. Each remembers its position, and switching reopens
the video there. The page always believes it is large, because YouTube chooses
picture quality from the player's size.

- `Silver/Phone` and `SilverMac`: the windows and player controls of each app. The
  rest of `Silver` is in both.
- `Silver/Core`: reads responses, plans skips, formats titles and defines the
  settings. Uses no Apple frameworks beyond Foundation, so it tests on Linux.
- `Silver/Resources/player.js`: data requests, starting videos, quality, captions.
- `Silver/Resources/bridge.js`: links the native controls to the video.
- `Silver/Resources/adblock.js`: ad removal.
- `Silver/CommunityData.swift`: the SponsorBlock, DeArrow and dislike servers.
- `Silver/YouTubeAPI.swift`: every request made to YouTube.
- `Silver/Core/TabSync.swift`: how changes made on several devices are merged.
- `Silver/CloudSync.swift` and `Silver/TabStore.swift`: exchange them through iCloud.
- `Silver/Router.swift`: which page is open, and where links lead.

## The same tabs on all devices

Open videos, positions and recently closed videos are kept in the person's private
iCloud storage. While in use, the apps ask for news every few seconds. The device
that last started playing a video decides its position, so late reports from the
other are ignored. When one device starts a video that another is playing, the other
stops.

This needs the following in the developer account:

- An iCloud container, `iCloud.com.jdogskizzle.silver`, turned on for the App IDs of
  both apps.
- In the container's production schema, a record type `Tab` with a field `data` of
  type Bytes.
- A Developer ID provisioning profile for `com.jdogskizzle.silver.mac`, as base64 in
  the repository secret `MAC_PROFILE`.

## Install on iPhone

Every change to the app on `main` is signed and sent to TestFlight, for the
developer's own team only. This needs an app in App Store Connect with the bundle
ID `com.jdogskizzle.silver.<Team ID>`, and these repository secrets for Actions:

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | Team ID, from the developer account's membership details |
| `APP_STORE_CONNECT_KEY_ID` | Key ID of a team API key with the Admin role |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID, shown above the list of keys |
| `APP_STORE_CONNECT_KEY` | Everything in the key's `.p8` file |

TestFlight builds last 90 days. Run the Build workflow by hand for a fresh one.
Each run also keeps an unsigned IPA, `Silver-unsigned-ipa`, for sideloading.

## Install on a Mac

Open `Silver.dmg` from the [latest release](https://github.com/jdogskizzle/youtube-silver/releases/latest)
and drag Silver to Applications. From then on it downloads new versions by itself
and puts them in place when it quits, using [Sparkle](https://sparkle-project.org).

Every change to the app on `main` is released this way. Besides the secrets above,
this needs three more, which `scripts/set-up-mac-releases.sh` makes. Run it on a Mac
signed in to GitHub in the browser:

| Secret | Value |
|---|---|
| `DEVELOPER_ID_CERTIFICATE` | Developer ID Application certificate and its key, as base64 of a `.p12` file |
| `DEVELOPER_ID_PASSWORD` | Password of that file |
| `UPDATE_KEY` | Key that signs updates. Installed copies accept no other |

`silver://open?url=` followed by a YouTube link opens it in the Mac app.

## Check it works

The account screen links to Diagnostics, which shows how long each video took to
start, the picture quality offered and delivered, watch-time reports, ads removed and segments skipped.

## Develop

Run `node --test tests/*.test.js` and `swift test`. On a Mac, run
`xcodegen generate` and open `Silver.xcodeproj`, which is not committed. Running
the Build workflow by hand can also test each app against YouTube, and check that the Mac app updates itself.

## Planned

Shorts, liking comments and replying to them.

Dislike counts come from [Return YouTube Dislike](https://returnyoutubedislike.com).
Uses SponsorBlock and DeArrow data from [sponsor.ajay.app](https://sponsor.ajay.app),
licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).

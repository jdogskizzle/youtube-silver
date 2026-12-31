# Silver

A personal iOS YouTube client with native screens, tabs, background play, ad
blocking, SponsorBlock, DeArrow and Return YouTube Dislike. Requires iOS 15 or later.

## How it works

Feeds, search, the watch screen and the player controls are native. Behind them
is one YouTube web page, kept loaded and showing only the video. It makes the
data requests and plays the video, so YouTube's own player still handles
playback checks and reports watch history.

Tabs share that one player. Each remembers its position, and switching reopens
the video there. The page always believes it is large, because YouTube chooses
picture quality from the player's size.

- `Silver/Core`: reads responses, plans skips, formats titles and defines the
  settings. Has no iOS code, so it tests on Linux.
- `Silver/Resources/player.js`: data requests, starting videos, quality, captions.
- `Silver/Resources/bridge.js`: links the native controls to the video.
- `Silver/Resources/adblock.js`: ad removal.
- `Silver/CommunityData.swift`: the SponsorBlock, DeArrow and dislike servers.
- `Silver/YouTubeAPI.swift`: every request made to YouTube.
- `Silver/Router.swift`: which page is open, and where links lead.

## Install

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

## Check it works

The account screen links to Diagnostics, which shows how long each video took to
start, the picture quality offered and delivered, watch-time reports, ads removed and segments skipped.

## Develop

Run `node --test tests/*.test.js` and `swift test`. On a Mac, run
`xcodegen generate` and open `Silver.xcodeproj`, which is not committed. Running
the Build workflow by hand can also test the app in a simulator against YouTube.

## Planned

Shorts, liking comments and replying to them.

Dislike counts come from [Return YouTube Dislike](https://returnyoutubedislike.com).
Uses SponsorBlock and DeArrow data from [sponsor.ajay.app](https://sponsor.ajay.app),
licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).

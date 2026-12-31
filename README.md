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

1. Open the latest **Build** run under Actions and download `Silver-unsigned-ipa`.
2. Unzip it to get `Silver.ipa`.
3. Sign and install it with AltStore, SideStore or Sideloadly.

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

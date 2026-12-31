# Silver

A personal iOS YouTube client with native screens, ad blocking and
SponsorBlock. Requires iOS 15 or later.

## How it works

Feeds, search, the watch screen and the player controls are native. Behind them
is one YouTube web page, kept loaded and showing only the video. It makes the
data requests and plays the video, so YouTube's own player still handles
playback checks and reports watch history.

Tabs share that one player. Each remembers its position, and switching reopens
the video there. The page always believes it is large, because YouTube chooses
picture quality from the player's size.

- `Silver/Core`: reads YouTube's responses. Has no iOS code, so it tests on Linux.
- `Silver/Resources/player.js`: data requests and starting videos.
- `Silver/Resources/bridge.js`: links the native controls to the video.
- `Silver/Resources/adblock.js`, `sponsorblock.js`: ad removal and skipping.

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

DeArrow, SponsorBlock categories, background audio, Picture in Picture,
Shorts, comments, likes, subscribing and captions.

Segment data comes from [SponsorBlock](https://sponsor.ajay.app).

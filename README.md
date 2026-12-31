# Silver

A personal iOS YouTube client: YouTube's mobile site in a native shell, with
ad blocking and SponsorBlock. Requires iOS 15 or later.

**Status:** one-tab prototype, to prove sign-in, watch history, ad removal and
segment skipping work before building further.

## Install

1. Open the latest **Build** run under Actions and download `Silver-unsigned-ipa`.
2. Unzip it to get `Silver.ipa`.
3. Sign and install it with AltStore, SideStore or Sideloadly.

## Check the prototype

The stethoscope button shows live results for each of these:

1. Sign in through YouTube's own page. A throwaway account is safest.
2. Watch a video for a minute, then look for it in your history on another device.
3. Play several videos that normally have ads.
4. Play a video with a known sponsor segment and see if it skips.

## Develop

Run the script tests with `node --test tests/*.test.js`. On a Mac, run
`xcodegen generate` and open `Silver.xcodeproj`, which is not committed.

## Planned

Tabs, DeArrow, SponsorBlock categories, background audio and Picture in Picture.

Segment data comes from [SponsorBlock](https://sponsor.ajay.app).

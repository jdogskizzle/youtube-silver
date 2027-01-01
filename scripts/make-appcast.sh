#!/bin/bash
# Prints the list of updates that installed copies read, with one entry.
# usage: UPDATE_KEY=… make-appcast.sh ARCHIVE URL VERSION BUILD
set -euo pipefail
tool=$(find build/SourcePackages/artifacts -path '*bin/sign_update' -type f | head -1)
signature=$(printf '%s\n' "$UPDATE_KEY" | "$tool" --ed-key-file - "$1")
cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Silver</title>
    <item>
      <title>Silver $3</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$4</sparkle:version>
      <sparkle:shortVersionString>$3</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <enclosure url="$2" type="application/octet-stream" $signature />
    </item>
  </channel>
</rss>
XML

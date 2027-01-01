#!/bin/bash
# Packs an app for installed copies to update to. Not as a disk image, because
# macOS now and then fails to open one, and a zip needs no mounting.
# usage: make-update.sh APP ZIP
set -euo pipefail
ditto -c -k --sequesterRsrc --keepParent "$1" "$2"

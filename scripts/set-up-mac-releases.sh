#!/bin/bash
# Run once on your own Mac. Makes what is needed to sign the Mac app and its
# updates, and copies each secret for you to paste into GitHub.
set -euo pipefail
umask 077
secrets=https://github.com/jdogskizzle/youtube-silver/settings/secrets/actions/new
folder="$HOME/Silver signing"
openssl=/usr/bin/openssl
mkdir -p "$folder"
cd "$folder"

pause() { read -r -p "$1 Then press Return. " _ < /dev/tty; }

if [ ! -s certificate.cer ]; then
  [ -s private.key ] || $openssl genrsa -out private.key 2048 2> /dev/null
  $openssl req -new -key private.key -subj "/CN=Silver" -out "Upload this to Apple.certSigningRequest"
  echo "1. Apple's site and a folder will open."
  echo "   Choose \"Developer ID Application\", then \"G2 Sub-CA\", and upload"
  echo "   \"Upload this to Apple.certSigningRequest\". Then click Download."
  open "https://developer.apple.com/account/resources/certificates/add"
  open .
  pause "   Do that now."
  # The one that belongs to this key, whatever it was saved as.
  ours=$($openssl rsa -in private.key -noout -modulus 2> /dev/null)
  for file in "$HOME"/Downloads/*.cer; do
    [ -e "$file" ] || continue
    if [ "$($openssl x509 -inform DER -in "$file" -noout -modulus 2> /dev/null)" = "$ours" ]; then
      $openssl x509 -inform DER -in "$file" -noout -subject | grep -q "Developer ID Application" ||
        { echo "That certificate is of another type. Choose Developer ID Application."; exit 1; }
      cp "$file" certificate.cer
    fi
  done
  [ -s certificate.cer ] || { echo "The certificate is not in Downloads. Download it, then run this again."; exit 1; }
fi

[ -s password.txt ] || $openssl rand -hex 24 > password.txt
[ -s update.key ] || $openssl rand -base64 32 > update.key
curl -fsS https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer | $openssl x509 -inform DER -out apple.pem
$openssl x509 -inform DER -in certificate.cer -out certificate.pem
$openssl pkcs12 -export -inkey private.key -in certificate.pem -certfile apple.pem \
  -passout file:password.txt -out certificate.p12

echo "2. Three secrets to add on GitHub. Each is copied, ready to paste."
add() { # add NAME VALUE
  printf '%s' "$2" | pbcopy
  open "$secrets"
  echo "   Name:   $1"
  pause "   Secret: paste it, and click Add secret."
}
add DEVELOPER_ID_CERTIFICATE "$(base64 < certificate.p12 | tr -d '\n')"
add DEVELOPER_ID_PASSWORD "$(cat password.txt)"
add UPDATE_KEY "$(cat update.key)"
printf '' | pbcopy

echo "Done. Keep the folder \"$folder\" private and backed up."
echo "Without its update.key, copies you already installed can't be updated."

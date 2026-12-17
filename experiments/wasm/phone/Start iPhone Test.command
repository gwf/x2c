#!/bin/zsh
# Double-click the copy in the prepared kit. Keep this Terminal open.
set -eu
set -o pipefail
cd -- "${0:A:h}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if [[ "${1:-}" == --local ]]; then
  ip=127.0.0.1
else
  ip=$(ipconfig getifaddr en0) || { echo 'Connect this Mac to Wi-Fi first.'; exit 1; }
fi
umask 077
mkdir -p results
report="results/$(date +%Y%m%d-%H%M%S).txt"
echo "Saving test results in $PWD/$report"
echo 'Keep this window open. Press Control-C to stop the test server.'
node serve.mjs try "$ip" | {
  read -r url
  echo "$url"
  dev=$(xcode-select -p 2>/dev/null || true)
  swift="$dev/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
  if [[ -x "$swift" ]]; then
    png=$(mktemp -d /tmp/x2c-qr.XXXXXXXX)/phone.png
    if "$swift" -sdk "$dev/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk" qr.swift "$url" "$png" </dev/null; then
      echo "QR code saved to $png"
      if [[ "$ip" != 127.0.0.1 ]]; then
        echo 'Scan with the iPhone camera. Open in Safari on the same Wi-Fi.'
        open -a Preview "$png" || true
      fi
    fi
  fi
  tee "$report"
}

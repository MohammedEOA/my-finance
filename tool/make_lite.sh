#!/usr/bin/env bash
# Turns this checkout into the light edition («النسخة الخفيفة») for other
# people: no on-phone reading model, barcode reader, bank statement PDF reader
# or location, so the APK is much smaller. Run it only in a throwaway copy
# (CI does it after the full APK is built): it changes files in place.
set -euo pipefail
cd "$(dirname "$0")/.."

# The files under lite/lib take the place of their twins under lib.
cp -R lite/lib/. lib/

# Their libraries are left out.
for dep in flutter_gemma mobile_scanner syncfusion_flutter_pdf geolocator; do
  sed -i "/^  $dep:/d" pubspec.yaml
done

# Tests use the full edition's libraries.
rm -rf test

# What the model library asked the phone for.
sed -i '/uses-native-library/d' android/app/src/main/AndroidManifest.xml
echo "light edition ready"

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

# The owner's own specs guides stay out (the guide itself works, empty).
sed -i '/assets\/specs_seed.json/d' pubspec.yaml
rm -f assets/specs_seed.json

# Tests use the full edition's libraries.
rm -rf test

# What the model library asked the phone for.
manifest=android/app/src/main/AndroidManifest.xml
sed -i '/uses-native-library/d' "$manifest"

# No reading of text messages and no location: Google Play Protect blocks an app
# installed from a file that can receive SMS. The bank messages feature is hidden.
sed -i '/android.permission.RECEIVE_SMS/d; /ACCESS_FINE_LOCATION/d; /ACCESS_COARSE_LOCATION/d' "$manifest"
perl -0pi -e 's/\s*<receiver\s+android:name="\.BankSmsReceiver".*?<\/receiver>//s' "$manifest"
if grep -q 'SMS' "$manifest"; then echo "SMS still in the manifest"; exit 1; fi
echo "light edition ready"

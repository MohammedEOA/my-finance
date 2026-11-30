// The light edition (tool/make_lite.sh) swaps this file for
// lite/lib/edition.dart. It leaves out the on-phone reading model, the barcode
// reader, the bank statement reader and location, for a much smaller download.

/// True in the light edition.
const isLite = false;

/// The file of this edition in each release.
const apkName = 'my-finance.apk';

/// Where this edition's newest build is published in the releases repository.
/// The light one has its own fixed release «lite», so builds up to 0.9.36
/// (which take the first .apk of the latest release) never see its file.
const releasePath = 'releases/latest';

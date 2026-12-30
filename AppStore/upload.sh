#!/bin/zsh
# Uploads an exported TAER iOS IPA to App Store Connect (TestFlight/App Store).
#
#   ASC_KEY_ID=... ASC_ISSUER_ID=... AppStore/upload.sh path/to/TAER.ipa
#
# The API key file is read from ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8
# (or ASC_KEY_PATH). The App Store Connect app record for is.nnv.taer must exist.
set -euo pipefail

if [[ "${1:-}" == "" ]]; then
    echo "usage: ASC_KEY_ID=... ASC_ISSUER_ID=... AppStore/upload.sh <TAER.ipa>" >&2
    exit 1
fi
ipa="$1"
: "${ASC_KEY_ID:?set ASC_KEY_ID}"
: "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
asc_key_path="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
if [[ ! -f "$asc_key_path" ]]; then
    echo "error: API key not found at $asc_key_path" >&2
    exit 1
fi
if [[ ! -f "$ipa" ]]; then
    echo "error: IPA not found at $ipa" >&2
    exit 1
fi

xcrun altool --upload-app -f "$ipa" -t ios \
    --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"

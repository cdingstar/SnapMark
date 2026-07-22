#!/usr/bin/env bash
set -euo pipefail

IDENTITY_NAME="${SNAPMARK_LOCAL_CODE_SIGN_IDENTITY:-SnapMark Local Code Signing}"
SUPPORT_DIR="${HOME}/Library/Application Support/SnapMark/Signing"
CERT_PATH="${SUPPORT_DIR}/SnapMarkLocalCodeSigning.cer"
KEY_PATH="${SUPPORT_DIR}/SnapMarkLocalCodeSigning.key"
P12_PATH="${SUPPORT_DIR}/SnapMarkLocalCodeSigning.p12"
P12_PASSWORD="SnapMarkLocalCodeSigning"

find_identity_hash() {
  security find-identity -v -p codesigning 2>/dev/null \
    | awk -v name="\"${IDENTITY_NAME}\"" 'index($0, name) { print $2; exit }'
}

EXISTING_HASH="$(find_identity_hash)"
if [[ -n "${EXISTING_HASH}" ]]; then
  printf '%s\n' "${EXISTING_HASH}"
  exit 0
fi

mkdir -p "${SUPPORT_DIR}"
chmod 700 "${SUPPORT_DIR}"
rm -f "${CERT_PATH}" "${KEY_PATH}" "${P12_PATH}"

openssl req \
  -x509 \
  -newkey rsa:2048 \
  -keyout "${KEY_PATH}" \
  -out "${CERT_PATH}" \
  -days 3650 \
  -nodes \
  -subj "/CN=${IDENTITY_NAME}/" \
  -addext "basicConstraints=critical,CA:TRUE" \
  -addext "keyUsage=critical,digitalSignature,keyCertSign" \
  -addext "extendedKeyUsage=codeSigning" \
  >/dev/null 2>&1

openssl pkcs12 \
  -export \
  -legacy \
  -inkey "${KEY_PATH}" \
  -in "${CERT_PATH}" \
  -out "${P12_PATH}" \
  -name "${IDENTITY_NAME}" \
  -passout "pass:${P12_PASSWORD}" \
  >/dev/null 2>&1

security import "${P12_PATH}" -P "${P12_PASSWORD}" -A -T /usr/bin/codesign >/dev/null
security add-trusted-cert \
  -d \
  -r trustRoot \
  -p codeSign \
  -k "${HOME}/Library/Keychains/login.keychain-db" \
  "${CERT_PATH}" \
  >/dev/null 2>&1 || true

EXISTING_HASH="$(find_identity_hash)"
if [[ -n "${EXISTING_HASH}" ]]; then
  printf '%s\n' "${EXISTING_HASH}"
  exit 0
fi

echo "failed to create local code signing identity: ${IDENTITY_NAME}" >&2
exit 1

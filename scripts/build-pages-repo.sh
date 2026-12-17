#!/usr/bin/env bash
set -euo pipefail

# Assemble a multi-arch Flatpak OSTree repository + metadata files for static hosting (e.g. GitHub Pages).
#
# Usage:
#   scripts/build-pages-repo.sh <output-site-dir> <base-url> <homepage-url> <input-repo-dir>...
#
# Optional environment variables for GPG signing:
#   GPG_KEY_ID      Key ID/fingerprint imported in GPG_HOMEDIR (or default GNUPGHOME)
#   GPG_HOMEDIR     Path to GPG homedir (optional)

if [[ $# -lt 4 ]]; then
  echo "Usage: $0 <output-site-dir> <base-url> <homepage-url> <input-repo-dir>..." >&2
  exit 1
fi

SITE_DIR="$1"
BASE_URL="${2%/}"
HOMEPAGE_URL="${3%/}"
shift 3
INPUT_REPOS=("$@")

REPO_DIR="${SITE_DIR}/repo"
REPO_URL="${BASE_URL}/repo"
APP_ID="com.larksuite.suite"
BRANCH="stable"

rm -rf "${SITE_DIR}"
mkdir -p "${REPO_DIR}"

ostree init --mode=archive --repo="${REPO_DIR}"

for src_repo in "${INPUT_REPOS[@]}"; do
  if [[ ! -d "${src_repo}" ]]; then
    echo "Input repo directory not found: ${src_repo}" >&2
    exit 1
  fi
  ostree pull-local --repo="${REPO_DIR}" "${src_repo}"
done

# Drop pre-existing unsigned appstream refs from build repos so
# flatpak build-update-repo always regenerates and GPG-signs them fresh.
while IFS= read -r ref; do
  case "${ref}" in
    appstream/*|appstream2/*)
      ostree --repo="${REPO_DIR}" refs --delete "${ref}"
      ;;
  esac
done < <(ostree --repo="${REPO_DIR}" refs)

UPDATE_ARGS=(
  --title="Lark Flatpak Repository"
  --comment="Unofficial Flatpak repository for Lark desktop client"
  --homepage="${HOMEPAGE_URL}"
  --prune
  --generate-static-deltas
)

GPG_KEY_B64=""
if [[ -n "${GPG_KEY_ID:-}" ]]; then
  GPG_ARGS=()
  SIGN_ARGS=(--gpg-sign="${GPG_KEY_ID}")
  if [[ -n "${GPG_HOMEDIR:-}" ]]; then
    GPG_ARGS+=(--homedir "${GPG_HOMEDIR}")
    SIGN_ARGS+=(--gpg-homedir="${GPG_HOMEDIR}")
    UPDATE_ARGS+=(--gpg-homedir="${GPG_HOMEDIR}")
  fi
  flatpak build-sign "${SIGN_ARGS[@]}" "${REPO_DIR}"
  UPDATE_ARGS+=(--gpg-sign="${GPG_KEY_ID}")
  GPG_KEY_B64="$(gpg "${GPG_ARGS[@]}" --export "${GPG_KEY_ID}" | base64 -w0)"
fi

flatpak build-update-repo "${UPDATE_ARGS[@]}" "${REPO_DIR}"

if [[ -n "${GPG_KEY_ID:-}" ]]; then
  if [[ ! -f "${REPO_DIR}/summary.sig" ]]; then
    echo "Expected signed summary.sig was not generated." >&2
    exit 1
  fi
  while IFS= read -r ref; do
    if ! ostree --repo="${REPO_DIR}" show --print-detached-metadata-key=ostree.gpgsigs "${ref}" >/dev/null 2>&1; then
      echo "Ref is missing GPG signature: ${ref}" >&2
      exit 1
    fi
  done < <(ostree --repo="${REPO_DIR}" refs)
fi

# Generate .flatpakrepo
{
  echo "[Flatpak Repo]"
  echo "Title=Lark Flatpak Repository"
  echo "Url=${REPO_URL}"
  echo "Homepage=${HOMEPAGE_URL}"
  echo "Comment=Flatpak repository for Lark desktop client"
  echo "Description=Automated Flatpak repository for Lark desktop client (com.larksuite.suite)"
  echo "Icon=${BASE_URL}/icon.svg"
  if [[ -n "${GPG_KEY_B64}" ]]; then
    echo "GPGKey=${GPG_KEY_B64}"
  fi
} > "${SITE_DIR}/lark.flatpakrepo"

# Generate .flatpakref
{
  echo "[Flatpak Ref]"
  echo "Title=Lark"
  echo "Name=${APP_ID}"
  echo "Branch=${BRANCH}"
  echo "Url=${REPO_URL}"
  echo "IsRuntime=false"
  echo "RuntimeRepo=https://dl.flathub.org/repo/flathub.flatpakrepo"
  echo "SuggestRemoteName=lark"
  if [[ -n "${GPG_KEY_B64}" ]]; then
    echo "GPGKey=${GPG_KEY_B64}"
  fi
} > "${SITE_DIR}/${APP_ID}.flatpakref"

cp com.larksuite.suite.svg "${SITE_DIR}/icon.svg"
touch "${SITE_DIR}/.nojekyll"

VERSION="$(sed -n 's/.*<release version="\([^"]*\)".*/\1/p' com.larksuite.suite.metainfo.xml | head -n1)"
VERSION="${VERSION:-unknown}"

cat > "${SITE_DIR}/index.html" <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Lark Flatpak Repository</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; max-width: 720px; margin: 3rem auto; padding: 0 1.25rem; line-height: 1.6; color: #1f2328; }
    header { display: flex; align-items: center; gap: 1rem; margin-bottom: 1.5rem; }
    img { width: 56px; height: 56px; border-radius: 12px; }
    pre { background: #f6f8fa; padding: 1rem; border-radius: 8px; overflow-x: auto; }
    code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
    a { color: #0969da; }
  </style>
</head>
<body>
  <header>
    <img src="icon.svg" alt="Lark">
    <div>
      <h1 style="margin:0;">Lark Flatpak Repository</h1>
      <div style="color:#57606a;">Latest version: <strong>${VERSION}</strong> · App ID: <code>${APP_ID}</code></div>
    </div>
  </header>

  <h2>Install</h2>
  <p>Add the repository and install Lark (automatically stays up to date via <code>flatpak update</code>):</p>
  <pre><code>flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak remote-add --user --if-not-exists lark ${BASE_URL}/lark.flatpakrepo
flatpak install --user lark ${APP_ID}</code></pre>

  <p>Or install directly via <a href="${APP_ID}.flatpakref">${APP_ID}.flatpakref</a>:</p>
  <pre><code>flatpak install --user ${BASE_URL}/${APP_ID}.flatpakref</code></pre>

  <h2>Links</h2>
  <ul>
    <li><a href="lark.flatpakrepo">lark.flatpakrepo</a></li>
    <li><a href="${APP_ID}.flatpakref">${APP_ID}.flatpakref</a></li>
    <li><a href="${HOMEPAGE_URL}">Source Repository</a></li>
  </ul>
</body>
</html>
EOF

echo "Built Flatpak Pages site at ${SITE_DIR} (version ${VERSION})."

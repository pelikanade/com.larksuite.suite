# Lark Flatpak (`com.larksuite.suite`)

Flatpak packaging for the official [Lark](https://www.larksuite.com/zh_cn/download) desktop client (`x86_64` and `aarch64`), using Flatpak `extra-data` to fetch and verify the upstream `.deb` package at install time.

## Prerequisites

Install the Freedesktop runtime/SDK and Electron BaseApp from Flathub:

```bash
flatpak install --user flathub \
  org.freedesktop.Platform//26.08 \
  org.freedesktop.Sdk//26.08 \
  org.electronjs.Electron2.BaseApp//26.08
```

Binary build and validation tools (`flatpak-builder`, `appstreamcli`, `desktop-file-validate`, `bsdtar`, `jq`, `curl`, `ostree`) are managed via [`devenv`](https://devenv.sh/).

## Usage

Enter the development shell or run scripts via `devenv`:

```bash
# Validate .desktop and AppStream metainfo
devenv shell -- validate-flatpak

# Build Flatpak and export to local OSTree repo (./repo)
devenv shell -- build-flatpak

# Build and install for the current user
devenv shell -- install-flatpak

# Run Lark
flatpak run com.larksuite.suite

# Check latest upstream Linux .deb release from Lark API
devenv shell -- check-lark-update

# Update manifest & metainfo to latest upstream version
devenv shell -- update-lark
```

## Automated Updates & Flatpak Repository (GitHub Pages)

1. Enable GitHub Pages in repository **Settings -> Pages** and set **Source** to **GitHub Actions**.
2. [`.github/workflows/auto-update.yml`](.github/workflows/auto-update.yml) runs daily (`02:17 UTC`) and via manual `workflow_dispatch`:
   - Queries `https://www.larksuite.com/api/downloads` for `Linux_deb_x64` and `Linux_deb_arm`.
   - When a newer version is available (with matching `x86_64` and `aarch64` versions), downloads both `.deb` packages, verifies MD5 against the API, computes exact SHA-256 and byte sizes, updates `com.larksuite.suite.yaml` and `com.larksuite.suite.metainfo.xml`, validates everything, commits, and pushes tag `v<version>-1` (packaging-only revisions for the same upstream version can be tagged manually as `v<version>-2`, `v<version>-3`, etc.).
   - Automatically invokes [`.github/workflows/publish-repo.yml`](.github/workflows/publish-repo.yml) to publish the updated multi-arch (`x86_64` + `aarch64`) OSTree repository to GitHub Pages.
3. [`.github/workflows/publish-repo.yml`](.github/workflows/publish-repo.yml) also runs on any manually pushed `v*` tag or `workflow_dispatch`.
   - Optional GPG signing: add `GPG_PRIVATE_KEY` (and `GPG_PASSPHRASE` if encrypted) in repository Secrets to GPG-sign the OSTree commits and embed `GPGKey` in `lark.flatpakrepo` and `com.larksuite.suite.flatpakref`.

### Installing from the GitHub Pages Remote

```bash
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak remote-add --user --if-not-exists lark https://<owner>.github.io/<repo>/lark.flatpakrepo
flatpak install --user lark com.larksuite.suite
```

Updates can then be installed anytime via:

```bash
flatpak update --user com.larksuite.suite
```

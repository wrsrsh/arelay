#!/bin/sh
# Install the latest release without sudo. Inspect this script before running it.
set -eu
umask 077

REPO="wrsrsh/arelay"
PREFIX="${ARELAY_PREFIX:-$HOME/.local}"
VERSION="${ARELAY_VERSION:-latest}"
case "$(uname -s)" in Darwin|Linux) ;; *) echo 'arelay supports macOS and Linux.' >&2; exit 1 ;; esac
command -v curl >/dev/null 2>&1 || { echo 'curl is required.' >&2; exit 1; }
command -v node >/dev/null 2>&1 || { echo 'Node.js 22.20+ or 24.5+ is required. On macOS: brew install node' >&2; exit 1; }
# 22.20 and 24.5 are the first releases on OpenSSL 3.5 (hybrid X25519MLKEM768 TLS by default); 23.x never got it.
node -e 'const [a, b] = process.versions.node.split(".").map(Number); if (a < 22 || (a === 22 && b < 20) || a === 23 || (a === 24 && b < 5)) process.exit(1)' || { echo 'Node.js 22.20+ or 24.5+ is required.' >&2; exit 1; }
case "$PREFIX" in /*) ;; *) echo 'ARELAY_PREFIX must be an absolute path.' >&2; exit 1 ;; esac
case "$VERSION" in latest) BASE="https://github.com/$REPO/releases/latest/download" ;; v[0-9]*) BASE="https://github.com/$REPO/releases/download/$VERSION" ;; *) echo 'ARELAY_VERSION must be latest or a v-prefixed release tag.' >&2; exit 1 ;; esac

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
curl --proto '=https' --tlsv1.2 -fsSL "$BASE/arelay.tar.gz" -o "$TMP/arelay.tar.gz"
curl --proto '=https' --tlsv1.2 -fsSL "$BASE/SHA256SUMS" -o "$TMP/SHA256SUMS"
(
  cd "$TMP"
  # Only verify the expected archive. Never let a checksum file select local paths.
  awk '$2 == "arelay.tar.gz" && length($1) == 64 && $1 !~ /[^0-9a-f]/ { print; found++ } END { if (found != 1) exit 1 }' SHA256SUMS > expected.sha256
  if command -v sha256sum >/dev/null 2>&1; then sha256sum -c expected.sha256 >/dev/null
  else shasum -a 256 -c expected.sha256 >/dev/null; fi
)
# Reject unexpected archive paths/types before extracting a downloaded release.
tar -tzf "$TMP/arelay.tar.gz" > "$TMP/entries"
awk 'seen[$0]++ { exit 1 } END { if (NR != 5) exit 1 }' "$TMP/entries"
tar -tvzf "$TMP/arelay.tar.gz" | awk 'substr($0, 1, 1) != "-" { exit 1 }'
while IFS= read -r entry; do
  case "$entry" in arelay.mjs|LICENSE|README.md|THIRD_PARTY_NOTICES.md|LICENSE.openai-codex) ;; *) echo "Unexpected archive entry: $entry" >&2; exit 1 ;; esac
done < "$TMP/entries"
mkdir "$TMP/unpack"
tar -xzf "$TMP/arelay.tar.gz" -C "$TMP/unpack"
for file in arelay.mjs LICENSE README.md THIRD_PARTY_NOTICES.md LICENSE.openai-codex; do
  [ -f "$TMP/unpack/$file" ] && [ ! -L "$TMP/unpack/$file" ] || { echo "Invalid release file: $file" >&2; exit 1; }
done
ACTUAL=$(node "$TMP/unpack/arelay.mjs" --version)
case "$ACTUAL" in *[!0-9.]*|'') echo 'Invalid release version.' >&2; exit 1 ;; esac
TARGET="$PREFIX/share/arelay/versions/$ACTUAL"
mkdir -p "$TARGET" "$PREFIX/bin"
if [ -e "$PREFIX/bin/arelay" ] || [ -L "$PREFIX/bin/arelay" ]; then
  [ -L "$PREFIX/bin/arelay" ] && [ "$(readlink "$PREFIX/bin/arelay")" = "$PREFIX/share/arelay/current/arelay.mjs" ] || { echo "$PREFIX/bin/arelay already exists and is not managed by this installer." >&2; exit 1; }
fi
cp "$TMP/unpack/"* "$TARGET/"
chmod 755 "$TARGET/arelay.mjs"
# -n avoids following an existing current-directory symlink on macOS and Linux.
ln -sfn "$TARGET" "$PREFIX/share/arelay/current"
ln -sfn "$PREFIX/share/arelay/current/arelay.mjs" "$PREFIX/bin/arelay"
if [ "${ARELAY_NO_SERVICE:-0}" = 1 ]; then
  printf 'arelay %s installed. Run arelay install to connect.\n' "$ACTUAL"
# Give curl | sh a keyboard; the CLI handles CI, TERM and ARELAY_NO_TUI.
elif [ -t 1 ] && ( : </dev/tty ) 2>/dev/null; then
  "$PREFIX/bin/arelay" install </dev/tty
else
  "$PREFIX/bin/arelay" install --no-interactive
fi
case ":$PATH:" in *":$PREFIX/bin:"*) ;; *) printf 'Add %s/bin to your shell PATH.\n' "$PREFIX" ;; esac

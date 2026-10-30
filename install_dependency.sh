#!/bin/bash
# Fetch the assets the app bundle needs that are not built from source: the
# mihomo core, the GeoIP database, and the web dashboard. Every download is
# verified against a pin — mihomo in Waypoint/goWaypoint/mihomo.sha256 (tag,
# commit and per-asset hashes), the rest in assets.sha256 — so an upstream
# release moving underneath us fails the bootstrap instead of silently changing
# what gets shipped.
#
#     ./install_dependency.sh              verify the pins, then install
#     ./install_dependency.sh --official   install the pinned official mihomo
#                                          binaries instead of building from
#                                          source; needs no Go toolchain
#     ./install_dependency.sh --update     re-pin the assets in assets.sha256
#     ./install_dependency.sh --strict     abort if the GeoIP database no
#                                          longer matches its pin
#
# The GeoIP database is the one asset upstream replaces in place, roughly daily,
# under a release tag that is literally "latest". There is no immutable version
# to pin, so a hash mismatch there cannot tell a legitimate republish from a
# tampered one, and it aborts only with --strict: by default the bootstrap says
# what changed and carries on. Every other pin is immutable, and a mismatch
# there still fails.
#
# --update trusts whatever upstream is serving at that moment; review the new
# bytes before committing the refreshed pins.
#
# Building from source is the default because it is the only mode that ties the
# shipped binary to the pinned tag and commit. --official is checksum-verified
# too, but against hashes computed from an upstream build that embeds its own
# wall-clock timestamp, so it cannot be proven to match that source.
set -euo pipefail

cd "$(dirname "$0")"

update=0
official=0
strict=0
while [ $# -gt 0 ]; do
    case "$1" in
        --update) update=1 ;;
        --official) official=1 ;;
        --strict) strict=1 ;;
        *)
            echo "usage: $0 [--update] [--official] [--strict]" >&2
            exit 2
            ;;
    esac
    shift
done

# shellcheck source=assets.sha256
. ./assets.sha256

echo "==> mihomo core"
# Not an array expansion: macOS ships bash 3.2, where "${arr[@]}" on an empty
# array trips `set -u`.
if [ "$official" = 1 ]; then
    (cd Waypoint/goWaypoint && python3 bundle_mihomo.py --official)
else
    (cd Waypoint/goWaypoint && python3 bundle_mihomo.py)
fi

echo "==> GeoIP database"
country_mmdb="https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/country.mmdb"
curl -fsSL -o Country.mmdb "$country_mmdb"
mmdb_actual=$(shasum -a 256 Country.mmdb | cut -d' ' -f1)
if [ "$mmdb_actual" != "$mmdb_sha256" ]; then
    if [ "$update" = 1 ]; then
        mmdb_sha256=$mmdb_actual
        echo "note: re-pinned Country.mmdb to $mmdb_sha256"
    elif [ "$strict" = 1 ]; then
        echo "error: Country.mmdb does not match the pinned hash" >&2
        echo "  pinned: $mmdb_sha256" >&2
        echo "  actual: $mmdb_actual" >&2
        echo "Re-pin it with: ./install_dependency.sh --update" >&2
        exit 1
    else
        echo "warning: Country.mmdb no longer matches the pinned hash" >&2
        echo "  pinned: $mmdb_sha256" >&2
        echo "  actual: $mmdb_actual" >&2
        echo "Upstream republishes this file in place, so a new hash is expected" >&2
        echo "once it is a day or two old. Continuing; re-pin with --update, or" >&2
        echo "require the pin with --strict." >&2
    fi
fi

echo "==> dashboard"
dashboard=Waypoint/Resources/dashboard
if [ "$update" = 1 ]; then
    tip=$(git ls-remote https://github.com/MetaCubeX/yacd.git refs/heads/gh-pages | cut -f1)
    if [ -z "$tip" ]; then
        echo "error: could not read the yacd gh-pages tip" >&2
        exit 1
    fi
    yacd_commit=$tip
    echo "note: re-pinned dashboard to $yacd_commit"
fi

rm -rf "$dashboard"
git init -q "$dashboard"
git -C "$dashboard" remote add origin https://github.com/MetaCubeX/yacd.git
if ! git -C "$dashboard" fetch -q --depth 1 origin "$yacd_commit" 2>/dev/null; then
    echo "error: could not fetch yacd commit $yacd_commit" >&2
    echo "The commit may have been garbage-collected upstream. Re-pin it with:" >&2
    echo "  ./install_dependency.sh --update" >&2
    exit 1
fi
git -C "$dashboard" checkout -q FETCH_HEAD
git -C "$dashboard" rev-parse HEAD | grep -qx "$yacd_commit"
rm -rf "$dashboard/.git"

if [ "$update" = 1 ]; then
    python3 - "$mmdb_sha256" "$yacd_commit" <<'PY'
import pathlib, re, sys

mmdb_sha256, yacd_commit = sys.argv[1], sys.argv[2]
pin = pathlib.Path("assets.sha256")
text = pin.read_text()
text = re.sub(r"^mmdb_sha256=.*$", f"mmdb_sha256={mmdb_sha256}", text, flags=re.M)
text = re.sub(r"^yacd_commit=.*$", f"yacd_commit={yacd_commit}", text, flags=re.M)
pin.write_text(text)
PY
fi

echo "==> install GeoIP database"
rm -f ./Waypoint/Resources/Country.mmdb
gzip -f Country.mmdb
mv Country.mmdb.gz ./Waypoint/Resources/Country.mmdb.gz

# The app target copies these three into the bundle, and a missing one fails the
# build with an error that names the file but not this script.
missing=0
for asset in Waypoint/Resources/mihomo Waypoint/Resources/dashboard \
             Waypoint/Resources/Country.mmdb.gz; do
    if [ ! -s "$asset" ]; then
        echo "error: $asset was not produced" >&2
        missing=1
    fi
done
[ "$missing" = 0 ] || exit 1

echo "done"

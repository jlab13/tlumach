#!/bin/sh
# Builds a release and publishes it:
#   1. Release build, signed with the Apple Development identity of
#      Configs/Signing.xcconfig (stable, so the Accessibility permission
#      survives updates; not notarized — see README, Install)
#   2. build/Tlumach-<version>.dmg with Tlumach.app and an /Applications link
#   3. tag v<version>, GitHub release with the DMG
#   4. Casks/tlumach.rb pointed at it (version, sha256), committed and pushed
#
#   scripts/release.sh            the version in project.yml (MARKETING_VERSION)
#   scripts/release.sh --dry-run  steps 1–2 only
set -eu
cd "$(dirname "$0")/.."

dry_run=0
[ "${1:-}" = "--dry-run" ] && dry_run=1

version=$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' project.yml)
[ -n "$version" ] || { echo "no MARKETING_VERSION in project.yml" >&2; exit 1; }
tag="v$version"
app=build/Build/Products/Release/Tlumach.app
dmg=build/Tlumach-$version.dmg

if [ $dry_run -eq 0 ]; then
    [ -z "$(git status --porcelain)" ] || { echo "commit your changes first" >&2; exit 1; }
    ! git rev-parse -q --verify "refs/tags/$tag" >/dev/null || { echo "$tag already exists: bump MARKETING_VERSION" >&2; exit 1; }
fi

echo "==> Building Tlumach $version"
make build CONFIG=Release
codesign --verify --strict "$app"

echo "==> Packing $dmg"
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/Tlumach.app"
ln -s /Applications "$staging/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname "Tlumach $version" -srcfolder "$staging" -format UDZO -fs HFS+ "$dmg"
sha=$(shasum -a 256 "$dmg" | cut -d' ' -f1)
echo "    sha256 $sha"

[ $dry_run -eq 1 ] && { echo "dry run: stopping before the tag and the release"; exit 0; }

echo "==> Publishing $tag"
git tag -a "$tag" -m "Tlumach $version"
git push origin "$tag"
gh release create "$tag" "$dmg" --title "Tlumach $version" --generate-notes

echo "==> Updating Casks/tlumach.rb"
sed -i '' -e "s/^  version \".*\"/  version \"$version\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" Casks/tlumach.rb
git add Casks/tlumach.rb
git commit -q -m "Cask: Tlumach $version"
git push -q origin HEAD
echo "Released $tag: brew upgrade --cask jlab13/tlumach/tlumach"

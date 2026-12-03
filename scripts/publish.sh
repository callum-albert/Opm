#!/bin/zsh
# Run in the user's terminal: uses existing SSH credentials and GitHub CLI auth.
set -euo pipefail
cd "${0:A:h:h}"
repo=callum-albert/Opm
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
tag="v$version"
[[ -f "release-notes/$tag.md" ]] || { print -u2 "Missing release-notes/$tag.md"; exit 1; }
for asset in dist/OMP-macOS-arm64.dmg dist/OMP-macOS-arm64.dmg.sha256 dist/OMP-macOS-arm64.zip; do
  [[ -f "$asset" ]] || { print -u2 "Missing $asset; build first"; exit 1; }
done
shasum -a 256 -c dist/OMP-macOS-arm64.dmg.sha256
# Git pushes use SSH; Release creation/uploads use GitHub's separate HTTPS API.
if ! gh auth status --hostname github.com >/dev/null 2>&1; then
  gh auth login --hostname github.com --git-protocol ssh --web
fi
gh api "repos/$repo" --silent
if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
  gh release view "$tag" --repo "$repo" --json url,tagName,assets
  print -u2 'This version already has a Release. Increment the version for another release.'
  exit 1
fi
if [[ ! -d .git ]]; then git init -b main; fi
if ! git remote get-url origin >/dev/null 2>&1; then git remote add origin "git@github.com:$repo.git"; fi
origin=$(git remote get-url origin)
case "$origin" in
  "https://github.com/$repo.git"|"git@github.com:$repo.git") git remote set-url origin "git@github.com:$repo.git" ;;
  *) print -u2 'Unexpected origin; stopped without changing it'; exit 1 ;;
esac
# Configure identity only for this repository; keep the user's global config intact.
if ! git config user.name >/dev/null; then git config user.name "$(gh api user --jq .login)"; fi
if ! git config user.email >/dev/null; then
  account=$(gh api user --jq .login)
  account_id=$(gh api user --jq .id)
  git config user.email "$account_id+$account@users.noreply.github.com"
fi
git fetch origin --tags
# A fresh repository can adopt the remote parent without changing local files.
# Remote-only files stay in the index; only the explicit project paths below are staged.
if ! git rev-parse --verify HEAD >/dev/null 2>&1 && git show-ref --verify --quiet refs/remotes/origin/main; then
  git reset --mixed origin/main
fi
git add Package.swift Sources Tests Engine Resources scripts docs README.md AGENTS.md .gitignore upstream/source.json upstream/README.txt release-notes
if ! git diff --cached --quiet; then git commit -m "Release $tag: native OMP desktop with GitHub update checks"; fi
# A non-fast-forward push stops here; existing remote history is never force-pushed.
git push -u origin HEAD:main
if git rev-parse "$tag" >/dev/null 2>&1; then
  [[ "$(git rev-parse "$tag^{commit}")" == "$(git rev-parse HEAD)" ]] || { print -u2 'Version tag points to another commit; increment the version'; exit 1; }
else
  git tag -a "$tag" -m "OMP $tag"
fi
git push origin "$tag"
gh release create "$tag" --repo "$repo" --verify-tag --title "OMP $tag" --notes-file "release-notes/$tag.md" dist/OMP-macOS-arm64.dmg dist/OMP-macOS-arm64.dmg.sha256 dist/OMP-macOS-arm64.zip
gh release view "$tag" --repo "$repo" --json url,tagName,assets

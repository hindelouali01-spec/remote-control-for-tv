#!/bin/bash
# Puts this project on GitHub (private repo) with the GitHub CLI.
# Run from Terminal:  bash push-to-github.sh
set -e
cd "$(dirname "$0")"

REPO="tv-remote-ios"

if ! command -v gh >/dev/null; then
  echo "Installing GitHub CLI…"; brew install gh
fi

# Sign in to GitHub (choose GitHub.com → HTTPS → Login with a web browser).
if ! gh auth status >/dev/null 2>&1; then
  gh auth login --hostname github.com --git-protocol https --web
fi
gh auth setup-git
echo "Signed in to GitHub as: $(gh api user --jq .login)"

git config user.email "hindelouali01@gmail.com"
git config user.name  "$(gh api user --jq '.name // .login')"

if [ ! -d .git ]; then git init -b main; fi
git add -A
git commit -m "Remote Control for Smart TV — iOS app and website" || echo "Nothing new to commit."

if git remote get-url origin >/dev/null 2>&1; then
  git push -u origin main
else
  gh repo create "$REPO" --private --source=. --remote=origin --push
fi

echo
echo "✅ Done: $(gh repo view --json url --jq .url)"

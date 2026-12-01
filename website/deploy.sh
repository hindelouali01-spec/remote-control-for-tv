#!/bin/bash
# Publishes the website to Firebase Hosting.
# First time only:  npm install -g firebase-tools   then   firebase login
set -e
cd "$(dirname "$0")"
if ! command -v firebase >/dev/null 2>&1; then
  echo "Firebase CLI not found. Install it with:  npm install -g firebase-tools"; exit 1
fi
firebase deploy --only hosting

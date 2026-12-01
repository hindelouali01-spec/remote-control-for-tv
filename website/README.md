# Website: Remote Control for Smart TV

A static site hosted on **Firebase Hosting**. It has no build step: every file in `public/` is published as-is.

| Page | URL | Use it for |
|---|---|---|
| Home | `/` | Marketing URL in App Store Connect |
| Support | `/support` | **Support URL** (required by Apple) |
| Privacy Policy | `/privacy` | **Privacy Policy URL** (required by Apple) |
| Terms of Use | `/terms` | Optional EULA link in the App Store description |
| 404 | any missing page | |

The old-style links `/privacy-policy`, `/terms-of-use`, `/help` and `/contact` redirect to the matching page.

## Publish (first time)

```bash
npm install -g firebase-tools      # install the Firebase CLI
firebase login                     # sign in with your Google account
cd "website"
firebase use unirem-tv-remote          # the "TV Remote Control" project (hindelouali01@gmail.com)
#   (to use a different project, put its ID in .firebaserc
#    and in Brand.swift → websiteBase)
./deploy.sh                        # or: firebase deploy --only hosting
```

Your site goes live at **https://unirem-tv-remote.web.app**.

## Publish an update
```bash
cd website && ./deploy.sh
```

## Things to fill in
- **App Store link:** set in `public/script.js` (`APP_STORE_URL`, app ID 6841235289).
- **Support email:** currently `hindelouali01@gmail.com` on every page. To change it everywhere:
  `grep -rl hindelouali01@gmail.com public | xargs sed -i '' 's/hindelouali01@gmail.com/you@example.com/g'`
  Also update `supportEmail` in the app's `Brand.swift`.

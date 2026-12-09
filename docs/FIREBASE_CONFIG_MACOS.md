# Firebase & Google Sign-In on macOS

The Android app uses the Firebase Android SDK. The macOS app keeps the same
backend contract but talks to Firebase over its documented REST APIs, because
the Firebase Apple SDK is not vendored in this repository.

## Sign-in on macOS: pairing via phone browser (primary)

The Android app is **not** modified for this. Instead:

1. macOS creates a node `/pairing/{code}` in Realtime Database (`status: "pending"`,
   `expiresAt` = now + 5 minutes) and shows a QR code containing
   `mynote-pair:{code}`. The code is 32 random bytes (base64url, 43 chars) —
   it is the only secret needed to read/write that one node.
2. The phone browser pairing page (`docs/pairing.html`, served by GitHub Pages)
   scans the QR with the browser camera (or reads `?code=` from the QR URL),
   confirms the Google account via Firebase web auth, and writes
   `status: "claimed"`, `googleIdToken`, `claimedUid`, and `email` into the
   same node. One-time hosting setup: enable GitHub Pages (repo Settings →
   Pages → branch `main`, folder `/docs`), add `syuhadak27.github.io` under
   Firebase Console → Authentication → Settings → Authorized domains, **and**
   add `https://syuhadak27.github.io` under Google Cloud Console (project
   `mynotes-30b82` → APIs & Services → Credentials → the Web OAuth client
   `869732787640-7344plh…` → Authorized JavaScript origins) — without it GIS
   fails with `unregistered_origin` and no Google token is returned.
3. macOS polls the node unauthenticated, exchanges the Google ID token itself
   via `signInWithIdp` (so macOS gets **its own** Firebase refresh token in the
   Keychain, not the phone's), verifies the returned uid matches `claimedUid`,
   then deletes the pairing node so the token cannot be replayed.

macOS therefore needs **no** Google OAuth Desktop client and no client secret
for the primary path — only `FirebaseAPIKey` + `FirebaseDatabaseURL`, both of
which are already filled in `Info.plist` (the API key is the same public web
key already committed in the Android `google-services.json`). The still-present
direct OAuth flow below is only a fallback when its keys are configured.

## What is already implemented

- Device pairing (above): QR generation + polling + token exchange in
  `AuthManager` (`startPairing`/`fetchPairing`/`completePairing`), QR modal in
  `DevicePairingModal`, and the phone-browser claim page at `docs/pairing.html`
  (QR + `?code=` URL both accepted; old `mynote-pair:` payloads also accepted).
- Google OAuth 2.0 with PKCE and a loopback redirect (`ASWebAuthenticationSession`) — fallback.
- Firebase Auth via `identitytoolkit.googleapis.com` (`signInWithIdp`, Google provider).
- Token refresh via `securetoken.googleapis.com`; refresh token stored in the macOS Keychain.
- Realtime Database sync via REST (`GET`/`PATCH`/`DELETE` on `/users/{uid}.json`)
  with the exact same node layout Android uses:
  `users/{uid}/notes/{id}`, `categories/{id}`, `revisions/{id}`, `settings`.

## Configuration

Fill these keys in `macOS/Resources/Info.plist` (or override with
`UserDefaults` keys `config.GoogleOAuthClientID`, `config.GoogleOAuthClientSecret`,
`config.FirebaseAPIKey`, `config.FirebaseDatabaseURL`):

| Key | Where to get it |
|---|---|
| `GoogleOAuthClientID` | Google Cloud Console → Credentials → OAuth client (type **Desktop app**) |
| `GoogleOAuthClientSecret` | Same client (Google may call it a secret; desktop clients still use PKCE) |
| `FirebaseAPIKey` | Firebase Console → Project settings → General → Web API key |
| `FirebaseDatabaseURL` | `https://<project>-default-rtdb.<region>.firebasedatabase.app` |

In Firebase Console:
1. Authentication → Sign-in method → enable **Google**.
2. Authentication → Settings → Authorized domains: add nothing for loopback; the
   OAuth client's authorized redirect URIs must include `http://127.0.0.1` (Google
   desktop clients allow loopback by default).
3. Realtime Database → Rules (same rules as Android):

```json
{
  "rules": {
    "users": {
      "$uid": {
        ".read": "auth != null && auth.uid === $uid",
        ".write": "auth != null && auth.uid === $uid"
      }
    },
    "pairing": {
      "$code": {
        ".read": true,
        ".write": true,
        ".validate": "!newData.exists() || (newData.hasChildren(['status', 'expiresAt', 'createdAt']) && newData.child('status').isString() && newData.child('expiresAt').isNumber())",
        "googleIdToken": {
          ".validate": "auth != null"
        }
      }
    }
  }
}
```

The `pairing` node is intentionally open: the 43-char random code in the QR is
the capability (like a password-reset link), each node lives 5 minutes and is
deleted after one use, and the `googleIdToken` field can only be written by a
signed-in user. **You must publish these updated rules for pairing to work** —
code changes alone cannot deploy rules. Without them, macOS shows
"database menolak akses (401)" when creating a pairing code. Publishing needs
your Google login (no tool here has it), either way:

- **Firebase Console (fastest):** Realtime Database → Rules → replace the whole
  rules JSON with the block above (keep the `users` node! publishing replaces
  *all* rules) → Publish.
- **Firebase CLI:** the repo root now has `firebase.json`, `database.rules.json`
  (same rules as above), and `.firebaserc` (project `mynotes-30b82`), so after a
  one-time `firebase login` it is just `firebase deploy --only database`.

Without these values the app still runs fully in local mode; the account section
says that sign-in is not configured and never fakes a login.

## Notes

- Media (images/audio) is not synced, exactly like Android; use JSON backup to
  move media between devices.
- The sync merge is per item with newest `updatedAt`/`createdAt` winning and
  remote winning ties, plus tombstones for permanent deletes.

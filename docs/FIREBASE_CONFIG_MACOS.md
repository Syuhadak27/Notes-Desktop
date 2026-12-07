# Firebase & Google Sign-In on macOS

The Android app uses the Firebase Android SDK. The macOS app keeps the same
backend contract but talks to Firebase over its documented REST APIs, because
the Firebase Apple SDK is not vendored in this repository.

## What is already implemented

- Google OAuth 2.0 with PKCE and a loopback redirect (`ASWebAuthenticationSession`).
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
    }
  }
}
```

Without these values the app still runs fully in local mode; the account section
says that sign-in is not configured and never fakes a login.

## Notes

- Media (images/audio) is not synced, exactly like Android; use JSON backup to
  move media between devices.
- The sync merge is per item with newest `updatedAt`/`createdAt` winning and
  remote winning ties, plus tombstones for permanent deletes.

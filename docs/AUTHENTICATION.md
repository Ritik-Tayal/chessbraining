# ChessBraining accounts

Guests can play immediately. In the React app choose **Register** or **Sign in** on the welcome screen or open **Your profile**. In Flutter open the profile card and select **Sign in or register**. Guest history stays with its guest ID. Account history follows the account's server-generated ID across devices.

## Backend environment

- `JWT_SECRET` is a Base64-encoded random key containing at least 32 bytes before encoding. Keep it in the API's environment only. For a manually managed API, generate it once with `openssl rand -base64 32` and save it privately. Render Blueprint deployments generate it automatically. Without it, a random per-process key is used, so restarting the API signs everyone out. All instances must share the same key.
- `GOOGLE_CLIENT_ID` is the public web application client ID from Google Cloud. Leave it unset to offer password and guest access only. No OAuth client secret is needed.
- The Spring Boot app reads process environment variables. A local .env file is only used if the launcher loads it.

The existing game tables must already exist when Hibernate schema management is disabled. For an existing PostgreSQL database with `SPRING_JPA_HIBERNATE_DDL_AUTO=none`, run [the additive account migration](../services/api/chessbraining-api/account-schema.sql) before deploying. With Hibernate `update`, Hibernate creates the new table automatically.

## Enable Google later

1. Configure the branding and audience of the app in [Google Auth Platform](https://console.cloud.google.com/auth/clients). Add test users if required by the selected publication status.
2. Create a Web application OAuth client. Add each exact origin under authorized JavaScript origins, including the deployed HTTPS origin and any local origin you actually use, such as `http://localhost:5173` or `http://localhost:5174`. Do not include a path.
3. Set `GOOGLE_CLIENT_ID` on the API, redeploy the API and refresh the client. The React client retrieves this public ID at runtime from `/api/v1/auth/config`.
4. For Android, also register an Android OAuth client in the same project for the application ID (currently `com.example.chessbraining_app`) and each signing certificate's SHA-1 fingerprint. Flutter uses the web client ID as the server audience. Set the Flutter API URL at build time with `--dart-define=CHESSBRAINING_API_BASE_URL=https://your-api.example/api/v1`.
5. Test with a fresh Google account, sign out, and verify that signing in again restores the same player ID. Accounts using email and password are kept separate. Sharing an email does not grant access to a different sign-in method.

## Session boundaries

JWTs have a two-hour lifetime. React keeps the session in tab-scoped session storage. Flutter keeps it in memory. Sign-out clears the local session. There is no refresh or server revocation endpoint. Use HTTPS in production. Before a public launch, configure request throttling for authentication endpoints at the edge. Email registration does not verify mailbox ownership. Guest accounts are unsuitable for ranked play.

See the [REST contract](API_CONTRACT.md#account-authentication) and [Google ID token verification guide](https://developers.google.com/identity/gsi/web/guides/verify-google-id-token).

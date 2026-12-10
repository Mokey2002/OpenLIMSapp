# OpenLIMS for iOS

A native SwiftUI companion for self-hosted OpenLIMS installations (iOS 17+). Version 0.2.0 introduces a read-only live workspace while retaining the original fictional offline demo.

## Connect to a laboratory

1. Obtain the canonical HTTPS server origin from your OpenLIMS administrator, including any custom port (for example, https://lims.example.edu:8443). Do not include /api/ or another path.
2. Enter the address and your existing OpenLIMS username and password.
3. Browse authorized samples, search by sample ID, load more results, or open a record to see its type, status, project, storage and assignment.
4. Use **Switch lab** to end the current local session and select another saved address. Enter credentials for that installation.

No central OpenLIMS service is required. University Wi-Fi or an authorized VPN may be required for private servers. The server must have a TLS certificate trusted by iOS; no certificate bypass or insecure HTTP is supported. Redirects are rejected, so use the final canonical origin. Deployments under a URL subpath are not yet supported.

## API contract

Uses the existing Django REST API routes:
- POST /api/auth/token/ (username/password)
- POST /api/auth/token/refresh/ (refresh JWT)
- GET /api/me/
- GET /api/samples/?page=1&page_size=50&search=...
 
Supports page-number pagination and older array responses. The backend decides which records the user can access. Live records are read-only in this release: status changes, sample creation, QR scanning, inventory, notifications and offline live sync are not implemented.

## Privacy and sessions

Only previously successful server origins are saved in UserDefaults. Passwords, JWTs and live samples are not intentionally persisted. Tokens live in memory, refresh once on an HTTP 401, and are discarded on switch/sign-out; sign-out is local and does not revoke the server-side JWT. Users reauthenticate after restarting the app or switching servers. The ephemeral URL session disables cookies, credential storage and response caching. Credentials and tokens are never sent to redirect destinations or pagination URLs. The offline demo still uses a separate local JSON store and never uploads data.

## Build

On a Mac with Xcode 16 or later, open OpenLIMS.xcodeproj, select the OpenLIMS scheme and an iOS simulator, and run. For an iPhone or TestFlight, configure signing and replace the placeholder bundle identifier (com.example.openlims) with your registered identifier. An unsigned simulator build can also be run by a macOS CI runner:

```sh
xcodebuild -project OpenLIMS.xcodeproj -scheme OpenLIMS -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Manual acceptance checks

Use test accounts and non-production sample data on two distinct HTTPS installations.

- Valid login shows the correct server, username, sample IDs and record details; bad credentials show an error.
- HTTP, invalid TLS, invalid addresses, redirects and non-OpenLIMS responses fail safely.
- A nondefault HTTPS port works; a private server works only when the phone has authorized network access.
- Search, clearing search, pull to refresh and loading the next page behave correctly; empty and forbidden responses are handled.
- An expired access token refreshes; invalid refresh requires login again.
- Switch from server A to B with overlapping numeric sample IDs: no A records or tokens should appear in B.
- Restart and verify saved addresses remain but credentials and live records do not.
- Open the demo and make local changes; verify no request to a laboratory is made.

These checks require a real iOS build and test servers; this document does not assert they have passed.

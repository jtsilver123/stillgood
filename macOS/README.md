# Stillgood for Mac

Run `./test.sh` with Xcode installed to exercise the scanner and draft reset using synthetic data. Run `./build.sh` for an ad hoc signed app in a temporary directory. Copy the printed app path to Applications if you want to keep it. This build is for local development.

Use only with a personal library. Cancel at startup if you use iCloud Shared Library. The app cannot reliably separate its photos. PhotoKit may download originals from iCloud for duplicate comparisons.

Search by place, date, or both. The scanner compares original still files and checks available local previews for visual similarity. Cloud-only previews can be missing. Only verified duplicate stills can be deleted after explicit selection and confirmation. For Live Photos, check motion and sound separately. The keeper must also be a Live Photo. Deletion affects Photos on synced devices. Keep albums are optional.

This public build ships without any personal catalog. Named faces and saved trips are unavailable. Local drafts use a separate app identifier. Resetting reviews preserves cached duplicate fingerprints.

## Apple team build

Use the Stillgood scheme in StillgoodMac.xcodeproj with the same Apple team and identifier as the mobile target. Enable Sign in with Apple and iCloud key-value storage for that App ID, then use a matching macOS signing profile. Regenerate with `xcodegen generate` if needed. The local script uses its own identifier and omits the Apple integrations.

Choose Sign in with Apple each launch for your own local draft, or continue as a guest. The Stillgood menu lets you sign out and quit. Sync is optional on each device. Sign into the same iCloud and Stillgood accounts and enable sync on Scan. Groups can show **Reviewed elsewhere** when every photo has a synced review marker and no local draft. Use **Skip reviewed** in Groups to hide these. Markers can be delayed, stale or missing. They never select a keeper or queue a deletion.

Only hashed review markers and the grid preference use iCloud key-value storage. Turning off sync on this device leaves existing cloud markers intact. Reset all scans while sync is on clears shared review markers and the local draft. Photos, local asset IDs, searches and decisions are never sent to this store.

## Offline locations

Country and city suggestions use [Natural Earth](https://www.naturalearthdata.com/) public domain map data (1:50m Admin 0 Countries and 1:10m Populated Places). The app reads embedded GPS locally. Country borders and city radii are approximate. A town may be absent, and photos without coordinates require a date-only search. The location database contains no user data.

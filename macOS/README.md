# Stillgood for Mac

Run `./test.sh` with Xcode installed to exercise the scanner and draft reset using synthetic data. Run `./build.sh` for an ad hoc signed app in a temporary directory. Copy the printed app path to Applications if you want to keep it. This build is for local development.

Use only with a personal library. Cancel at startup if you use iCloud Shared Library. The app cannot reliably separate its photos. PhotoKit may download originals from iCloud for duplicate comparisons.

Search by date or scan everything. The scanner compares original still files and checks available local previews for visual similarity. Cloud-only previews can be missing. Only verified duplicate stills can be deleted after explicit selection and confirmation. Deletion affects Photos on synced devices. Keep albums are optional.

This public build ships without any personal catalog. Named faces, saved trips, and location search are unavailable. Local drafts use a separate app identifier. Resetting reviews preserves cached duplicate fingerprints.

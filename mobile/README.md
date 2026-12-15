# Stillgood for iPhone and iPad

Open **Stillgood.xcodeproj** in Xcode. Select the Stillgood scheme and an iPhone or iPad simulator, then press Command-R. The project targets iOS and iPadOS 17 or later and was built with Xcode 27.2. No third-party packages are needed. The project file is included, so you can ignore project.yml unless regenerating it with XcodeGen.

## Your profile

Use Sign in with Apple or continue as a guest. Apple sign-in uses a local Keychain session. Each profile has separate local drafts. Review decisions and face profiles stay local. Guest mode is shared by anyone using guest mode on this device.

On Scan, tap **Set my face**, choose a personal photo and tap your face. Save up to three crops. Vision compares crops during review using general image similarity. It can miss faces or suggest the wrong person. **That’s me** protects the photo and reopens that group. Clearing a tag also reopens the group. Review the full image before queuing extras. Use Profile to clear face data or erase a local profile. Neither action alters Photos.

## Optional iCloud progress

Sign in with Apple and enable **Sync review progress with iCloud** in Profile on each device. Only newly reviewed photo markers and the grid setting are shared. Each device maps photos independently. If a photo is unavailable or a marker has not arrived, keep reviewing normally. **Reviewed elsewhere** requires a marker for every shot in the group and no local decision. Use **Skip reviewed elsewhere** in Groups to hide these groups temporarily. Markers never queue a deletion or choose a keeper. Undo changes a local decision and leaves the fact of review intact. Reset reviews or erase the profile with sync enabled to clear shared progress. Guest and sample reviews are excluded.

## Try it privately

Choose **Try a sample review** on Scan. Eight groups of illustrations let you test the flow without granting Photos access. Practice changes stay in memory and cannot modify Photos. The debug launch argument `--practice` opens this mode directly.

## Install a development build

1. Connect an iPhone or iPad to the Mac and select it in Xcode.
2. Open the Stillgood target’s Signing & Capabilities tab. Select a development team. The Stillgood release uses `app.stillgood.ios`. For your own build, choose an identifier registered to your team and enable Sign in with Apple and iCloud Key-value storage. Update the entitlement suffix to match your own bundle identifier.
3. Press Command-R and follow any signing and Developer Mode prompts on your device.

This package contains source code for local development. A physical device needs a signed build.

## Scan safely

**Scan all photos** includes iCloud Photos automatically. The first scan asks whether you use a Shared Photo Library. The app remembers your answer locally per profile. If that changes, open **Scan options → Change library setup** before scanning again. With limited Photos access, only authorized photos are scanned.

- If you participate in iCloud Shared Library, use **Choose personal photos** and select only your own items. A library-wide PhotoKit fetch can include shared-library items. Stillgood excludes Shared Albums and hidden photos. Limited Photos access further restricts what can be checked.
- Search by place, date or both. Try “Vietnam last October” or “Nov 9–17”.
- Leave the app open while scanning. Stillgood requests iCloud previews as needed, then checks original still files for likely copies. **Check every original** broadens exact detection and can require substantial network use. Prefer Wi-Fi. A unique byte length can rule out exact copies without downloading the original on supported systems.
- **Exact stills** share a SHA-256 digest of the original photo file. Live Photo videos and metadata can differ. **Visual matches** and **Similar photos** are heuristic comparisons. Inspect the full previews before deciding. Similarity can miss copies or find false matches.
- The mobile app uses its own on-device index. It does not read the Mac face index, sync review drafts between devices or offer the Mac single-photo clutter queue. Recommendations compare favorites, Live Photos, resolution and preview detail.

## Review in any order

Tap **Groups**, choose a match type or review status, and tap any group. Tap an image to choose a keeper, or use the expand icon and pinch to inspect details. Save to return to the grid. **Review in order** is an alternative for longer runs. Holding Save can advance through high-confidence still pairs only. Close calls need a manual choice.

Keep all and Decide later queue nothing for deletion. Decisions are saved locally against the current set of photos and versions. Repeating a scan can restore the same matches. Reset all reviews clears saved choices on this device. It leaves Photos and the scan caches alone.

## Confirm

The queue is a draft. Select items explicitly in Confirm and inspect the corresponding keeper. **Select all** includes visual matches and similar photos. Deleting affects Apple Photos and iCloud devices. Live Photos include motion and sound. The app rechecks assets and keepers before requesting a PhotoKit deletion. Undo only changes the draft. Recover already deleted items through Recently Deleted in Apple Photos. Creating a Keep album is optional and separate.

## Tests

On a Mac with Xcode installed, run `bash test.sh`. These checks use synthetic photos and mock file reads. They cover grouping, dates, protections, hash reuse, invalidation, cancellation and streaming. They do not request Photos access or delete files from Photos.

## Offline locations

Country and city suggestions use [Natural Earth](https://www.naturalearthdata.com/) public domain map data (1:50m Admin 0 Countries and 1:10m Populated Places). The app reads embedded GPS locally. Country borders and city radii are approximate. A town may be absent, and photos without coordinates require a date-only search. The location database contains no user data.

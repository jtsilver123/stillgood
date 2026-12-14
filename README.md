# Stillgood

Review duplicates and similar photos on iPhone, iPad and Mac. Choose the shot to keep, then inspect the proposed removals before changing Apple Photos.

## Build

- [iPhone and iPad](mobile/) · Open `mobile/Stillgood.xcodeproj` in Xcode. Run on a simulator and choose **Continue without signing in** to try the sample review. For a personal device build, configure your own signing team, app identifier and Sign in with Apple capability.
- [Mac](macOS/) · Follow the build instructions in the macOS folder.

## Privacy and safety

The apps process photos locally. iCloud Photos may download originals. The mobile app uses optional face crops for visual hints. Check faces yourself before deciding. If you use iCloud Shared Library, use the personal photo picker on mobile.

Review choices are drafts. Confirming a deletion changes Photos and can propagate to synced devices. A matching still image does not guarantee matching Live Photo motion, audio or edits.

This repository contains source code. No photo library, personal face index, signing keys or provisioning profiles are included.

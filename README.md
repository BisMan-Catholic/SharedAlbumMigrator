<p align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Shared Album Migrator icon">
</p>

<h1 align="center">Shared Album Migrator</h1>

<p align="center"><b>Move an older shared album into a new full-resolution one, with your originals.</b></p>

<p align="center">
  <a href="https://github.com/BisMan-Catholic/SharedAlbumMigrator/actions/workflows/build.yml"><img src="https://github.com/BisMan-Catholic/SharedAlbumMigrator/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="https://github.com/BisMan-Catholic/SharedAlbumMigrator/actions/workflows/validate.yml"><img src="https://github.com/BisMan-Catholic/SharedAlbumMigrator/actions/workflows/validate.yml/badge.svg" alt="Validate"></a>
  <img src="https://img.shields.io/badge/iOS-27%2B-blue" alt="iOS 27+">
  <img src="https://img.shields.io/badge/macOS-27%2B-blue" alt="macOS 27+">
  <img src="https://img.shields.io/badge/price-free-brightgreen" alt="Free">
  <img src="https://img.shields.io/badge/data%20collected-none-brightgreen" alt="Data Not Collected">
</p>

---

Shared albums made before iOS 27 and macOS 27 only hold reduced copies: photos up
to 2048 pixels and videos up to 720p. Photos can upgrade an old album, but the
photos already in it stay reduced. Shared Album Migrator rebuilds the album with
the full-resolution originals from your own library wherever it finds them, so
your new shared album looks the way the photos were taken. It's free, with no
accounts, ads or tracking.

## Features

### Finds your originals
For each photo and video in the old album, it looks in your library for the
original taken at the same moment, with the same shape, place and length. Bursts
and other close calls are marked for you to check.

### Copies what you don't have
Photos other people added, which aren't in your library, are copied at the size
the old album kept, with their date, location and Live Photo motion.

### Search and sort
Find an album by name, or narrow the review list by date, kind or status, like "july 2019 video" or "check". Sort albums by name, number of items, or newest or oldest photos, and the review list by date or with the matches to check first. Picking a destination or a duplicate-check album uses the same search and sort.

### Keeps track of what's done
Mark an album as migrated when a move finishes, or with a swipe or a right-click. With Mark album as migrated when done on, an album is marked by itself once every item has gone into the album in your library. Migrated albums show a badge and move to the bottom of the list, so the ones left to do stay on top, and you can hide them.

### Delete old albums
Touch and hold an old shared album, or right-click it, to delete it once it's moved. The app deletes it when Photos allows; otherwise it shows the steps in Photos.

### Several albums at once
Pick several albums with Move Several and they're moved one after another, each into its own album in your library. Matches to check can be left out for a later look.

### Picks up where it stopped
Each album shows how far it got, like "212 of 340 moved". A move that was stopped, or cut short when the app closed, carries on in the same library album next time, skipping what's already there.

### Low-resolution leftovers
The report lists the items that had no original in your library and stayed at the shared size, so you know which ones to ask the person who took them for.

### Finish in Photos, then clean up
For each album, the app shows the steps to add it to the new shared album in Photos, checks that every item made it there, and then deletes the album in your library (the photos stay). Add a note to any album, like which new shared album it went into.

### Skips duplicates
Pick your new shared album and anything already in it is left out. Run it again
after a stop and it carries on where it left off.

### Clear report
See what moved at full resolution, what was copied, what was skipped and what
couldn't be moved, and share the report.

## Getting started

1. In Photos, create your new shared album (Shared Albums, then Add, with
   Make Album Temporary off), or make it at step 5.
2. Open Shared Album Migrator and allow full access to Photos.
3. Pick the old shared album, then pick the new one under New shared album.
4. Tap Scan, check the list, and tap Move.
5. In Photos, open the album the app made, select everything, and choose
   Share > Add to Shared Album, then your new album, or New Shared Album
   to make it there. Photos uploads the originals at full resolution.

Photos doesn't let apps create shared albums or add to them, so that last step
happens in Photos. Comments, likes and who added each photo can't be carried
over, because Photos doesn't share them with apps.

## Privacy

Shared Album Migrator doesn't collect anything. It reads your photo library on
your device and adds to it; nothing is sent anywhere by the app. The developer
can't see your photos. There are no analytics, ads or third-party SDKs. Read the
full [privacy policy](PRIVACY.md).

## Requirements

- iPhone or iPad with iOS 27 or later, or a Mac with macOS 27 or later
- iCloud Photos and Shared Albums turned on
- Full access to Photos

## Support

Found a bug or have an idea? [Open an issue](https://github.com/BisMan-Catholic/SharedAlbumMigrator/issues).

---

## Development

Shared Album Migrator is a SwiftUI app for iPhone, iPad and Mac. The Xcode
project is generated by [XcodeGen](https://github.com/yonaskolb/XcodeGen) from
`project.yml`.

```sh
brew install xcodegen
xcodegen
open SharedAlbumMigrator.xcodeproj
```

Set your Team ID under **Signing & Capabilities** to run on a device, and keep
it out of commits. Builds, TestFlight uploads and App Store submissions run in
GitHub Actions, using the shared workflows in
[BisMan-Catholic/.github](https://github.com/BisMan-Catholic/.github), which
also describes how releases work.

| Folder | What's in it |
|---|---|
| `App/` | The SwiftUI app, shared by the iPhone, iPad and Mac targets |
| `Packages/MigratorCore/` | Matching, planning and reports, with no PhotoKit, tested with `swift test` |
| `Resources/` | Asset catalog and the privacy manifest |
| `Tests/` | Unit tests for the app layer |
| `UITests/` | App Store screenshot tests, run in screenshot mode with made-up albums |
| `docs/RESEARCH.md` | What Apple allows for shared albums, with sources |
| `fastlane/` | App Store submission and screenshot upload lanes |

## License

© 2026 BisMan Catholic. All rights reserved.

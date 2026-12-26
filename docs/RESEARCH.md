# Old vs new shared albums: what Apple allows

Checked December 22, 2026.

## The two formats

| | Old (created on iOS/macOS 26 or earlier) | New (created on iOS/macOS 27 or later, or iCloud.com) |
|---|---|---|
| Photo quality | Reduced to 2048 px long edge (panoramas up to 5400 px wide) | Original format, full resolution |
| Video quality | Up to 720p, 15 minutes | Original format, full resolution |
| iCloud storage | Doesn't count | Counts against the owner's storage, including items others add |
| Items per album | 5,000 | No limit beyond the owner's storage |
| Participants | 99 subscribers | 100 including the owner, web participants allowed |
| Comments / likes | Up to 200 per item | Emoji reactions mentioned; comments not described |
| Temporary albums | n/a | Up to 5,000 items, no storage use, expire after 30 days |

Sources: [Shared Albums limits](https://support.apple.com/en-us/148868), [quality differences](https://support.apple.com/en-us/148676), [MacForce summary](https://www.macforce.com/blog/shared-albums-at-work-what-changed-and-why-your-icloud-storage-may-fill-up), [Snapshot Solutions summary](https://snapshotsolutions.com/apple-shared-albums-updates/).

## Apple's built-in upgrade

Photos has **Upgrade Shared Album** (iPhone/iPad: album > More; Mac: Manage Shared Album). It converts an album in place. What's already in it keeps its reduced quality and stays out of storage; only items added after the upgrade are full resolution. The pre-upgrade copy is kept under Archived Shared Albums for six months. Participants need version 27 or iCloud.com. Source: [Upgrade a shared album](https://support.apple.com/en-us/108916).

So the built-in upgrade changes the format but can't bring back lost detail. That gap is what this app fills.

## What PhotoKit allows (iOS/macOS 27 SDK)

- **Reading old shared albums: yes.** `PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumCloudShared, options:)` lists them, and their assets can be read. Files come back at the shared (reduced) size.
- **Telling old from new format: no.** `PHAssetCollectionSubtype` still has only `.albumCloudShared` for shared albums; there's no new subtype or property. ([iOS 27 enum listing](https://learn.microsoft.com/en-us/dotnet/api/photos.phassetcollectionsubtype?view=net-ios-27.0-10.0))
- **Creating a shared album: no.** `PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle:)` makes regular albums only. ([PHAssetCollectionChangeRequest](https://developer.apple.com/documentation/photos/phassetcollectionchangerequest))
- **Adding to a shared album: no** for old-format albums. `canPerform(.addContent)` is false and a change fails with `PHPhotosError.changeNotSupported` (3300). ([field report](https://github.com/kurtschwarz/homie/issues/17)) Nothing in the [iOS 27 release notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes) adds shared album writing; the only PhotoKit changes are an `addedDate` fix and a nullable `filename` on `PHAssetResource`. Whether new-format albums answer differently hasn't been documented; the app checks `canPerform(.addContent)` at run time and adds directly if Photos ever says yes.
- **Deleting a shared album: up to Photos.** `PHAssetCollectionChangeRequest.deleteAssetCollections(_:)` is the API, and Photos answers per album through `canPerform(.delete)`. Apple doesn't document which shared albums say yes (likely only ones the person owns). The app offers Delete only when `canPerform(.delete)` is true, and otherwise shows the steps to delete the album in Photos. Deleting a shared album removes it for every subscriber.
- **Metadata:** capture date, location, pixel size, media type, duration and favorite state are readable and are carried over. Comments, likes, who added each item and the subscriber list aren't exposed to apps, so they can't be carried over.

## Resulting design

1. Read the old album.
2. For each item, look in the person's own library for the full-resolution original (same capture time within a couple of seconds, same shape, same place when both have a location, same length for videos, never smaller). Bursts and other near-ties are flagged for review.
3. If there's no original, copy the shared version into the library, keeping date, location and Live Photo pairing.
4. Skip anything already in the destination or in a chosen new-format shared album.
5. Put everything in a library album, then the person adds that album's items to the new shared album in Photos (Share > Add to Shared Album). Photos uploads the originals at full resolution. This last step stays manual because apps can't write to shared albums. Photos' own Add to Shared Album sheet can also make the new shared album (New Shared Album), so the person can create and fill it in one step.

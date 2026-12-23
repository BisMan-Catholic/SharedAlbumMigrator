# Shared Album Migrator: notes for Claude and other coding agents

SwiftUI app for iPhone, iPad (`SharedAlbumMigrator`) and Mac
(`SharedAlbumMigratorMac`), built with XcodeGen and shipped through TestFlight
and the App Store. It moves the items in an old-format iCloud Shared Album into
an album in the person's library, swapping each reduced shared copy for the
full-resolution original when the library has it. Read this before changing
anything.

## Layout

- `project.yml`: the XcodeGen spec (targets, settings, version). The
  `.xcodeproj` and `Mac/SharedAlbumMigratorMac.entitlements` are generated and
  not committed.
- `App/`: the app, compiled into both the iOS and the Mac target.
  `Services/` wraps PhotoKit (`PhotoLibraryService`), copies shared items into
  the library (`AssetCopier`) and runs the scan and the move (`MigrationEngine`).
  `MigrationModel` is the `@Observable` state for the screens in `Views/`.
- `Packages/MigratorCore/`: fingerprints, matching, planning and the report,
  with no PhotoKit, so it builds and tests on Linux too.
- `Resources/`: asset catalog and `PrivacyInfo.xcprivacy`.
- `Tests/`: unit tests for the app layer (iOS).
- `docs/RESEARCH.md`: what Apple allows for shared albums, with sources.
- `README.md` is user documentation; `CHANGELOG.md` is the release history;
  `PRIVACY.md` is the privacy policy linked from the App Store listing.

## Identifiers

Bundle ID `com.bismanautomations.sharedalbummigrator` (the App ID is registered under this prefix), shared by the iOS and Mac
apps (universal purchase). No App Group or iCloud container. These can never
change after the first App Store release.

## Checks

The shared checks below, plus `swift test --package-path Packages/MigratorCore`.

## Conventions

- PhotoKit can read shared albums (`.albumCloudShared`) but can't create them,
  add to them, or tell an old-format album from a new one. Check
  `canPerform(.addContent)` before writing to any album, and keep the last step
  (Share > Add to Shared Album in Photos) in the UI's wording unless Apple adds
  an API.
- Matching rules and tolerances live in `MigratorCore` (`AssetMatcher`,
  `MatchTolerance`) and are covered by its tests. Change both together.
- Work off the main actor goes through `MigrationEngine` in a detached task; the
  model passes `localIdentifier` strings, not `PHAsset`s, across actors.
- The migrated-album list is the app's own record (`MigratedAlbumStore`, UserDefaults key `migratedAlbums.v1`, model in `MigratorCore`). It's kept per device on purpose: a shared album's `localIdentifier` differs between devices.
- Swift 5 language mode with minimal strict concurrency, like TwoCents.
- UI wording: "shared album", "library", "original", "shared copy".

## Open decisions

- Real-device test with an old shared album, including other people's items and
  bursts, before the first TestFlight build.

<!-- BEGIN BisMan-Catholic shared rules -->
<!-- This block is the same in every BisMan-Catholic repo. Edit it in
     BisMan-Catholic/.github (templates/CLAUDE.shared.md) and copy it to
     every repo; the Validate workflow's "standards" job checks it matches. -->

## Shared rules (every BisMan-Catholic repo)

### Releases

- The version lives in `MARKETING_VERSION` in `project.yml`. CI sets the
  build number (`CURRENT_PROJECT_VERSION`) to the workflow run number, so
  never bump it by hand.
- Versions follow [Semantic Versioning](https://semver.org): patch for fixes,
  translations, docs and CI; minor for new features, screens, widgets or
  intents; major when something users rely on is removed or their data has to
  be migrated in a way they'll notice.
- Check what is released before choosing a version:
  `git ls-remote --tags origin | awk -F/ '{print $3}' | sort -V | tail -1`
  (`sort -V`: plain sorting puts `v1.10.0` before `v1.9.0`). Never add
  changes to a released version. If `MARKETING_VERSION` has no tag yet, add
  to its CHANGELOG section instead of bumping again.
- In the release commit, named `Release X.Y.Z`, bump `MARKETING_VERSION` and
  write the notes directly under a new `## [X.Y.Z] - YYYY-MM-DD` heading in
  `CHANGELOG.md` (Keep a Changelog: Added, Changed, Deprecated, Removed,
  Fixed, Security), with that version's link at the bottom. There is no
  `## [Unreleased]` section. The standards check fails if one is present.
- Ask Donavan before every push. Push fast-forward only: never force-push,
  rebase or amend anything already pushed, or rewrite history in any other
  way.
- Pushing to `main` runs **Draft release**, which creates or refreshes a
  draft `vX.Y.Z` whose notes are just that version's CHANGELOG section and a
  Full Changelog link. **Donavan publishes the draft himself**; publishing
  creates the tag, and the tag runs **TestFlight**. Never create or push
  tags, publish releases, edit published releases, or run **App Store
  Release**.
- TestFlight first checks that the tag matches `project.yml` and the
  CHANGELOG and is on `main`. If it fails, fix it with a new patch release,
  not by moving the tag.

### Commits

- Author commits as `Donavan Becker <donavan.becker@icloud.com>` (set
  `git config user.name` / `user.email` in the clone). Credit an AI
  assistant with a `Co-Authored-By:` trailer if you like, never as the author.
- Subject lines are plain, imperative and say what changed for the user
  ("Show what's left in each category on the widget"). No `fix:`/`feat:`
  prefixes. Release commits are "Release X.Y.Z".
- Commit and push only when asked.

### CI (shared workflows)

- `.github/workflows/` holds thin callers of the reusable workflows in
  [BisMan-Catholic/.github](https://github.com/BisMan-Catholic/.github):
  `build.yml` (each scheme for its platform, package and unit tests),
  `validate.yml` (standards), `draft-release.yml`, `testflight.yml`,
  `app-store-release.yml` and, optionally, `screenshots.yml`. Don't add
  steps or other jobs to the callers. Use the shared workflow's inputs, or
  change the shared workflow so every app gets the improvement.
- The App Store Connect API key and Team ID are organization secrets
  (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`), passed with
  `secrets: inherit`. Never write them, or a `.p8` file, into the repo.
- A workflow only this repo needs (a server deploy, a data sync) starts with
  `# Repo-specific: <why>`. Everything else is a shared caller.
- TestFlight archives are signed ad hoc and signed for the App Store at
  upload, so no Apple Development certificate is made. Don't switch a repo
  to `archive-signing: automatic` without a reason.
- The apps target the newest major OS (27) only, unless this repo's notes
  above say why it supports older ones. Changing the minimum means changing
  `project.yml`, the README's badge and Requirements, and a CHANGELOG entry
  together.

### Before saying work is done

Generate the project and build every target the way CI does:

```
xcodegen
xcodebuild build-for-testing -project <App>.xcodeproj -scheme <App> \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

Also run the unit tests when the repo has them, build each other platform in
`build.yml`, and run the standards check:
`python <path to BisMan-Catholic/.github>/scripts/check_repo.py .`.
Without a Mac, say what couldn't be built.

### Code and docs

- Change `project.yml`, never a generated `.xcodeproj`, `Info.plist` or
  entitlements file. `DEVELOPMENT_TEAM` stays `YOUR_TEAM_ID` in git.
- Bundle IDs, App Group and iCloud container IDs, CloudKit record types and
  fields, App Intent identifiers and widget kinds never change after a
  release. Data model changes are migrations; when the CloudKit schema
  changes, say so in the CHANGELOG and remind Donavan to deploy it to
  Production before the TestFlight build is tested.
- Keep the privacy promise: no analytics, ads, tracking or third-party SDKs,
  and no data leaves the user's devices and iCloud except what they choose to
  share. When what the app accesses changes, update `PRIVACY.md` and
  `PrivacyInfo.xcprivacy` in the same commit.
- Never put personal details in the repo (README, CHANGELOG, code, tests,
  screenshots, demo data): no names, email addresses, Team IDs, account or
  device identifiers, or real health or financial data. Use placeholders.
- `README.md` is user documentation with the standard header (icon, name,
  promise, badges) and sections Features, Getting started, Privacy,
  Requirements, Support, Development, License. Use plain language and the
  names the app's UI uses.
<!-- END BisMan-Catholic shared rules -->

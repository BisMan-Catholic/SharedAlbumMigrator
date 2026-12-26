import Foundation
import MigratorCore
import Photos

/// App Store screenshot mode. The UI tests launch the app with `-screenshots`:
/// Photos isn't touched, the albums and photos are made up, and nothing is
/// saved. `-screenshotScene destination|plan|report` opens that step;
/// without it the app shows the album list.
enum ScreenshotMode {
    static let isActive = ProcessInfo.processInfo.arguments.contains("-screenshots")

    static var scene: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screenshotScene"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// Settings for screenshot mode, emptied at each launch so runs don't
    /// leave anything behind.
    static let defaults: UserDefaults = {
        let name = "SharedAlbumMigrator.Screenshots"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }()

    // MARK: Made-up albums

    private static func shared(_ id: String, _ title: String, _ count: Int, from: (Int, Int), to: (Int, Int)) -> AlbumInfo {
        let start = calendar.date(from: DateComponents(year: from.0, month: from.1, day: 2))
        let end = calendar.date(from: DateComponents(year: to.0, month: to.1, day: 20))
        return AlbumInfo(id: id, title: title, itemCount: count, kind: .shared, acceptsAppAdds: false, canDelete: true,
                         newestItemDate: end, oldestItemDate: start)
    }

    static let lakeTrip = shared("demo-lake", "Lake Trip 2019", 192, from: (2019, 7), to: (2019, 7))

    static let sharedAlbums: [AlbumInfo] = [
        shared("demo-baby", "Baby's First Year", 1204, from: (2020, 3), to: (2021, 3)),
        shared("demo-christmas", "Christmas 2018", 248, from: (2018, 12), to: (2018, 12)),
        shared("demo-recipes", "Family Recipes", 41, from: (2016, 5), to: (2023, 11)),
        shared("demo-grandma", "Grandma's 80th", 316, from: (2022, 6), to: (2022, 6)),
        lakeTrip,
        shared("demo-soccer", "Soccer Season", 87, from: (2023, 8), to: (2023, 11)),
        shared("demo-wedding", "Wedding Weekend", 530, from: (2017, 9), to: (2017, 9)),
    ]

    static let libraryAlbums: [AlbumInfo] = [
        AlbumInfo(id: "demo-cards", title: "Holiday Cards", itemCount: 24, kind: .library, acceptsAppAdds: true),
        AlbumInfo(id: "demo-picks", title: "Vacation Picks", itemCount: 61, kind: .library, acceptsAppAdds: true),
    ]

    /// Albums already marked as migrated in the album list.
    static let migratedIDs = ["demo-christmas", "demo-recipes"]

    // MARK: Made-up photos

    private static let calendar = Calendar(identifier: .gregorian)

    private static func date(day: Int, hour: Int, minute: Int) -> Date {
        let components = DateComponents(year: 2019, month: 7, day: day, hour: hour, minute: minute)
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 1_562_000_000)
    }

    private static func item(_ n: Int, _ kind: MediaKind, day: Int, hour: Int, minute: Int) -> AssetFingerprint {
        let portrait = n % 3 == 0
        let shared = kind == .video ? (1280, 720) : (portrait ? (1536, 2048) : (2048, 1536))
        return AssetFingerprint(
            id: "demo-photo-\(n)",
            kind: kind,
            creationDate: date(day: day, hour: hour, minute: minute),
            pixelWidth: shared.0,
            pixelHeight: shared.1,
            duration: kind == .video ? 24 : 0
        )
    }

    static let planItems: [PlanItem] = [
        PlanItem(source: item(1, .photo, day: 4, hour: 9, minute: 12),
                 action: .useOriginal(originalID: "demo-original-1", confidence: 0.98, needsReview: false, isHigherResolution: true)),
        PlanItem(source: item(2, .livePhoto, day: 4, hour: 9, minute: 40),
                 action: .useOriginal(originalID: "demo-original-2", confidence: 0.97, needsReview: false, isHigherResolution: true)),
        PlanItem(source: item(3, .photo, day: 4, hour: 13, minute: 5),
                 action: .useOriginal(originalID: "demo-original-3", confidence: 0.71, needsReview: true, isHigherResolution: true)),
        PlanItem(source: item(4, .video, day: 4, hour: 18, minute: 22),
                 action: .useOriginal(originalID: "demo-original-4", confidence: 0.95, needsReview: false, isHigherResolution: true)),
        PlanItem(source: item(5, .photo, day: 5, hour: 7, minute: 48), action: .copySharedVersion),
        PlanItem(source: item(6, .photo, day: 5, hour: 11, minute: 30),
                 action: .useOriginal(originalID: "demo-original-6", confidence: 0.99, needsReview: false, isHigherResolution: true)),
        PlanItem(source: item(7, .photo, day: 5, hour: 16, minute: 2), action: .skipDuplicate(matchingID: "demo-dup-7")),
        PlanItem(source: item(8, .livePhoto, day: 6, hour: 10, minute: 15), action: .copySharedVersion),
        PlanItem(source: item(9, .photo, day: 6, hour: 20, minute: 41),
                 action: .useOriginal(originalID: "demo-original-9", confidence: 0.96, needsReview: false, isHigherResolution: true)),
    ]

    static func report(destinationTitle: String) -> MigrationReport {
        var entries: [ReportEntry] = []
        func add(_ count: Int, _ outcome: ItemOutcome, _ prefix: String) {
            for i in 0..<count {
                entries.append(ReportEntry(sourceID: "\(prefix)-\(i)", kind: .photo, creationDate: date(day: 4, hour: 9, minute: 0), outcome: outcome))
            }
        }
        add(142, .addedOriginal, "o")
        add(9, .addedLibraryItem, "l")
        add(37, .addedSharedCopy, "c")
        add(4, .skippedDuplicate, "s")
        var report = MigrationReport(sourceAlbumTitle: lakeTrip.title, destinationTitle: destinationTitle,
                                     startedAt: date(day: 6, hour: 21, minute: 0), entries: entries)
        report.finishedAt = date(day: 6, hour: 21, minute: 6)
        return report
    }

    // MARK: Setting up the app

    @MainActor
    static func seed(_ model: MigrationModel) {
        model.authorization = .authorized
        model.sharedAlbums = sharedAlbums
        model.libraryAlbums = libraryAlbums
        for album in sharedAlbums where migratedIDs.contains(album.id) {
            model.migrated.mark(album)
        }
        seedRecords(model)

        switch scene {
        case "destination":
            model.selectSource(lakeTrip)
            model.path = [.destination]
        case "plan":
            model.selectSource(lakeTrip)
            model.planItems = planItems
            model.path = [.destination, .plan]
        case "report":
            model.selectSource(lakeTrip)
            model.planItems = planItems
            finishRun(model)
            model.path = [.destination, .plan, .report]
        default:
            break
        }
    }

    /// Progress and notes shown in the album list: one move that stopped part
    /// way, and finished ones for the migrated albums.
    @MainActor
    private static func seedRecords(_ model: MigrationModel) {
        func staging(_ album: AlbumInfo) -> AlbumInfo {
            AlbumInfo(id: "\(album.id)-staging", title: "\(album.title) (to share)", itemCount: album.itemCount, kind: .library, acceptsAppAdds: true)
        }
        func entries(_ outcomes: [(Int, ItemOutcome)]) -> [ReportEntry] {
            var result: [ReportEntry] = []
            for (count, outcome) in outcomes {
                for _ in 0..<count {
                    result.append(ReportEntry(sourceID: "seed-\(result.count)", kind: .photo, creationDate: nil, outcome: outcome))
                }
            }
            return result
        }
        guard let grandma = sharedAlbums.first(where: { $0.id == "demo-grandma" }),
              let christmas = sharedAlbums.first(where: { $0.id == "demo-christmas" }),
              let recipes = sharedAlbums.first(where: { $0.id == "demo-recipes" }) else { return }

        let stopped = MigrationReport(sourceAlbumTitle: grandma.title, destinationTitle: staging(grandma).title,
                                      entries: entries([(180, .addedOriginal), (32, .addedSharedCopy), (104, .failed(reason: "Stopped before this item."))]),
                                      wasCancelled: true)
        model.records.finishRun(source: grandma, staging: staging(grandma), report: stopped)

        let done = MigrationReport(sourceAlbumTitle: christmas.title, destinationTitle: staging(christmas).title,
                                   entries: entries([(219, .addedOriginal), (29, .addedSharedCopy)]))
        model.records.finishRun(source: christmas, staging: staging(christmas), report: done)
        model.records.setNote("Went into Family Christmas", for: christmas)
        model.records.setNote("Went into Family Recipes 2027", for: recipes)
    }

    /// What a finished move looks like, without touching Photos.
    @MainActor
    static func finishRun(_ model: MigrationModel) {
        guard let source = model.source else { return }
        let destination = AlbumInfo(id: "demo-destination", title: model.newAlbumTitle, itemCount: 188, kind: .library, acceptsAppAdds: true)
        let result = report(destinationTitle: destination.title)
        model.resolvedDestination = destination
        model.destinationChoice = .existing(destination)
        model.report = result
        model.recordFinishedRun(source: source, destination: destination, report: result)
        model.applyAutoMark(source: source, destination: destination, report: result)
    }
}

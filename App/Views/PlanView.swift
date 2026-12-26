import MigratorCore
import SwiftUI

/// Step 3: review what will happen before anything changes.
struct PlanView: View {
    @Environment(MigrationModel.self) private var model
    @State private var filter: Filter = .all
    @State private var searchText = ""
    @AppStorage("planSortOrder") private var sortRaw = PlanSortOrder.oldestFirst.rawValue

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case review = "To check"
        case originals = "Originals"
        case copies = "Copies"
        case skipped = "Skipped"
        var id: String { rawValue }
    }

    var body: some View {
        List {
            if model.isWorking {
                Section {
                    ProgressView(value: model.progress.fraction) {
                        Text(model.progress.message)
                    } currentValueLabel: {
                        if model.progress.total > 0 {
                            Text("\(model.progress.completed) of \(model.progress.total)")
                        }
                    }
                }
            } else if !model.planItems.isEmpty {
                summarySection
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    let items = filteredItems
                    ForEach(items) { item in
                        PlanRow(item: item) { included in
                            model.setIncluded(included, for: item.id)
                        }
                    }
                    if items.isEmpty && !searchText.isEmpty {
                        Text("No items match \"\(searchText)\".")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay {
            if !model.isWorking && model.planItems.isEmpty {
                ContentUnavailableView("Nothing to move", systemImage: "photo.on.rectangle.angled",
                                       description: Text("The album is empty, or the scan was stopped."))
            }
        }
        .searchable(text: $searchText, prompt: "Date, video, original…")
        .navigationTitle("Review")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Move \(model.summary.included)") {
                    model.run()
                    model.path.append(.running)
                }
                .disabled(model.isWorking || model.summary.included == 0)
            }
            if model.isWorking {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Stop") { model.cancelWork() }
                }
            } else if !model.planItems.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Sort By", selection: $sortRaw) {
                            ForEach(PlanSortOrder.allCases) { order in
                                Text(order.label).tag(order.rawValue)
                            }
                        }
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down")
                    }
                }
            }
        }
    }

    private var summarySection: some View {
        let summary = model.summary
        return Section {
            LabeledContent("Full-resolution originals found", value: "\(summary.originals)")
            if summary.needsReview > 0 {
                LabeledContent("Matches to check", value: "\(summary.needsReview)")
            }
            LabeledContent("Shared copies to import", value: "\(summary.sharedCopies)")
            LabeledContent("Already there, skipped", value: "\(summary.duplicates)")
            if summary.unsupported > 0 {
                LabeledContent("Can't be moved", value: "\(summary.unsupported)")
            }
        } header: {
            Text("\(summary.total) items in the shared album")
        } footer: {
            Text(summary.needsReview > 0
                 ? "Matches to check had more than one possible original, often from a burst. Untick any that look wrong to leave them out."
                 : "Untick anything you'd rather leave behind.")
        }
    }

    private var filteredItems: [PlanItem] {
        let byTab = model.planItems.filter { item in
            switch filter {
            case .all: return true
            case .review: return item.needsReview
            case .originals: if case .useOriginal = item.action { return true } else { return false }
            case .copies: return item.action == .copySharedVersion
            case .skipped: return !item.action.isTransfer
            }
        }
        let order = PlanSortOrder(rawValue: sortRaw) ?? .oldestFirst
        return order.sorted(PlanSearchIndex.filter(byTab, query: SearchQuery(searchText)))
    }
}

struct PlanRow: View {
    let item: PlanItem
    let onToggle: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            AssetThumbnail(assetID: item.source.id)
            if case .useOriginal(let originalID, _, _, _) = item.action {
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                AssetThumbnail(assetID: originalID)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if item.action.isTransfer {
                Toggle("Include", isOn: Binding(get: { item.isIncluded }, set: onToggle))
                    .labelsHidden()
            }
        }
    }

    private var title: String {
        switch item.action {
        case .useOriginal(_, _, let review, let larger):
            if review { return "Check this match" }
            return larger ? "Full-resolution original" : "From your library (same size)"
        case .copySharedVersion: return "Shared copy"
        case .skipDuplicate: return "Already there"
        case .unsupported: return "Can't be moved"
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let date = item.source.creationDate {
            parts.append(date.formatted(date: .abbreviated, time: .shortened))
        }
        parts.append(item.source.kind == .video ? "Video" : (item.source.kind == .livePhoto ? "Live Photo" : "Photo"))
        if case .unsupported(let reason) = item.action { parts.append(reason) }
        return parts.joined(separator: " · ")
    }
}

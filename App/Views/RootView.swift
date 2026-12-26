import SwiftUI

struct RootView: View {
    @Environment(MigrationModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            Group {
                if model.hasFullAccess {
                    SourceView()
                } else {
                    AccessView()
                }
            }
            .navigationDestination(for: MigrationModel.Step.self) { step in
                switch step {
                case .destination: DestinationView()
                case .plan: PlanView()
                case .running, .report: RunView()
                case .queue: QueueView()
                case .access: AccessView()
                case .source: SourceView()
                }
            }
        }
        .task {
            if model.hasFullAccess && model.sharedAlbums.isEmpty {
                await model.loadAlbums()
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

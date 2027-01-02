import SpectreloCore
import SwiftUI

/// Every notice of the student's classes and courses: the newest, and what is still unread from before. The rows, the page
/// of one notice and its read state are the ones Today uses.
struct NoticesPage: View {
    @State private var older: [Notice] = []
    @State private var onlyNew = false
    @Environment(AppModel.self) private var model
    var body: some View {
        let day = model.day, all = Notice.together(day.notices ?? [], unread: older), shown = onlyNew ? all.filter { !$0.isRead } : all
        SmallPage(title: "Notices", line: Text("\(all.count { !$0.isRead }) new")) {
            if day.isMadeUp, !model.isDemo { SampleNote() }
            if !all.isEmpty { Picker(selection: $onlyNew.animation(Motion.quick)) { Text("All").tag(false); Text("Unread").tag(true) } label: { Text("Which notices") }.pickerStyle(.segmented).accessibilityIdentifier("which-notices") }
            if !shown.isEmpty { NoticeRows(notices: shown) }
            else if !all.isEmpty { Text("You have read them all.").type(.body).foregroundStyle(Color.muted).card() }
            else if day.notices != nil { Text("No notices yet. What your classes and courses announce stands here.").type(.body).foregroundStyle(Color.muted).card() }
            if let t = day.noticeTrouble { TroubleCard(trouble: t) { Task { await load() } } } else if day.notices == nil { WaitingRows() }
        }
        .refreshable { await load() }
        // Also on the way back from a notice: it is read now.
        .onAppear { Task { await loadOlder() } }
        .task(id: LearningModel.key(model)) { if model.day.notices == nil { await load() } }
    }
    private func load() async { await model.day.load(); await loadOlder() }
    /// Only an addition: without it the newest are still there.
    private func loadOlder() async {
        LearningModel.shared.follow(model); guard !model.day.isMadeUp else { older = []; return }
        if let n = try? await LearningModel.shared.ask({ try await $0.unreadNotices(token: $1) }) { older = n }
    }
}

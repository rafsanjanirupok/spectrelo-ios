import SpectreloCore
import SwiftUI
import WebKit

/// A class in Spectrelo's own room, with the course's resources and questions one tap away while it goes on.
struct LiveRoomPage: View {
    let pass: LiveRoomPass, course: String, courseName: String
    private enum Beside: String, Identifiable { case files, questions; var id: String { rawValue } }
    private struct Frame: UIViewRepresentable { let web: WKWebView; func makeUIView(context: Context) -> WKWebView { web }; func updateUIView(_ v: WKWebView, context: Context) {} }
    @Environment(\.dismiss) private var dismiss
    @State private var room: LiveRoom?
    @State private var beside: Beside?
    @State private var asks = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let room { stage(room) } else { Color.black }
            }
            .background(Color.paper)
            .navigationTitle(Text(verbatim: pass.title)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { if room?.step == .inside { asks = true } else { leave() } } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")).accessibilityIdentifier("leave-room")
                        .confirmationDialog(Text("Leave the class?"), isPresented: $asks, titleVisibility: .visible) { Button("Leave", role: .destructive) { leave() } } message: { Text("You can join again until it ends.") }
                }
            }
        }
        .task { if room == nil { let r = LiveRoom(pass); room = r; r.open() } }
        .onDisappear { room?.leave() }
        .interactiveDismissDisabled()
        .sheet(item: $beside) { b in BesideRoom(place: .part(b == .files ? .files : .questions, course: course, name: courseName)) }
    }
    private func leave() { room?.leave(); dismiss() }
    @ViewBuilder private func stage(_ room: LiveRoom) -> some View {
        switch room.step {
        case .opening, .inside:
            ZStack { Color.black; Frame(web: room.web).accessibilityIdentifier("live-room"); if room.step == .opening { ProgressView().tint(Color.white) } }
            VStack(alignment: .leading, spacing: Space.s) {
                Text(pass.isHost ? "You are the host" : "You join with your microphone and camera off.").type(.detail).foregroundStyle(Color.muted)
                if pass.isPractice { Text("A practice room of a free public service. It is meant for trying out.").type(.detail).foregroundStyle(Color.muted) }
                HStack(spacing: Space.s) {
                    Button { beside = .files } label: { Label("Resources", systemImage: "folder") }.accessibilityIdentifier("room-files")
                    Button { beside = .questions } label: { Label("Questions", systemImage: "bubble.left.and.bubble.right") }.accessibilityIdentifier("room-questions")
                }
                .buttonStyle(MainButton(fill: .card, text: .ink))
            }
            .padding(Space.page).frame(maxWidth: .infinity, alignment: .leading)
        case .over: end("checkmark.circle", "The class has ended", "If the tutor adds a recording, it stands with the class under Live classes.")
        case .failed:
            end("wifi.exclamationmark", "The live room could not load", "Check the connection and try again.")
            Button { room.open() } label: { Text("Try again") }.buttonStyle(MainButton()).padding(Space.page).accessibilityIdentifier("room-again")
        }
    }
    private func end(_ symbol: String, _ title: LocalizedStringResource, _ line: LocalizedStringResource) -> some View {
        VStack(spacing: Space.m) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(Color.brand).accessibilityHidden(true)
            Text(title).type(.heading).foregroundStyle(Color.ink); Text(line).type(.body).foregroundStyle(Color.muted)
            Button { leave() } label: { Text("Back to the live classes") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("room-back")
        }
        .multilineTextAlignment(.center).padding(Space.page).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Over the room: the class goes on behind it, and can still be heard.
private struct BesideRoom: View {
    let place: BatchPlace
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()
    var body: some View {
        NavigationStack(path: $path) {
            BatchPlaceView(place: place).modifier(CoursePlaces(path: $path, tab: model.tab))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("close-beside") } }
        }
        .presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

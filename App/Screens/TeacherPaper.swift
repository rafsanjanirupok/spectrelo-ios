import SpectreloCore
import SwiftUI

/// A written set for a teacher, handed in: the minutes for its photos, and what to do.
struct AddPagesCard: View {
    let sending: PaperSending
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Add photos of your pages").type(.heading).foregroundStyle(Color.ink)
                Spacer(minLength: Space.s)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let left = sending.clock.seconds()
                    Text(clock: left).type(.heading, digits: true).foregroundStyle(left <= 60 ? Color.wrong : .ink).accessibilityLabel(Text("\(Text(clock: left)) left"))
                }
                .accessibilityIdentifier("photo-clock")
            }
            Text("Take a clear photo of every page, under its question. Only the teacher sees them. Then tap “Send to the teacher”.").type(.body).foregroundStyle(Color.ink)
        }
        .card()
    }
}

/// Stands at the foot while photos can be added.
struct SendPaperFoot: View {
    let sending: PaperSending
    @State private var asks = false
    var body: some View {
        let count = sending.pages.all.count
        VStack(spacing: Space.s) {
            switch sending.notice {
            case .someMissing: note("Some photos have not gone yet. Wait a moment, or remove them, then send again.")
            case .notSent(let e): VStack(alignment: .leading, spacing: Space.xs) { note("Not sent yet. Try again."); if let e, let t = SignInTrouble(e, google: false) { TroubleText(trouble: t).foregroundStyle(Color.muted) } }
            case nil: EmptyView()
            }
            Button { asks = true } label: { if sending.isSending { HStack(spacing: Space.s) { ProgressView(); Text("Sending") } } else { Label("Send to the teacher", systemImage: "paperplane.fill") } }
                .buttonStyle(MainButton()).disabled(sending.isSending).accessibilityIdentifier("send-paper")
                .examWindow("Send to the teacher", isPresented: $asks, words: count == 0 ? Text("There is no photo yet. Without one, nothing goes to the teacher: the model answers open and you give your own marks. It does not count as a set you sent.") : Text("\(count) pages go to the teacher. You cannot add or change photos after that."), stay: ExamChoice(name: "Go back"), go: [ExamChoice(name: count == 0 ? "I mark it myself" : "Send to the teacher") { Task { await sending.send() } }], isReady: count > 0)
        }
        .animation(Motion.quick, value: sending.notice)
    }
    private func note(_ words: LocalizedStringResource) -> some View { Text(words).type(.detail).foregroundStyle(Color.wrong).padding(Space.m).glassEffect(.regular, in: .rect(cornerRadius: Size.inner)).accessibilityIdentifier("send-note") }
}

/// The student's pages under one question, once they are with the teacher.
struct SentPages: View {
    let pages: [AnswerPage], load: (AnswerPage) async -> UIImage?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(pages.isEmpty ? "No photo for this question" : "Your pages").type(.caption).foregroundStyle(Color.muted)
            if !pages.isEmpty { AnswerPageRow(pages: pages, load: load) }
        }
    }
}

/// Before a written set starts: who gives the marks, and how often a teacher does.
struct WhoMarks: View {
    let rule: TeacherRule
    @Binding var toTeacher: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Who gives the marks?").type(.headline).foregroundStyle(Color.ink)
            Picker(selection: $toTeacher.animation(Motion.quick)) { Text("I mark it myself").tag(false); Text("A teacher").tag(true) } label: { Text("Who gives the marks?") }.pickerStyle(.segmented).accessibilityIdentifier("who-marks")
            if toTeacher {
                Text("Sets you can send in any \(Text(Duration.seconds(rule.days * 86_400), format: .units(allowed: [.days], width: .wide))): \(Text(rule.sets, format: .number)). Marking your own has no limit.").type(.detail).foregroundStyle(Color.muted)
                if let next = rule.next { Text("You can send the next one from \(Text(next, format: .dateTime.day().month(.wide).hour().minute())).").type(.headline).foregroundStyle(Color.ink).accessibilityIdentifier("next-send") }
            }
        }
        .card()
    }
}

/// On the bank's first page: a paper whose photos are still to come.
struct PhotosWaitCard: View {
    let exam: Exam, open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.m) {
                Image(systemName: "doc.viewfinder").font(.title).foregroundStyle(exam.subject.text).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) { Text("Add photos of your pages").type(.headline).foregroundStyle(Color.ink); exam.name.type(.detail).foregroundStyle(Color.muted) }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("Go on").type(.headline).foregroundStyle(Color.onBrand).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.brand, in: .capsule)
            }
            .card()
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("adding")
    }
}

import SwiftUI

/// One button of the window that is asked before an exam, a practice or a viva is left or handed in.
struct ExamChoice {
    let name: LocalizedStringResource
    var act: () -> Void = {}
}

/// The one window asked before a student leaves, ends or hands in: what happens to the answers and the clock, and the
/// choices. `stay` stands first and is the filled one, unless everything is done (`isReady`): then handing in is. A tap
/// beside it does nothing. On its side and on a wide screen the buttons share a line; a long name wraps.
private struct ExamWindow: ViewModifier {
    @Binding var isPresented: Bool
    let title: LocalizedStringResource, words: Text, stay: ExamChoice, go: [ExamChoice], isReady: Bool
    /// Done when the window is gone: a page may not leave while it still stands.
    @State private var chosen: (() -> Void)?
    /// Read at the page: inside a sheet an iPad calls itself narrow.
    @Environment(\.horizontalSizeClass) private var wide
    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: { let act = chosen; chosen = nil; act?() }) {
            ExamWindowPage(title: title, words: words, stay: stay, go: go, isReady: isReady, isWide: wide == .regular) { c in chosen = c?.act; isPresented = false }
        }
    }
}

private struct ExamWindowPage: View {
    let title: LocalizedStringResource, words: Text, stay: ExamChoice, go: [ExamChoice], isReady: Bool, isWide: Bool, take: (ExamChoice?) -> Void
    @Environment(\.verticalSizeClass) private var tall
    @State private var said: CGFloat = 120
    @State private var foot: CGFloat = 180
    var body: some View {
        let isLine = tall == .compact || isWide
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(title).type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("exam-window")
                    words.type(.body).foregroundStyle(Color.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Space.xl).padding(.bottom, -Space.s).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { said = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            let line = isLine ? AnyLayout(HStackLayout(spacing: Space.s)) : AnyLayout(VStackLayout(spacing: Space.s))
            line {
                button(stay, isMain: !isReady).accessibilityIdentifier("window-stay")
                ForEach(Array(go.enumerated()), id: \.offset) { n, c in button(c, isMain: isReady && n == 0).accessibilityIdentifier("window-go-\(n)") }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.xl).padding(.vertical, Space.m).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 }
        }
        .frame(idealHeight: said + foot)
        .background(Color.paper).presentationBackground(Color.paper)
        .presentationDetents([.height(said + foot)]).presentationSizing(.form.fitted(horizontal: false, vertical: true)).presentationDragIndicator(.hidden)
        .interactiveDismissDisabled().accessibilityAction(.escape) { take(nil) }
    }
    private func button(_ c: ExamChoice, isMain: Bool) -> some View {
        Button { take(c) } label: { Text(c.name).multilineTextAlignment(.center).frame(maxHeight: .infinity) }
            .buttonStyle(MainButton(fill: isMain ? .brand : .card, text: isMain ? .onBrand : .ink))
    }
}

extension View {
    func examWindow(_ title: LocalizedStringResource, isPresented: Binding<Bool>, words: Text, stay: ExamChoice, go: [ExamChoice], isReady: Bool = false) -> some View {
        modifier(ExamWindow(isPresented: isPresented, title: title, words: words, stay: stay, go: go, isReady: isReady))
    }
}

import SpectreloCore
import SwiftUI

enum Motion {
    static let quick = Animation.spring(duration: 0.28, bounce: 0.12)
    static let settle = Animation.spring(duration: 0.5, bounce: 0.18)
    static let light = Animation.spring(duration: 0.95, bounce: 0.08)
}

/// The one main action of a screen. It gives under the finger and comes back.
struct MainButton: ButtonStyle {
    var fill: Color = .brand, text: Color = .onBrand
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.type(.headline).foregroundStyle(text)
            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(maxWidth: .infinity, minHeight: Size.button)
            .background(fill, in: .capsule).opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.965 : 1).animation(Motion.quick, value: configuration.isPressed)
            .contentShape(.capsule)
    }
}

/// For rows, cards and covers: the thing itself moves a little, nothing else changes.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(Motion.quick, value: configuration.isPressed)
    }
}

extension View {
    func card(_ padding: CGFloat = Space.l) -> some View { self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).background(Color.card, in: .rect(cornerRadius: Size.panel)) }
    /// Rows that stand together on one card.
    func rows() -> some View { background(Color.card, in: .rect(cornerRadius: Size.panel)) }
    /// Reading width on iPad and an open iPhone Duo.
    func readable() -> some View { frame(maxWidth: 700).frame(maxWidth: .infinity) }
    /// The column of every page: one edge for titles, headings and cards.
    func page() -> some View { padding(.horizontal, Space.page).padding(.top, Space.s).padding(.bottom, Space.xl).readable() }

    /// What floats at the bottom of a page. Apple's own soft edge calms the words behind it: never a painted band.
    func foot(@ViewBuilder _ bar: () -> some View) -> some View {
        safeAreaBar(edge: .bottom, spacing: 0) {
            bar().padding(.horizontal, Space.page).padding(.vertical, Space.s).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .softEdges()
    }
    /// The page melts away under the glass at the top and the bottom, with no line across the screen.
    func softEdges() -> some View { scrollEdgeEffectStyle(.soft, for: .all).toolbarBackgroundVisibility(.hidden, for: .navigationBar) }
}

extension View {
    /// The reader follows its page, not the phone or the app's theme. The wish alone (`preferredColorScheme`) is lost when a page
    /// is light on a dark phone, and a sheet or a small panel never hears of it: so each of them is told, words and glass too.
    func follows(dark: Bool) -> some View { environment(\.colorScheme, dark ? .dark : .light).preferredColorScheme(dark ? .dark : .light) }
}

/// A field in its box: a tap anywhere on the box writes, not only on the line of words in it.
private struct WholeBox: ViewModifier {
    @FocusState private var writes: Bool
    func body(content: Content) -> some View { content.focused($writes).contentShape(.rect).onTapGesture { writes = true } }
}
extension View { func wholeBox() -> some View { modifier(WholeBox()) } }

/// A tab's page: the title and what one can do there share one row of Apple's bar. Reading down leaves one small word.
private struct TabPage<Buttons: ToolbarContent>: ViewModifier {
    let title: LocalizedStringResource, line: Text?
    /// Said in place of the title while the page is at its top: the whole sentence, and a shorter one when there is no room.
    let hello: (full: Text, short: Text)?
    let count: Int
    @ToolbarContentBuilder let buttons: Buttons
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var isLow = false
    @State private var width: CGFloat = 390
    @State private var gap: CGFloat = 0
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 16 } action: { _, low in withAnimation(Motion.quick) { isLow = low } }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .softEdges()
            .background(Color.paper)
            .navigationTitle(Text(title)).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { words }.sharedBackgroundVisibility(.hidden)
                if count > 0 {
                    buttons
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                YouButton()
            }
    }

    /// The bar's own row, less the round picture and the buttons beside it, with air to spare: the moment the row is a
    /// little too full, Apple folds the picture and the buttons into a "more" button. Seen with 32 points less.
    private var room: CGFloat { max(120, min(width, 760) - Space.page * 2 - 84 - (count > 0 ? CGFloat(count) * 48 + 20 : 0)) }
    private var style: TypeStyle { locale.language.languageCode?.identifier == "en" ? .title : .heading }

    private var words: some View {
        ZStack(alignment: .leading) {
            // Reading down, the word stands on its own small glass, so nothing that passes under it can be read through it.
            if isLow { Text(title).type(.headline).padding(.horizontal, Space.m).frame(height: Size.tap).glassEffect().transition(.opacity) }
            VStack(alignment: .leading, spacing: 0) {
                if let hello {
                    ViewThatFits(in: .horizontal) {
                        hello.full.type(style); hello.full.type(.heading); hello.full.type(.heading, scale: 0.9); hello.full.type(.heading, scale: 0.8)
                        hello.short.type(style); hello.short.type(.heading, scale: 0.8)
                    }
                } else { Text(title).type(style) }
                line?.type(.detail).foregroundStyle(Color.muted).minimumScaleFactor(0.8)
            }
            .opacity(isLow ? 0 : 1).offset(y: isLow ? -8 : 0)
        }
        .foregroundStyle(Color.ink).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).accessibilityIdentifier("page-title")
        .padding(.leading, abs(gap) <= Space.s ? gap : 0)
        .frame(width: room, alignment: .leading)
        // Apple's bar starts at 20 on iOS 26 and at 16 on iOS 27; the page under it always starts at 16. So it is measured.
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { x in gap = Space.page - (direction == .rightToLeft ? width - x - room : x) }
    }
}

extension View {
    func tabPage<B: ToolbarContent>(_ title: LocalizedStringResource, line: Text? = nil, hello: (full: Text, short: Text)? = nil, count: Int, @ToolbarContentBuilder buttons: () -> B) -> some View {
        modifier(Paced(page: title.key)).modifier(TabPage(title: title, line: line, hello: hello, count: count, buttons: buttons))
    }
}

extension View {
    func tabPage(_ title: LocalizedStringResource) -> some View { tabPage(title, count: 0) { ToolbarItem(placement: .topBarTrailing) { EmptyView() } } }
}

/// A smaller page behind one of the bar's buttons: its title stands on the same edge as everything under it.
struct SmallPage<Content: View>: View {
    let title: LocalizedStringResource, line: Text
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    line.type(.detail).foregroundStyle(Color.muted)
                }
                content
            }
            .page()
        }
        .softEdges().background(Color.paper).navigationTitle(Text(title)).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
    }
}

struct SectionTitle: View {
    let title: LocalizedStringResource
    var trailing: Text?
    /// The first heading on a page needs no air above it.
    var isFirst = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(title).type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing?.type(.detail, digits: true).foregroundStyle(Color.muted)
        }
        .padding(.top, isFirst ? 0 : Space.m)
    }
}

/// The line between two rows starts where their words start.
struct RowLine: View {
    let inset: CGFloat
    var body: some View { Rectangle().fill(Color.track).frame(height: 1).padding(.leading, inset) }
}

import SpectreloCore
import SwiftUI

/// The app's own pages by name, for Search: what somebody looks for is found also when they do not know where it stands.
/// The lines and the everyday words are the website's.
enum Place: String, CaseIterable, Identifiable, Hashable {
    case learning, courses, engineering, planner, timetable, reminders, practice, questions, pictures, mocks, classes, teaching, subjects, notes, doubts, lines, terms, links, references, worksheets, recordings, packet, left, analysis, words, assistant, freeBooks, oral, purchases, compare, focus, settings, help, feedback, trash, leaderboard, ask, marks
    var id: String { rawValue }

    var name: LocalizedStringResource {
        switch self {
        case .learning: "My learning"; case .courses: "Courses and batches"; case .engineering: "Engineering MCQ"; case .planner: "Study plan"; case .timetable: "My timetable"; case .reminders: "Reminders"; case .practice: "Practice"; case .questions: "My questions"; case .mocks: "Mock exams"
        case .classes: "My classes"; case .teaching: "Teaching"; case .subjects: "My subjects"; case .notes: "All notes"; case .doubts: "All doubts"; case .lines: "Reflections"; case .references: "References"; case .worksheets: "Worksheets"; case .packet: "Export for NotebookLM"; case .recordings: "Audio"; case .terms: "My glossary"; case .links: "Resources"; case .left: "What's left"; case .analysis: "My analysis"; case .words: "Dictionary"; case .assistant: "Assistant"
        case .pictures: "Images"; case .purchases: "My purchases"; case .compare: "Compare"; case .focus: "Focus timer"; case .settings: "Settings"; case .freeBooks: "Free books"; case .oral: "Viva practice"; case .help: "Help"; case .feedback: "Feedback"; case .trash: "Trash"; case .leaderboard: "Leaderboard"; case .ask: "Ask AI"; case .marks: "Marks and GPA"
        }
    }
    var line: LocalizedStringResource? {
        switch self {
        case .learning: "Your courses and books, and where you stopped"; case .courses: "Your courses and batches, and every one you can take"; case .engineering: "Timed HSC multiple-choice exams, your history and a leaderboard"; case .planner: "A day-by-day plan to your exam"; case .timetable: "Your weekly classes and labs"; case .reminders: "Due, coming and done, and your quiet hours"
        case .practice: "Answer questions and review mistakes"; case .questions: "All your questions in one place"; case .pictures: "Pictures you added to your questions."; case .classes: "Join with a code, or open your class"; case .teaching: "Your own courses: lessons, students and price"
        case .subjects: "Notes, doubts, marks and chapters"; case .notes: "Of every subject, with search"; case .doubts: "Open and solved, of every subject"; case .references: "Papers, books and pages you study from, ready to be cited."; case .worksheets: "Sheets to fill in here or on paper"; case .packet: "One file for NotebookLM and others"; case .recordings: "Lectures as sound, with their text"; case .lines: "Lines you write for yourself"; case .terms: "Terms with your own definitions"; case .links: "Websites you come back to"; case .left: "Tests and exams you still have to pass"; case .analysis: "Your scores, weak topics and progress"; case .words: "Terms from every subject"
        case .assistant: "Ask about your own books, with page citations"; case .focus: "A timer for studying without distraction"; case .settings: "Account, language, notifications"; case .freeBooks: "Books with an open licence. Your page, marks and notes stay yours."; case .oral: "Answer aloud, then judge yourself"; case .help: "Answers to common questions"; case .feedback: "Tell us what to fix or add"; case .trash: "Restore deleted items for 30 days"
        case .leaderboard: "Who has the most points in the exams, and your own place"; case .ask: "Say in your own words what you are looking for, and it shows you the place in the app."
        case .marks: "Your marks in each subject, and your GPA"
        case .mocks, .purchases, .compare: nil
        }
    }
    /// Everyday words somebody may type instead of the name.
    private var hints: LocalizedStringResource? {
        switch self {
        case .learning: "words.learning"; case .courses: "words.courses"; case .engineering: "words.engineering"; case .planner: "words.planner"; case .reminders: "words.reminders"; case .practice: "words.practice"; case .questions: "words.questions"; case .classes: "words.classes"; case .teaching: "words.teaching"
        case .subjects: "words.subjects"; case .analysis: "words.analysis"; case .words: "words.dictionary"; case .assistant: "words.assistant"; case .focus: "words.focus"; case .settings: "words.settings"
        case .help: "words.help"; case .feedback: "words.feedback"; case .trash: "words.trash"; case .oral: "words.viva"; case .recordings: "words.audio"; case .pictures: "words.images"; case .links: "words.resources"; case .packet: "words.packet"
        case .notes: "words.notes"; case .doubts: "words.doubts"; case .lines: "words.reflections"; case .terms: "words.glossary"; case .references: "words.references"; case .worksheets: "words.worksheets"; case .left: "words.whatsLeft"
        case .leaderboard: "words.leaderboard"; case .ask: "words.ask"; case .marks: "words.marks"
        case .mocks, .purchases, .compare, .timetable, .freeBooks: nil
        }
    }
    var symbol: String {
        switch self {
        case .learning: "graduationcap.fill"; case .courses: "play.rectangle.fill"; case .engineering: "compass.drawing"; case .planner: "calendar"; case .timetable: "calendar.day.timeline.left"; case .reminders: "bell.fill"; case .practice: "checklist"; case .questions: "square.stack.3d.up.fill"; case .mocks: "doc.text.fill"
        case .classes: "person.3.fill"; case .teaching: "person.crop.rectangle.stack.fill"; case .subjects: "books.vertical.fill"; case .notes: "note.text"; case .doubts: "questionmark.bubble.fill"; case .lines: "quote.opening"; case .references: "text.quote"; case .worksheets: "doc.text.fill"; case .packet: "shippingbox.fill"; case .recordings: "waveform"; case .terms: "character.book.closed.fill"; case .links: "link"; case .left: "checklist"; case .analysis: "chart.bar.fill"; case .words: "character.book.closed.fill"; case .assistant: "sparkles"
        case .pictures: "photo.on.rectangle.angled"; case .purchases: "bag.fill"; case .compare: "chart.line.uptrend.xyaxis"; case .focus: "timer"; case .settings: "gearshape.fill"; case .freeBooks: "gift.fill"; case .oral: "person.wave.2"; case .help: "questionmark.circle.fill"; case .feedback: "bubble.left.and.text.bubble.right"; case .trash: "trash.fill"; case .leaderboard: "trophy.fill"; case .ask: "questionmark.bubble.fill"; case .marks: "function"
        }
    }
    var light: Subject {
        switch self {
        case .learning, .subjects, .questions, .pictures, .marks: .maths; case .engineering, .analysis, .settings, .notes, .lines, .terms, .links, .references, .worksheets, .packet, .recordings, .left: .physics; case .planner, .timetable, .compare, .reminders, .doubts: .chemistry; case .practice, .classes, .teaching, .assistant, .courses: .biology
        case .words, .mocks, .freeBooks: .english; case .oral, .ask: .biology; case .purchases, .leaderboard: .bangla; case .focus, .help, .feedback: .ict; case .trash: .chemistry
        }
    }

    static func all(_ model: AppModel) -> [Place] {
        allCases.filter { switch $0 { case .assistant, .ask, .leaderboard, .compare, .freeBooks, .oral, .feedback, .trash: model.saved != nil; case .purchases: model.shop.isSignedIn; case .teaching: model.saved?.user.mayTeach == true; default: true } }
    }
    /// The order agreed with the Android app (1 Jan 2027). What is used most stands first, the same for everyone, and is not repeated below.
    static let groups: [(title: LocalizedStringResource, places: [Place])] = [
        ("Most used", [.learning, .planner, .practice, .classes, .analysis, .subjects]),
        ("Study", [.courses, .engineering, .leaderboard, .marks, .questions, .mocks, .notes, .doubts, .freeBooks, .purchases, .compare]),
        ("Plan", [.timetable, .reminders, .left, .focus, .lines]),
        ("Tools", [.ask, .assistant, .worksheets, .oral, .words, .terms, .references, .links, .recordings, .pictures, .packet, .teaching]),
        ("The app", [.settings, .help, .feedback, .trash]),
    ]
    /// Every typed word begins some word of the name, its line or its everyday words, as on the website.
    func matches(_ typed: String, in locale: Locale) -> Bool {
        func split(_ s: String) -> [String] { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let mine = split([name, line, hints].compactMap { $0 }.map { r in var r = r; r.locale = locale; return String(localized: r) }.joined(separator: " ")), asked = split(typed)
        return !asked.isEmpty && asked.allSatisfy { a in mine.contains { $0.hasPrefix(a) } }
    }

    /// A place that has its own tab, sheet or cover is not a page of Search.
    @MainActor func leaves(_ model: AppModel) -> (() -> Void)? {
        switch self {
        case .engineering: return { model.tab = .exams }
        case .courses: return { model.courses.isChosen = true; model.tab = .books }
        case .focus: return { model.opensClock = true }
        case .settings: return { model.showsYou = true }
        default: return nil
        }
    }
    @MainActor @ViewBuilder func page(_ space: Namespace.ID) -> some View {
        switch self {
        case .learning: LearningPage(space: space)
        case .planner: PlanPlaceView(place: .planner())
        case .timetable: TimetablePage()
        case .reminders: RemindersPage()
        case .practice: PracticePage()
        case .questions: OwnQuestionsPage(course: nil)
        case .pictures: OwnPicturesPage()
        case .mocks: MocksPage()
        case .classes: ClassesPage()
        case .teaching: TeachingPage()
        case .subjects: SubjectsPage()
        case .notes: AllNotesPage()
        case .doubts: AllDoubtsPage()
        case .lines: LinesPage()
        case .terms: OwnWordsPage()
        case .links: OwnLinksPage()
        case .references: ReferencesPage()
        case .worksheets: WorksheetsPage()
        case .packet: PacketPage()
        case .recordings: RecordingsPage()
        case .left: LeftPage()
        case .analysis: ResultsPage()
        case .words: DictionaryPage()
        case .assistant: AssistantPage()
        case .freeBooks: FreeBooksPage()
        case .oral: OralPage()
        case .purchases: OrdersPage()
        case .compare: ComparePage()
        case .help: HelpPage()
        case .feedback: TellPage()
        case .trash: TrashPage()
        case .leaderboard: LeaderboardPage()
        case .marks: MarksPage()
        case .ask: AskPage()
        case .engineering, .focus, .settings, .courses: EmptyView()
        }
    }
}

/// One place, opened as it wants to be.
struct PlaceLink<Label: View>: View {
    let place: Place
    @ViewBuilder let label: Label
    @Environment(AppModel.self) private var model
    var body: some View {
        Group { if let go = place.leaves(model) { Button(action: go) { label } } else { NavigationLink(value: place) { label } } }.accessibilityIdentifier("place-\(place.rawValue)")
    }
}

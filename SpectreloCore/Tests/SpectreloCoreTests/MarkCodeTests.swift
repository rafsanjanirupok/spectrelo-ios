import SpectreloCore
import Testing

@Test func theCodeOnAPageIsTheEndOfTheAccountsNumber() {
    func code(_ id: String) -> String { User(id: id, displayName: "Nadia Karim", email: "nadia@example.com", emailVerified: true).code }
    #expect(code("00000000-0000-4000-8000-0000008b0d8b") == "8B0D8B")
    #expect(code("00000000-0000-4000-8000-00000000-b10f4f") == "B10F4F")
    #expect(code("ab-c") == "ABC")
}

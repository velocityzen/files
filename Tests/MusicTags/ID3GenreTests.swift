import Testing

@testable import MusicTags

@Suite("ID3 genres")
struct ID3GenreTests {
    @Test(
        "A genre is a name, a number, or both",
        arguments: [
            ("Jazz", "Jazz"), ("17", "Rock"), ("(17)", "Rock"), ("(4)Eurodisco", "Eurodisco"),
            ("(51)(39)", "Techno-Industrial"), ("(RX)", "Remix"), ("(CR)", "Cover"),
            ("((x)", "(x)"), ("(new) wave", "(new) wave"), ("191", "Psybient"), ("192", nil),
            ("(255)", nil), ("(99999999999999999999)", nil), ("()", "()"), ("(", "("),
        ])
    func names(written: String, name: String?) {
        #expect(ID3Genre.name(of: written) == name)
    }
}

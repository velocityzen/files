/// A value as a file has it, with the name that its tag system gives it
struct TagText {
    let name: String
    let text: String

    /// Nil for a value that has no text
    init?(name: String, text: String?) {
        guard let text else {
            return nil
        }
        self.name = name
        self.text = text
    }
}

/// What one tag system calls each value, the best name first. Several systems have more than
/// one name for a value, and programs disagree on which to write.
struct TagNames: Sendable {
    var title: [String]
    var artist: [String]
    var album: [String]
    var albumArtist: [String]
    var track: [String]
    var disc: [String]
    /// Of the recording, or else of the release
    var date: [String]
    var genre: [String]
    var composer: [String]

    /// Every name, to know which of a file's tags to read
    var all: Set<String> {
        Set(title + artist + album + albumArtist + track + disc + date + genre + composer)
    }
}

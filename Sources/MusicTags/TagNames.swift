/// The text of one tag in a file.
struct TagText {
    /// The name that the tag system of the file uses, such as `TIT2`.
    let name: String
    /// The text as the file has it, such as `3/12`.
    let text: String

    /// Creates a tag text. The result is `nil` if there is no text.
    init?(name: String, text: String?) {
        guard let text else {
            return nil
        }
        self.name = name
        self.text = text
    }
}

/// The names that one tag system uses for each value.
///
/// Some systems have several names for the same value, and programs do not agree on which one to
/// write. The preferred name comes first.
struct TagNames: Sendable {
    var title: [String]
    var artist: [String]
    var album: [String]
    var albumArtist: [String]
    /// The number of the track. The number of tracks can follow it, as in `3/12`.
    var track: [String]
    /// The number of tracks, if the system has a separate name for it.
    var trackTotal: [String] = []
    var disc: [String]
    var discTotal: [String] = []
    /// The date of the recording or, if there is none, of the release.
    var date: [String]
    var genre: [String]
    var composer: [String]

    /// All names. A parser uses them to find out which tags of a file it must read.
    var all: Set<String> {
        Set(
            title + artist + album + albumArtist + track + trackTotal + disc + discTotal + date
                + genre + composer)
    }
}

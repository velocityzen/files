import FP

extension MusicTags {
    /// The tags that the texts of a file give. If it has several for one name, the first
    /// counts.
    init(_ texts: [TagText], _ names: TagNames) {
        self.init(
            title: texts.first(names.title),
            artist: texts.first(names.artist),
            album: texts.first(names.album),
            albumArtist: texts.first(names.albumArtist),
            track: texts.first(names.track, Self.number),
            trackTotal: texts.first(names.track, Self.total)
                ?? texts.first(names.trackTotal, Self.number),
            disc: texts.first(names.disc, Self.number),
            discTotal: texts.first(names.disc, Self.total)
                ?? texts.first(names.discTotal, Self.number),
            year: texts.first(names.date, Self.year),
            genre: texts.first(names.genre),
            composer: texts.first(names.composer)
        )
    }

    /// `3` of `3/12` or `03`. Programs write a zero for no number.
    private static func number(_ text: String) -> Int? {
        Int(text.prefix(while: \.isASCIIDigit)).flatMap(Self.positive)
    }

    /// `12` of `3/12`
    private static func total(_ text: String) -> Int? {
        text.firstIndex(of: "/").flatMap { slash in
            number(String(text[slash...].dropFirst().drop { $0 == " " }))
        }
    }

    /// The first four digits in a row: `2005` of `2005-08-08`, `20050808` and `08/08/2005`
    private static func year(_ text: String) -> Int? {
        text.split { !$0.isASCIIDigit }
            .first { $0.count >= 4 }
            .flatMap { Int($0.prefix(4)) }
            .flatMap(Self.positive)
    }

    private static func positive(_ number: Int) -> Int? {
        number > 0 ? number : nil
    }
}

extension [TagText] {
    /// The value of the best name whose text gives one. Searched in order for each name, since
    /// a file has so few texts that a dictionary of them costs more than it saves.
    fileprivate func first<Value>(_ names: [String], _ value: (String) -> Value?) -> Value? {
        for name in names {
            if let found = first(where: { $0.name == name }).flatMap({ value($0.text) }) {
                return found
            }
        }
        return nil
    }

    fileprivate func first(_ names: [String]) -> String? {
        first(names) { $0 }
    }
}

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

extension Result where Success == MusicTags {
    /// The tags from another place in the file, if there are none here
    func orIfEmpty(_ other: () -> Self) -> Self {
        flatMap { $0 == MusicTags() ? other() : self }
    }
}

import FP

extension MusicTags {
    /// The tags that the texts of a file give. If it has several for one name, the first
    /// counts.
    init(_ texts: [TagText], _ names: TagNames) {
        let texts = Dictionary(
            texts.map { ($0.name, $0.text) }, uniquingKeysWith: { first, _ in first })
        let found = { (names: [String]) in names.lazy.compactMap { texts[$0] } }
        self.init(
            title: found(names.title).first,
            artist: found(names.artist).first,
            album: found(names.album).first,
            albumArtist: found(names.albumArtist).first,
            track: found(names.track).compactMap(Self.number).first,
            trackTotal: found(names.track).compactMap(Self.total).first
                ?? found(names.trackTotal).compactMap(Self.number).first,
            disc: found(names.disc).compactMap(Self.number).first,
            discTotal: found(names.disc).compactMap(Self.total).first
                ?? found(names.discTotal).compactMap(Self.number).first,
            year: found(names.date).compactMap(Self.year).first,
            genre: found(names.genre).first,
            composer: found(names.composer).first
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

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

extension Result where Success == MusicTags {
    /// The tags from another place in the file, if there are none here
    func orIfEmpty(_ other: () -> Self) -> Self {
        flatMap { $0 == MusicTags() ? other() : self }
    }
}

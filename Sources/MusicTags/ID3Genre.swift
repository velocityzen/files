/// Converts the genres of ID3 tags to names. ID3 has a number for each common genre.
enum ID3Genre {
    /// Returns the genre in the text of an ID3v2 frame.
    ///
    /// The text can have one of these forms:
    ///
    /// - A name, such as `Disco`.
    /// - A number, such as `4`.
    /// - A number in parentheses, such as `(4)`.
    /// - A number in parentheses and a more exact name, such as `(4)Eurodisco`. The name counts.
    ///
    /// - Parameter text: The text of the frame.
    /// - Returns: The name of the genre, or `nil` if no genre has the number.
    static func name(of text: String) -> String? {
        if text.allSatisfy(\.isASCIIDigit) {
            return Int(text).flatMap(name(at:))
        }
        // Two parentheses at the start mean that the name itself starts with a parenthesis
        guard text.hasPrefix("("), !text.hasPrefix("(("), let end = text.firstIndex(of: ")") else {
            return text.hasPrefix("((") ? String(text.dropFirst()) : text
        }
        let code = text[text.index(after: text.startIndex)..<end]
        let rest = text[text.index(after: end)...].drop { $0 == " " }
        let coded: String? =
            switch code {
                case "RX": "Remix"
                case "CR": "Cover"
                default: Int(code).flatMap(name(at:))
            }
        // Parentheses around other text are part of the name
        guard coded != nil || !code.isEmpty && code.allSatisfy(\.isASCIIDigit) else {
            return text
        }
        return rest.isEmpty || rest.hasPrefix("(") ? coded : String(rest)
    }

    /// Returns the genre with a number, or `nil` if no genre has the number.
    static func name(at number: Int) -> String? {
        names.indices.contains(number) ? names[number] : nil
    }

    /// The names, by number. The first 80 are from the ID3v1 standard. Winamp added the others.
    private static let names = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop",
        "Jazz", "Metal", "New Age", "Oldies", "Other", "Pop", "R&B", "Rap", "Reggae", "Rock",
        "Techno", "Industrial", "Alternative", "Ska", "Death Metal", "Pranks", "Soundtrack",
        "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk", "Fusion", "Trance",
        "Classical", "Instrumental", "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise",
        "Alt. Rock", "Bass", "Soul", "Punk", "Space", "Meditative", "Instrumental Pop",
        "Instrumental Rock", "Ethnic", "Gothic", "Darkwave", "Techno-Industrial", "Electronic",
        "Pop-Folk", "Eurodance", "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta Rap",
        "Top 40", "Christian Rap", "Pop/Funk", "Jungle", "Native American", "Cabaret",
        "New Wave", "Psychedelic", "Rave", "Showtunes", "Trailer", "Lo-Fi", "Tribal",
        "Acid Punk", "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock",
        "Folk", "Folk-Rock", "National Folk", "Swing", "Fast-Fusion", "Bebop", "Latin",
        "Revival", "Celtic", "Bluegrass", "Avantgarde", "Gothic Rock", "Progressive Rock",
        "Psychedelic Rock", "Symphonic Rock", "Slow Rock", "Big Band", "Chorus",
        "Easy Listening", "Acoustic", "Humour", "Speech", "Chanson", "Opera", "Chamber Music",
        "Sonata", "Symphony", "Booty Bass", "Primus", "Porn Groove", "Satire", "Slow Jam",
        "Club", "Tango", "Samba", "Folklore", "Ballad", "Power Ballad", "Rhythmic Soul",
        "Freestyle", "Duet", "Punk Rock", "Drum Solo", "A Cappella", "Euro-House", "Dance Hall",
        "Goa", "Drum & Bass", "Club-House", "Hardcore", "Terror", "Indie", "BritPop",
        "Afro-Punk", "Polsk Punk", "Beat", "Christian Gangsta Rap", "Heavy Metal", "Black Metal",
        "Crossover", "Contemporary Christian", "Christian Rock", "Merengue", "Salsa",
        "Thrash Metal", "Anime", "JPop", "Synthpop", "Abstract", "Art Rock", "Baroque",
        "Bhangra", "Big Beat", "Breakbeat", "Chillout", "Downtempo", "Dub", "EBM", "Eclectic",
        "Electro", "Electroclash", "Emo", "Experimental", "Garage", "Global", "IDM", "Illbient",
        "Industro-Goth", "Jam Band", "Krautrock", "Leftfield", "Lounge", "Math Rock",
        "New Romantic", "Nu-Breakz", "Post-Punk", "Post-Rock", "Psytrance", "Shoegaze",
        "Space Rock", "Trop Rock", "World Music", "Neoclassical", "Audiobook", "Audio Theatre",
        "Neue Deutsche Welle", "Podcast", "Indie Rock", "G-Funk", "Dubstep", "Garage Rock",
        "Psybient",
    ]
}

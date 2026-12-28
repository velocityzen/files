import BytesReader
import Foundation
import MediaSamples
import Testing

@testable import MusicTags

/// Files for which TagLib got bug reports, and the values that TagLib 2.3.2 reads from them
@Suite("TagLib samples")
struct TagLibSampleTests {
    private static func read(_ name: String) -> Result<MusicTags, MediaTagsError> {
        MusicTags.read(from: MediaSamples.path(name, .music, .taglib))
    }

    @Test(
        "The tags are the ones that TagLib reads",
        arguments: [
            // MP3 files with an APE tag, alone or with an ID3 tag
            ("ape.mp3", MusicTags(title: "Title")),
            ("ape-id3v1.mp3", MusicTags(title: "Title")),
            ("ape-id3v2.mp3", MusicTags(title: "Title")),
            // A frame without content
            (
                "broken-tenc.mp3",
                MusicTags(
                    title: "Take On Me", artist: "A Ha", album: "1985", track: 1, year: 1985,
                    genre: "80s")
            ),
            // The second tag does not count
            (
                "duplicate_id3v2.mp3",
                MusicTags(title: "TitleXXXX", artist: "ArtistXXXX", album: "AlbumXXXX")
            ),
            (
                "duplicate_id3v2.aiff",
                MusicTags(title: "Title1", artist: "Artist1", album: "Album1")
            ),
            ("duplicate_tags.wav", MusicTags(title: "Title1", artist: "Artist1", album: "Album1")),
            ("multiple-vc.flac", MusicTags(artist: "Artist 1")),
            // Version 2.2, with the day in a frame of its own
            ("id3v22-tda.mp3", MusicTags(track: 1, year: 2010)),
            // Version 2.2 as iTunes writes it
            (
                "itunes10.mp3",
                MusicTags(
                    title: "iTunes10MP3", artist: "Artist", album: "Album",
                    albumArtist: "Album Artist", track: 1, trackTotal: 10, disc: 1, discTotal: 2,
                    year: 2011, genre: "Heavy Metal", composer: "Composer")
            ),
            ("rare_frames.mp3", MusicTags(genre: "Pop")),
            // Unsynchronization of the whole tag
            (
                "unsynch.mp3",
                MusicTags(
                    title: "My babe just cares for me", artist: "Nina Simone", album: "100% Jazz",
                    track: 3)
            ),
            // A cover that is not in the box of an item
            ("covr-junk.m4a", MusicTags(artist: "Test Artist")),
            ("gnre.m4a", MusicTags(genre: "Ska")),
            // The names of the values in a box of their own
            (
                "keyed.m4a",
                MusicTags(title: "Call 17", artist: "Test caller", album: "Support calls")
            ),
            // The metadata box without a version
            ("non-full-meta.m4a", MusicTags(artist: "Test Artist!!!!")),
            ("zero-length-mdat.m4a", MusicTags(title: "Sine wave 440Hz")),
            ("lowercase-fields.ogg", MusicTags(title: "TEST TITLE", artist: "TEST ARTIST")),
            // A stream with video before the one with audio
            ("multiplex.ogg", MusicTags(title: "Paper Lights")),
            (
                "real_example.wma",
                MusicTags(
                    title: "Wake Up, Get Up, Get Out There", artist: "Shoji Meguro",
                    album: "Persona 5: Sounds of Rebellion", albumArtist: "Shoji Meguro", track: 1,
                    genre: "Alternative")
            ),
            // The chunks with text that AIFF had before ID3. `NativeTag` of TagLib reads them.
            ("alaw.aifc", MusicTags(title: "woodblock", artist: "Prosonus")),
        ])
    func tags(name: String, expected: MusicTags) {
        #expect(Self.read(name) == .success(expected))
    }

    /// These two samples contain only a tag. Without sound after it, a file is not an MP3 file.
    @Test(
        "The tags of a file without sound are the ones that TagLib reads",
        arguments: [
            (
                "extended-header.mp3",
                MusicTags(
                    title: "Druids", artist: "Excelsis", album: "Vo Chrieger U Drache", track: 3,
                    year: 2013, genre: "Folk/Power Metal")
            ),
            // Unsynchronization of one frame
            ("unsynch24.mp3", MusicTags(title: "Hi")),
        ])
    func tagWithoutSound(name: String, expected: MusicTags) throws {
        let tag = try Data(contentsOf: URL(filePath: MediaSamples.path(name, .music, .taglib)))
        #expect(Self.read(name) == .failure(.unsupportedFormat))
        let sound = Data([0xFF, 0xFB, 0x90, 0x64]) + Data(count: 413)
        #expect(readTags(in: tag + sound, formats: MusicTags.formats) == .success(expected))
    }

    @Test(
        "A file without tags is no error",
        arguments: [
            "empty_flac.oga", "infloop.wav", "mpeg-sync-flac.flac", "segfault.aif", "segfault.wav",
            "zero-size-chunk.wav", "zerodiv.ape",
        ])
    func noTags(name: String) {
        #expect(Self.read(name) == .success(MusicTags()))
    }

    /// TagLib reads what it can. Files gives an error if a tag goes on after the end of the file,
    /// because the rest of the tag is missing.
    @Test(
        "A file that ends too early is damaged",
        arguments: [
            "compressed_id3_frame.mp3", "excessive_alloc.mp3", "infloop.wv", "invalid-chunk.wav",
            "longloop.ape", "segfault.oga", "w000.mp3",
        ])
    func damaged(name: String) {
        #expect(Self.read(name) == .failure(.damaged))
    }
}

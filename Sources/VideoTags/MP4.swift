import FP
import Foundation
import MediaBytes

/// MP4, M4V and MOV files. Programs that sort films write the short names of iTunes. Phones
/// write long names, and many cameras write only texts, in a list that is older than both.
enum MP4 {
    /// The best name of each value first
    private enum Item {
        static let title = ["©nam", "com.apple.quicktime.title", "title"]
        static let show = ["tvsh"]
        static let season = ["tvsn"]
        static let episode = ["tves"]
        static let make = ["com.apple.quicktime.make", "com.android.manufacturer", "make"]
        static let camera = ["com.apple.quicktime.model", "com.android.model", "model"]
        static let captured = ["com.apple.quicktime.creationdate"]
        static let all = Set(title + show + season + episode + make + camera + captured)
    }

    private enum UserText {
        static let title = "©nam"
        static let make = "©mak"
        static let camera = "©mod"
        static let captured = "©day"
        static let all: Set = [title, make, camera, captured]
    }

    /// Empty tags if nothing describes the file
    static func tags(in file: ByteSection) -> Result<VideoTags, MediaTagsError> {
        Movie.box(in: file).mapFound(tags(ofMovie:)).map { $0 ?? VideoTags() }
    }

    private static func tags(ofMovie movie: ByteSection) -> Result<VideoTags, MediaTagsError> {
        Movie.items(in: movie, named: Item.all)
            .bind { _ in Movie.userTexts(in: movie, named: UserText.all) }
            .bind { _, _ in Movie.created(movie) }
            .map(tags)
    }

    private static func tags(
        items: [MovieValue], userTexts: [MovieValue], created: CaptureDate?
    ) -> VideoTags {
        let values = { (names: [String]) in
            names.lazy.compactMap { name in items.first { $0.name == name } }
        }
        let text = { (names: [String]) in values(names).compactMap(\.text).first }
        let userText = { (name: String) in userTexts.first { $0.name == name }?.text }
        return VideoTags(
            title: text(Item.title) ?? userText(UserText.title),
            show: text(Item.show),
            season: values(Item.season).first?.bytes.number,
            episode: values(Item.episode).first?.bytes.number,
            // The first two have the time where the camera was
            captured: text(Item.captured).flatMap(CaptureDate.init)
                ?? userText(UserText.captured).flatMap(CaptureDate.init) ?? created,
            make: text(Item.make) ?? userText(UserText.make),
            camera: text(Item.camera) ?? userText(UserText.camera))
    }
}

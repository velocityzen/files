import BytesReader
import FP
import Foundation

/// Reads the tags of MP4, M4V and MOV files.
///
/// Different programs store the tags in different ways. Programs that manage films use the short
/// names of iTunes. Phones use long names. Many cameras write only user data, which is the oldest
/// way.
enum MP4 {
    /// The names of each value in the metadata lists. The preferred name comes first.
    private enum Item {
        static let title = ["©nam", "com.apple.quicktime.title", "title"]
        static let show = ["tvsh"]
        static let season = ["tvsn"]
        static let episode = ["tves"]
        static let cameraMake = ["com.apple.quicktime.make", "com.android.manufacturer", "make"]
        static let cameraModel = ["com.apple.quicktime.model", "com.android.model", "model"]
        static let captureDate = ["com.apple.quicktime.creationdate"]
        static let all = Set(
            title + show + season + episode + cameraMake + cameraModel + captureDate)
    }

    /// The names of each text in the user data.
    private enum UserText {
        static let title = "©nam"
        static let cameraMake = "©mak"
        static let cameraModel = "©mod"
        static let captureDate = "©day"
        static let all: Set = [title, cameraMake, cameraModel, captureDate]
    }

    /// Reads the tags of a file. Each tag is `nil` if nothing describes the file.
    static func tags(in file: ByteSection) -> Result<VideoTags, MediaTagsError> {
        Movie.box(in: file).mapFound(tags(ofMovie:)).map { $0 ?? VideoTags() }
    }

    /// Reads the tags in the `moov` box of a file.
    private static func tags(ofMovie movie: ByteSection) -> Result<VideoTags, MediaTagsError> {
        Movie.items(in: movie, named: Item.all)
            .bind { _ in Movie.userTexts(in: movie, named: UserText.all) }
            .bind { _, _ in Movie.creationDate(in: movie) }
            .map(tags)
    }

    /// Chooses the best value for each tag.
    ///
    /// - Parameters:
    ///   - items: The values from the metadata lists.
    ///   - userTexts: The texts from the user data.
    ///   - created: The creation date in the header of the movie.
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
            // The first two are in the local time of the camera, and the last one is in UTC
            captureDate: text(Item.captureDate).flatMap(CaptureDate.init)
                ?? userText(UserText.captureDate).flatMap(CaptureDate.init) ?? created,
            cameraMake: text(Item.cameraMake) ?? userText(UserText.cameraMake),
            cameraModel: text(Item.cameraModel) ?? userText(UserText.cameraModel))
    }
}

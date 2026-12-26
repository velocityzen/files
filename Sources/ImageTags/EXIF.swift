import MediaBytes

/// The tags of an EXIF block, which has the structure of a TIFF file
enum EXIF {
    private static let make: UInt16 = 0x010F
    private static let model: UInt16 = 0x0110
    private static let details: UInt16 = 0x8769
    private static let original: UInt16 = 0x9003
    private static let digitized: UInt16 = 0x9004
    private static let lens: UInt16 = 0xA434

    static func tags(in block: ByteSection) -> Result<ImageTags, MediaTagsError> {
        TIFFDirectory.first(in: block).flatMap { image in
            image.directory(details).flatMap { details in
                // Some raw files have the date beside the camera's name
                captured(in: [details, image].compactMap(\.self)).flatMap { captured in
                    image.text(make).flatMap { make in
                        image.text(model).flatMap { model in
                            (details?.text(lens) ?? .success(nil)).map { lens in
                                ImageTags(captured: captured, make: make, camera: model, lens: lens)
                            }
                        }
                    }
                }
            }
        }
    }

    /// When the photo was taken, or else when it was scanned. `DateTime` is left out, because
    /// editors change it when they save.
    private static func captured(in directories: [TIFFDirectory]) -> Result<
        CaptureDate?, MediaTagsError
    > {
        for tag in [original, digitized] {
            for directory in directories {
                switch directory.text(tag) {
                    case .failure(let error): return .failure(error)
                    case .success(let text):
                        if let date = text.flatMap(CaptureDate.init) { return .success(date) }
                }
            }
        }
        return .success(nil)
    }
}

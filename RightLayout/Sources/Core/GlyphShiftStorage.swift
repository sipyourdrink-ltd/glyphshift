import Foundation

package enum GlyphShiftStorage {
    /// Where statistics and learned data are kept:
    /// ~/Library/Application Support/com.sipyourdrink.glyphshift
    static var applicationSupportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("com.sipyourdrink.glyphshift")
    }

    /// Deletes files that earlier builds wrote and nothing reads any more: the weights of
    /// a removed model, which held hashes of parts of corrected words.
    package static func removeRetiredFiles(in directory: URL? = nil) {
        let personalization = (directory ?? applicationSupportDirectory).appendingPathComponent("Personalization")
        for name in ["adapter_weights_v4.json", "adapter_weights_v4.tmp"] {
            try? FileManager.default.removeItem(at: personalization.appendingPathComponent(name))
        }
    }
}

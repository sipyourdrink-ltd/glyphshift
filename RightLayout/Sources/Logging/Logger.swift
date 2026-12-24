// Modified for GlyphShift, 2026.
import Foundation
import os.log

extension Logger {
    static let app = Logger(subsystem: "com.sipyourdrink.glyphshift", category: "app")
    static let engine = Logger(subsystem: "com.sipyourdrink.glyphshift", category: "engine")
    static let detection = Logger(subsystem: "com.sipyourdrink.glyphshift", category: "detection")
    static let events = Logger(subsystem: "com.sipyourdrink.glyphshift", category: "events")
    static let inputSource = Logger(subsystem: "com.sipyourdrink.glyphshift", category: "inputSource")
    static let hotkey = Logger(subsystem: "com.sipyourdrink.glyphshift", category: "hotkey")
    static let profile = Logger(subsystem: "com.sipyourdrink.glyphshift", category: "profile")
}

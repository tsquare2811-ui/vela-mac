import Libmpv

enum MPVCheck {
    static var version: String {
        let v = UInt32(truncatingIfNeeded: mpv_client_api_version())
        return "\(v >> 16).\(v & 0xFFFF)"
    }
}

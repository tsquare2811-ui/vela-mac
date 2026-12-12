import Foundation

struct RawOnlineSubtitle: Decodable {
    let url: String
    let lang: String?
}

struct RawOnlineSubtitles: Decodable {
    let subtitles: [RawOnlineSubtitle]?
}

struct OnlineSubtitle: Identifiable, Hashable, Sendable {
    let id = UUID()
    let url: URL
    let lang: String
}

enum OnlineSubtitles {
    static let names: [String: String] = [
        "eng": "English", "hin": "Hindi", "tam": "Tamil", "tel": "Telugu",
        "mal": "Malayalam", "kan": "Kannada", "ben": "Bengali", "mar": "Marathi",
        "pan": "Punjabi", "guj": "Gujarati", "urd": "Urdu", "nep": "Nepali",
        "sin": "Sinhala", "spa": "Spanish", "fre": "French", "ger": "German",
        "ita": "Italian", "por": "Portuguese", "pob": "Portuguese (Brazil)",
        "ara": "Arabic", "rus": "Russian", "tur": "Turkish", "kor": "Korean",
        "jpn": "Japanese", "chi": "Chinese", "zht": "Chinese (Traditional)",
        "zhe": "Chinese (Bilingual)", "ind": "Indonesian", "may": "Malay",
        "vie": "Vietnamese", "tha": "Thai", "dut": "Dutch", "pol": "Polish",
        "swe": "Swedish", "nor": "Norwegian", "dan": "Danish", "fin": "Finnish",
        "gre": "Greek", "heb": "Hebrew", "rum": "Romanian", "hun": "Hungarian",
        "cze": "Czech", "ukr": "Ukrainian", "per": "Persian", "bul": "Bulgarian",
        "hrv": "Croatian", "srp": "Serbian", "slo": "Slovak", "slv": "Slovenian"
    ]

    static func name(_ code: String) -> String {
        if let known = names[code] { return known }
        return code.isEmpty ? "Unknown" : code.uppercased()
    }

    static func search(type: String, id: String) async throws -> [OnlineSubtitle] {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        guard let url = URL(string: "https://opensubtitles-v3.strem.io/subtitles/\(type)/\(encoded).json") else {
            return []
        }
        var lastError: Error = URLError(.unknown)
        for _ in 0..<4 {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 20
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode == 404 { return [] }
                let decoded = try JSONDecoder().decode(RawOnlineSubtitles.self, from: data)
                return (decoded.subtitles ?? []).compactMap { raw in
                    guard let link = URL(string: raw.url) else { return nil }
                    return OnlineSubtitle(url: link, lang: raw.lang ?? "")
                }
            } catch {
                lastError = error
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
        throw lastError
    }
}

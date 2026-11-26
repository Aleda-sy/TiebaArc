import Foundation

/// The two wire sources share one playback contract; a poster alone is never a media URL.
struct TiebaVideoDescriptor: Hashable, Sendable, Identifiable {
    var videoURL: URL?
    var posterURL: URL?
    var webURL: URL?
    var duration: UInt32 = 0
    var width: UInt32 = 0
    var height: UInt32 = 0

    var id: String { (videoURL ?? webURL ?? posterURL)?.absoluteString ?? "video" }
    var aspectRatio: CGFloat {
        guard width > 0, height > 0 else { return 16 / 9 }
        return min(2, max(0.65, CGFloat(width) / CGFloat(height)))
    }
    var durationText: String? {
        guard duration > 0 else { return nil }
        let seconds = Int(duration)
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func thread(_ thread: Tieba_ThreadInfo) -> Self? {
        let inlineVideo = thread.richAbstract.lazy.compactMap { inline($0) }.first
        guard thread.hasVideoInfo else { return inlineVideo }
        let info = thread.videoInfo
        let direct = TiebaVideoRequest.mediaURL(info.videoURL)
        let poster = tiebaImageURL(info.thumbnailURL)
        guard direct != nil || inlineVideo != nil || poster != nil else { return nil }
        return Self(videoURL: direct ?? inlineVideo?.videoURL, posterURL: poster ?? inlineVideo?.posterURL,
                    webURL: inlineVideo?.webURL ?? URL(string: "https://tieba.baidu.com/p/\(thread.tid)"),
                    duration: info.videoDuration > 0 ? info.videoDuration : (inlineVideo?.duration ?? 0),
                    width: info.videoWidth > 0 ? info.videoWidth : (inlineVideo?.width ?? info.thumbnailWidth),
                    height: info.videoHeight > 0 ? info.videoHeight : (inlineVideo?.height ?? info.thumbnailHeight))
    }

    static func inline(_ content: Tieba_PbContent, fallback: Self? = nil) -> Self? {
        guard content.type == 5 else { return nil }
        let direct = TiebaVideoRequest.mediaURL(content.link) ?? fallback?.videoURL
        let page = TiebaVideoRequest.webURL(content.text)
            ?? (TiebaVideoRequest.mediaURL(content.link) == nil ? TiebaVideoRequest.webURL(content.link) : nil)
            ?? fallback?.webURL
        let poster = tiebaImageURL(content.src) ?? fallback?.posterURL
        guard direct != nil || page != nil else { return nil }
        let size = content.bsize.split(separator: ",").compactMap { UInt32($0.trimmingCharacters(in: .whitespaces)) }
        return Self(videoURL: direct, posterURL: poster, webURL: page,
                    duration: content.duringTime > 0 ? content.duringTime : (fallback?.duration ?? 0),
                    width: content.width > 0 ? content.width : (size.count == 2 ? size[0] : (fallback?.width ?? 0)),
                    height: content.height > 0 ? content.height : (size.count == 2 ? size[1] : (fallback?.height ?? 0)))
    }

    static func hasInlineVideo(in contents: [Tieba_PbContent], fallback: Self? = nil) -> Bool {
        contents.contains { inline($0, fallback: fallback) != nil }
    }
}

enum TiebaVideoRequest {
    static let userAgent = CommonRequestBuilder.userAgent("tieba/12.52.1.0")

    static func mediaURL(_ raw: String) -> URL? {
        #if DEBUG
        // A complete bundled audiovisual fixture follows the real AVFoundation path.
        if let local = URL(string: raw), local.isFileURL,
           local.standardizedFileURL.path.hasPrefix(Bundle.main.bundleURL.path + "/") { return local }
        #endif
        guard let url = webURL(raw) else { return nil }
        if let host = url.host?.lowercased(), ["tieba.baidu.com", "www.tieba.com"].contains(host),
           url.path.hasPrefix("/p/") || url.path == "/f" { return nil }
        return url
    }

    static func webURL(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("//") { text = "https:" + text }
        guard var parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil else { return nil }
        // Public Baidu video CDNs support TLS. Do not add a broad ATS exception.
        if scheme == "http", ["baidu.com", "bdstatic.com", "bdimg.com", "baidubce.com"].contains(where: {
            host.lowercased() == $0 || host.lowercased().hasSuffix("." + $0)
        }) { parts.scheme = "https" }
        return parts.url
    }

    /// Mirrors the public AVURLAsset User-Agent option for read-only CDN diagnostics.
    /// No account credentials or undocumented generic AVFoundation header option is used.
    static func request(for url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        if !url.isFileURL { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        return request
    }
}

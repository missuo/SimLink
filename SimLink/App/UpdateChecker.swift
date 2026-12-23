import Foundation

struct UpdateRelease: Equatable {
    let tagName: String
    let version: String
    let title: String
    let releaseNotes: String
    let htmlURL: URL
    let assetName: String
    let downloadURL: URL
    let sha256: String?

    var displayTag: String {
        if tagName.hasPrefix("v") || tagName.hasPrefix("V") {
            return tagName
        }
        return "v\(version)"
    }

    /// LCSign Download & Import URL:
    /// `loadcontroller://import?url=<http_url>&name=<filename>&sha256=<64-hex>`
    var lcsignImportURL: URL? {
        var components = URLComponents()
        components.scheme = "loadcontroller"
        components.host = "import"

        let ext = (assetName as NSString).pathExtension
        let finalExt = ext.isEmpty ? "ipa" : ext
        let savedName = "SimLink-\(displayTag).\(finalExt)"

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "url", value: downloadURL.absoluteString),
            URLQueryItem(name: "name", value: savedName),
        ]
        if let sha256, UpdateChecker.isValidSHA256(sha256) {
            queryItems.append(URLQueryItem(name: "sha256", value: sha256.lowercased()))
        }
        components.queryItems = queryItems
        return components.url
    }

    var conciseNotes: String {
        let lines = releaseNotes
            .components(separatedBy: .newlines)
            .map { line -> String in
                var trimmed = line.trimmingCharacters(in: .whitespaces)
                while trimmed.hasPrefix("#") {
                    trimmed.removeFirst()
                }
                return trimmed.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return "" }
        let joined = lines.prefix(6).joined(separator: "\n")
        if joined.count <= 260 {
            return joined
        }
        return String(joined.prefix(257)) + "…"
    }
}

enum UpdateCheckOutcome {
    case updateAvailable(UpdateRelease)
    case upToDate(latestVersion: String)
    case failed(String)
}

final class UpdateChecker {
    static let latestReleaseURL = URL(string: "https://api.github.com/repos/missuo/SimLink/releases/latest")!
    static let lcsignProbeURL = URL(string: "loadcontroller://")!

    private enum DefaultsKey {
        static let lastCheckTimestamp = "simlink.update.lastCheckTimestamp"
        static let skippedTag = "simlink.update.skippedTag"
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: String
            let digest: String?

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
                case digest
            }
        }

        let tagName: String
        let name: String?
        let body: String?
        let htmlURL: String
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlURL = "html_url"
            case draft
            case prerelease
            case assets
        }
    }

    private let session: URLSession
    private let defaults: UserDefaults
    private let automaticCheckInterval: TimeInterval = 6 * 60 * 60
    private var hasCheckedInSession = false

    init(session: URLSession? = nil, defaults: UserDefaults = .standard) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 12
            config.timeoutIntervalForResource = 20
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
        self.defaults = defaults
    }

    func shouldRunAutomaticCheck(now: Date = Date()) -> Bool {
        if !hasCheckedInSession {
            return true
        }
        let last = defaults.double(forKey: DefaultsKey.lastCheckTimestamp)
        guard last > 0 else { return true }
        return now.timeIntervalSince1970 - last >= automaticCheckInterval
    }

    func isSkipped(_ release: UpdateRelease) -> Bool {
        defaults.string(forKey: DefaultsKey.skippedTag) == release.tagName
    }

    func markSkipped(_ release: UpdateRelease) {
        defaults.set(release.tagName, forKey: DefaultsKey.skippedTag)
    }

    func clearSkipped() {
        defaults.removeObject(forKey: DefaultsKey.skippedTag)
    }

    func checkForUpdates(
        currentVersion: String,
        completion: @escaping (UpdateCheckOutcome) -> Void
    ) {
        hasCheckedInSession = true
        defaults.set(Date().timeIntervalSince1970, forKey: DefaultsKey.lastCheckTimestamp)

        var request = URLRequest(url: Self.latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("SimLink/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: request) { data, response, error in
            if let error {
                DispatchQueue.main.async {
                    completion(.failed(error.localizedDescription))
                }
                return
            }

            guard let http = response as? HTTPURLResponse else {
                DispatchQueue.main.async {
                    completion(.failed(L10n.tr("update.error.invalid_response")))
                }
                return
            }

            guard (200...299).contains(http.statusCode), let data else {
                DispatchQueue.main.async {
                    completion(.failed(L10n.tr("update.error.http_status", http.statusCode)))
                }
                return
            }

            do {
                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                if release.draft == true || release.prerelease == true {
                    DispatchQueue.main.async {
                        completion(.upToDate(latestVersion: currentVersion))
                    }
                    return
                }

                let latestVersion = Self.normalizeVersion(release.tagName)
                guard Self.isVersion(latestVersion, newerThan: currentVersion) else {
                    DispatchQueue.main.async {
                        completion(.upToDate(latestVersion: latestVersion))
                    }
                    return
                }

                guard let htmlURL = URL(string: release.htmlURL),
                      let asset = Self.preferredInstallAsset(from: release.assets),
                      let downloadURL = URL(string: asset.browserDownloadURL) else {
                    DispatchQueue.main.async {
                        completion(.failed(L10n.tr("update.error.missing_asset")))
                    }
                    return
                }

                let update = UpdateRelease(
                    tagName: release.tagName,
                    version: latestVersion,
                    title: (release.name?.isEmpty == false ? release.name! : release.tagName),
                    releaseNotes: release.body ?? "",
                    htmlURL: htmlURL,
                    assetName: asset.name,
                    downloadURL: downloadURL,
                    sha256: Self.extractSHA256(from: asset.digest)
                )
                DispatchQueue.main.async {
                    completion(.updateAvailable(update))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failed(error.localizedDescription))
                }
            }
        }
        task.resume()
    }

    // MARK: - Asset Selection & Parsing

    /// Prefer the raw unsigned IPA for LCSign signing, falling back cleanly to
    /// standard IPAs or `.tipa` if a release omits it.
    private static func preferredInstallAsset(from assets: [GitHubRelease.Asset]) -> GitHubRelease.Asset? {
        if let unsigned = assets.first(where: { $0.name.caseInsensitiveCompare("SimLink-unsigned.ipa") == .orderedSame }) {
            return unsigned
        }
        if let standard = assets.first(where: { $0.name.caseInsensitiveCompare("SimLink.ipa") == .orderedSame }) {
            return standard
        }
        if let anyUnsigned = assets.first(where: {
            let lower = $0.name.lowercased()
            return lower.hasSuffix(".ipa") && lower.contains("unsigned")
        }) {
            return anyUnsigned
        }
        if let anyIPA = assets.first(where: { $0.name.lowercased().hasSuffix(".ipa") }) {
            return anyIPA
        }
        return assets.first(where: { $0.name.lowercased().hasSuffix(".tipa") })
    }

    static func extractSHA256(from digest: String?) -> String? {
        guard let digest else { return nil }
        let trimmed = digest.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate: String
        if trimmed.lowercased().hasPrefix("sha256:") {
            candidate = String(trimmed.dropFirst("sha256:".count))
        } else {
            candidate = trimmed
        }
        return isValidSHA256(candidate) ? candidate.lowercased() : nil
    }

    static func isValidSHA256(_ hex: String) -> Bool {
        guard hex.count == 64 else { return false }
        return hex.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) ||
            (scalar.value >= 65 && scalar.value <= 70) ||
            (scalar.value >= 97 && scalar.value <= 102)
        }
    }

    static func normalizeVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = parseVersion(candidate)
        let rhs = parseVersion(current)
        let maxCount = max(lhs.numbers.count, rhs.numbers.count)
        for index in 0..<maxCount {
            let a = index < lhs.numbers.count ? lhs.numbers[index] : 0
            let b = index < rhs.numbers.count ? rhs.numbers[index] : 0
            if a != b {
                return a > b
            }
        }
        // Release version (no prerelease suffix) is newer than a prerelease of the same numbers.
        if lhs.prerelease.isEmpty != rhs.prerelease.isEmpty {
            return lhs.prerelease.isEmpty
        }
        return lhs.prerelease.localizedStandardCompare(rhs.prerelease) == .orderedDescending
    }

    private static func parseVersion(_ raw: String) -> (numbers: [Int], prerelease: String) {
        let normalized = normalizeVersion(raw)
        let withoutBuild = normalized.split(separator: "+", maxSplits: 1).first.map(String.init) ?? normalized
        let parts = withoutBuild.split(separator: "-", maxSplits: 1)
        let core = String(parts.first ?? "")
        let prerelease = parts.count > 1 ? String(parts[1]) : ""
        let numbers = core.split(separator: ".").map { segment -> Int in
            let digits = segment.prefix { $0.isNumber }
            return Int(digits) ?? 0
        }
        return (numbers, prerelease)
    }
}

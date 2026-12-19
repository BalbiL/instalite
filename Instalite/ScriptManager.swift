import Foundation
import Combine

@MainActor
final class ScriptManager: ObservableObject {
    @Published private(set) var activeCSS: String = ""
    @Published private(set) var activeJS: String = ""
    @Published private(set) var sourceLabel: String = "Embarqué (local)"
    @Published private(set) var scriptVersion: String = "inconnue"
    @Published private(set) var lastUpdatedAt: Date?
    @Published private(set) var lastStatusMessage: String?
    @Published private(set) var isUpdating: Bool = false
    @Published private(set) var scriptRevision: UUID = UUID()

    private let cacheDirectory: URL
    private let remoteBaseURLString: String

    private var cachedCSSURL: URL { cacheDirectory.appendingPathComponent("instalite.css") }
    private var cachedJSURL: URL { cacheDirectory.appendingPathComponent("instalite.js") }

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = appSupport.appendingPathComponent("InstaliteScripts", isDirectory: true)
        self.remoteBaseURLString = (Bundle.main.object(forInfoDictionaryKey: "InstaliteRemoteScriptsBaseURL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        loadInitialScripts()
    }

    var isRemoteConfigured: Bool {
        !remoteBaseURLString.isEmpty && !remoteBaseURLString.contains("REPLACE_WITH_YOUR_GITHUB_USERNAME")
    }

    func loadInitialScripts() {
        if let cachedCSS = try? String(contentsOf: cachedCSSURL, encoding: .utf8),
           let cachedJS = try? String(contentsOf: cachedJSURL, encoding: .utf8),
           !cachedJS.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            activeCSS = cachedCSS
            activeJS = cachedJS
            sourceLabel = "GitHub (cache local)"
            scriptVersion = Self.extractVersion(from: cachedJS)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: cachedJSURL.path),
               let modDate = attrs[.modificationDate] as? Date {
                lastUpdatedAt = modDate
            }
            return
        }

        loadBundledFallback()
    }

    private func loadBundledFallback() {
        let bundledCSS = loadBundleResource(name: "instalite", ext: "css") ?? ""
        let bundledJS = loadBundleResource(name: "instalite", ext: "js") ?? ""
        activeCSS = bundledCSS
        activeJS = bundledJS
        sourceLabel = "Embarqué (local)"
        scriptVersion = Self.extractVersion(from: bundledJS)
    }

    private func loadBundleResource(name: String, ext: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    @discardableResult
    func refreshRemoteScripts() async -> Bool {
        guard isRemoteConfigured else {
            lastStatusMessage = "URL GitHub non configurée dans Info.plist (utilisation des scripts embarqués)."
            return false
        }

        guard let cssURL = URL(string: "\(remoteBaseURLString)/instalite.css"),
              let jsURL = URL(string: "\(remoteBaseURLString)/instalite.js") else {
            lastStatusMessage = "URL distante invalide."
            return false
        }

        isUpdating = true
        defer { isUpdating = false }

        do {
            async let cssFetch = fetchText(from: cssURL)
            async let jsFetch = fetchText(from: jsURL)
            let (newCSS, newJS) = try await (cssFetch, jsFetch)

            guard !newJS.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                lastStatusMessage = "Le script JS distant est vide, fallback conservé."
                return false
            }

            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try newCSS.write(to: cachedCSSURL, atomically: true, encoding: .utf8)
            try newJS.write(to: cachedJSURL, atomically: true, encoding: .utf8)

            let changed = (newCSS != activeCSS) || (newJS != activeJS)
            activeCSS = newCSS
            activeJS = newJS
            sourceLabel = "GitHub (distant)"
            scriptVersion = Self.extractVersion(from: newJS)
            lastUpdatedAt = Date()
            lastStatusMessage = changed ? "Scripts mis à jour (v\(scriptVersion))." : "Scripts déjà à jour (v\(scriptVersion))."

            if changed {
                scriptRevision = UUID()
            }
            return changed
        } catch {
            lastStatusMessage = "Impossible de joindre GitHub (\(error.localizedDescription)). Fallback actif."
            return false
        }
    }

    func resetToBundledScripts() {
        try? FileManager.default.removeItem(at: cachedCSSURL)
        try? FileManager.default.removeItem(at: cachedJSURL)
        loadBundledFallback()
        lastUpdatedAt = nil
        lastStatusMessage = "Retour aux scripts embarqués dans l'IPA."
        scriptRevision = UUID()
    }

    private func fetchText(from url: URL) async throws -> String {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("Instalite-iOS/1.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw URLError(.cannotDecodeContentData)
        }
        return text
    }

    private static func extractVersion(from js: String) -> String {
        for line in js.components(separatedBy: .newlines).prefix(20) {
            if let range = line.range(of: "@version") {
                let value = line[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    return value
                }
            }
        }
        return "1.0.0"
    }
}

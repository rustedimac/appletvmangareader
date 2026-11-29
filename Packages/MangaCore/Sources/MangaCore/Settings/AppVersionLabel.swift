import Foundation

/// The line at the bottom of Settings that says which build is installed
/// (John, 2026-11-29): "Version 0.1.0 (12) · abc1234".
public enum AppVersionLabel {
    /// `version` is CFBundleShortVersionString, `build` CFBundleVersion,
    /// `commit` the short git commit stamped after the build (empty when
    /// the build had no git checkout).
    public static func text(version: String?, build: String?, commit: String?) -> String {
        let clean = { (s: String?) -> String? in
            guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty, !s.hasPrefix("$(") else { return nil }
            return s
        }
        var line = "Version \(clean(version) ?? "unknown")"
        if let build = clean(build) { line += " (\(build))" }
        if let commit = clean(commit) { line += " · \(commit)" }
        return line
    }

    /// From an Info.plist dictionary (`Bundle.main.infoDictionary`).
    public static func text(info: [String: Any]?) -> String {
        text(version: info?["CFBundleShortVersionString"] as? String,
             build: info?["CFBundleVersion"] as? String,
             commit: info?["MRGitCommit"] as? String)
    }
}

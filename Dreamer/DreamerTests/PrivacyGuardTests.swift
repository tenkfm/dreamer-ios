import Foundation
import Testing
@testable import Dreamer

/// Guards against personal data leaking through logs, caches or plain HTTP.
struct PrivacyGuardTests {
    /// The app's Swift sources.
    private static var sources: [(name: String, text: String)] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Dreamer")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        return files.compactMap { url in (try? String(contentsOf: url, encoding: .utf8)).map { (url.lastPathComponent, $0) } }
    }

    @Test func nothingIsPrintedToTheDeviceLog() throws {
        // A call, not a name ending in "print" (setFingerprint): start of line, space or bracket before it.
        let printCall = try Regex(#"(^|[\s({\[;,=])(print|debugPrint)\("#).anchorsMatchLineEndings()
        for source in Self.sources {
            #expect(source.text.firstMatch(of: printCall) == nil, "\(source.name) prints")
            #expect(!source.text.contains("NSLog("), "\(source.name) uses NSLog")
            #expect(!source.text.contains("os_log("), "\(source.name) uses os_log")
        }
    }

    /// Every interpolated value in a Logger message says whether it may show (only enums and codes).
    @Test func loggerInterpolationsAreMarked() throws {
        let call = try Regex(#"\.(debug|info|notice|error|warning|fault|log)\("([^"]*)"\)"#)
        for source in Self.sources where source.text.contains("Logger(") {
            for match in source.text.matches(of: call) {
                let message = String(source.text[match.range])
                let interpolations = message.components(separatedBy: #"\("#).count - 1
                let marked = message.components(separatedBy: "privacy:").count - 1
                #expect(interpolations == marked, "\(source.name): \(message)")
            }
        }
    }

    @Test func noPlainHTTPAndNoTransportExceptions() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") == nil)
        for source in Self.sources {
            #expect(!source.text.contains("\"http://"), "\(source.name) has a plain http URL")
        }
    }

    @Test func apiAnswersAndMediaAreNeverCachedOnDisk() {
        let api = APIClient.makeSession().configuration
        #expect(api.urlCache == nil)
        #expect(api.requestCachePolicy == .reloadIgnoringLocalCacheData)
        #expect(APIClient.mediaSession.configuration.urlCache == nil)
    }

    /// Build 202610043 was rejected (ITMS-91064): tracking was declared with no tracking domains,
    /// which Apple does not accept. iOS blocks every listed domain after a tracking refusal, so a
    /// service the app needs must never be there.
    @Test func privacyManifestDeclaresTrackingConsistently() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Dreamer/Resources/PrivacyInfo.xcprivacy")
        let manifest = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        #expect(manifest["NSPrivacyTracking"] as? Bool == true)
        let domains = manifest["NSPrivacyTrackingDomains"] as? [String] ?? []
        #expect(!domains.isEmpty)
        for domain in domains {
            #expect(domain.hasPrefix("att."), "\(domain) is not an AppsFlyer tracking-only host")
            for needed in ["dreamerapp.io", "posthog", "revenuecat", "sentry", "apple.com"] {
                #expect(!domain.contains(needed), "\(domain) would be blocked after a tracking refusal")
            }
        }
        let types = manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]] ?? []
        let tracked = Set(types.filter { $0["NSPrivacyCollectedDataTypeTracking"] as? Bool == true }
            .compactMap { $0["NSPrivacyCollectedDataType"] as? String })
        for type in ["DeviceID", "UserID", "AdvertisingData"] {
            #expect(tracked.contains("NSPrivacyCollectedDataType\(type)"), "\(type) is not marked as tracking")
        }
    }
}

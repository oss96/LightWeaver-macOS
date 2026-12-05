import CryptoKit
import Foundation

public enum DownloadIdentity {
    public static func ownerScope(serverURL: URL, userID: String) -> String {
        hash([serverURL.absoluteString, userID])
    }

    public static func requestKey(
        ownerScope: String?,
        itemID: String,
        mediaSourceID: String?,
        remoteURL: URL
    ) -> String {
        hash([ownerScope ?? "", itemID, mediaSourceID ?? "", remoteURL.absoluteString])
    }

    private static func hash(_ values: [String]) -> String {
        let source = values.map { "\($0.utf8.count):\($0)" }.joined()
        return SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

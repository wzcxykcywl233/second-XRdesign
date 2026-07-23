import Foundation
import MultipeerConnectivity

/// Swift 6 adaptation for delegate callbacks delivered from MCSession threads.
/// The connection object owns mutable MultipeerConnectivity state, while UI
/// callbacks are explicitly delivered to MainActor.
final class Swift6LANCallbackBridge: NSObject, MCSessionDelegate, @unchecked Sendable {
    private let onData: @MainActor (Data) -> Void

    init(onData: @escaping @MainActor (Data) -> Void) {
        self.onData = onData
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let callback = onData
        Task { @MainActor in callback(data) }
    }

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {}
    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

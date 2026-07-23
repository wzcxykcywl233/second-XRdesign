import Foundation
import MultipeerConnectivity

final class StarPetLANPeer: NSObject {
    private enum Mode {
        case idle
        case host
        case client
    }

    private static let serviceType = "starpet-link"

    private let peerID: MCPeerID
    private let session: MCSession
    private let onStatus: @MainActor (_ status: String, _ isHost: Bool, _ isConnected: Bool) -> Void
    private let onData: @MainActor (_ data: Data) -> Void

    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var mode: Mode = .idle

    init(
        displayName: String,
        onStatus: @escaping @MainActor (_ status: String, _ isHost: Bool, _ isConnected: Bool) -> Void,
        onData: @escaping @MainActor (_ data: Data) -> Void
    ) {
        peerID = MCPeerID(displayName: displayName)
        session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        self.onStatus = onStatus
        self.onData = onData
        super.init()
        session.delegate = self
    }

    func startHosting() {
        stopDiscoveryOnly()
        mode = .host
        advertiser = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: nil, serviceType: Self.serviceType)
        advertiser?.delegate = self
        advertiser?.startAdvertisingPeer()
        publishStatus("局域网主机：等待从机加入")
    }

    func joinHost() {
        stopDiscoveryOnly()
        mode = .client
        browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        browser?.delegate = self
        browser?.startBrowsingForPeers()
        publishStatus("正在搜索局域网主机")
    }

    func stop() {
        stopDiscoveryOnly()
        session.disconnect()
        mode = .idle
        publishStatus("局域网未连接")
    }

    func send(_ data: Data, reliably: Bool = true) {
        guard !session.connectedPeers.isEmpty else { return }
        do {
            try session.send(data, toPeers: session.connectedPeers, with: reliably ? .reliable : .unreliable)
        } catch {
            print("failed to send LAN data: \(error)")
        }
    }

    private func stopDiscoveryOnly() {
        advertiser?.stopAdvertisingPeer()
        advertiser?.delegate = nil
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        browser = nil
    }

    private func publishStatus(_ idleStatus: String? = nil) {
        let isHost = mode == .host
        let connectedCount = session.connectedPeers.count
        let isConnected = connectedCount > 0
        let status = idleStatus ?? {
            if isConnected {
                return isHost ? "局域网主机：已连接 \(connectedCount) 台从机" : "局域网从机：已连接主机"
            }
            switch mode {
            case .idle: return "局域网未连接"
            case .host: return "局域网主机：等待从机加入"
            case .client: return "正在搜索局域网主机"
            }
        }()

        Task { @MainActor in
            onStatus(status, isHost, isConnected)
        }
    }
}

extension StarPetLANPeer: MCNearbyServiceAdvertiserDelegate {
    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        invitationHandler(true, session)
        publishStatus("局域网主机：正在连接 \(peerID.displayName)")
    }

    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didNotStartAdvertisingPeer error: Error
    ) {
        publishStatus("局域网主机启动失败")
        print("LAN advertiser failed: \(error)")
    }
}

extension StarPetLANPeer: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard session.connectedPeers.isEmpty else { return }
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 10)
        publishStatus("找到局域网主机，正在请求加入")
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        publishStatus()
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        publishStatus("局域网搜索失败")
        print("LAN browser failed: \(error)")
    }
}

extension StarPetLANPeer: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        publishStatus()
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in
            onData(data)
        }
    }

    func session(
        _ session: MCSession,
        didReceive stream: InputStream,
        withName streamName: String,
        fromPeer peerID: MCPeerID
    ) {}

    func session(
        _ session: MCSession,
        didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        with progress: Progress
    ) {}

    func session(
        _ session: MCSession,
        didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        at localURL: URL?,
        withError error: Error?
    ) {}
}

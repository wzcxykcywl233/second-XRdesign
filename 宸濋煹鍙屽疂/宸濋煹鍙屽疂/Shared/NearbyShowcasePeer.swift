import Combine
import Foundation
import MultipeerConnectivity

@MainActor
final class NearbyShowcasePeer: ObservableObject {
    @Published private(set) var status = "附近设备未连接"
    @Published private(set) var isConnected = false
    @Published private(set) var isHosting = false
    var onPacket: ((ShowcasePacket) -> Void)?

    private var transport: PeerTransport?

    func host() {
        ensureTransport()
        transport?.startHosting()
    }

    func join() {
        ensureTransport()
        transport?.joinHost()
    }

    func stop() {
        transport?.stop()
    }

    func send(layout: ShowcaseLayout, kind: ShowcasePacket.Kind = .layout) {
        guard let data = try? JSONEncoder().encode(
            ShowcasePacket(kind: kind, layout: layout, sentAt: Date().timeIntervalSince1970)
        ) else { return }
        transport?.send(data)
    }

    private func ensureTransport() {
        guard transport == nil else { return }
        transport = PeerTransport(
            displayName: ProcessInfo.processInfo.hostName,
            onStatus: { [weak self] status, isHost, connected in
                self?.status = status
                self?.isHosting = isHost
                self?.isConnected = connected
            },
            onData: { [weak self] data in
                guard let packet = try? JSONDecoder().decode(ShowcasePacket.self, from: data) else { return }
                self?.onPacket?(packet)
            }
        )
    }
}

private final class PeerTransport: NSObject, @unchecked Sendable {
    private enum Mode { case idle, host, client }
    private static let serviceType = "chuanyun-photo"

    private let peerID: MCPeerID
    private let session: MCSession
    private let onStatus: @MainActor (String, Bool, Bool) -> Void
    private let onData: @MainActor (Data) -> Void
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var mode = Mode.idle

    init(
        displayName: String,
        onStatus: @escaping @MainActor (String, Bool, Bool) -> Void,
        onData: @escaping @MainActor (Data) -> Void
    ) {
        peerID = MCPeerID(displayName: displayName)
        session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        self.onStatus = onStatus
        self.onData = onData
        super.init()
        session.delegate = self
    }

    func startHosting() {
        stopDiscovery()
        mode = .host
        advertiser = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: nil, serviceType: Self.serviceType)
        advertiser?.delegate = self
        advertiser?.startAdvertisingPeer()
        publish("Vision Pro 正在等待 iPhone 加入")
    }

    func joinHost() {
        stopDiscovery()
        mode = .client
        browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        browser?.delegate = self
        browser?.startBrowsingForPeers()
        publish("正在寻找附近的 Vision Pro")
    }

    func stop() {
        stopDiscovery()
        session.disconnect()
        mode = .idle
        publish("附近设备未连接")
    }

    func send(_ data: Data) {
        guard !session.connectedPeers.isEmpty else { return }
        try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
    }

    private func stopDiscovery() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser = nil
    }

    private func publish(_ override: String? = nil) {
        let connected = !session.connectedPeers.isEmpty
        let message = override ?? (connected ? "已连接 \(session.connectedPeers.count) 台合影设备" : "附近设备未连接")
        let callback = onStatus
        let isHost = mode == .host
        Task { @MainActor in callback(message, isHost, connected) }
    }
}

extension PeerTransport: MCNearbyServiceAdvertiserDelegate {
    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        invitationHandler(true, session)
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        publish("附近联机主机启动失败")
    }
}

extension PeerTransport: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard session.connectedPeers.isEmpty else { return }
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 12)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        publish("附近设备搜索失败")
    }
}

extension PeerTransport: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        publish()
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let callback = onData
        Task { @MainActor in callback(data) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

import AVFoundation
import Foundation

@MainActor
final class DisplayPetAudioController {
    enum FeedingSound {
        case none
        case chasing
        case eating
    }

    private var players: [String: AVAudioPlayer] = [:]
    private var feedingSound: FeedingSound = .none

    func playRandomMeow() {
        playOneShot(Bool.random() ? "catmeow1" : "catmeow2")
    }

    func setPurring(_ enabled: Bool) {
        setLoop("purringcat", enabled: enabled)
    }

    func setFeedingSound(_ sound: FeedingSound) {
        guard feedingSound != sound else { return }
        feedingSound = sound
        setLoop("catfood", enabled: sound == .chasing)
        setLoop("cateating", enabled: sound == .eating)
    }

    func playStarving() {
        playOneShot("cat-starve")
    }

    func stopAll() {
        players.values.forEach { $0.stop() }
        players.removeAll()
        feedingSound = .none
    }

    private func playOneShot(_ name: String) {
        guard let player = player(named: name) else { return }
        player.numberOfLoops = 0
        player.currentTime = 0
        player.play()
    }

    private func setLoop(_ name: String, enabled: Bool) {
        guard let player = player(named: name) else { return }
        if enabled {
            guard !player.isPlaying else { return }
            player.numberOfLoops = -1
            player.currentTime = 0
            player.play()
        } else if player.isPlaying {
            player.stop()
            player.currentTime = 0
        }
    }

    private func player(named name: String) -> AVAudioPlayer? {
        if let cached = players[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3"),
              let player = try? AVAudioPlayer(contentsOf: url) else {
            print("failed to load audio: \(name).mp3")
            return nil
        }
        player.prepareToPlay()
        players[name] = player
        return player
    }
}

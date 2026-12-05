import SwiftUI
import AVKit

@main
struct AirVidApp: App {
    @StateObject private var model = ReceiverModel()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(model) }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: ReceiverModel
    var body: some View {
        VStack(spacing: 12) {
            Text(model.name).font(.headline)
            if let player = model.player {
                VideoPlayer(player: player).frame(maxHeight: 260)
            } else {
                Text("Waiting for AirPlay video...")
                    .foregroundColor(.secondary)
                    .frame(height: 120)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.logs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding()
    }
}

final class ReceiverModel: ObservableObject {
    @Published var player: AVPlayer?
    @Published var logs: [String] = []
    let name = UIDevice.current.name + " (AirVid)"
    private var server: AirPlayServer!

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)

        server = AirPlayServer(name: name)
        server.onLog = { [weak self] s in DispatchQueue.main.async { self?.logs.append(s) } }
        server.onPlay = { [weak self] url, start in DispatchQueue.main.async { self?.play(url, start: start) } }
        server.onStop = { [weak self] in DispatchQueue.main.async { self?.player?.pause(); self?.player = nil } }
        server.onRate = { [weak self] r in DispatchQueue.main.async { self?.player?.rate = r } }
        server.onScrub = { [weak self] t in
            DispatchQueue.main.async { self?.player?.seek(to: CMTime(seconds: t, preferredTimescale: 600)) }
        }
        server.playbackInfo = { [weak self] in
            let read: () -> (Double, Double, Float) = {
                guard let p = self?.player, let item = p.currentItem else { return (0, 0, 0) }
                let d = item.duration.seconds
                return (d.isFinite ? d : 0, p.currentTime().seconds, p.rate)
            }
            return Thread.isMainThread ? read() : DispatchQueue.main.sync(execute: read)
        }
        server.start()
    }

    private func play(_ url: URL, start: Double) {
        logs.append("PLAY \(url.absoluteString)")
        let p = AVPlayer(url: url)
        if start > 0 { p.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
        p.play()
        player = p
    }
}

import SwiftUI
import CallKit

@objc(DIHUDFactory) final class HUDFactory: NSObject {
    @objc static func make() -> UIViewController {
        let vc = UIHostingController(rootView: Island())
        vc.view.backgroundColor = .clear
        return vc
    }
}

final class Live: ObservableObject {
    @Published var cfg = Store.load()
    @Published var now = Date().timeIntervalSince1970
    @Published var song = ""
    @Published var playing = false
    @Published var battery = 0
    @Published var charging = false
    @Published var call = ""
    private let calls = CXCallObserver()

    private typealias NowPlaying = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
    private let nowPlaying: NowPlaying? = {
        let url = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/MediaRemote.framework") as CFURL
        guard let b = CFBundleCreate(nil, url),
              let p = CFBundleGetFunctionPointerForName(b, "MRMediaRemoteGetNowPlayingInfo" as CFString)
        else { return nil }
        return unsafeBitCast(p, to: NowPlaying.self)
    }()

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        var reload: Int32 = 0, quit: Int32 = 0
        notify_register_dispatch("com.local.di.reload", &reload, .main) { [weak self] _ in
            let c = Store.load()
            if !c.on { exit(0) }
            self?.cfg = c
        }
        notify_register_dispatch("com.local.di.quit", &quit, .main) { _ in exit(0) }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        now = Date().timeIntervalSince1970
        battery = Int(UIDevice.current.batteryLevel * 100)
        let s = UIDevice.current.batteryState
        charging = s == .charging || s == .full
        if let c = calls.calls.first(where: { !$0.hasEnded }) {
            call = c.hasConnected ? "Đang gọi" : (c.isOutgoing ? "Đang quay số" : "Cuộc gọi đến")
        } else { call = "" }
        nowPlaying?(.main) { [weak self] info in
            self?.song = info?["kMRMediaRemoteNowPlayingInfoTitle"] as? String ?? ""
            self?.playing = (info?["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double ?? 0) > 0
        }
    }
}

struct Island: View {
    @StateObject private var m = Live()

    var body: some View {
        VStack {
            content
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(width: m.cfg.w, height: m.cfg.h)
                .background(Color.black)
                .clipShape(Capsule())
                .padding(.top, m.cfg.y)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .ignoresSafeArea()
    }

    // Ưu tiên: cuộc gọi > hẹn giờ > nhạc > sạc
    @ViewBuilder private var content: some View {
        let left = Int(m.cfg.end - m.now)
        if !m.call.isEmpty {
            Label(m.call, systemImage: "phone.fill").foregroundColor(.green)
        } else if m.cfg.end > 0 && left > -10 {
            Label(left > 0 ? String(format: "%d:%02d", left / 60, left % 60) : "Hết giờ!",
                  systemImage: "timer").foregroundColor(.orange)
        } else if m.playing {
            HStack {
                Image(systemName: "music.note")
                Text(m.song)
                Spacer(minLength: 4)
                Wave()
            }
        } else if m.charging {
            HStack {
                Image(systemName: "bolt.fill").foregroundColor(.green)
                Spacer()
                Text("\(m.battery)%")
            }
        } else {
            Color.clear
        }
    }
}

struct Wave: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.15)) { t in
            HStack(spacing: 2) {
                ForEach(0..<4) { i in
                    Capsule().fill(Color.green).frame(width: 3,
                        height: 4 + 12 * abs(sin(t.date.timeIntervalSince1970 * 5 + Double(i) * 1.3)))
                }
            }
        }
    }
}

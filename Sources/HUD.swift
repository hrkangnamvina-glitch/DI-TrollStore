import SwiftUI
import CallKit
import AVFoundation

@objc(DIHUDFactory) final class HUDFactory: NSObject {
    @objc static func make() -> UIViewController {
        let vc = UIHostingController(rootView: Island())
        vc.view.backgroundColor = .clear
        return vc
    }
}

struct Item: Equatable {
    var icon: String
    var title: String
    var detail = ""
    var app = ""
    var kind = 0   // 1: nhạc, 2: cuộc gọi
}

final class Live: ObservableObject {
    @Published var cfg = Store.load()
    @Published var items: [Item] = []
    @Published var event: Item?
    @Published var expanded = false
    @Published var hidden = false
    @Published var art: UIImage?
    @Published var progress = 0.0
    @Published var unread = 0
    @Published var picture = UIImage(contentsOfFile: Store.imagePath)
    private var ringing = false
    private var timeout: DispatchWorkItem?

    private var music: Item?
    private var musicApp = "com.apple.Music"
    private var charging = false
    private var route = ""
    private var callStart: Date?
    private var lastNote = Date()
    private var down: CGPoint?
    private var press: DispatchWorkItem?
    private let calls = CXCallObserver()
    private let mr = CFBundleCreate(nil, URL(fileURLWithPath: "/System/Library/PrivateFrameworks/MediaRemote.framework") as CFURL)

    var current: Item? { hidden ? nil : (event ?? items.first) }

    // Dùng chung cho vẽ và nhận chạm; neo mép trên nên chỉ nở xuống dưới
    var size: CGSize {
        let w = CGFloat(cfg.w), h = CGFloat(cfg.h)
        let wide = min(UIScreen.main.bounds.width - 16, w + CGFloat(cfg.extraW))
        let tall = max(h, CGFloat(cfg.openH))
        if expanded { return CGSize(width: wide, height: tall) }
        if let e = event, !hidden { return CGSize(width: wide, height: ["bolt.fill", "headphones"].contains(e.icon) ? h : tall) }
        return CGSize(width: w, height: h)
    }

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        watch("com.local.di.reload") { [self] _ in
            cfg = Store.load()
            picture = UIImage(contentsOfFile: Store.imagePath)
            if !cfg.on { exit(0) }
        }
        watch("com.local.di.quit") { _ in exit(0) }
        watch("com.apple.springboard.lockstate") { [self] s in
            if s == 0 { show(Item(icon: "lock.open.fill", title: "Đã mở khóa"), for: 1) }
        }
        watch("com.apple.springboard.ringerstate") { [self] s in
            show(Item(icon: s == 0 ? "bell.slash.fill" : "bell.fill", title: s == 0 ? "Im lặng" : "Chuông"))
        }
        NotificationCenter.default.addObserver(forName: .init("DITouch"), object: nil, queue: .main) { [self] n in
            touch(n.userInfo ?? [:])
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] _ in tick() }
    }

    private func watch(_ name: String, _ f: @escaping (UInt64) -> Void) {
        var t: Int32 = 0
        notify_register_dispatch(name, &t, .main) { token in
            var state: UInt64 = 0
            notify_get_state(token, &state)
            f(state)
        }
    }

    private func show(_ i: Item, for seconds: Double = 5) {
        hidden = false
        event = i
        schedule(seconds)
    }

    private func collapse() {
        expanded = false
        event = nil
    }

    // 5 giây không tương tác thì thu về kích thước đã cài
    private func schedule(_ seconds: Double = 5) {
        timeout?.cancel()
        let work = DispatchWorkItem { [self] in collapse() }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

    private func tick() {
        let device = UIDevice.current
        let plugged = device.batteryState == .charging || device.batteryState == .full
        if plugged && !charging {
            show(Item(icon: "bolt.fill", title: "Đang sạc \(Int(device.batteryLevel * 100))%"), for: 1)
        }
        charging = plugged

        let out = AVAudioSession.sharedInstance().currentRoute.outputs.first
        let bt = out?.portType == .bluetoothA2DP || out?.portType == .headphones ? (out?.portName ?? "") : ""
        if !bt.isEmpty && bt != route { show(Item(icon: "headphones", title: bt), for: 1) }
        route = bt

        var list: [Item] = []
        if let c = calls.calls.first(where: { !$0.hasEnded }) {
            let incoming = !c.isOutgoing && !c.hasConnected
            if incoming && !ringing {
                show(Item(icon: "phone.fill", title: "Cuộc gọi đến", app: "com.apple.mobilephone", kind: 2))
            }
            ringing = incoming
            if c.hasConnected && callStart == nil { callStart = Date() }
            let sec = Int(Date().timeIntervalSince(callStart ?? Date()))
            list.append(Item(icon: "phone.fill", title: c.hasConnected ? clock(sec) : "Đang kết nối",
                             app: "com.apple.mobilephone", kind: 2))
        } else {
            if ringing { show(Item(icon: "phone.arrow.down.left", title: "Cuộc gọi nhỡ", app: "com.apple.mobilephone")) }
            ringing = false
            callStart = nil
        }
        let left = Int(cfg.end - Date().timeIntervalSince1970)
        if cfg.end > 0 && left > -10 {
            list.append(Item(icon: "timer", title: left > 0 ? clock(left) : "Hết giờ!", app: "com.apple.mobiletimer"))
        }
        if let m = music { list.append(m) }
        if UIScreen.main.isCaptured { list.append(Item(icon: "record.circle", title: "Đang ghi màn hình")) }
        if DIHotspot() { list.append(Item(icon: "personalhotspot", title: "Điểm truy cập", app: "com.apple.Preferences")) }
        items = list
        readMusic()
        readNotes()
    }

    private func mrFn<T>(_ name: String, _: T.Type) -> T? {
        guard let p = CFBundleGetFunctionPointerForName(mr, name as CFString) else { return nil }
        return unsafeBitCast(p, to: T.self)
    }

    private func readMusic() {
        typealias Info = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
        typealias Client = @convention(c) (DispatchQueue, @escaping @convention(block) (NSObject?) -> Void) -> Void
        mrFn("MRMediaRemoteGetNowPlayingInfo", Info.self)?(.main) { [self] d in
            let key = "kMRMediaRemoteNowPlayingInfo"
            let playing = (d?[key + "PlaybackRate"] as? Double ?? 0) > 0
            if let t = d?[key + "Title"] as? String, playing || expanded {
                music = Item(icon: "music.note", title: t, detail: d?[key + "Artist"] as? String ?? "",
                             app: musicApp, kind: 1)
            } else {
                music = nil
            }
            art = (d?[key + "ArtworkData"] as? Data).flatMap { UIImage(data: $0) }
            let total = max(1, d?[key + "Duration"] as? Double ?? 1)
            progress = min(1, (d?[key + "ElapsedTime"] as? Double ?? 0) / total)
        }
        mrFn("MRMediaRemoteGetNowPlayingClient", Client.self)?(.main) { [self] c in
            musicApp = c?.value(forKey: "bundleIdentifier") as? String ?? musicApp
        }
    }

    // Chỉ đọc app khớp từ khóa; dữ liệu chỉ hiển thị, không lưu, không gửi đi
    private func readNotes() {
        let root = "/var/mobile/Library/UserNotifications"
        let keys = cfg.apps.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let apps = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        var total = 0
        defer { unread = total }
        for app in apps where keys.contains(where: { app.lowercased().contains($0) }) {
            guard let data = FileManager.default.contents(atPath: "\(root)/\(app)/DeliveredNotifications.plist"),
                  let list = (try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(data)) as? [[String: Any]]
            else { continue }
            total += list.count
            for n in list {
                guard let date = n["AppNotificationCreationDate"] as? Date, date > lastNote else { continue }
                lastNote = date
                let title = n["AppNotificationTitle"] as? String ?? "Thông báo"
                let body = n["AppNotificationMessage"] as? String ?? ""
                var icon = "bell.fill"
                if app.lowercased().contains("maps") {
                    let t = (title + " " + body).lowercased()
                    if t.contains("trái") || t.contains("left") { icon = "arrow.turn.up.left" }
                    else if t.contains("phải") || t.contains("right") { icon = "arrow.turn.up.right" }
                    else { icon = "arrow.up" }
                }
                show(Item(icon: icon, title: title, detail: body, app: app))
            }
        }
    }

    private func touch(_ info: [AnyHashable: Any]) {
        let p = CGPoint(x: info["x"] as? Double ?? 0, y: info["y"] as? Double ?? 0)
        let s = size
        let rect = CGRect(x: (UIScreen.main.bounds.width - s.width) / 2, y: CGFloat(cfg.y),
                          width: s.width, height: s.height)
        if info["down"] as? Bool == true {
            guard rect.contains(p) else { expanded = false; return }
            down = p
            schedule()
            let work = DispatchWorkItem { [self] in
                hidden = false
                expanded = true
                down = nil
            }
            press = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        } else {
            press?.cancel()
            guard let start = down else { return }
            down = nil
            if abs(p.x - start.x) > 40 {
                hidden.toggle()
                collapse()
            } else if !expanded {                       // chạm lần 1: mở rộng
                hidden = false
                expanded = true
            } else if p.y > rect.midY && (current?.kind ?? 0) > 0 {
                control(min(2, max(0, Int((p.x - rect.minX) / (rect.width / 3)))))
            } else if let app = current?.app, !app.isEmpty {
                DIOpenApp(app)                          // chạm tiếp: mở app
                collapse()
            }
        }
    }

    private func control(_ column: Int) {
        if current?.kind == 2 {
            if column == 0 { DIToggleMute() } else if column == 2 { DIEndCall() }
        } else if current?.kind == 1 {
            typealias Send = @convention(c) (Int32, CFDictionary?) -> Bool
            let commands: [Int32] = [5, 2, 4]   // lùi, phát/dừng, tới
            _ = mrFn("MRMediaRemoteSendCommand", Send.self)?(commands[column], nil)
        }
    }
}

struct Island: View {
    @StateObject private var m = Live()

    var body: some View {
        let s = m.size
        return content
            .frame(width: s.width, height: s.height)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: min(s.height / 2, 32), style: .continuous))
            .overlay(split, alignment: .trailing)
            .overlay(counter, alignment: .leading)
            .padding(.top, CGFloat(m.cfg.y))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundColor(.white)
            .font(.system(size: 12, weight: .semibold))
            .ignoresSafeArea()
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: s)
    }

    // Tự tách đôi khi có 2 tác vụ cùng chạy
    @ViewBuilder private var split: some View {
        if !m.expanded && m.event == nil && !m.hidden && m.items.count > 1 {
            Image(systemName: m.items[1].icon)
                .frame(width: m.size.height, height: m.size.height)
                .background(Circle().fill(Color.black))
                .offset(x: m.size.height + 6)
        }
    }

    // Số thông báo đang chờ
    @ViewBuilder private var counter: some View {
        if m.unread > 0 && m.current == nil {
            Text("\(m.unread)")
                .padding(.horizontal, 5)
                .background(Capsule().fill(Color.red))
                .padding(.leading, 8)
        }
    }

    @ViewBuilder private var content: some View {
        if let i = m.current {
            VStack(spacing: 6) {
                HStack {
                    if m.expanded, i.kind == 1, let art = m.art {
                        Image(uiImage: art).resizable().frame(width: 32, height: 32).cornerRadius(8)
                    } else {
                        Image(systemName: i.icon).foregroundColor(.green)
                    }
                    VStack(alignment: .leading) {
                        Text(i.title)
                        if !i.detail.isEmpty && (m.expanded || m.event != nil) {
                            Text(i.detail).foregroundColor(.gray)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    if i.kind > 0 { Wave() }
                }
                if m.expanded && i.kind > 0 {
                    if i.kind == 1 { ProgressView(value: m.progress).tint(.white) }
                    HStack {
                        ForEach(i.kind == 1 ? ["backward.fill", "playpause.fill", "forward.fill"]
                                            : ["mic.slash.fill", "waveform", "phone.down.fill"], id: \.self) {
                            Image(systemName: $0).font(.title2).frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
        } else {
            IdleFace(cfg: m.cfg, image: m.picture)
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

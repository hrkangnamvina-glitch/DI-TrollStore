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
    var side = ""  // chữ bên phải khi viên chỉ kéo dài
}

final class Live: ObservableObject {
    @Published var cfg = Store.load()
    @Published var items: [Item] = []
    @Published var event: Item?
    @Published var expanded = false
    @Published var hidden = false
    @Published var art: UIImage?
    @Published var progress = 0.0
    @Published var counts = [0, 0, 0]   // gọi nhỡ, tin nhắn, thông báo
    private var lastApp = ""
    @Published var picture = UIImage(contentsOfFile: Store.imagePath)
    @Published var mascotImg = UIImage(contentsOfFile: Store.mascotPath)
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
        let wide = min(UIScreen.main.bounds.width - 16, w + 2 * CGFloat(cfg.extraW))
        let tall = max(h, CGFloat(cfg.openH))
        if expanded { return CGSize(width: wide, height: tall) }
        if let e = event, !hidden {
            let short = !e.side.isEmpty || e.icon == "headphones"
            return CGSize(width: wide, height: short ? h : tall)
        }
        return CGSize(width: w, height: h)
    }

    private var warned = 101   // mốc pin yếu đã báo gần nhất

    init(preview: Bool = false) {
        if preview {   // chỉ để xem thử trong app, không nghe hệ thống
            cfg.y = 8
            NotificationCenter.default.addObserver(forName: .init("DIDemo"), object: nil, queue: .main) { [self] n in
                if let c = n.object as? Cfg { cfg = c; cfg.y = 8 }
                if let i = n.object as? Item { show(i, for: 2.5) }
            }
            return
        }
        UIDevice.current.isBatteryMonitoringEnabled = true
        watch("com.local.di.reload") { [self] _ in
            cfg = Store.load()
            picture = UIImage(contentsOfFile: Store.imagePath)
            mascotImg = UIImage(contentsOfFile: Store.mascotPath)
            if !cfg.on { exit(0) }
        }
        watch("com.local.di.quit") { _ in exit(0) }
        watch("com.apple.springboard.ringerstate") { [self] s in
            show(Item(icon: s == 0 ? "bell.slash.fill" : "bell.fill", title: "", side: s == 0 ? "Im lặng" : "Chuông"), for: 1.5)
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
        if !i.app.isEmpty { lastApp = i.app }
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
        if plugged != charging {
            show(Item(icon: plugged ? "bolt.fill" : "bolt.slash.fill", title: "",
                      side: "\(Int(device.batteryLevel * 100))%"), for: 1)
        }
        charging = plugged

        // Pin yếu: báo ở 20%, 10%, 5%
        let level = Int((device.batteryLevel * 100).rounded())
        if plugged || level > 20 {
            warned = 101
        } else if level >= 0, let mark = [5, 10, 20].first(where: { level <= $0 }), mark < warned {
            warned = mark
            show(Item(icon: "battery.25", title: "Pin yếu", side: "\(level)%"), for: 3)
        }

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

    // Chỉ đọc app đã chọn; dữ liệu chỉ hiển thị, không lưu, không gửi đi
    private func readNotes() {
        let root = "/var/mobile/Library/UserNotifications"
        let chosen = Set(cfg.selected.map { $0.lowercased() })
        let since = lastNote
        let apps = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        var found = [0, 0, 0]
        defer { counts = found }
        for app in apps where chosen.contains(app.lowercased()) {
            guard let data = FileManager.default.contents(atPath: "\(root)/\(app)/DeliveredNotifications.plist"),
                  let list = (try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(data)) as? [[String: Any]]
            else { continue }
            let name = app.lowercased()
            let isChat = ["mobilesms", "messenger", "zingalo"].contains(where: { name.contains($0) })
            found[name.contains("mobilephone") ? 0 : (isChat ? 1 : 2)] += list.count
            if lastApp.isEmpty && !list.isEmpty { lastApp = app }
            for n in list {
                guard let date = n["AppNotificationCreationDate"] as? Date, date > since else { continue }
                lastNote = max(lastNote, date)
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
        let phase = info["phase"] as? Int ?? 2
        let s = size
        let rect = CGRect(x: (UIScreen.main.bounds.width - s.width) / 2, y: CGFloat(cfg.y),
                          width: s.width, height: s.height)
        if phase == 0 {
            EyeBrain.shared.touch()
            guard rect.contains(p) else { expanded = false; return }
            down = p
            schedule()
            press?.cancel()
            let work = DispatchWorkItem { [self] in hold() }
            press = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
            return
        }
        guard let start = down else { return }
        if phase == 1 {
            if hypot(p.x - start.x, p.y - start.y) > 15 { press?.cancel() }
            return
        }
        press?.cancel()
        down = nil
        if abs(p.x - start.x) > 40 {
            hidden.toggle()
            collapse()
        } else if !expanded {
            hidden = false
            expanded = true
        } else if p.y > rect.midY && (current?.kind ?? 0) > 0 {
            control(min(2, max(0, Int((p.x - rect.minX) / (rect.width / 3)))))
        } else {
            openCurrent()
        }
    }

    // Giữ: nhạc thì mở bảng điều khiển, còn lại (hoặc giữ lần nữa) thì mở app
    private func hold() {
        down = nil
        hidden = false
        schedule()
        if !expanded && current?.kind == 1 { expanded = true } else { openCurrent() }
    }

    private func openCurrent() {
        let app = current?.app ?? (counts == [0, 0, 0] ? "" : lastApp)
        if app.isEmpty { expanded = true; return }
        DIOpenApp(app)
        collapse()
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

struct IslandShape: Shape {
    let flat: Bool
    var radius: CGFloat
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }
    func path(in r: CGRect) -> Path {
        let c = min(radius, r.height / 2)
        return Path(UIBezierPath(roundedRect: r,
                                 byRoundingCorners: flat ? [.bottomLeft, .bottomRight] : .allCorners,
                                 cornerRadii: CGSize(width: c, height: c)).cgPath)
    }
}

struct Disc: View {
    let art: UIImage?
    let size: CGFloat
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30)) { t in
            ZStack {
                Circle().fill(Color.gray)
                if let art = art {
                    Image(uiImage: art).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note")
                }
                Circle().fill(Color.black).frame(width: size * 0.18, height: size * 0.18)
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .rotationEffect(.degrees(t.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 6) * 60))
        }
    }
}

struct Island: View {
    @StateObject private var m: Live

    init(preview: Bool = false) {
        _m = StateObject(wrappedValue: Live(preview: preview))
    }

    var body: some View {
        let s = m.size
        let shape = IslandShape(flat: m.cfg.shape == 1,
                                radius: m.cfg.shape == 1 ? CGFloat(m.cfg.radius) : min(s.height / 2, 32))
        return VStack(spacing: 4) {
            content
                .id("\(m.current?.icon ?? "")\(m.expanded)")
                .transition(.scale(scale: 0.5).combined(with: .opacity))
                .shadow(color: .black, radius: m.cfg.bgA < 0.5 ? 2 : 0)
                .frame(width: s.width, height: s.height)
                .background(shape.fill(Color(red: m.cfg.bgR, green: m.cfg.bgG, blue: m.cfg.bgB).opacity(max(0.01, m.cfg.bgA))))
                .clipShape(shape)
                .overlay(split, alignment: .trailing)
            bubbles
        }
        .padding(.top, CGFloat(m.cfg.y))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundColor(.white)
        .font(.system(size: 12, weight: .semibold))
        .ignoresSafeArea()
        .animation(.spring(response: 0.45, dampingFraction: 0.68), value: s)
        .animation(.spring(response: 0.45, dampingFraction: 0.68), value: m.current?.icon)
    }

    @ViewBuilder private var bubbles: some View {
        if !m.expanded && m.event == nil {
            HStack(spacing: 6) {
                ForEach(0..<3) { i in
                    if m.counts[i] > 0 {
                        Label("\(m.counts[i])", systemImage: ["phone.fill", "message.fill", "bell.fill"][i])
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(Capsule().fill(Color.black))
                    }
                }
            }
        }
    }

    @ViewBuilder private var split: some View {
        if !m.expanded && m.event == nil && !m.hidden && m.items.count > 1 {
            Image(systemName: m.items[1].icon)
                .frame(width: m.size.height, height: m.size.height)
                .background(Circle().fill(Color.black))
                .offset(x: m.size.height + 6)
        }
    }

    @ViewBuilder private var content: some View {
        if let i = m.current {
            if !i.side.isEmpty {
                HStack {
                    Image(systemName: i.icon)
                        .foregroundColor(i.icon == "bolt.fill" ? .green : (i.icon.hasPrefix("battery") ? .red : .orange))
                    if !i.title.isEmpty { Text(i.title) }
                    Spacer()
                    Text(i.side)
                }
                .padding(.horizontal, 8)
            } else if i.kind == 1 && !m.expanded {
                HStack {
                    Disc(art: m.art, size: CGFloat(m.cfg.h) - 8)
                    Spacer()
                    Wave()
                }
                .padding(.horizontal, 8)
            } else {
                full(i)
            }
        } else {
            IdleFace(cfg: m.cfg, image: m.picture, mascot: m.mascotImg)
        }
    }

    private func full(_ i: Item) -> some View {
        VStack(spacing: 6) {
            HStack {
                if m.expanded, i.kind == 1, let art = m.art {
                    Image(uiImage: art).resizable().frame(width: 32, height: 32).cornerRadius(8)
                } else {
                    Image(systemName: i.icon).foregroundColor(.green)
                }
                VStack(alignment: .leading) {
                    Text(i.title)
                    if !i.detail.isEmpty { Text(i.detail).foregroundColor(.gray) }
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

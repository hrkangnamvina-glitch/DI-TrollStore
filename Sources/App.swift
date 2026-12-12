import SwiftUI

@objc(DIAppDelegate) final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = UIHostingController(rootView: ContentView())
        window?.makeKeyAndVisible()
        return true
    }
}

struct ContentView: View {
    @State private var c = Store.load()
    private let presets: [(String, Double, Double, Double)] = [
        ("iPhone 11", 35, 170, 34),
        ("iPhone 12 / 13 / 14", 35, 155, 32),
        ("12 / 13 Pro Max, 14 Plus", 35, 170, 34)
    ]

    var body: some View {
        NavigationView {
            Form {
                previewSection
                Toggle(Store.privileged ? "Bật Mini Island" : "Bật cửa sổ nổi (PiP)", isOn: Binding(
                    get: { c.on },
                    set: { toggle($0) }))
                Section("Vị trí và kích thước") {
                    row("Y-Offset (từ mép trên)", $c.y, 0...90)
                    row("Rộng", $c.w, 80...360)
                    row("↳ Dài thêm mỗi bên (sạc / mở)", $c.extraW, 0...80)
                    row("Cao", $c.h, 20...60)
                    row("↳ Cao khi mở rộng", $c.openH, 50...180)
                }
                StyleSection(c: $c)
                FaceSection(c: $c)
                Section("Cấu hình nhanh") {
                    ForEach(presets, id: \.0) { p in
                        Button(p.0) { c.y = p.1; c.w = p.2; c.h = p.3 }
                    }
                }
                Section("Thông báo") {
                    NavigationLink(destination: AppPicker(selected: $c.selected)) {
                        Text("Chọn app nhận thông báo (\(c.selected.count))")
                    }
                }
                Section("Hẹn giờ") {
                    ForEach([1, 5, 10], id: \.self) { m in
                        Button("\(m) phút") { c.end = Date().timeIntervalSince1970 + Double(m * 60) }
                    }
                    Button("Hủy hẹn giờ") { c.end = 0 }
                }
                Section {
                    Button("Khôi phục mặc định (tắt)", role: .destructive) { c = Cfg() }
                    Button("Respring") { DIRespring() }
                }
                Section {
                    Text("Ý tưởng & thiết kế: Toàn Fluter")
                    Text(Store.privileged ? "Chế độ: TrollStore (đầy đủ)" : "Chế độ: PiP (ESign)")
                    Text("Phiên bản \(info("CFBundleShortVersionString")) (build \(info("CFBundleVersion")))")
                }
            }
            .navigationTitle("Mini Island")
        }
        .onChange(of: c) {
            Store.save($0)
            PipIsland.shared.cfg = $0
            NotificationCenter.default.post(name: .init("DIDemo"), object: $0)
        }
        .onAppear {
            if c.on { if Store.privileged { start() } else { PipIsland.shared.start(c) } }
            DispatchQueue.main.async { NotificationCenter.default.post(name: .init("DIDemo"), object: c) }
        }
    }

    private func row(_ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            Text("\(title): \(v.wrappedValue, specifier: "%.1f") pt")
            Slider(value: v, in: range, step: 0.5)
        }
    }

    private var previewSection: some View {
        Section("Xem thử ngay trong app") {
            if !Store.privileged {
                Text("Chế độ PiP (iOS 17+ / ESign)").foregroundColor(.orange)
                PipHost().frame(height: 100).listRowBackground(Color.gray.opacity(0.25))
            }
            Island(preview: true).frame(height: 140).listRowBackground(Color.gray.opacity(0.25))
            Button("Cắm sạc") { demo(Item(icon: "bolt.fill", title: "", side: "80%")) }
            Button("Im lặng") { demo(Item(icon: "bell.slash.fill", title: "", side: "Im lặng")) }
            Button("Pin yếu") { demo(Item(icon: "battery.25", title: "Pin yếu", side: "20%")) }
            Button("Thông báo") { demo(Item(icon: "bell.fill", title: "Tin nhắn mới", detail: "Nội dung thử")) }
        }
    }

    private func demo(_ item: Item) {
        NotificationCenter.default.post(name: .init("DIDemo"), object: c)
        NotificationCenter.default.post(name: .init("DIDemo"), object: item)
    }

    private func toggle(_ on: Bool) {
        c.on = on
        Store.save(c)
        PipIsland.shared.cfg = c
        if Store.privileged {
            if on { start() }
        } else if on {
            PipIsland.shared.start(c)
        } else {
            PipIsland.shared.stop()
        }
    }

    private func info(_ key: String) -> String {
        Bundle.main.infoDictionary?[key] as? String ?? "?"
    }

    private func start() {
        notify_post("com.local.di.quit")   // tránh chạy trùng HUD
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { DISpawnHUD() }
    }
}

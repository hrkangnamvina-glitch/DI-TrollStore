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
                Toggle("Bật Mini Island", isOn: Binding(
                    get: { c.on },
                    set: { c.on = $0; Store.save(c); if $0 { start() } }))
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
                    Text("Phiên bản \(info("CFBundleShortVersionString")) (build \(info("CFBundleVersion")))")
                }
            }
            .navigationTitle("Mini Island")
        }
        .onChange(of: c) { Store.save($0) }
        .onAppear { if c.on { start() } }
    }

    private func row(_ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            Text("\(title): \(v.wrappedValue, specifier: "%.1f") pt")
            Slider(value: v, in: range, step: 0.5)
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

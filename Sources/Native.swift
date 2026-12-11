import SwiftUI

// Cùng cơ chế với DynamicCow (đổi ArtworkDeviceSubType), nhưng ghi bằng quyền TrollStore, không dùng exploit
struct GestaltError: LocalizedError {
    let errorDescription: String?
}

enum Gestalt {
    static let url = URL(fileURLWithPath: "/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist")
    static let backup = URL(fileURLWithPath: "/var/mobile/Library/Preferences/com.local.di.gestalt.bak")
    static let key = "ArtworkDeviceSubType"

    static func read(_ file: URL) throws -> (root: NSMutableDictionary, traits: NSMutableDictionary) {
        let data = try Data(contentsOf: file)
        guard let root = try PropertyListSerialization.propertyList(from: data, options: .mutableContainersAndLeaves, format: nil) as? NSMutableDictionary,
              let extra = root["CacheExtra"] as? NSMutableDictionary,
              let traits = extra["oPeik/9e8lQWMszEjbPzng"] as? NSMutableDictionary,
              traits[key] is Int
        else { throw GestaltError(errorDescription: "Cấu trúc MobileGestalt lạ, không ghi gì cả") }
        return (root, traits)
    }

    static var current: Int? { (try? read(url))?.traits[key] as? Int }

    static func set(_ value: Int) throws {
        let file = try read(url)
        if !FileManager.default.fileExists(atPath: backup.path) {
            try FileManager.default.copyItem(at: url, to: backup)   // chỉ sao lưu bản đầu tiên
        }
        file.traits[key] = value
        let data = try PropertyListSerialization.data(fromPropertyList: file.root, format: .binary, options: 0)
        try data.write(to: url, options: .atomic)
    }

    static func restore() throws {
        guard let original = try read(backup).traits[key] as? Int else { return }
        try set(original)   // chỉ trả lại đúng một giá trị đã đổi
    }
}

struct NativeSection: View {
    let disableOverlay: () -> Void
    @State var subtype = 2556
    @State var current = Gestalt.current
    @State var message = ""
    @State var confirm = false

    var body: some View {
        let now = current.map { "\($0)" } ?? "không đọc được"
        Section("Island gốc (kiểu DynamicCow, iOS 16+)") {
            Text("SubType hiện tại: \(now)")
            Picker("Giả lập", selection: $subtype) {
                Text("14 Pro").tag(2556)
                Text("14 Pro Max").tag(2796)
            }
            .pickerStyle(.segmented)
            Button("Bật Island gốc") { confirm = true }
                .confirmationDialog("Sẽ sửa tệp hệ thống. Hãy sao lưu máy trước.",
                                    isPresented: $confirm, titleVisibility: .visible) {
                    Button("Đã sao lưu, tiếp tục", role: .destructive) {
                        run("Đã ghi. Bấm Respring.") {
                            try Gestalt.set(subtype)
                            disableOverlay()
                        }
                    }
                }
            Button("Khôi phục gốc") {
                run("Đã khôi phục. Bấm Respring.") { try Gestalt.restore() }
            }
            if !message.isEmpty { Text(message) }
        }
        .disabled(ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 16)
    }

    private func run(_ success: String, _ action: () throws -> Void) {
        do { try action(); message = success } catch { message = error.localizedDescription }
        current = Gestalt.current
    }
}

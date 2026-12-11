import SwiftUI

struct Cfg: Codable, Equatable {
    var on = false
    var shape = 0, clear = false
    var radius = 18.0
    var extraW = 20.0, openH = 90.0
    var face = 1, eyeColor = 0
    var eyeSize = 12.0, blink = 4.0
    var selected = ["com.apple.mobilephone", "com.apple.MobileSMS"]
    var y = 35.0, w = 160.0, h = 34.0
    var end = 0.0   // thời điểm hẹn giờ kết thúc
}

enum Store {
    static let url = URL(fileURLWithPath: "/var/mobile/Library/Preferences/com.local.di.json")
    static let imagePath = "/var/mobile/Library/Preferences/com.local.di.img"
    // Gộp cài đặt đã lưu lên mặc định, để cập nhật bản mới không mất cài đặt
    static func load() -> Cfg {
        let base = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Cfg()))) as? [String: Any] ?? [:]
        guard let old = try? Data(contentsOf: url),
              let saved = (try? JSONSerialization.jsonObject(with: old)) as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: base.merging(saved) { $1 }),
              let c = try? JSONDecoder().decode(Cfg.self, from: data)
        else { return Cfg() }
        return c
    }
    static func save(_ c: Cfg) {
        try? JSONEncoder().encode(c).write(to: url, options: .atomic)
        notify_post("com.local.di.reload")
    }
}

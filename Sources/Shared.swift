import SwiftUI

struct Cfg: Codable, Equatable {
    var on = false
    var shape = 0, clear = false
    var radius = 18.0
    var extraW = 20.0, openH = 90.0
    var face = 1, eyeColor = 0
    var eyeSize = 12.0, blink = 4.0
    var apps = "mobilesms,mobilephone,messenger,zingalo,grab,shopee,google.maps,xyz.be,gsm"
    var y = 35.0, w = 160.0, h = 34.0
    var end = 0.0   // thời điểm hẹn giờ kết thúc
}

enum Store {
    static let url = URL(fileURLWithPath: "/var/mobile/Library/Preferences/com.local.di.json")
    static let imagePath = "/var/mobile/Library/Preferences/com.local.di.img"
    static func load() -> Cfg {
        (try? JSONDecoder().decode(Cfg.self, from: Data(contentsOf: url))) ?? Cfg()
    }
    static func save(_ c: Cfg) {
        try? JSONEncoder().encode(c).write(to: url, options: .atomic)
        notify_post("com.local.di.reload")
    }
}

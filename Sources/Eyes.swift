import SwiftUI

// Bộ não của đôi mắt: liếc ngẫu nhiên, chớp đơn/đôi, buồn ngủ theo pin và thời gian không chạm
final class EyeBrain {
    static let shared = EyeBrain()

    struct Frame {
        var px = 0.0, py = 0.0   // vị trí đồng tử, -1...1
        var blink = 0.0          // 0 mở, 1 nhắm
        var lid = 0.0            // mí sụp do buồn ngủ
        var widen = 0.0          // mở to mắt khi chạm
        var zzz = false
        var rise = 0.0           // chữ Zzz bay lên, 0...1
    }

    private var from = (x: 0.0, y: 0.0), to = (x: 0.0, y: 0.0), cur = (x: 0.0, y: 0.0)
    private var moveStart = 0.0, moveLen = 0.4, nextLook = 0.0
    private var blinkAt = 0.0, blinkN = 1
    private var lastTouch = Date().timeIntervalSince1970, touchAt = 0.0
    private var lid = 0.0
    private let spots: [(x: Double, y: Double)] = [(0, 0), (-1, 0), (1, 0), (0, -1), (-0.8, -0.8), (0.8, -0.8), (-0.8, 0.8), (0.8, 0.8)]

    init() { UIDevice.current.isBatteryMonitoringEnabled = true }

    func touch() {
        lastTouch = Date().timeIntervalSince1970
        touchAt = lastTouch
    }

    func frame(_ t: Double, sleepAfter: Double) -> Frame {
        let device = UIDevice.current
        let level = Int((device.batteryLevel * 100).rounded())
        let charging = device.batteryState == .charging || device.batteryState == .full
        var target = 0.0
        if !charging && level >= 0 {
            if level <= 15 { target = 0.85 } else if level <= 30 { target = 0.55 } else if level <= 50 { target = 0.27 }
        }
        let idle = t - lastTouch
        if idle > sleepAfter { target = max(target, min(0.6, (idle - sleepAfter) / 60 * 0.6)) }
        if charging || t - touchAt < 3 { target = 0 }
        lid += (target - lid) * 0.04

        if t >= nextLook {   // chọn hướng nhìn mới, dừng ngẫu nhiên, càng buồn ngủ càng chậm
            from = cur
            to = spots.randomElement() ?? (0, 0)
            moveStart = t
            moveLen = .random(in: 0.22...0.5)
            nextLook = t + moveLen + .random(in: 0.8...3.0) * (1 + 3 * lid)
        }
        let k = min(1, max(0, (t - moveStart) / moveLen))
        let e = k * k * (3 - 2 * k)
        cur = (from.x + (to.x - from.x) * e, from.y + (to.y - from.y) * e)

        let p = t - blinkAt
        var b = 0.0
        for i in 0..<blinkN {
            let q = p - Double(i) * 0.26
            if q >= 0 && q < 0.18 { b = max(b, sin(q / 0.18 * .pi)) }
        }
        if p > Double(blinkN) * 0.26 {
            blinkAt = t + .random(in: 2...6) * (1 + lid)
            blinkN = Int.random(in: 0..<4) == 0 ? 2 : 1
        }

        var f = Frame()
        f.px = cur.x
        f.py = cur.y + (lid > 0.4 && lid < 0.7 ? 0.35 * max(0, sin(t * 0.7)) : 0)   // gật gù nhẹ
        f.blink = b
        f.lid = lid
        f.widen = max(0, 1 - (t - touchAt) / 1.2)
        f.zzz = lid > 0.75
        f.rise = t.truncatingRemainder(dividingBy: 2) / 2
        return f
    }
}

struct EyeView: View {
    let f: EyeBrain.Frame
    let size: CGFloat
    let color: Color
    let bg: Color

    var body: some View {
        let s = size * (1 + 0.25 * CGFloat(f.widen))
        let cover = CGFloat(max(f.lid, f.blink))
        Circle().fill(color)
            .overlay(Circle().fill(Color.black).frame(width: s * 0.42, height: s * 0.42)
                .offset(x: CGFloat(f.px) * s * 0.24, y: CGFloat(f.py) * s * 0.24))
            .overlay(Rectangle().fill(bg).frame(height: s * cover), alignment: .top)
            .frame(width: s, height: s)
            .clipShape(Circle())
    }
}

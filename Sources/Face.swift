import SwiftUI
import PhotosUI

let eyeColors: [(String, Color)] = [("Trắng", .white), ("Xanh", .cyan), ("Lá", .green), ("Vàng", .yellow), ("Hồng", .pink)]

struct IdleFace: View {
    let cfg: Cfg
    let image: UIImage?
    var mascot: UIImage?

    var body: some View {
        ZStack {
            Color.clear   // luôn có nội dung để viên được vẽ
            if cfg.face == 1 {
                TimelineView(.periodic(from: .now, by: 1)) { t in Text(t.date, style: .time) }
            } else if cfg.face == 2 {
                eyes
            } else if cfg.face == 3, let image = image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: CGFloat(cfg.w), height: CGFloat(cfg.h))
                    .clipped()
            }
        }
        .overlay(mascotView, alignment: .leading)
    }

    @ViewBuilder private var mascotView: some View {
        if cfg.mascot, let m = mascot {
            Image(uiImage: m).resizable().scaledToFill()
                .frame(width: CGFloat(cfg.h) - 8, height: CGFloat(cfg.h) - 8)
                .clipShape(Circle())
                .padding(.leading, 6)
        }
    }

    private var eyes: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30)) { t in
            let f = EyeBrain.shared.frame(t.date.timeIntervalSince1970, sleepAfter: cfg.sleepMin * 60)
            let size = CGFloat(cfg.eyeSize)
            let bg = Color(red: cfg.bgR * cfg.bgA, green: cfg.bgG * cfg.bgA, blue: cfg.bgB * cfg.bgA)
            ZStack {
                HStack(spacing: size) {
                    EyeView(f: f, size: size, color: eyeColors[cfg.eyeColor].1, bg: bg)
                    EyeView(f: f, size: size, color: eyeColors[cfg.eyeColor].1, bg: bg)
                }
                if f.zzz {
                    Text("Zzz").font(.system(size: 9, weight: .bold))
                        .offset(x: size * 1.7, y: -size * 0.4 - CGFloat(f.rise) * 8)
                        .opacity(1 - f.rise)
                }
            }
        }
    }
}

struct FaceSection: View {
    @Binding var c: Cfg
    @State var picking = false
    @State var pickingMascot = false

    var body: some View {
        Section("Giao diện chờ") {
            Picker("Kiểu", selection: $c.face) {
                Text("Trống").tag(0)
                Text("Đồng hồ").tag(1)
                Text("Mắt").tag(2)
                Text("Ảnh").tag(3)
            }
            .pickerStyle(.segmented)
            if c.face == 2 {
                Picker("Màu mắt", selection: $c.eyeColor) {
                    ForEach(0..<eyeColors.count, id: \.self) { Text(eyeColors[$0].0).tag($0) }
                }
                Text("Cỡ mắt: \(Int(c.eyeSize)) pt")
                Slider(value: $c.eyeSize, in: 6...28, step: 1)
                Text("Buồn ngủ sau \(Int(c.sleepMin)) phút không chạm")
                Slider(value: $c.sleepMin, in: 1...30, step: 1)
            }
            if c.face == 3 {
                let scale = Double(UIScreen.main.scale)
                Text("Ảnh cần: \(Int(c.w)) × \(Int(c.h)) pt = \(Int(c.w * scale)) × \(Int(c.h * scale)) px")
                Button("Chọn ảnh") { picking = true }
                    .sheet(isPresented: $picking) { PhotoPicker { save($0, to: Store.imagePath) } }
            }
            Toggle("Hiện linh vật bên trái", isOn: $c.mascot)
            Button("Chọn ảnh linh vật") { pickingMascot = true }
                .sheet(isPresented: $pickingMascot) { PhotoPicker { save($0, to: Store.mascotPath) } }
        }
    }

    private func save(_ image: UIImage, to path: String) {
        let size = CGSize(width: 400, height: 400 * image.size.height / max(1, image.size.width))
        let data = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
        Store.save(c)   // báo HUD nạp lại
    }
}

struct PhotoPicker: UIViewControllerRepresentable {
    let done: (UIImage) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ vc: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let done: (UIImage) -> Void
        init(done: @escaping (UIImage) -> Void) { self.done = done }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            results.first?.itemProvider.loadObject(ofClass: UIImage.self) { [done] object, _ in
                if let image = object as? UIImage { DispatchQueue.main.async { done(image) } }
            }
        }
    }
}

struct StyleSection: View {
    @Binding var c: Cfg

    var body: some View {
        Section("Kiểu dáng") {
            Picker("Hình dạng", selection: $c.shape) {
                Text("Viên thuốc").tag(0)
                Text("Vuông trên, tròn dưới").tag(1)
            }
            .pickerStyle(.segmented)
            if c.shape == 1 {
                Text("Bo góc: \(Int(c.radius)) pt")
                Slider(value: $c.radius, in: 0...45, step: 1)
            }
            ColorPicker("Màu nền", selection: Binding(
                get: { Color(red: c.bgR, green: c.bgG, blue: c.bgB) },
                set: { color in
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                    UIColor(color).getRed(&r, green: &g, blue: &b, alpha: nil)
                    c.bgR = Double(r)
                    c.bgG = Double(g)
                    c.bgB = Double(b)
                }), supportsOpacity: false)
            Text("Độ đậm nền: \(Int(c.bgA * 100))%")
            Slider(value: $c.bgA, in: 0...1, step: 0.01)
        }
    }
}

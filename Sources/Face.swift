import SwiftUI
import PhotosUI

private let eyeColors: [(String, Color)] = [("Trắng", .white), ("Xanh", .cyan), ("Lá", .green), ("Vàng", .yellow), ("Hồng", .pink)]

struct IdleFace: View {
    let cfg: Cfg
    let image: UIImage?

    var body: some View {
        ZStack {
            Color.clear   // luôn có nội dung để viên đen được vẽ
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
    }

    private var eyes: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { t in
            let closed = t.date.timeIntervalSince1970.truncatingRemainder(dividingBy: cfg.blink) < 0.15
            let size = CGFloat(cfg.eyeSize)
            HStack(spacing: size) {
                ForEach(0..<2) { _ in
                    Circle().fill(eyeColors[cfg.eyeColor].1)
                        .overlay(Circle().fill(Color.black).frame(width: size * 0.4, height: size * 0.4))
                        .frame(width: size, height: size)
                        .scaleEffect(x: 1, y: closed ? 0.1 : 1)
                }
            }
            .animation(.easeInOut(duration: 0.08), value: closed)
        }
    }
}

struct FaceSection: View {
    @Binding var c: Cfg
    @State var picking = false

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
                Text("Chớp mỗi \(Int(c.blink)) giây")
                Slider(value: $c.blink, in: 1...10, step: 1)
            }
            if c.face == 3 {
                let scale = Double(UIScreen.main.scale)
                Text("Ảnh cần: \(Int(c.w)) × \(Int(c.h)) pt = \(Int(c.w * scale)) × \(Int(c.h * scale)) px")
                Button("Chọn ảnh") { picking = true }
                    .sheet(isPresented: $picking) { PhotoPicker(done: save) }
            }
        }
    }

    private func save(_ image: UIImage) {
        let size = CGSize(width: 400, height: 400 * image.size.height / max(1, image.size.width))
        let data = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        try? data.write(to: URL(fileURLWithPath: Store.imagePath), options: .atomic)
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
            Picker("Nền", selection: $c.clear) {
                Text("Đen").tag(false)
                Text("Trong suốt").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }
}

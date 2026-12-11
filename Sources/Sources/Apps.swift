import SwiftUI

struct AppInfo: Identifiable {
    let id: String
    let name: String
    let icon: UIImage?
}

struct AppPicker: View {
    @Binding var selected: [String]
    @State var apps: [AppInfo] = []
    @State var search = ""
    @State var readable = 0

    var body: some View {
        List {
            Text("Đọc được dữ liệu thông báo của \(readable) app").foregroundColor(.secondary)
            ForEach(apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { app in
                Button { toggle(app.id) } label: {
                    HStack {
                        if let icon = app.icon {
                            Image(uiImage: icon).resizable().frame(width: 30, height: 30).cornerRadius(7)
                        }
                        Text(app.name).foregroundColor(.primary)
                        Spacer()
                        if selected.contains(app.id) { Image(systemName: "checkmark.circle.fill") }
                    }
                }
            }
        }
        .searchable(text: $search)
        .navigationTitle("Chọn app")
        .onAppear(perform: load)
    }

    private func toggle(_ id: String) {
        if let i = selected.firstIndex(of: id) { selected.remove(at: i) } else { selected.append(id) }
    }

    private func load() {
        let list: [AppInfo] = DIInstalledApps().compactMap { d in
            guard let id = d["id"] as? String, let name = d["name"] as? String else { return nil }
            return AppInfo(id: id, name: name, icon: d["icon"] as? UIImage)
        }
        apps = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let root = "/var/mobile/Library/UserNotifications"
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        readable = folders.filter { FileManager.default.fileExists(atPath: "\(root)/\($0)/DeliveredNotifications.plist") }.count
    }
}

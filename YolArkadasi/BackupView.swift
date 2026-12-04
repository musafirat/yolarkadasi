import SwiftUI

/// Yedekleme ve eşitleme: sunucu ayarı, yedek kodu oluşturma / başka cihazın koduna bağlanma.
struct BackupView: View {
    @Bindable private var share = LiveShare.shared
    @State private var backup = BackupService.shared
    @State private var joinCode = ""

    var body: some View {
        List {
            Section {
                Toggle("Yedekle ve eşitle", isOn: Binding(
                    get: { backup.enabled },
                    set: { on in
                        if !on { backup.turnOff() } else { backup.setUp(joining: backup.code.isEmpty ? nil : backup.code) }
                    }))
            } footer: {
                Text("Sık kullanılanlar, yolculuk geçmişi, araçlar ve dolum kaydı kendi sunucuna yedeklenir. Aynı yedek kodunu giren iPhone ve Android cihazlar eşitlenir.")
            }
            if backup.enabled {
                Section {
                    LabeledContent("Yedek kodu") {
                        Text(grouped(backup.code))
                            .font(.body.monospaced().bold())
                            .textSelection(.enabled)
                    }
                    Button(backup.syncing ? "Eşitleniyor…" : "Şimdi eşitle") { backup.syncSoon() }
                        .disabled(backup.syncing)
                } footer: {
                    if let error = backup.lastError {
                        Text(error).foregroundStyle(.red)
                    } else if let last = backup.lastSync {
                        Text("Son eşitleme: \(last.formatted(date: .abbreviated, time: .shortened))")
                    }
                }
                Section {
                    TextField("Başka cihazın yedek kodu", text: $joinCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button("Bu koda bağlan") {
                        backup.setUp(joining: joinCode)
                        joinCode = ""
                    }
                    .disabled(LiveShare.normalize(joinCode).count < 8)
                } footer: {
                    Text("Bağlanınca iki cihazdaki kayıtlar birleşir, hiçbiri silinmez.")
                }
            }
            Section {
                TextField("https://konum.ornek.com", text: $share.serverURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Sunucu şifresi (TOKEN, varsa)", text: $share.token)
            } header: {
                Text("Sunucu")
            } footer: {
                Text("Canlı konum ile aynı sunucu. Kurulum: depodaki server/README.md.")
            }
        }
        .navigationTitle("Yedekleme")
    }

    private func grouped(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 4).map { start in
            let from = code.index(code.startIndex, offsetBy: start)
            let to = code.index(from, offsetBy: min(4, code.count - start))
            return String(code[from..<to])
        }.joined(separator: "-")
    }
}

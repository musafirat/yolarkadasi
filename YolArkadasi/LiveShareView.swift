import SwiftUI

/// Canlı konum: sunucu ayarı, eşleşme kodu oluşturma / katılma, paylaşımı durdurma.
struct LiveShareView: View {
    @Bindable private var share = LiveShare.shared
    @State private var joinCode = ""
    @State private var durationIndex = 0

    private var duration: TimeInterval? { LiveShare.durations[durationIndex].seconds }
    private var serverReady: Bool { share.serverURL.lowercased().hasPrefix("http") }

    var body: some View {
        List {
            Section {
                Toggle("Canlı konum paylaşımı", isOn: $share.enabled)
            } footer: {
                Text("Aynı kodu giren cihazlar birbirini haritada görür. Konumun yalnızca senin sunucuna gider, süre dolunca ya da durdurunca silinir. Uygulama kapalıyken de yaklaşık 500 m'de bir konum gider; bunun için konum iznini \"Her zaman\" yap.")
            }
            if share.enabled {
                if let code = share.code {
                    activeSection(code)
                } else {
                    startSection
                }
                Section {
                    TextField("Adın (karşı tarafta görünür)", text: $share.name)
                    TextField("https://konum.ornek.com", text: $share.serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Sunucu şifresi (TOKEN, varsa)", text: $share.token)
                } header: {
                    Text("Sunucu")
                } footer: {
                    Text("Kurulum: depodaki server/README.md. Eşleşen iki cihaz aynı sunucuyu kullanmalı.")
                }
            }
        }
        .navigationTitle("Canlı konum")
    }

    private var startSection: some View {
        Section {
            Picker("Süre", selection: $durationIndex) {
                ForEach(LiveShare.durations.indices, id: \.self) { Text(LiveShare.durations[$0].title).tag($0) }
            }
            Button("Yeni kod oluştur ve paylaş", systemImage: "person.2.fill") {
                share.start(duration: duration)
            }
            .disabled(!serverReady)
            HStack {
                TextField("Karşı tarafın kodu", text: $joinCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Katıl") {
                    share.start(joining: joinCode, duration: duration)
                    joinCode = ""
                }
                .disabled(!serverReady || LiveShare.normalize(joinCode).count < 4)
            }
        } header: {
            Text("Eşleş")
        } footer: {
            if !serverReady { Text("Önce aşağıya sunucu adresini yaz.") }
        }
    }

    private func activeSection(_ code: String) -> some View {
        Section {
            LabeledContent("Kod") {
                Text(code).font(.title2.monospaced().bold()).textSelection(.enabled)
            }
            ShareLink(item: "Yol Arkadaşı eşleşme kodum: \(code)") {
                Label("Kodu gönder", systemImage: "square.and.arrow.up")
            }
            LabeledContent("Bitiş", value: share.until?.formatted(date: .omitted, time: .shortened) ?? "Ben durdurana kadar")
            if share.peers.isEmpty {
                Text("Karşı tarafın katılması bekleniyor…").foregroundStyle(.secondary)
            }
            ForEach(share.peers) { peer in
                PeerRow(peer: peer)
            }
            if let error = share.lastError {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Button("Paylaşımı durdur", systemImage: "stop.circle", role: .destructive) {
                share.stop()
            }
        } header: {
            Text("Paylaşım açık")
        }
    }
}

struct PeerRow: View {
    let peer: LiveShare.Peer

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(peer.displayName, systemImage: "person.fill")
            Text(PeerRow.detail(peer)).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// "Kadıköy'e gidiyor, varış 22:40 · 1 dk önce"
    static func detail(_ peer: LiveShare.Peer) -> String {
        var parts: [String] = []
        if let eta = peer.etaDate {
            let target = peer.dest.map { "\($0) yolunda, " } ?? ""
            parts.append("\(target)varış \(eta.formatted(date: .omitted, time: .shortened))")
        }
        parts.append(peer.updated.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }
}

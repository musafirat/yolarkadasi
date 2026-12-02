import SwiftUI

/// Hakkımızda: geliştirici, sürüm ve özellikler.
struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    private let features: [(icon: String, title: String, detail: String)] = [
        ("map.fill", "Araç ve yürüyüş rotası", "Türkçe sesli adım adım yönlendirme, rotadan çıkınca yeniden hesaplama, alternatif rotalar, ücretli yol ve otoyoldan kaçınma."),
        ("mappin.and.ellipse", "Kolay hedef", "Adres ve yer adı önerileri, haritaya uzun basınca \"buraya git\", ev, iş ve sık kullanılanlar, ara nokta ekleme."),
        ("parkingsign.circle.fill", "Park yeri hatırlatıcı", "Araçtan inince park yerini kendiliğinden kaydeder, fotoğrafını çektirir, 200 m kala \"Aracın burada\" der."),
        ("speedometer", "Hız ve radar", "Hız göstergesi, hız sınırı uyarısı, EDS ve kendi eklediğin radar noktaları."),
        ("fuelpump.fill", "Yakıt ve araç", "Güncel akaryakıt fiyatıyla yolculuk maliyeti, dolum kaydı ile gerçek tüketim, muayene, sigorta, yağ ve lastik hatırlatıcıları."),
        ("clock.fill", "Planlı çıkış", "Çıkış ya da varış saatine göre trafiğe uygun plan; zamanı gelince yönlendirme başlar."),
        ("sparkles", "Gezi modu", "Hava durumuna göre yakın ya da uzak gezi, kahvaltı ve akşam yemeği önerileri."),
        ("car.fill", "CarPlay, Siri ve widget", "Araç ekranında yönlendirme, \"eve götür\", \"bugün beni gezdir\", kilit ekranında varış saati."),
        ("lock.shield.fill", "Gizlilik", "Konumun ve yolculukların sadece telefonunda saklanır; sunucuya gönderilmez.")
    ]

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Image("Logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 110, height: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                    Text("Yol Arkadaşı")
                        .font(.title.bold())
                    Text("Sürüm \(version)")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }
            Section("Geliştiren") {
                LabeledContent("Geliştirici", value: "Musa FIRAT")
            }
            Section("Özellikler") {
                ForEach(features, id: \.title) { feature in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(feature.title).font(.headline)
                            Text(feature.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: feature.icon).foregroundStyle(Color.accentColor)
                    }
                }
            }
            Section {
                Text("Harita ve rotalar: Apple Haritalar. Hız sınırı ve radar verisi: © OpenStreetMap katkıcıları. Hava durumu: Open-Meteo. Akaryakıt fiyatları: Opet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Veri kaynakları")
            }
        }
        .navigationTitle("Hakkımızda")
        .navigationBarTitleDisplayMode(.inline)
    }
}

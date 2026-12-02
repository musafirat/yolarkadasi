import SwiftUI
import UserNotifications

/// İlk açılış: her iznin neden gerektiğini anlatıp sırayla ister. Her adım atlanabilir.
struct OnboardingView: View {
    let onFinish: () -> Void

    private struct Step {
        let icon: String
        let title: String
        let text: String
        let button: String
        let action: @MainActor () -> Void
        let skip: @MainActor () -> Void
    }

    @State private var index = 0

    private var steps: [Step] {
        [
            Step(icon: "location.fill",
                 title: "Konumun",
                 text: "Haritada nerede olduğunu göstermek, rota çizmek ve sesli yönlendirme için konumuna ihtiyacım var. Sonraki ekranda \"Uygulamayı kullanırken\"i seç.",
                 button: "Konum izni ver",
                 action: { NavigationManager.shared.requestLocationPermission() },
                 skip: {}),
            Step(icon: "parkingsign.circle.fill",
                 title: "Aracını nereye park ettin?",
                 text: "Araçtan inince park yerini kendiliğinden kaydeder, döndüğünde 200 m kala \"Aracın burada\" derim. Bunun için \"Her zaman\" konum ve hareket izni gerekir. Pil dostu çalışır: sadece önemli konum değişikliklerinde uyanırım.",
                 button: "Park algılamayı aç",
                 action: { ParkingDetector.shared.enable() },
                 skip: { SettingsStore.shared.autoParking = false }),
            Step(icon: "bell.badge.fill",
                 title: "Bildirimler",
                 text: "Planladığın çıkış saatini, park ettiğin yeri, muayene ve sigorta tarihlerini haber verebilmem için bildirim izni gerekir.",
                 button: "Bildirimlere izin ver",
                 action: { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } },
                 skip: {}),
            Step(icon: "house.fill",
                 title: "Ev ve iş",
                 text: "Ana ekrandaki \"Ev ekle\" ve \"İş ekle\" düğmelerine dokunup adresi ara; sonra tek dokunuşla, widget'tan ya da \"Yol Arkadaşı eve götür\" diyerek gidebilirsin. Menü'den aracını ekleyince rotalarda yakıt tahmini de görürsün.",
                 button: "Başlayalım",
                 action: {},
                 skip: {})
        ]
    }

    var body: some View {
        let step = steps[index]
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: step.icon)
                .font(.system(size: 72))
                .foregroundStyle(Color.accentColor)
            Text(step.title)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(step.text)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                step.action()
                next()
            } label: {
                Text(step.button).bold().frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if index < steps.count - 1 {
                Button("Şimdi değil") {
                    step.skip()
                    next()
                }
                .controlSize(.large)
            }
            HStack(spacing: 8) {
                ForEach(steps.indices, id: \.self) { i in
                    Circle()
                        .fill(i == index ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }
        }
        .padding(24)
        .animation(.default, value: index)
    }

    private func next() {
        if index < steps.count - 1 {
            index += 1
        } else {
            onFinish()
        }
    }
}

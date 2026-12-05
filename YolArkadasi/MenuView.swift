import SwiftUI

/// Ayarlar ve diğer ekranlara açılan menü.
struct MenuView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let car = ParkingStore.shared.parkedCar {
                        Button {
                            dismiss()
                            // Menü kapanınca açılsın; iki sayfa aynı anda açılıp kapanamıyor.
                            Task {
                                try? await Task.sleep(for: .milliseconds(450))
                                AppRouter.shared.showParkedCar = true
                            }
                        } label: {
                            LabeledContent {
                                Text(car.date.formatted(date: .omitted, time: .shortened))
                            } label: {
                                Label("Aracım nerede?", systemImage: "car.fill")
                            }
                        }
                    } else {
                        Label("Kayıtlı park yeri yok", systemImage: "car")
                            .foregroundStyle(.secondary)
                    }
                    NavigationLink("Gezi modu") {
                        OutingView { place in
                            dismiss()
                            Task {
                                try? await NavigationManager.shared.preview(to: place, by: .automobile)
                            }
                        }
                    }
                    NavigationLink {
                        LiveShareView()
                    } label: {
                        LabeledContent("Canlı konum", value: LiveShare.shared.isActive ? "Açık" : "")
                    }
                    NavigationLink("Sık kullanılanlar") {
                        FavoritesView { place in
                            dismiss()
                            Task {
                                try? await NavigationManager.shared.preview(to: place, by: .automobile)
                            }
                        }
                    }
                    NavigationLink("Kayıtlı rotalar") {
                        SavedRoutesView { dismiss() }
                    }
                    NavigationLink("Yolculuk geçmişi") {
                        HistoryView()
                    }
                }
                Section("Öneriler") {
                    SuggestionToggles()
                }
                Section {
                    RoutePreferenceToggles()
                } header: {
                    Text("Rota tercihleri")
                } footer: {
                    Text("Yeni hesaplanan rotalarda geçerli. Önizlemede 3'e kadar alternatif rota gösterilir. Aynı yere aynı yoldan iki kez gidince o yol \"Tercih ettiğiniz rota\" olarak önerilir; sürülen yollar yalnızca telefonda tutulur.")
                }
                Section {
                    NavigationScreenToggles()
                } header: {
                    Text("Yönlendirme ekranı")
                } footer: {
                    Text("Varış saati ve kalan mesafe her zaman görünür.")
                }
                Section {
                    ParkingToggle()
                    Button("Uygulama izinleri", systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                } header: {
                    Text("Park algılama")
                } footer: {
                    Text("Araçtan inince park yerini kaydeder, 200 m kala haber verir. \"Her zaman\" konum ve hareket izni gerekir.")
                }
                Section("Ayarlar") {
                    NavigationLink("Aracım ve yakıt") {
                        VehicleView()
                    }
                    NavigationLink {
                        BackupView()
                    } label: {
                        LabeledContent("Yedekleme ve eşitleme", value: BackupService.shared.enabled ? "Açık" : "")
                    }
                    NavigationLink("Akaryakıt markalarım") {
                        BrandPickerView(kind: .fuel)
                    }
                    NavigationLink("Otopark işletmecileri") {
                        BrandPickerView(kind: .parking)
                    }
                }
                Section {
                    NavigationLink("Hakkımızda") {
                        AboutView()
                    }
                }
            }
            .navigationTitle("Menü")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                }
            }
        }
    }
}

/// Çoklu seçim: sadece seçilen markaların istasyonları / otoparkları gösterilir.
struct BrandPickerView: View {
    let kind: POIKind
    @State private var settings = SettingsStore.shared
    @State private var newName = ""

    private var names: [String] { kind == .fuel ? settings.fuelBrands : settings.parkingOperators }
    private var selected: Set<String> { kind == .fuel ? settings.selectedFuelBrands : settings.selectedParkingOperators }

    var body: some View {
        List {
            Section {
                ForEach(names, id: \.self) { name in
                    Button {
                        kind == .fuel ? settings.toggleFuelBrand(name) : settings.toggleParkingOperator(name)
                    } label: {
                        HStack {
                            Text(name).foregroundStyle(.primary)
                            Spacer()
                            if selected.contains(name) {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            } footer: {
                Text(selected.isEmpty ? "Hiçbiri seçili değilse hepsi gösterilir." : "Sadece seçtiklerin gösterilir.")
            }
            Section("Listede yoksa ekle") {
                HStack {
                    TextField("Ad", text: $newName)
                    Button("Ekle") {
                        kind == .fuel ? settings.addFuelBrand(newName) : settings.addParkingOperator(newName)
                        newName = ""
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .navigationTitle(kind == .fuel ? "Akaryakıt markalarım" : "Otopark işletmecileri")
    }
}

/// Yönlendirme sırasında ekranda neyin görüneceği.
struct NavigationScreenToggles: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        Picker("Sesli bildirim", selection: $settings.voiceMode) {
            ForEach(VoiceMode.allCases) { mode in
                VStack(alignment: .leading) {
                    Text(mode.title)
                    Text(mode.detail).font(.caption).foregroundStyle(.secondary)
                }
                .tag(mode)
            }
        }
        .pickerStyle(.navigationLink)
        Toggle("Tahmini yakıt ve maliyet", isOn: $settings.navShowFuel)
        Toggle("Hız göstergesi ve hız sınırı", isOn: $settings.navShowSpeed)
        Toggle("Radar ekle düğmesi", isOn: $settings.navShowRadarButton)
        Toggle("Alternatif rota düğmesi", isOn: $settings.navShowDetourButton)
        Toggle("İhbar düğmesi (trafik, polis, kaza)", isOn: $settings.navShowReportButton)
        Picker("Kavşak yön oku", selection: $settings.maneuverArrowPosition) {
            ForEach(ManeuverArrowPosition.allCases) { Text($0.title).tag($0) }
        }
        Toggle("2 saatte bir mola önerisi", isOn: $settings.breakReminder)
        Picker("Gece modu", selection: $settings.nightMode) {
            ForEach(NightModeSetting.allCases) { Text($0.title).tag($0) }
        }
    }
}

struct ParkingToggle: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        Toggle("Otomatik park algılama", isOn: $settings.autoParking)
    }
}

struct RoutePreferenceToggles: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        Toggle("Ücretli yollardan kaçın", isOn: $settings.avoidTolls)
        Toggle("Otoyollardan kaçın", isOn: $settings.avoidHighways)
        Toggle("Haritada trafik", isOn: $settings.showTraffic)
        TextField("TomTom anahtarı (isteğe bağlı)", text: $settings.tomtomKey)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        Text("developer.tomtom.com adresinden ücretsiz anahtar alınır. Girilirse varış süresi TomTom'un güncel trafiğine göre hesaplanır.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        Toggle("İstanbul'da olağan trafik (İBB)", isOn: $settings.ibbTraffic)
        Text("İstanbul'da rota, İBB verisine göre o saatin olağan trafiğiyle renklenir. Kendi sunucun gerekir (Canlı konum adresi).")
            .font(.footnote)
            .foregroundStyle(.secondary)
        Toggle("Sık gittiğim yolu öğren", isOn: $settings.learnRoutes)
        if !PreferredRoutes.shared.isEmpty || cleared {
            Button("Öğrenilen yolları sil", role: .destructive) {
                PreferredRoutes.shared.clear()
                cleared = true
            }
            .disabled(cleared)
        }
    }

    @State private var cleared = false
}

/// Öneri özelliklerinin aç/kapa düğmeleri.
struct SuggestionToggles: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        Toggle("Sabah kahvaltı önerisi", isOn: $settings.suggestBreakfast)
        Toggle("Öğle yemeği önerisi", isOn: $settings.suggestLunch)
        Toggle("Akşam yemeği önerisi", isOn: $settings.suggestDinner)
        Toggle("Bu saatte sık gittiğim yere rota", isOn: $settings.suggestFrequentRoute)
        Toggle("Sık kullanılanlara ekleme sorusu", isOn: $settings.suggestFavorites)
        Toggle("Hafta sonu gezi modu düğmesi", isOn: $settings.showWeekendTourButton)
    }
}

import Foundation

/// "Nereye gitmek istiyorsun?" sorusuna şaka cevaplar: uzaklara, uzaya, Fizan'a...
/// Arama yerine espri gösterilir. Sadece tam eşleşmede; "Fizan Kafe" gibi gerçek aramalar etkilenmez.
enum JokeDestinations {
    private static let jokes: [(words: [String], quips: [String])] = [
        (["uzaklara", "uzaga", "uzak", "cok uzaklara", "uzaklar"], [
            "Uzaklar güzel ama benzin pahalı. Önce bir il seçsek?",
            "\"Uzaklara\" için rota hesaplıyorum… 3. turda hesap makinesi pes etti.",
            "Uzaklara gitmek kolay, dönüşü kim çizecek? Bir adres yaz bari.",
            "Şarkı gibi oldu ama MapKit şarkı sözü bilmiyor."
        ]),
        (["uzaya", "uzay", "uzaya git"], [
            "Uzaya rota: düz git, 100 km sonra yukarı dön. Trafik yok ama park yeri de yok.",
            "Araç ayarlarında roket yakıtı bulamadım. Benzin ya da dizel olsa?",
            "Uzayda radar yok ama hız sınırı ışık hızı, dikkat et!"
        ]),
        (["fizana", "fizan"], [
            "Fizan'a rota: önce Trablus'a kadar git, sonra çölde sağa. Su almayı unutma!",
            "Fizan'a gidenin dönmediği söylenir. Ben senin dönmeni isterim; başka yer?",
            "Fizan uzak, kahve yakın. Gezi modunda kahvaltı önereyim mi?"
        ]),
        (["aya", "ay", "aya git"], [
            "Ay'a rota hesaplandı: 384.400 km, tahmini varış… pek yakında değil.",
            "Ay'da benzinlik yok, otopark var ama krater biraz derin.",
            "Ay'a gitmek için önce ayakkabıları bağla, sonra roketi."
        ]),
        (["marsa", "mars"], [
            "Mars'a yol üstü benzinlik yok. Yakıtın yeterse hadi!",
            "Mars'ta da trafik varmış; sadece robotlar sıkıştırıyor.",
            "Tahmini varış 7 ay. Mola hatırlatıcısını kapatayım mı?"
        ]),
        (["dunyanin sonuna", "dunyanin sonu", "dunyanin ucuna"], [
            "Dünya yuvarlak; dünyanın sonuna gidersen evine varırsın.",
            "Dünyanın sonu için rota: sürekli düz git, Ev favorisinde bitir.",
            "Dünyanın sonu kapalıymış, yarın tekrar dene."
        ]),
        (["kaf dagina", "kaf dagi", "kaf daginin ardina"], [
            "Kaf Dağı'nın ardına rota yok ama masal modu yakında. :)",
            "Kaf Dağı'na giden yol masaldan geçiyor; MapKit masal okumuyor."
        ]),
        (["hicbir yere", "hic bir yere", "hicbir yer", "bilmiyorum", "farketmez", "fark etmez"], [
            "Kararsız mısın? Gezi modu tam sana göre: Menü > Gezi modu.",
            "Hiçbir yere gitmek de bir rota: başarıyla vardın! 🎉",
            "Bilmiyorsan ben bilirim: önce bir çay, sonra karar."
        ]),
        (["cehenneme", "cehennem"], [
            "Oraya rota çizmeyelim, trafiği zaten cehennem gibi.",
            "Sinirlendin galiba. 2 saattir sürüyorsan mola vakti!"
        ]),
        (["sonsuzluga", "sonsuzluk", "sonsuzluga ve otesine"], [
            "Sonsuzluğa ve ötesine! Önce yakıt deposunu doldur.",
            "Sonsuzluk için ETA hesaplanamadı: ∞ dakika."
        ])
    ]

    /// Sorgu bir şaka yeriyse rastgele bir espri; değilse nil.
    nonisolated static func quip(for query: String) -> String? {
        let key = normalized(query)
        return jokes.first { $0.words.contains(key) }?.quips.randomElement()
    }

    /// Küçük harf, Türkçe karakterler sadeleşmiş, kesme işaretleri ve noktalama atılmış.
    nonisolated static func normalized(_ text: String) -> String {
        let folded = text.lowercased(with: Locale(identifier: "tr_TR"))
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "tr_TR"))
            .replacingOccurrences(of: "ı", with: "i")
        let kept = folded.filter { $0.isLetter || $0 == " " }
        return kept.split(separator: " ").joined(separator: " ")
    }
}

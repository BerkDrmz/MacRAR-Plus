# MacRAR Plus

**2.4.15** ile `node_modules/.bin` gibi göreli dosya bağlantıları içeren proje ZIP’lerini açabilirsiniz. Bağlantı hedeflerinin de seçime dahil olması için projeyi birlikte çıkartın. MacRAR Plus yeni bir klasör oluşturur ve varsa eski kopyayı korur. Finder ZIP’lerindeki gizli `._` dosyaları da artık doğrulanır. [Sürüm notları](docs/plus/2.4.15.tr.md)

## Finder performans karşılaştırması

2.4.13 ölçümlerinde uygulama açıkken şifreli, sıkıştırılmış, dört parçalı RAR5 arşivlerinde elde edilen ortancalar aşağıdadır.

| Çıktı | MacRAR Plus | UnRAR 7.23 | Süre azalması |
|---|---:|---:|---:|
| 1 GiB normal | 1,126 sn | 1,413 sn | %20,3 |
| 1 GiB solid | 1,115 sn | 1,435 sn | %22,3 |
| 4,125 GiB solid | 5,065 sn | 5,861 sn | %13,6 |

Apple M4, 16 GB, dahili disk ve adaptör bağlı. İlk iki test dört, son test üç tur sürdü. Finder isteği ile doğrudan UnRAR çıkarma süreleri karşılaştırıldı. Sonuçlar bu veri ve donanım için geçerlidir. 2.4.14 için yeniden performans ölçümü yapılmadı. [Ham süreler ve yöntem](docs/plus/2.4.13-Finder-performance.tr.md)

**2.4.14** komut satırından çalıştırılan arşiv işlemleri başarısız olduğunda veya iptal edildiğinde 1 döndürür. [Sürüm notları ve kullanım](docs/plus/2.4.14.tr.md)

**2.4.13** Finder’da sıkıştırılmış çok parçalı RAR5 ve solid arşivlerin çıkartılmasını hızlandırır. [Sürüm ve derleme notları](docs/plus/2.4.13.tr.md)

**2.4.12** Finder’dan yeni klasöre çıkartırken uygun arşivlerde gereksiz listelemeyi ve dosyaları tek tek taşıma adımını kaldırır. [Sürüm notları](docs/plus/2.4.12.tr.md)

**2.4.11** uygun çok parçalı RAR5 arşivlerinde dosya verisini MacRAR Plus’ın kendi motoruyla çıkartır. [Sürüm notları ve komut kullanımı](docs/plus/2.4.11.tr.md)

**2.4.10** Finder’dan uygun RAR arşivlerini çıkartırken dolu dosyaları baştan okumadan standart çıkartmayı sürdürür. [Sürüm notları](docs/plus/2.4.10.tr.md)

**2.4.9** Finder’dan büyük, çok parçalı RAR dosyalarını çıkartırken doğrulamayı aynı anda yürütür. Uygun dosyalarda boş bölgeleri diske yazmadan korur. [Sürüm notları](docs/plus/2.4.9.tr.md)

**2.4.8** Mac elektriğe bağlıyken başlangıç diskindeki büyük arşivlerin parçalarını aynı anda doğrulayabilir. [Sürüm notları](docs/plus/2.4.8.tr.md)

**[MacRAR Plus 2.4.7](https://github.com/BerkDrmz/MacRAR-Plus/releases/tag/v2.4.7)** Finder’dan çıkartırken her arşivi bir kez daha baştan sona okuma gereğini ortadan kaldırır. Bu iyileştirme çok parçalı arşivlerde de geçerlidir. [Sürüm notları](docs/plus/2.4.7.tr.md)

**2.4.6** büyük ZIP ve 7z işlemlerinde ilerleme göstergesini güncel tutar. [Sürüm notları](docs/plus/2.4.6.tr.md)

**2.4.3** ZIP açarken dosyanın ve üst klasörlerinin genişletilmiş özniteliklerini beklemeden dosya bilgilerini denetler. [Sürüm notları](docs/plus/2.4.3.tr.md)

**2.4.1** birden fazla arşivi ayrı pencerelerde açar. Büyük listelerde arama arka planda çalışır. Sonuçlarda bir klasöre çift tıklayınca klasör, arşivdeki yerinde açılır. Çıkartma sırasında kaynak arşiv ve parçaları korunur. [Sürüm notları](docs/plus/2.4.1.tr.md)

**[MacRAR Plus 2.4.0](https://github.com/BerkDrmz/MacRAR-Plus/releases/tag/v2.4.0)** ile Finder’da sağ tıklayıp doğrudan ZIP veya RAR oluşturabilir ve arşivleri çıkartabilirsiniz. Uygulama içinde [yalnızca aramanızla eşleşen dosyaları çıkartabilirsiniz](docs/plus/2.4.0.tr.md). Örneğin `ext:pdf` yazıp **Eşleşenleri çıkart…** düğmesine bastığınızda PDF dosyaları klasör yapısıyla birlikte çıkartılır.

MacRAR'ın arşiv motorunu koruyan, Mac için geliştirilmiş bir sürüm. Swift/AppKit dosya listesi, SwiftUI çalışma alanı ve yerel Quick Look önizlemesi kullanır. Dosyalar ağ üzerinden gönderilmez.

MacRAR Plus geliştiricisi: [BerkDrmz](https://github.com/BerkDrmz).

Apple Silicon ve macOS 13 veya üzeri gerekir. `./build.sh` ve ardından `./package.sh` ile yerel ZIP ve DMG paketleri `dist/` altında hazırlanır. Yayımlanan sürümlere [GitHub Releases](https://github.com/BerkDrmz/MacRAR-Plus/releases) üzerinden ulaşabilirsiniz.

Özgün kaynak kodun telif bildirimleri ve MIT lisansı [LICENSE](LICENSE) dosyasında korunur.

## Finder sağ tık menüsü

**MacRAR Plus → Finder sağ tık menüsü…** ile genişletmenin durumunu kontrol edin. Gerekirse **Genişletmeleri Aç** ile Finder listesinde MacRAR Plus’ı etkinleştirin.

- Dosyaya veya klasöre sağ tıklayıp **MacRAR Plus ile ZIP Yap**, **MacRAR Plus ile RAR Yap** veya **MacRAR Plus ile Sıkıştır…** seçeneklerinden birini seçin.
- Bir arşivde **Buraya Çıkart**, arşivin adına göre klasöre çıkartma, **Şuraya Çıkart…** ve **Arşivi Test Et** doğrudan görünür. Birden fazla arşiv seçiliyken **Ayrı Klasörlere Çıkart** her arşiv için ayrı bir hedef kullanır.
- **ZIP Dosyaları İçin Varsayılan Yap** diğer biçimlerin açılış ayarlarını korur.

Genişletme menüyü seçilen dosya adlarından oluşturur. Komut seçtiğinizde işlem ve yollar, tek kullanımlık bir yerel istekle ana uygulamaya iletilir. Dosyaları MacRAR Plus işler. Hızlı Eylemler de kullanılabilir.

## Başlatma

Apple Silicon, macOS 13+ gerekir. Bu yerel paket ad-hoc imzalıdır; Apple Developer ID ile imzalanmış ve notarize edilmiş bir dağıtım değildir.

```sh
open "build/MacRAR Plus.app"
```

Hazır ZIP/DMG paketleri `dist/` içinde bulunur. DMG içinden uygulamayı Applications klasörüne sürükleyebilirsiniz. Finder hızlı eylemleri uygulama menüsünden ayrıca kurulabilir. Varsayılan arşiv uygulamasını değiştirmek uygulama menüsünden seçilir.

## Kolay kullanım

1. **Aç** ile arşivi seçin. Dosya türü filtresi listenin üstündeki **Tüm dosyalar** menüsündedir.
2. Seçim yaptığınızda **Çıkart…** yalnızca seçilen öğeleri çıkartır. Seçilen klasörlerin tüm içeriği dahildir. Seçim yoksa etkin filtreye uyan dosyalar, filtre de yoksa tüm arşiv çıkartılır. **Temizle** (⇧⌘F) aramayı ve tür filtresini sıfırlar. **Dosya → Tüm arşivi çıkart…** (⇧⌘E) filtre açıkken de çalışır.
3. **Diğer** menüsünden dosya bilgileri, dosya ekleme, bütünlük testi, arşiv haritası, CSV/JSON aktarımı, toplu işlemler ve geçmiş açılır.

Sıkıştırma penceresi ilk olarak konum ve biçimi gösterir. Şifre için **Şifreyle koru** seçeneğini açın. Profil, sıkıştırma seviyesi, parçalara bölme ve diğer ayrıntılar **Gelişmiş seçenekler** altında bulunur. Finder’da sağ tık → Hızlı Eylemler → **MacRAR Plus • Sıkıştır…** aynı pencereyi açar.

## Eklenenler

- **Arşiv haritası (⇧⌘M):** arşivi çıkarmadan en büyük dosyaları ve türlerin toplam açılmış boyutunu gösterir. Aynı boyut/CRC32’ye sahip dosyaları tekrar adayı olarak gruplar; kesin kopya olduğunu iddia etmez ve otomatik silmez. **Listede bul** dosyayı arşivde seçer. Ekranda ilk 50 dosya/tür/grup, her grupta ilk 20 üye gösterilir; toplamlar bütün arşivi kapsar.
- **İfade ve hariç tutma araması:** `"yıllık rapor" -yedek ext:pdf type:file encrypted:no`. `size>10MB`, `after:2026-01-01` ve `before:2026-12-31` ile birlikte çalışır. `*` ve `?` gerçek karakterdir. Araçlar menüsünde arama rehberi ve büyük/boş/şifreli dosya aramaları bulunur. **⇧⌘F** arama ve kategoriyi temizler.
- **CSV/JSON dosya listesi:** Dosya menüsünden seçili öğeleri ve seçili klasörlerin tüm içeriğini; seçim yoksa filtreye uyan kayıtları aktarır. CSV’de formül benzeri metinler güvenli hale getirilir; JSON’da adlar aynen korunur. Arşiv ve bilinen parçalarının üzerine kayıt engellenir.
- **Pratik işlemler:** dosya adı/yol kopyalama ve arşivi Finder’da gösterme.
- Son açılan arşivlerle başlangıç ekranı, sürükle-bırak, sistem açık/koyu görünümü.
- Belge, görsel, ses/video, kod/veri ve şifreli öğe filtreleri; filtreyle birlikte çalışan yol araması.
- Sıralanabilir sütunlar; başlığa sağ tıklayarak tarih ve CRC32 sütunlarını gösterme.
- **Diğer → Dosya bilgilerini göster / gizle** ile açılan dosya/çoklu seçim bilgi paneli. Dar pencerede listeye alan bırakmak için gizlenir.
- Tek dosyayı seçip **Boşluk** veya **⌘Y** ile yerel Quick Look önizlemesi.
- Toplu çıkarma ve bütünlük testi kuyruğu (**⇧⌘B**). Her arşiv ayrı klasöre çıkarılır, mevcut klasörlere sessizce karıştırılmaz. Kuyruk mevcut işlemden sonra durdurulabilir; işlem penceresinden çalışan iş iptal edilebilir.
- Yerel işlem geçmişi; son 100 işlemin sonucu ve Finder kısayolu.
- Arka planda arşiv listeleme; arayüz büyük arşiv okunurken yanıt vermeye devam eder.
- Önbelleklenen klasör toplamları ve sınırlandırılmış işlem günlükleri.
- Şifresiz oluşturma/eklemede yanlışlıkla şifre ekleyen komut seçenekleri düzeltildi. Yeni arşiv penceresi ücretsiz ZIP biçimiyle başlar.

## Arşiv ve veri koruması

Çıkarma öncesi yollar, boyut bilgisi, hedef bağlantılar ve boş disk alanı kontrol edilir. Motor önce yeni bir geçici klasöre çıkarır. Başarılı işlemden sonra çıkarılan öğeler kontrol edilerek hedefe aktarılır. Motor hatası veya iptal, bu geçici çıkarma klasörünü temizler. Çok dosyalı aktarım başarısız olursa değişmemiş çıktılar geri alınır ve eski hedef kopyaları yerine konur. Dış düzenleme veya dosya sistemi hatası geri almayı engellerse kurtarma kopyaları korunur ve konumları bildirilir.

Desteklenen sembolik bağlantıları içeren tek parçalı ZIP’ler salt okunur açılır. Bağlantı kaydı şifresiz olmalı ve aynı seçimdeki normal bir dosyayı göreli yolla doğrudan göstermelidir. MacRAR Plus önce dosyaları doğrular, ardından bağlantıları oluşturur. Bağlantı içeren seçimlerde **Buraya Çıkart** ve **Şuraya Çıkart** da arşiv adını taşıyan yeni bir klasör kullanır. Aynı ad doluysa klasör adına sayı eklenir. Sürükleyerek çıkartma ve yeniden sıkıştırma için bağlantı içermeyen öğeleri seçin.

Hedef klasör dışına çıkan yollar, mutlak yollar, eksik hedefler, bağlantı zincirleri, klasör bağlantıları ve sabit bağlantılar desteklenmez. Bu kontroller macOS sandbox yerine geçmez.

Arşive ekleme ve silme bir kopya üzerinde yapılır; motor başarılı olunca asıl arşiv değiştirilir. Büyük arşivler için aynı diskte kopyaya yetecek ek alan gerekir. Çok parçalı arşiv düzenleme sunulmaz.

“Kaynakları sil” seçeneği motorun erken silme seçeneğine gönderilmez. Tüm sıkıştırma aşamaları ve bütünlük testi başarılı olduktan sonra kaynaklar Çöp Sepeti'ne taşınır. Parçalı çıktı ile bu seçenek birlikte kullanılamaz.

## Biçimler

RAR (eski sürümler dahil), ZIP, 7z, TAR, TAR.GZ, TAR.XZ ve 7-Zip'in okuyabildiği diğer arşivler açılır. Şifreli arşivler ve çok parçalı RAR/7z arşivleri desteklenir. Oluşturma: RAR 5, ZIP, 7z, TAR, TAR.GZ, TAR.XZ, TAR.BZ2. RAR 7 motoru RAR 4 oluşturmadığından bu seçenek kaldırılmıştır; RAR 4 okumak desteklenir.

ZIP şifreleri bu motorda yazdırılabilir ASCII karakterleriyle sınırlıdır. Türkçe veya emojili şifreler için 7z seçin.

RAR oluşturma, RARLAB'ın deneme/lisans koşullarına tabidir. ZIP/7z/TAR oluşturma ücretsiz motor kullanır. Motor lisansları uygulamanın Resources klasörüne eklenir.

## Geliştirme

Xcode Command Line Tools ve Swift derleyicisi gerekir. Harici Swift/JavaScript paketi kullanılmaz.

```sh
./fetch-tools.sh   # resmi kaynaklardan RAR/UNRAR ve 7zz
./build.sh         # yerel .app
./test.sh          # gerçek arşivlerle regresyon testleri
./package.sh       # yerel ZIP ve DMG
```

`./build.sh install` uygulamayı `/Applications/MacRAR Plus.app` konumuna kopyalar ve Plus'a ait Finder hızlı eylemlerini kurar. Orijinal MacRAR'ın uygulama kimliği ve hızlı eylemleri ayrıdır. Developer ID/notarizasyon için kendi sertifikanız ve notarytool profilinizle `release.sh` kullanılabilir. Kaynak kod [GitHub deposunda](https://github.com/BerkDrmz/MacRAR-Plus) bulunur.

Testler Unicode dosya adlarını, bozuk arşivleri, yol taşmasını, bağlantıları, literal seçili dosya çıkarmayı, şifreli arşivleri, çok parçalı 7z'yi, güvenli aktarımı, ekleme/silmeyi, iptali, yedi oluşturma biçimini ve toplu kuyruğu çalıştırır.

![MacRAR Plus](docs/plus/Workspace.png)

![MacRAR Plus — Sıkıştırma](docs/plus/Compression.png)

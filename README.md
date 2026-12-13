# KOCIO

<p align="center">
  <strong>Akademik takip, öğrenci koçluğu ve kurum yönetimi tek platformda.</strong>
</p>

<p align="center">
  <a href="https://github.com/aiveratech/Kocio/actions/workflows/flutter-android.yml">
    <img src="https://github.com/aiveratech/Kocio/actions/workflows/flutter-android.yml/badge.svg?branch=flutter-mobile" alt="Android CI">
  </a>
  <img src="https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white" alt="Android">
  <img src="https://img.shields.io/badge/Framework-Flutter-02569B?logo=flutter&logoColor=white" alt="Flutter">
  <img src="https://img.shields.io/badge/Backend-Supabase-3ECF8E?logo=supabase&logoColor=white" alt="Supabase">
</p>

KOCIO; öğrencilerin akademik gelişimini izlemek, koç-öğrenci iletişimini güçlendirmek ve eğitim kurumlarının operasyonlarını tek bir dijital çalışma alanında toplamak amacıyla geliştirilen bir eğitim teknolojileri platformudur.

## Ürün alanları

### Öğrenci ve koçluk
- Kişisel çalışma planı ve günlük görev takibi
- Konu ilerlemesi ve akademik gelişim kayıtları
- Deneme sınavı sonuçları ve performans takibi
- Koç geri bildirimi ve görev yorumları
- Öğrenci-koç eşleştirmeleri

### Kurum yönetimi
- Kurum ve üyelik yapısı
- Kurum yöneticisi, koç, öğrenci ve veli rolleri
- Davet kodları ve üyelik süreçleri
- Kurum içi koç-öğrenci ilişkileri
- İşlem ve denetim kayıtları

### Veli erişimi
- Öğrenci-veli bağlantısı
- Davet ve açık rıza temelli erişim akışı
- Yetkili olunan öğrenci raporlarını görüntüleme

### Platform yönetimi
- Platform yöneticisi erişimi
- Kurum yönetimi ve yönetici davetleri
- Platform genel bakış ve yönetim kayıtları

> **Geliştirme notu:** Bu başlıklar ürünün kod tabanında ve veritabanında bulunan modül alanlarını özetler. Her ekranın ve akışın üretim ortamında tamamlandığı veya canlı kullanıcılarla uçtan uca doğrulandığı anlamına gelmez. Geliştirme ve doğrulama çalışmaları devam etmektedir.

## Teknoloji

- **Mobil uygulama:** Flutter / Dart
- **Kimlik doğrulama ve veritabanı:** Supabase Auth ve PostgreSQL
- **Veri güvenliği:** Row Level Security (RLS), rol ve üyelik kontrolleri
- **Otomatik doğrulama:** GitHub Actions üzerinden Flutter analiz, widget testleri ve Android APK derlemesi

## Depo yapısı

```text
.
├── .github/workflows/     # CI ve Android APK iş akışları
├── kocio_flutter/         # Flutter mobil uygulaması
└── supabase/
    ├── migrations/        # Veritabanı migration kaynakları
    └── README.md          # Supabase kurulum ve güvenlik notları
```

## Geliştirme ortamı

Gereksinimler:
- Flutter SDK (projenin kullandığı sürüm için CI iş akışını kontrol edin)
- Android SDK
- Git

Projeyi yerel ortamda açmak için:

```bash
git clone https://github.com/aiveratech/Kocio.git
cd Kocio
git checkout flutter-mobile
cd kocio_flutter
flutter pub get
flutter analyze
flutter test
```

Android APK derlemesi:

```bash
flutter build apk --release
```

APK çıktısı Flutter tarafından `build/app/outputs/flutter-apk/app-release.apk` konumuna yazılır.

## Supabase kurulumu ve güvenlik

Veritabanı kurulum adımları, migration sırası, canlı veritabanıyla kaynak geçmişi arasındaki farklar ve güvenlik kontrol listesi için [Supabase kurulum notlarını](supabase/README.md) okuyun.

**Önemli güvenlik kuralları:**
- Supabase `service_role` anahtarını mobil uygulamaya eklemeyin.
- Ayrıcalıklı hesap oluşturma, rol atama ve davet işlemlerini güvenilir sunucu tarafı işlevleriyle yürütün.
- Gerçek öğrenci veya veli verilerini kullanmadan önce RLS politikalarını ve rol sınırlarını ayrı test hesaplarıyla doğrulayın.
- Migration geçmişi uzlaştırılmadan canlı veritabanına toplu migration uygulamayın.

## CI / Android derlemeleri

[GitHub Actions](https://github.com/aiveratech/Kocio/actions) üzerinden analiz, test ve Android APK derleme sonuçlarını takip edebilirsiniz. APK yalnızca ilgili iş akışı başarıyla tamamlanıp artifact yayımlandığında indirilmeye hazır kabul edilir.

## Geliştirme durumu

KOCIO aktif geliştirme aşamasındadır. Öncelik; platform ve kurum yönetimi akışlarını tamamlamak, rol tabanlı erişimi doğrulamak, öğrenci/koç/veli süreçlerini uçtan uca test etmek ve akademik raporlama modüllerini olgunlaştırmaktır.

## Katkı ve geri bildirim

Hata bildirimleri ve geliştirme önerileri için [GitHub Issues](https://github.com/aiveratech/Kocio/issues) bölümünü kullanabilirsiniz.

---

<p align="center">
  <strong>KOCIO</strong> · Eğitimde takip, rehberlik ve yönetim.
</p>

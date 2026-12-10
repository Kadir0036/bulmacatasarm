# Puzzle Dünyası

Flutter tabanlı, koyu gece mavisi ve altın renk paletli jigsaw puzzle oyunu.

## İçerik
- Splash ve ana sayfa
- Günün bulmacası ve kayıtlı oyuna devam kartı
- 12 temalı kategori kartı ve kategoriye özel seviye haritaları
- Seviye/zorluk seçimi
- Puzzle oyun alanı, sürüklenebilir parçalar, alt parça tepsisi
- Duraklatma ve bölüm tamamlama pencereleri
- Profil, istatistik, koleksiyon ve ayarlar sayfaları
- Yerel kategori görselleri (`assets/categories/`)

## Geliştirme

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

## GitHub Actions
`.github/workflows/build-apk.yml` dosyası Android iskeletini oluşturup release APK üretir. Workflow tamamlandığında `puzzle-dunyasi-apk` adlı artifact içinden APK indirilebilir.

## Notlar
- Uygulama portre yönünde çalışacak şekilde ayarlanmıştır.
- Kategori görselleri projeye yerel asset olarak eklenmiştir; uygulama içinde internet bağlantısı gerektirmez.
- Android platform klasörü GitHub Actions akışında oluşturulur.

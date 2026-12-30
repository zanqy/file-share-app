# FileShareApp

Kirim file, foto, video, musik, dan pesan teks langsung antar perangkat Android — tanpa kabel, tanpa cloud, tanpa akun.

## Fitur

- **Mode Normal** — perangkat di Wi-Fi yang sama saling menemukan lewat UDP broadcast, transfer file lewat TCP dengan protokol frame `FSH1`.
- **Mode Kilat** — koneksi langsung lewat Wi-Fi Direct (butuh izin perangkat sekitar/lokasi dan Location Mode aktif); otomatis turun ke mode Normal jika tidak didukung.
- **Perangkat Dipercaya** — tandai perangkat sekali, kiriman berikutnya diterima otomatis. Pengirim yang belum dipercaya harus menunggu persetujuan penerima.
- **Inbox per perangkat** — item diterima dikelompokkan berdasarkan pengirim; foto/video/musik dibuka dengan aplikasi bawaan, teks ditampilkan langsung.
- **Status jujur** — progres berdasarkan konfirmasi penerima (`fileAck`), kecepatan, sisa waktu, plus notifikasi saat selesai/gagal.
- **Hapus aman** — item masuk tong sampah dulu; hapus permanen wajib mengetik nama file persis.

## Build & test

Butuh Flutter 3.44.x, JDK 17, Android SDK 34+.

```bash
cd FileShareApp
flutter pub get
flutter test
flutter build apk --debug   # atau ./gradlew assembleDebug dari android/
```

## Struktur

- `lib/core/` — model item, validasi, protokol frame, progress, validator hapus.
- `lib/transport/` — discovery UDP, engine transfer, TCP transport, Wi-Fi Direct bridge, receiver service.
- `lib/trust/`, `lib/inbox/` — trust store (SharedPreferences) dan penyimpanan inbox/trash.
- `lib/ui/`, `lib/theme/` — layar Flutter dark theme.
- `android/app/src/main/kotlin/` — bridge native: Wi-Fi Direct, storage, open file, notifikasi.

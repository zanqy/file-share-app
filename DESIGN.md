# Design: FileShareApp (Android)

Status: **draft — menunggu approval**.

Lokasi: `FileShareApp/DESIGN.md` (sudah ada di repo, jadi tidak ada file baru).

## Apa itu (ringkas)
Aplikasi Android untuk berbagi file, foto, video, musik, dan pesan teks langsung antar perangkat (HP/tablet). Tanpa kabel, tanpa cloud, tanpa akun. Bisa dipakai di satu Wi-Fi (mode normal); ada opsi "mode kilat" untuk jalur langsung antar perangkat yang lebih cepat dan bisa jalan walau perangkat tidak di jaringan sama; kiriman tetap bisa jalan saat kita berada di luar rumah / beda jaringan.

## Kebutuhan wajib → fitur
- F1 Kirim file/foto/video/musik/pesan teks langsung antar perangkat, tanpa nyambung ulang/kabel.
- F2 Tanpa kabel, tanpa cloud, tanpa akun.
- F3 Bisa dipakai di satu Wi-Fi.
- F4 Opsi "mode kilat" untuk jalur lebih cepat (jalur langsung antar perangkat).
- F5 Tandai perangkat sekali → kirim berikutnya langsung ke situ; terima otomatis dari perangkat yang dipercaya.
- F6 Izin terima berulang-ulang disambungkan (perangkat/penerima dikonfirmasi sekali saja).
- F7 Berkas masuk (per perangkat) yang bisa langsung dibuka (gambar, video, musik, teks).
- F8 Hapus aman: tong sampah dengan validator sebelum hapus permanen.
- F9 Status pengiriman jujur: progres sesuai konfirmasi penerima, kecepatan, sisa waktu, notifikasi selesai/gagal.

## Asumsi (saya buat dulu — konfirmasi bila lu pikir beda)
- "di luar rumah / beda jaringan": mode normal tetap butuh Wi-Fi yang sama antara dua perangkat; mode kilat (Wi-Fi Direct) bisa menghubungkan perangkat yang tidak perlu di jaringan sama. Jadi "beda jaringan" diartikan sebagai "bukan di jaringan yang sama", bukan "harus bisa bertemu tanpa jaringan".
- "tanpa kabel": Bluetooth/RF bukan jalur utama. Wi-Fi Direct memakai link Wi-Fi langsung (bukan kabel).
- "tanpa akun": tidak ada akun. Kepercayaan perangkat disimpan lokal di masing-masing perangkat (tidak ada akun terpusat).
- "Bisa dipakai di satu Wi-Fi": mode normal hanya melihat perangkat di jaringan yang sama (subnet broadcast), bukan seluruh internet.

## Konteks yang sudah diverifikasi
- Flutter 3.44.4 tersedia via symlink `/mnt/gudang/home/flutter-sdk/bin`; JDK 11 di `/usr/bin`, JDK 17/21 di `~/.sdkman/candidates/java`; gradle 8.7, adb 1.0.41 di `/usr/bin`; Android SDK `~/Android/Sdk` (platforms android-30..37, build-tools, ndk).
- Skill `skill` OpenCode pakai id polos (teratasi di `AGENTS.md`).
- Plugin superpowers pasang di `~/.config/opencode/plugins/superpowers`.
- Dua perangkat ADB terhubung (Evercoss GM01, vivo 1808) untuk pengujian nanti.
- Mesin: ~3.7 GB RAM total; build Gradle harus dijalankan di background dan memakai `--max-workers=1`, JVM in-process untuk Kotlin (jangan naikkan workers).

## Stack & cara dibangun
- Stack: **Flutter** (satu codebase; UI Compose/Material, platform channel untuk transport). Trade-off yang diambil: butuh Flutter SDK (sudah tersedia).
- Baseline hijau yang dipakai sebagai titik mulai (dari skill `android-gradle-check-build`): AGP 8.5.2 + Gradle 8.7 + JDK 17, Kotlin 2.0.21, compileSdk/targetSdk 34, minSdk 26. Sebelum kode fitur, dulu scaffold (Gradle files + manifest + empty Compose Activity + theme) lalu `assembleDebug` hijau.
- Aturan visual: dark theme (ini aturan pengguna untuk semua app-nya); visual akhir akan dipakai skill `ui-ux-pro-max` (design system, a11y, icon, dll.) saat UI dibuat.

## Arsitektur & pilihan teknis (research dulu)
Transport yang dipertimbangkan:
- A. Wi-Fi Direct (P2P) — direct antar perangkat, bisa jalan walau tidak di jaringan sama (mode kilat). Trade-off: butuh permissions (ACCESS_FINE_LOCATION maxSdk 32, ACCESS_WIFI_STATE, CHANGE_WIFI_STATE, INTERNET, NEARBY_WIFI_DEVICES API 33+), butuh Location Mode aktif untuk discoverPeers/requestPeers, dan tidak semua perangkat support.
- B. Nearby Messages — deprecated, sudah berhenti jalan. Ditolak.
- C. Nearby Connections API — discovery + transfer file + progress callback tanpa jaringan, tapi bergantung Google Play services dan kebijakan Android (auto-on radio berakhir late 2026: radio harus diaktifkan manual). Bisa jadi fallback kalau Wi-Fi Direct tidak tersedia.
- D. Ad-hoc Wi-Fi + UDP discovery — Android tidak support ad-hoc mode. Ditolak.
- E. Hand-rolled UDP broadcast + TCP (mode normal) — tanpa dependency, butuh jaringan yang sama. Pilihan saya untuk mode normal.

Pilihan saya:
- Mode normal: discovery perangkat di Wi-Fi yang sama via UDP broadcast (hand-rolled, tanpa dependency) + sambungan TCP (receiver punya `ServerSocket` di port ephemeral; sender `connect` ke alamat+port itu). Transfer file memakai protokol berframe (magic + JSON header + byte stream) dengan acks.
- Mode kilat: Wi-Fi Direct (via platform channel ke `WifiP2pManager`) untuk discover/connect antar perangkat; transfer tetap via TCP socket di atas koneksi P2P. Kalau perangkat tidak support Wi-Fi Direct, mode kilat otomatis turun ke mode normal (tanpa error keras).

Alternatif yang dipertimbangkan tapi ditolak untuk v1: Nearby Connections API (pilihan C) — dicatat sebagai fallback potensial, bukan default.

## Alur (flow)
Normal dan mode kilat memakai alur yang sama, hanya beda cara perangkat ditemukan/terhubung.

S (sender):
1. Pilih item: file (satu atau banyak, dari penyimpanan) atau teks.
2. Pilih target perangkat (daftar perangkat yang sudah dikonfirmasi/trust; perangkat baru perlu konfirmasi dulu).
3. Kirim → request terkirim.

P (receiver):
1. Menerima request (daftar item: nama, ukuran, tipe; untuk teks: isi teks).
2. Jika dari perangkat yang dipercaya (trust) → auto-accept. Kalau belum → dialog konfirmasi eksplisit ("Terima file X dari perangkat Y?" / "Terima teks dari ...?"). Bisa juga "Tolak".
3. Transfer: frame + acks; progress berasal dari acks penerima (bytes diterima / total). Status sementara: % , bytes terkonfirmasi, kecepatan, sisa waktu.
4. Selesai → penerima menyimpan item ke inbox per perangkat; notifikasi.

Pesan teks: request teks → receiver melihat teks di inbox (ruang teks per perangkat).

## Kepercayaan perangkat (tanpa akun)
- Identitas perangkat: nama (default "HP-xxx") + ID acak tersimpan lokal.
- Sampai dua perangkat belum dikenal: keduanya menampilkan ID masing-masing; masing-masing menyetujui trust untuk ID itu.
- Setelah trusted: auto-accept dari perangkat itu; kirim berikutnya "langsung ke situ" (default target = perangkat trusted).

## Penyimpanan & hapus aman
- File masuk disimpan ke folder internal perangkat (bukan SD card umum), mis. `<filesDir>/inbox/<device>/<item>`.
- Daftar "Bersihkan" (trash) per perangkat: setiap item menampilkan nama, ukuran, checksum (sha-256) bila bisa dipastikan.
- Hapus permanen butuh validator: dialog menampilkan nama file → harus ketik persis nama file untuk mengonfirmasi. Ada "Batalkan" (kembali ke trash).

## Status pengiriman (jujur)
- State per transfer: pending → transferring → completed | failed | cancelled.
- Progres = (bytes diterima dari aks penerima) / total; bukan progres kirim.
- Kecepatan = rata-rata bytes/detik berdasarkan jendela aks; sisa waktu = (total - diterima) / kecepatan.
- Notifikasi Android untuk selesai/gagal (channel khusus).

## UI (tentative; detail via skill ui-ux-pro-max)
Screens:
- Home/Send: pilih item (file multi / teks) → pilih target → Kirim.
- Perangkat: daftar perangkat (ada/ belum dikonfirmasi), trust management.
- Inbox per perangkat: item masuk (file, teks); tap buka langsung (image/video viewer, music player, teks tampil).
- Trash/Bersihkan.
- Status overlay saat transfer.

## Lingkungan & risiko build
- Mesin: 3.7 GB RAM; build Gradle harus background; pakai `--max-workers=1` dan `kotlin.compiler.execution.strategy=in-process` (jangan naikkan workers) — dari catatan skill `android-gradle-check-build`.
- JDK pairing: AGP 8.x butuh JDK 17 (system Java 11 tidak cukup).
- Wi-Fi Direct butuh hardware support; fallback ke mode normal bila tidak.
- Dua perangkat ADB tersedia untuk pengujian (Evercoss GM01, vivo 1808).

## Pertanyaan yang masih terbuka (saya putuskan dulu, konfirmasi bila lu mau)
1. Cross-network: mode kilat via Wi-Fi Direct (perangkat tidak perlu di jaringan sama) — didukung.
2. Mode normal discovery: hand-rolled UDP broadcast (tanpa dependency) — dipilih untuk v1.
3. Sinkan file masuk: folder internal (pilihan saya).

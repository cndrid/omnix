<div align="center">

# OmniX

**Musik tanpa batas, ringan dan cepat — 100% gratis, tanpa iklan, tanpa premium.**

Pemutar musik lintas platform berbasis Flutter untuk Android dan Windows.
Cari dan putar lagu resmi, susun playlist sendiri, dan nikmati audio tanpa batas.

[![GitHub release](https://img.shields.io/github/v/release/cndrid/omnix)](https://github.com/cndrid/omnix/releases)
[![GitHub stars](https://img.shields.io/github/stars/cndrid/omnix)](https://github.com/cndrid/omnix/stargazers)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows-blue)](#unduh)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

[**Unduh versi terbaru**](https://github.com/cndrid/omnix/releases) · [Fitur](#fitur-utama) · [Tampilan](#tampilan) · [Build dari source](#build-dari-source) · [Lisensi](#lisensi)

</div>

---

## Tentang OmniX

OmniX adalah aplikasi pemutar musik yang dibangun sepenuhnya di sisi klien (*client-side*): pencarian, metadata, dan pemutaran berjalan langsung dari perangkat kamu, tanpa bergantung pada server perantara. Hasilnya aplikasi terasa ringan dan cepat dibuka, cepat memutar lagu, dan tetap jalan mulus di HP kelas menengah.

Desainnya memakai tema gelap datar (*flat dark*) dengan aksen ungu dan tombol putar hijau — sengaja dibuat ringan supaya performa tidak dikorbankan demi efek visual.

## Tampilan

| Beranda | Cari |
| :---: | :---: |
| ![Beranda OmniX](docs/screenshots/beranda.jpg) | ![Pencarian OmniX](docs/screenshots/cari.jpg) |

| Sedang Diputar + Lirik | Antrean Berikutnya |
| :---: | :---: |
| ![Pemutar OmniX](docs/screenshots/pemutar.jpg) | ![Up Next OmniX](docs/screenshots/up-next.jpg) |

> Taruh file screenshot dengan nama di atas ke folder `docs/screenshots/` agar gambar tampil di halaman ini.

## Fitur utama

- **100% gratis, tanpa iklan** — semua fitur terbuka untuk semua orang, tidak ada paket premium dan tidak ada fitur yang dikunci.
- **Mode tamu** — cari dan putar lagu langsung tanpa akun. Masuk hanya diperlukan untuk menyukai lagu, membuat playlist, menyimpan ke koleksi, dan sinkronisasi.
- **Sinkronisasi akun Google** — koleksi, playlist, dan riwayat kamu tersimpan dan tersinkron antar perangkat.
- **Lirik tersinkron** — lirik berjalan mengikuti lagu yang sedang diputar, baris aktif ditandai jelas di pemutar.
- **Unduh offline** — simpan lagu ke perangkat dan putar tanpa koneksi internet.
- **Putar cepat** — alamat stream lagu disimpan di cache persisten di perangkat, jadi lagu yang pernah diputar akan mulai jauh lebih cepat.
- **Antrean cerdas (Up Next)** — antrean lagu berikutnya tersusun otomatis dan bisa dikelola; musik berlanjut terus tanpa kamu harus memilih lagu satu per satu.
- **Halaman Artis, Album, dan Playlist** — jelajahi rilisan resmi, album, dan lagu terpopuler dari artis favoritmu.
- **Beranda yang hidup** — bagian Trending Saat Ini dan Baru Diputar, dengan deretan kartu yang digeser ke samping.
- **Pencarian lengkap** — saring hasil berdasarkan Semua, Lagu, Artis, atau Playlist.
- **Pemutaran latar belakang** — musik tetap berjalan saat layar mati atau kamu membuka aplikasi lain, lengkap dengan kontrol media di notifikasi.
- **Ringan** — tema gelap datar tanpa efek kaca berat, hemat baterai dan ramah HP kelas menengah.

## Unduh

Unduhan untuk Android dan Windows diarahkan lewat halaman rilis resmi:

**[github.com/cndrid/omnix/releases](https://github.com/cndrid/omnix/releases)**

1. Buka halaman rilis di atas.
2. Pilih rilis terbaru.
3. Unduh file sesuai perangkat kamu, lalu pasang seperti aplikasi biasa.

Untuk Android, izinkan pemasangan dari sumber tidak dikenal bila diminta oleh sistem.

## Teknologi

| Bagian | Teknologi |
| :--- | :--- |
| Aplikasi | Flutter (Dart), satu basis kode untuk Android & Windows |
| State management | Riverpod |
| Pemutar audio | just_audio + kontrol media sistem |
| Akun & sinkronisasi | Supabase (autentikasi Google, database, penyimpanan) |
| Cache & data lokal | Drift (SQLite) — termasuk cache stream persisten |
| Lirik | LRCLIB, langsung dari aplikasi |

Streaming berjalan *client-side*: aplikasi mengambil dan memutar audio langsung dari perangkat pengguna, tanpa server perantara yang bisa lambat atau mati di tengah jalan.

## Build dari source

Butuh [Flutter SDK](https://docs.flutter.dev/get-started/install) versi stabil terbaru.

```bash
git clone https://github.com/cndrid/omnix.git
cd omnix/omniX-app
flutter pub get
flutter run
```

Membangun rilis:

```bash
# Android (APK)
flutter build apk --release

# Windows
flutter build windows --release
```

## Dukung proyek ini

Kalau OmniX bermanfaat buat kamu, cara paling gampang mendukungnya:

- Beri **bintang (star)** di repo ini supaya makin banyak yang menemukannya.
- Bagikan ke teman yang butuh pemutar musik gratis tanpa iklan.
- Laporkan bug atau usulkan fitur lewat [Issues](https://github.com/cndrid/omnix/issues).

## Lisensi

OmniX dirilis di bawah [Lisensi MIT](LICENSE).

Kamu bebas menggunakan, menyalin, mengubah, menggabungkan, menerbitkan, mendistribusikan, mensublisensikan, dan/atau menjual salinan perangkat lunak ini, selama pemberitahuan hak cipta dan izin ini disertakan di semua salinan atau bagian penting dari perangkat lunak ini. Perangkat lunak ini disediakan "sebagaimana adanya", tanpa jaminan apa pun. Teks lengkap lisensinya ada di file [LICENSE](LICENSE).

Copyright (c) 2026 Chandra Wirawan (cndr.id)

---

<div align="center">

**OmniX** — by cndr.id

*Enjoy with OmniX: dengarkan lagu resmi, susun playlist sendiri, dan nikmati audio tanpa batas.*

</div>

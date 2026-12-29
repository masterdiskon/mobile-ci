# Alur kerja dan rilis

Untuk developer, QA, dan penanggung jawab rilis. Berlaku di semua app yang
memakai pipeline ini.

Dokumen ini menyebut **branch staging** untuk tempat ticket digabung. Namanya bisa
berbeda di tiap app, misalnya `feature/main` atau `develop`. Lihat `staging-branch` di
`.github/workflows/release.yml` milik app.

## Ringkasan

| Kejadian | Yang jalan | Yang menerima |
|---|---|---|
| Push ke branch ticket, tanpa PR | Tidak ada | - |
| PR ke branch staging | Lint dan tes | - |
| Merge ke branch staging | Lint, tes, build | Tester di Firebase App Distribution |
| PR dari staging ke `main` | Lint, tes, build | Google Play internal testing |
| **PR itu di-merge ke `main`** | Lint, tes, build | **Google Play production, semua user** |

Build hanya dimulai kalau lint dan tes lolos. Tabel ini untuk Android; iOS ada di
[bagian iOS](#ios).

## Developer: mengerjakan ticket

1. Buat branch dari branch staging terbaru, misalnya `feat/ABC-123-filter-hotel`.
2. Kerjakan, push, lalu buka PR ke branch staging.
3. Tunggu hasil lint dan tes di halaman PR. Kalau merah, klik **Details**, perbaiki,
   lalu push lagi ke branch yang sama.
4. Minta review. Merge setelah hijau dan disetujui.

Jangan push langsung ke branch staging atau `main`, dan jangan merge PR yang merah.
GitHub Free tidak bisa mengunci branch di repo private, jadi ini kesepakatan tim.

Jangan menaikkan versi di PR ticket. Itu dilakukan sekali saat mau rilis.

## QA: mengetes

Setiap merge ke branch staging mengirim build ke Firebase App Distribution. Catatan
rilisnya berisi branch, commit, dan pesan commit.

- Kalau app dari Play Store sudah terpasang, hapus dulu. Tanda tangannya berbeda,
  jadi build Firebase tidak bisa menimpanya.
- Build testing biasanya hanya untuk HP `arm64`, yaitu hampir semua HP sekarang.

**Mengetes satu ticket sebelum di-merge:** buka **Actions > Release > Run workflow**,
pilih branch ticket itu, lalu target `android-firebase`.

## Penanggung jawab: merilis ke production

1. Di branch staging, naikkan `versionName` di `android/app/build.gradle`, misalnya
   dari `3.0.26` ke `3.0.27`. `versionCode` tidak perlu diubah.
2. Buka PR dari branch staging ke `main`. Build dikirim ke internal testing.
3. Kalau di Play Console build itu berstatus draft, rilis dulu di **Internal testing**.
   Setelah itu tester bisa memasangnya dari Play Store.
4. Ada bug? Perbaiki lewat PR ke branch staging. PR rilis ikut ter-update, dan build
   internal baru dikirim otomatis.
5. Sudah aman? Merge PR rilis ke `main`.

> **Langkah 5 mengirim versi baru ke semua user dan tidak bisa ditarik.** Kalau ada
> masalah, jalan keluarnya hanya merilis versi perbaikan. Sepakati siapa yang boleh
> me-merge ke `main`, dan hindari merilis menjelang libur.

Merge ke `main` **tidak** merilis kalau:

- `versionName` tidak naik. Peringatannya sudah muncul saat PR dibuka.
- Kodenya di-push langsung, bukan lewat PR yang di-merge.
- Yang berubah hanya dokumen, `.github/`, atau `ios/`.

PR yang masih berstatus draft di GitHub juga tidak dikirim ke internal testing.

Jangan mempromosikan build internal ke production lewat Play Console. Build testing
bisa jadi hanya berisi satu jenis CPU; build production dibuat lengkap.

## Bug darurat di production

1. Buat branch dari `main`, perbaiki, dan naikkan `versionName`.
2. Buka PR ke `main`, lalu cek build-nya di internal testing.
3. Merge untuk merilis.
4. Gabungkan `main` kembali ke branch staging. Kalau tidak, bug-nya muncul lagi di
   rilis berikutnya.

## iOS

iOS tidak dirilis oleh PR atau merge.

| Pemicu | Hasil |
|---|---|
| **Run workflow**, target `ios-testflight` | TestFlight |
| Push tag `ios-v3.0.37` | App Store |

Tag harus menunjuk ke commit yang sudah ada di `main`:

```sh
git checkout main && git pull
git tag ios-v3.0.37
git push origin ios-v3.0.37
```

## Versi

| Nilai | Siapa yang menaikkan |
|---|---|
| `versionName`, yang dilihat user | Orang, sekali per rilis |
| `versionCode`, nomor internal Google Play | Pipeline, otomatis saat upload ke Google Play |

Angka `versionCode` di `build.gradle` boleh tertinggal. Pipeline memakai angka bebas
berikutnya di Google Play dan tidak meng-commit perubahannya.

## Kalau pipeline gagal

Buka tab **Actions**, pilih run yang merah, lalu buka langkah yang gagal.

| Gagal di | Artinya | Yang dilakukan |
|---|---|---|
| Lint atau Test | Ada kesalahan di kode | Perbaiki, lalu push lagi |
| Decide what to release | `versionName` atau target tidak terbaca | Baca pesannya, lalu cek `build.gradle` |
| Write .env | `APP_ENV` kosong atau ada key yang kurang | Isi ulang secret `APP_ENV` |
| Check store access and versionCode | Kunci dicabut, akses kurang, atau versi terpakai | Baca pesannya; biasanya kunci perlu diganti |
| Run Fastlane | Build atau upload gagal | Cari baris `error` atau `[!]` terakhir di log |

- **Re-run jobs** mengulang commit yang sama. Pakai hanya untuk gangguan sementara.
- Kalau kodenya sudah diperbaiki, push perbaikannya atau pakai **Run workflow**.

Pertanyaan yang sering muncul:

- **Tidak ada build setelah merge.** Buka run-nya, lalu baca catatan dari **Decide what
  to release**. Di situ tertulis alasannya. Kalau tidak ada run sama sekali, yang
  berubah hanya dokumen, `.github/`, atau `ios/`.
- **Build saya hilang dari antrean.** Kalau beberapa merge ke staging berdekatan, build
  yang masih antre diganti yang terbaru. Isinya sudah mencakup merge sebelumnya.

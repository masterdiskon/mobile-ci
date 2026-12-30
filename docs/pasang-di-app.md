# Memasang pipeline di app baru

Untuk developer yang menyiapkan CI/CD sebuah app React Native. Cara memakainya
sehari-hari ada di [alur-rilis.md](alur-rilis.md).

## 1. Amankan kunci dulu

Cek apakah kunci pernah masuk git:

```sh
git log --all --oneline -- '*.jks' '*.keystore' '*.p8' '*.p12' .env '*play-console*.json'
```

Kalau ada hasilnya, anggap kunci itu sudah bocor. Menghapus file-nya saja tidak cukup,
karena isinya tetap ada di riwayat git.

- Kunci service account: buat yang baru, lalu cabut yang lama.
- Upload key Android: minta reset di Play Console, bagian App signing.
- Isi `.env`: ganti setiap nilai yang rahasia.

Setelah itu tambahkan file-file tersebut ke `.gitignore`.

## 2. Siapkan app

- [ ] Branch default di GitHub adalah `main`.
- [ ] `android/app/build.gradle` menulis `applicationId`, `versionCode`, dan `versionName`
      sebagai nilai biasa, bukan variabel.
- [ ] Ada `android/Gemfile` dan `android/Gemfile.lock` dengan Fastlane dan plugin
      `firebase_app_distribution`. Untuk iOS, hal yang sama di `ios/`.
- [ ] Lint dan tes lolos di laptop.

Fastfile Android perlu tiga lane. Namanya boleh lain, asal `lane` di `release.yml`
disesuaikan.

| Lane | Tugas |
|---|---|
| `distribute` | Build APK, upload ke Firebase App Distribution |
| `internal` | Build AAB, upload ke track internal |
| `production` | Build AAB, upload ke track production |

- Lane jangan mengubah `versionCode`, karena sudah diatur pipeline.
- Upload ke Google Play membaca kunci dari `SUPPLY_JSON_KEY` atau
  `PLAY_CONSOLE_JSON_KEY_FILE`. File-nya juga ada di `android/fastlane/play-console.json`.
- Upload ke Firebase memakai `GOOGLE_APPLICATION_CREDENTIALS`, yang dibaca otomatis oleh
  plugin-nya.
- `ENV["RELEASE_NOTES"]` berisi branch, commit, dan pesan commit untuk catatan rilis.

## 3. Salin workflow

Salin [`examples/ci.yml`](../examples/ci.yml) dan
[`examples/release.yml`](../examples/release.yml) ke `.github/workflows/`, lalu ubah:

| Bagian | Isi |
|---|---|
| `develop` | Nama branch staging app. Ada di `branches` **dan** `staging-branch`; keduanya harus sama |
| `signing-prefix` | Awalan variabel signing di `build.gradle`. `MYAPP_UPLOAD` berarti `MYAPP_UPLOAD_STORE_FILE`, `_STORE_PASSWORD`, `_KEY_ALIAS`, `_KEY_PASSWORD` |
| `keystore-path` | Pengganti `signing-prefix`, kalau `build.gradle` membaca file keystore di lokasi tetap |
| `node-version`, `install-command` | Kalau app tidak memakai Node 22 atau `npm ci`. Isi di `check`, `android`, dan `ios` |
| `lint-command`, `test-command` | Kalau app tidak memakai `npm run lint` dan `npm test`. Isi di `check` |

`architectures` membuat build testing lebih cepat, tapi butuh baris ini di
`android/app/build.gradle`. Tanpa baris ini, hapus `architectures` dari `release.yml`.

```groovy
ndk {
    abiFilters(*project.property("reactNativeArchitectures").split(","))
}
```

## 4. Isi secret

Jalankan dari folder app. Nilai yang tidak ditulis di perintah akan ditanyakan `gh`,
jadi tidak tersimpan di riwayat terminal.

```sh
gh secret set APP_ENV < .env
base64 -i upload.jks | gh secret set ANDROID_KEYSTORE_BASE64
gh secret set ANDROID_KEYSTORE_PASSWORD
gh secret set ANDROID_KEY_ALIAS
gh secret set ANDROID_KEY_PASSWORD
base64 -i play-console.json | gh secret set PLAY_CONSOLE_JSON_BASE64
base64 -i firebase.json | gh secret set FIREBASE_SERVICE_ACCOUNT_BASE64
```

- **Google Play:** service account khusus, dengan izin rilis untuk app ini saja.
- **Firebase:** service account dengan role Firebase App Distribution Admin.
- Kalau ada `.env.example`, setiap key di dalamnya wajib punya nilai di `APP_ENV`.
- Isi `.env` ikut masuk ke dalam app dan bisa dibaca siapa pun yang membongkarnya.
  Jangan menaruh kunci server di sana.

Secret iOS ada di [README](../README.md#secrets).

### File lain yang diabaikan git

Kalau build butuh file lain yang tidak ada di git, tulis daftarnya di `app-files.txt`,
satu path per baris. Isinya disimpan di secret `APP_FILES`, yang perlu diisi ulang setiap
kali salah satu file berubah. Build berhenti kalau ada yang belum terisi.

```sh
grep -vE '^ *(#|$)' app-files.txt | while read -r file; do
  jq -n --arg file "$file" --arg data "$(base64 -i "$file")" '{($file): $data}'
done | jq -s add | gh secret set APP_FILES
```

### App yang memuat kode repo lain

EurekaPlus memuat kode Master Diskon dan Jaja dari folder di sebelahnya. Untuk app seperti
itu:

1. Tulis repo dan commit lengkapnya di `companion-repos.txt`:

   ```
   masterdiskon/MasterDiskonApp 0123456789abcdef0123456789abcdef01234567
   ```

2. Pasang deploy key **baca-saja** yang berbeda di setiap repo itu.
3. Simpan private key-nya di secret `COMPANION_DEPLOY_KEYS`, sebagai JSON
   `{"owner/repo": "private key"}`.
4. Teruskan secret itu ke job `check` dan `android` di `ci.yml` dan `release.yml`.

Perubahan di repo pendamping baru ikut setelah commit di `companion-repos.txt` diganti.

## 5. Siapkan Firebase dan Google Play

- [ ] Grup tester di Firebase App Distribution sudah ada, dan namanya sama dengan yang
      dipakai lane `distribute`.
- [ ] Kalau app memakai login Google, SHA-1 dari upload key sudah terdaftar di Firebase.
      Tanpa itu, login gagal di build Firebase.
- [ ] App sudah pernah di-upload manual sekali ke Google Play.

## 6. Coba, dari yang paling aman

1. Buka PR kecil ke branch staging. Hanya lint dan tes yang boleh jalan.
2. Merge PR itu. Build harus sampai ke Firebase.
3. Buka PR dari staging ke `main`. Build harus sampai ke internal testing.
4. Baru setelah itu lakukan rilis production pertama.

Workflow baru dikenali GitHub setelah file-nya ada di branch terkait. **Run workflow**
baru muncul setelah `release.yml` ada di `main`. Commit yang memasukkan pipeline ke
branch staging bisa langsung memicu build pertama ke Firebase.

Perubahan yang hanya menyentuh dokumen, `.github/`, atau `ios/` tidak memicu build.

## Biaya

App di repo private memakai jatah menit GitHub Actions milik organisasinya. GitHub
Free memberi 2.000 menit per bulan untuk satu organisasi, bukan per app. Build Android
pertama tanpa cache di Master Diskon memakan sekitar 16 menit. Menit macOS dihitung
sekitar 10 kali lipat, jadi pakai build iOS seperlunya.

## Memperbarui versi pipeline

App memanggil versi tetap, misalnya `@v1.4.0`, jadi perubahan di repo ini tidak
langsung mengenai app. Untuk memperbarui, ganti versinya di **semua** baris `uses:` pada
`ci.yml` dan `release.yml`, lalu coba lewat branch staging dulu.

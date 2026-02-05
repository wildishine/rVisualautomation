# Timeline Eksekusi rVisualautomation (Checklist)

## Step 0 — Stability & Init (Fixing 0xC0000005)

- [x] Pindahkan objek global statik ke konstruksi eksplisit di main()
- [x] Pastikan addLibraryPath dipanggil paling awal setelah QGuiApplication
- [x] Tambahkan try-catch di main untuk menangkap exception startup
- [x] Bersihkan DLL FFmpeg lama di build/bin sebelum copy ulang
- [x] Jalankan windeployqt menyeluruh ke build/bin dengan --qmldir ./ui
- [x] Pastikan libwinpthread-1.dll, libgcc_s_seh-1.dll, libstdc++-6.dll ada di bin
- [x] Verifikasi: aplikasi membuka window walau tanpa audio/video

## Step 1 — Transport & Sink

- [x] Definisikan API play/pause/stop/seek di EngineController (Q_INVOKABLE)
- [x] Emit sinyal ke QML untuk perubahan state transport
- [x] Implement flush aman saat seek (stop decoder, avcodec_flush, reset clocks)
- [x] Re-prime pipeline setelah seek sebelum resume playback
- [x] Tampilkan progress/timecode akurat di UI saat seek/play/resume
- [x] Verifikasi integrasi: skenario play → seek → resume (cek AV sync stabil)

## Step 2 — Playlist & State

- [x] Jadikan TrackStateRole sumber kebenaran di EngineController
- [x] Sinkronkan mutasi state ke PlaylistModel dengan emit dataChanged deterministik
- [x] Persist playlist ke SQLite (nama, posisi, metadata, thumbnail)
- [x] Verifikasi unit: mutasi TrackStateRole, simpan/muat playlist konsisten

## Step 3 — UI/UX Operasional

- [x] Tambahkan Unity Gain mark (0 dB) pada FaderSlider QML
- [x] Implement snapping fader ke 0 dB dengan toleransi kecil
- [x] Deteksi kanal audio Mono/Stereo otomatis untuk VU meter
- [x] Tampilkan indikator kanal aktif (L/R atau Mono) di VU meter
- [x] Verifikasi UI: uji snapping fader dan pembacaan level kanal

## Step 4 — Rendering OpenGL (Uploader)

- [x] Buat modul GLUploader terpisah untuk upload frame ke GPU
- [x] Aktifkan opsi PBO untuk upload asinkron bila tersedia
- [x] Minimalkan penggunaan glTexSubImage2D di jalur panas
- [x] Pilih format/pixfmt optimal dan set alignment/pixel store yang benar
- [x] Profil waktu upload per frame dan total waktu render
- [x] Verifikasi stabilitas render dan penurunan latensi

## Step 5 — Decode & Filter (Loudnorm/Bypass)

- [x] Terapkan filter “anull” pada jalur preview untuk latensi rendah
- [x] Bangun argumen loudnorm dengan measured I/TP/LRA/threshold saat program
- [x] Fallback ke loudnorm dual‑pass bila data terukur tidak tersedia
- [x] Verifikasi audio: audit level terintegrasi/puncak sesuai SOP
- [x] Profil performa decoder dan filter pada materi uji

## Step 6 — Logging & Monitoring

- [x] Tampilkan status pipeline (decode/convert/render) di UI
- [x] Warn/QML bridge: masukkan peringatan QML/FFmpeg ke LogModel secara ringkas
- [x] Tambahkan metrik throughput uploader dan waktu render/frame
- [x] Tambahkan metrik AV drift untuk memantau sinkronisasi
- [x] Verifikasi: cek log dan indikator UI saat normal/tekanan

## Step 7 — Build & Deployment Automation

- [x] Otomatiskan penyalinan DLL FFmpeg dari FFMPEG_ROOT ke build/bin (post‑build)
- [x] Pastikan windeployqt mengemas QML/Sql/Multimedia lengkap
- [x] Validasi library path runtime (plugins/qml) tanpa perubahan manual
- [x] Verifikasi: build Release, jalankan dari build/bin tanpa error dependensi

## Step 8 — Verifikasi & Uji

- [x] Uji integrasi transport: play → seek → resume (assert AV sync)
- [x] Uji unit model: TrackStateRole mutasi dan persist/reload playlist
- [x] Smoke test UI: fader snapping, VU meter kanal, indikator pipeline
- [x] Lint/type‑check bila tersedia, build Release, jalankan aplikasi

## Catatan Eksekusi

- [ ] Eksekusi berurutan: Step 1–3 → 4–5 → 6–7 → 8
- [ ] Setiap step ditutup dengan verifikasi yang jelas (integrasi/unit/smoke)
- [x] Jaga kompatibilitas UI/QML eksisting selama perubahan bertahap

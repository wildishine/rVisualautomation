# rVisualautomation Software Development Guide

## Table of Contents

- Part 1 — System Architecture Overview (#part-1)
- Part 2 — Operational SOP (#part-2)
- Part 3 — Audio Output & Gain Structure (#part-3)

<a id="part-1"></a>

# PART 1 — SYSTEM ARCHITECTURE OVERVIEW

### 1.1 Core Components

- **EngineController**: Central hub managing Audio/Video engines, Transport, and Playlist.
- **VideoEngine**: Handles video decoding (FFmpeg), rendering (OpenGL/Qt), and pipeline management.
- **AudioEngine**: Handles audio decoding (FFmpeg), mixing (Custom), and output (WASAPI).
- **PlaylistController**: Manages the rundown, track sequencing, and state.
- **UI Layer (QML)**: purely observer/command layer. No business logic in QML.

### 1.2 Threading Model

- **Main Thread (UI)**: QML rendering, user interaction.
- **Audio Thread (WASAPI)**: Real-time audio mixing callback. High priority.
- **Video Decoding Thread**: FFmpeg decoding loop.
- **Video Rendering**: Triggered by Qt's scene graph or specific render timer.

---

<a id="part-2"></a>

# PART 2 — OPERATIONAL SOP (Standard Operating Procedures)

### 1. MEDIA LIBRARY — INGEST & PREVIEW LOGIC

#### 1.1 Media Ingest (Import Media)

- **Saat user menambahkan file (video / audio):**
  - Media langsung masuk ke daftar **Media Library**.
  - **Sistem otomatis:**
    - Validasi file (exist, readable).
    - Ekstraksi metadata dasar (durasi, resolusi, channel audio, codec).
  - **Media valid:** Masuk ke kategori sesuai (VIDEO / AUDIO). Otomatis muncul di “Recently Added”.
  - **Media invalid / corrupt:** Ditolak. Error message eksplisit ke UI.

#### 1.2 Preview Trigger (Double Click Media Library)

- **Double-click item Media Library:**
  - Media langsung dimuat ke **Preview Engine**.
  - **Preview auto-play** (tanpa perlu Play manual).
  - Video tampil di **Preview Monitor**.
  - **Audio:** Terdeteksi oleh AudioEngine. VU Meter Preview menyala real-time.

#### 1.3 Audio Isolation & CUE Logic (Preview)

- **Audio Preview:** TIDAK masuk ke Master Output. TIDAK mempengaruhi Program Out.
- **Audio Preview hanya terdengar jika tombol CUE aktif:**
  - **CUE OFF:** Audio preview mute total (di output hardware), tapi VU Meter tetap aktif.
  - **CUE ON:** Audio preview terdengar di monitoring (headphone).
- **Master output tetap bersih.**
- **Tombol CUE:** Hijau → CUE aktif. Normal → CUE nonaktif. Toggle click (ON ↔ OFF).

### 2. PREVIEW MONITOR — TRANSPORT & SCRUB CONTROL

#### 2.1 Preview Transport Controls

Saat media aktif di Preview Monitor, fitur kontrol berikut wajib aktif:

- **Play** → Melanjutkan preview.
- **Pause** → Pause video + audio preview.
- **Stop** → Kembali ke posisi awal (timecode 0).
- **Restart** → Stop + Play dari awal.
- _Semua kontrol hanya mempengaruhi Preview, tidak pernah Program Out._

#### 2.2 Preview Scrub / Slider Logic

- **Preview memiliki slider / scrub bar:**
  - User dapat menggeser manual ke timecode tertentu.
  - Video dan audio preview harus seek sinkron.
- **Saat scrub:** Playback mengikuti posisi slider. Audio preview mengikuti video (audio tetap slave ke clock).

### 3. PLAYLIST — ARRANGEMENT & PLAYBACK LOGIC

#### 3.1 Playlist Population

- Media hanya bisa masuk ke Playlist via **Drag & Drop** dari Media Library.
- Playlist menyimpan reference media, bukan copy file.
- Urutan playlist mengikuti urutan drop / rearrange.

#### 3.2 Playlist Transport Control

- Playlist hanya dikontrol via ikon **Play / Pause global**.
- Tombol Play / Pause selalu dalam keadaan “standby aktif”:
  - Selalu terlihat menyala (ready).
  - Tidak pernah disabled kecuali playlist kosong.

#### 3.3 Playlist Playback Behavior

- **Saat Play ditekan:**
  - Item aktif: Diputar di Program Out Monitor.
  - Audio masuk ke Master Output.
  - VU Meter Master menyala.
  - Durasi & progress berjalan real-time.
- **Saat Pause ditekan:**
  - Video + audio pause bersamaan.
  - State pause konsisten di Playlist & Program Out.

#### 3.4 Playlist State Color Logic

| Status Playlist    | Warna               | Definisi                |
| :----------------- | :------------------ | :---------------------- |
| **Now Playing**    | **Hijau** (#27ae60) | Sedang putar            |
| **Coming Up Next** | **Biru** (#2980b9)  | Belum diputar / Antrean |
| **Played**         | **Merah** (#c0392b) | Sudah selesai           |
| **Idle**           | **Abu-abu**         | Tidak aktif             |

- **Transisi wajib:** Biru → Hijau → Merah.
- Tidak boleh lompat state.

### 4. AUDIO OUTPUT — CHANNEL DETECTION LOGIC

#### 4.1 Auto Detect Channel Mode

- **Saat media dimuat:** Sistem otomatis mendeteksi channel audio (Mono / Stereo).

#### 4.2 VU Meter Visualization Rules

- **Audio Mono:** Hanya satu channel aktif (L atau R). Blok spektrum: Hanya satu sisi menyala.
- **Audio Stereo:** Dua channel aktif (L dan R). Level masing-masing channel independen.
- _Berlaku untuk Preview Output dan Master Output._

### 5. NOW PLAYING — ACTIVE PROGRAM METADATA

- **Saat Playlist Play aktif:** Panel NOW PLAYING otomatis terisi:
  - Nama artis.
  - Judul lagu.
  - Durasi total.
  - Progress time berjalan.
- **NOW PLAYING:** Selalu merepresentasikan Program Out, bukan Preview.

### 6. COMING UP NEXT — QUEUE AWARENESS

- **COMING UP NEXT:** Menampilkan item playlist berikutnya (warna biru).
- Diambil dari urutan playlist setelah Now Playing.
- **Saat media selesai:**
  - Status item: Hijau → Merah.
  - Item berikutnya: Otomatis menjadi Now Playing (jika Auto-Next aktif). Atau menunggu Play manual.

### 7. NON-NEGOTIABLE OPERATIONAL RULES

1. **Preview ≠ Program Out:** Tidak boleh saling mengganggu.
2. **Audio adalah Master Clock:** Video wajib follow audio.
3. **UI adalah Command Layer:** UI crash ≠ Engine berhenti.
4. **Click-Safe:** Spam klik tidak boleh crash / deadlock.
5. **Visual Feedback Harus Jujur:** Warna, status, meter = kondisi engine nyata.

### 8. INTENDED BROADCAST BEHAVIOR (SUMMARY)

- **Preview** = checking content (safe, isolated).
- **Playlist** = execution layer (on-air).
- **Audio** = master reference.
- Operator bisa bekerja cepat tanpa takut salah klik.

---

<a id="part-3"></a>

# PART 3 — AUDIO OUTPUT & GAIN STRUCTURE

### 9. OUTPUTS — MASTER & PREVIEW GAIN STRUCTURE

#### 9.1 Master Output Fader (Program Out)

**9.1.1 Default & Physical Position**

- **Default Master Output Fader** = 0 dB (UNITY GAIN)
- **Posisi visual fader:** Berada tepat di tengah
- **Ditandai jelas sebagai Unity Mark (0 dB)**
- _Unity Gain adalah posisi referensi standar broadcast, bukan sekadar default angka._

**9.1.2 Gain Range Rules (Non-Negotiable)**

| Parameter           | Nilai              |
| :------------------ | :----------------- |
| **Minimum**         | −∞ dB (Mute)       |
| **Default / Unity** | 0 dB               |
| **Maksimum**        | +6 dB (Hard Limit) |

- **Aturan keras:** Master Output TIDAK BOLEH melebihi +6 dB.
- +6 dB adalah boost darurat, bukan posisi kerja normal.
- Tidak ada auto-gain tersembunyi di atas fader.

**9.1.3 Operational Meaning**

- **0 dB (Unity)** → Engine mengeluarkan audio tanpa penguatan atau pelemahan.
- **> 0 dB** → Manual gain boost oleh operator (harus sadar risiko).
- **< 0 dB** → Attenuation (penurunan level).

#### 9.2 Preview Output Fader (Monitoring / Cue Path)

**9.2.1 Preview Output Characteristics**

- **Preview Output adalah:**
  - Jalur monitoring terisolasi
  - Tidak pernah masuk Program Out
  - Tidak pernah direkam / disiarkan
- **Preview Output hanya aktif saat CUE ON.**

**9.2.2 Preview Fader Behavior**

| Parameter    | Nilai        |
| :----------- | :----------- |
| **Default**  | 0 dB (Unity) |
| **Maksimum** | +6 dB        |
| **Minimum**  | −∞ dB        |

- **Catatan penting:** Preview Fader independen penuh dari Master Fader. Mengubah Preview Fader tidak pernah mempengaruhi Master Output.

### 10. OUTPUTS UI — VISUAL & INTERACTION RULES

#### 10.1 Master Output UI Rules

Master Output Section menampilkan:

1. **Fader Volume**
2. **Numeric dB readout**
3. **Stereo / Mono VU Meter**

- **Visual rules:**
  - Unity Mark harus terlihat jelas
  - Posisi default saat startup: Fader tepat di Unity
  - Numeric readout = 0.0 dB

#### 10.2 Preview Output UI Rules

Preview Output menampilkan:

1. **Fader Volume** (monitoring only)
2. **VU Meter Preview**
3. **Indicator CUE**

- **Saat CUE OFF:**
  - Preview VU Meter boleh tetap bergerak (menunjukkan sinyal masuk)
  - Tidak ada audio keluar ke device monitoring
- **Saat CUE ON:**
  - Preview audio aktif
  - Indikator CUE menyala hijau solid

### 11. AUDIO SAFETY & BROADCAST DISCIPLINE

#### 11.1 No Hidden Gain Rule

- Tidak boleh ada:
  - Auto gain tersembunyi
  - Makeup gain diam-diam
  - “Smart volume” di belakang layar
- Semua gain harus terlihat dan bisa dikontrol operator.

#### 11.2 Loudness & Gain Separation

- **Loudnorm** → Leveling konten (preprocessing)
- **Fader** → Kontrol output (live control)
- Keduanya tidak boleh saling menimpa secara diam-diam.

### 12. INTENDED REAL-WORLD BEHAVIOR

- Operator membuka aplikasi → Master langsung aman di 0 dB.
- Tidak ada “suara meledak” saat Play pertama.
- Preview bisa keras/lembut tanpa risiko ke siaran.
- Struktur audio terasa seperti: **🎛️ Mixer broadcast profesional**, bukan media player biasa.

# rVisualautomation — FINAL Broadcast Engine Blueprint

## Table of Contents

- Part 1 — Core Philosophy, Goals, and Architecture (#part-1)
- Part 2.1 — Audio Thread Internals (#part-2-1)
- Part 2.2 — Audio Mixer & Track Graph (#part-2-2a)
- Part 2.2 — Audio Graph, Mixer, Channel Architecture (#part-2-2b)
- Part 2.3 — FFmpeg Audio Decode → AudioChannel Integration (#part-2-3)
- Part 2.4 — Audio Output Device (#part-2-4)
- Part 2.5 — Audio Engine Public API (#part-2-5)
- Part 2.6 — Stress Test & Certification (#part-2-6)
- Part 3 — Video Engine (#part-3)
- Part 4 — Transport Controller (#part-4)
- Part 5 — Playlist & Automation (#part-5)
- Part 6 — UI Control Surface & Operator Workflow (#part-6)
- Part 7 — Full C++ Skeleton (#part-7)
- Part 8 — traeAI Execution Prompt (#part-8)
- Part 9 — Stress Test & Burn‑In (#part-9)
- Part 10 — Professional Output (#part-10)
- Part 11 — Deployment Blueprint (#part-11)
- Part 12 — SOP Operator & Workflow (#part-12)
- Part 13 — Operational Monitoring & NOC (#part-13)
- Part 14 — Broadcast Readiness Certification (#part-14)
- Part 15 — Master Prompt (#part-15)

<a id="part-1"></a>

# PART 1 — CORE PHILOSOPHY, GOALS, AND ARCHITECTURE

---

## 1. Positioning

rVisualautomation is a **desktop broadcast automation system** designed to operate at **CasparCG-class** standards:

- Frame-accurate
- Audio-clock driven
- Deterministic playback
- GPU-accelerated rendering
- Broadcast-safe failure behavior

This system is **NOT**:

- A media player
- A multimedia experiment
- A Qt demo

This system **IS**:

- A real-time media engine
- A professional broadcast backend with a UI shell

---

## 2. Absolute Design Laws (Non‑Negotiable)

1. **Audio is the master clock** — always
2. **Video is a slave** to audio timing
3. **No implicit clocks** (no Qt timers, no GStreamer clocks)
4. **Frame-based video pipeline** (decoded frames, not pipelines)
5. **Explicit buffer ownership**
6. **Zero blocking on render or audio threads**
7. **Fail silent, not loud** (no glitches on failure)

Violating any rule = non-broadcast-grade system.

---

## 3. Technology Decisions (FINAL)

| Domain       | Technology             | Status        |
| ------------ | ---------------------- | ------------- |
| Video Decode | FFmpeg (libavcodec)    | FINAL         |
| Audio Decode | FFmpeg (libavcodec)    | FINAL         |
| Audio Mix    | Custom Engine          | FINAL         |
| Clock        | Audio Sample Clock     | FINAL         |
| Rendering    | OpenGL / GPU           | FINAL         |
| UI           | Qt / QML               | Observer Only |
| Sync         | Sample → Frame Mapping | FINAL         |

**Explicitly removed:**

- GStreamer ❌
- BASS ❌
- QMediaPlayer ❌

---

## 4. High-Level System Topology

```text
[ FFmpeg Decoder Threads ]
          |
          v
[ Raw Audio Buffers ] ---> [ Audio Engine ] ---> Audio Device / Stream
          |
          v
[ Video Frame Queue ] ---> [ Video Renderer ] ---> GPU / Screen

                    ^
                    |
             Audio Sample Clock
```

Everything is slaved to **audio sample position**.

---

## 5. Thread Model

| Thread       | Responsibility      | Realtime |
| ------------ | ------------------- | -------- |
| Audio Thread | Mixing + Output     | HARD RT  |
| Video Decode | Frame decode        | Soft RT  |
| Video Render | GPU upload + draw   | Soft RT  |
| Control      | Transport, Playlist | Non-RT   |
| UI           | Visualization       | Non-RT   |

The UI **never controls time**.

---

## 6. Audio‑Driven Synchronization Model

### Core Formula

```text
video_frame_index = floor(audio_sample_position / samples_per_frame)
```

Where:

- `samples_per_frame = sample_rate / fps`

Example:

- 48,000 Hz audio
- 25 FPS video

```text
samples_per_frame = 1920
```

Video frames advance **only** when audio advances.

---

## 7. Why This Matches CasparCG

| CasparCG             | rVisualautomation    |
| -------------------- | -------------------- |
| FFmpeg decode        | FFmpeg decode        |
| Internal audio mixer | Internal audio mixer |
| Audio clock          | Audio clock          |
| GPU rendering        | GPU rendering        |
| Frame store          | Frame queue          |

This is a **true architectural parity**, not imitation.

---

## 8. What Comes Next (Next Canvas)

PART 2 will define:

- Audio Engine internals
- Buffer formats
- Mixer graph
- Clock implementation
- Device abstraction

---

**END OF PART 1**

<a id="part-2-1"></a>

# PART 2.1 — Audio Thread Internals (Caspar-Style)

> **Project:** rVisualautomation
> **Document Type:** Normative Engineering Specification
> **Scope:** Audio Thread & Realtime Execution Model
> **Status:** FINAL — NON‑NEGOTIABLE
> **Audience:** Engine Developers, QA, traeAI Executor

---

## 0. POSITIONING & AUTHORITY

Dokumen ini **mengunci secara mutlak** bagaimana Audio Thread bekerja di rVisualautomation.

Jika ada implementasi yang:

- Menggunakan mutex di audio thread
- Melakukan alokasi memori di callback audio
- Mengandalkan timer OS / Qt

Maka implementasi tersebut **DIANGGAP CACAT BROADCAST**.

Dokumen ini setara kontrak teknis.

---

## 1. DEFINISI AUDIO THREAD

### 1.1 Apa itu Audio Thread

**Audio Thread** adalah thread dengan prioritas realtime yang:

- Dipanggil langsung oleh **audio backend** (WASAPI / ASIO)
- Bertanggung jawab **HANYA** untuk:
  - Mixing
  - DSP minimal
  - Mengisi output buffer

Audio Thread **BUKAN**:

- Decoder
- Scheduler
- Controller
- Logger

> 🎯 Audio Thread = mesin jahit audio

---

## 2. REALTIME SAFETY — HARD RULES

### 2.1 Larangan Mutlak di Audio Thread

| Larangan                 | Alasan                                |
| ------------------------ | ------------------------------------- |
| `new` / `delete`         | Memory allocation tidak deterministic |
| `std::vector::push_back` | Bisa realloc                          |
| Mutex / lock             | Priority inversion                    |
| Logging                  | IO blocking                           |
| Exception                | Stack unwinding                       |
| Qt API                   | Tidak realtime-safe                   |
| Sleep / wait             | Buffer underrun                       |

Jika satu saja dilanggar → **audio drop risk**.

---

## 3. THREAD TOPOLOGY (FINAL)

```
[ Decode Thread ] ----> [ Lock‑Free RingBuffer ] ----> [ Audio Thread ] ----> DAC
       (FFmpeg)                  (SPSC)                    (Realtime)
```

### 3.1 Decode Thread

- Bebas blocking
- Bebas alokasi
- Output: PCM float32

### 3.2 Audio Thread

- Tidak pernah block
- Tidak pernah allocate
- Tidak pernah menunggu siapa pun

---

## 4. AUDIO CALLBACK CONTRACT

### 4.1 Signature Konseptual

```cpp
void audioCallback(float* outputInterleaved,
                   int frames,
                   int channels) noexcept;
```

**Catatan penting:**

- `noexcept` WAJIB
- Tidak boleh throw

---

## 5. SAMPLE ACCOUNTING (MASTER CLOCK CORE)

### 5.1 Variabel Wajib

```cpp
std::atomic<uint64_t> samplesRendered;
uint32_t sampleRate; // locked at startup
```

### 5.2 Update Clock

```cpp
samplesRendered += frames;
```

### 5.3 Clock Derivation

```cpp
double AudioEngine::clockSeconds() const noexcept {
    return static_cast<double>(samplesRendered.load()) / sampleRate;
}
```

❌ Tidak ada clock lain
❌ Tidak ada koreksi berbasis OS time

---

## 6. BUFFER STRATEGY (LOCK‑FREE)

### 6.1 RingBuffer Type

- **Single Producer / Single Consumer (SPSC)**
- Fixed size
- Power-of-two capacity

### 6.2 Read Strategy

Jika buffer kosong:

- Output **silence** (0.0f)
- Clock tetap maju

> Silence lebih aman daripada block

---

## 7. MIXING EXECUTION MODEL

### 7.1 Loop Structure

```cpp
for (int i = 0; i < frames; ++i) {
    float L = 0.f;
    float R = 0.f;

    for (auto& track : activeTracks) {
        if (!track.active) continue;
        L += track.readL() * track.gain;
        R += track.readR() * track.gain;
    }

    output[2*i]     = limiter(L);
    output[2*i + 1] = limiter(R);
}
```

### 7.2 Determinism Rule

- Iterasi track **urutan tetap**
- Tidak bergantung container dinamis

---

## 8. DSP MINIMALISM PRINCIPLE

### 8.1 Yang BOLEH di Audio Thread

- Gain
- Pan
- Hard limiter (stateless / minimal state)

### 8.2 Yang DILARANG

- FFT
- Compressor lookahead
- Loudness measurement

DSP berat harus di **offline / non‑realtime thread**.

---

## 9. FAILURE BEHAVIOR (AUDIO THREAD)

| Kondisi         | Perilaku              |
| --------------- | --------------------- |
| Buffer underrun | Output silence        |
| Track EOF       | Auto deactivate track |
| Decode stall    | Audio tetap jalan     |
| Video crash     | Tidak relevan         |

Audio Thread **tidak pernah berhenti sendiri**.

---

## 10. PRIORITY & SCHEDULING

### 10.1 Windows Recommendation

- WASAPI Exclusive
- Thread priority: `THREAD_PRIORITY_TIME_CRITICAL`

### 10.2 CPU Affinity (Opsional)

- Pisahkan dari UI core
- Hindari core dengan GPU ISR

---

## 11. VALIDATION TEST (MANDATORY)

### Test A — Callback Purity

- Jalankan audio callback
- Inject artificial load di decode thread
- **PASS:** Audio tidak glitch

### Test B — Silence Safety

- Kosongkan buffer
- **PASS:** Output silence, clock maju

### Test C — 24h Stability

- Continuous render 24 jam
- **PASS:** No drift, no crash

---

## 12. DEFINITION OF DONE (PART 2.1)

Audio Thread dianggap **SIAP BROADCAST** jika:

- Tidak ada alokasi di callback
- Clock berbasis sample
- Underrun tidak menghentikan audio
- Video/UI crash tidak berdampak

Jika lulus → lanjut **PART 2.2 — Mixer & DSP Graph**.

---

📌 **Dokumen ini FINAL.**
Tidak boleh diubah tanpa revisi versi dan audit QA.

<a id="part-2-2a"></a>

# PART 2.2 — Audio Mixer & Track Graph (Caspar-Style)

> **Status:** FINAL / NON‑NEGOTIABLE
> **Audience:** Core Engine Developers, Audio DSP Engineers
> **Scope:** Defines the internal audio routing, track lifecycle, mixer topology, and deterministic processing rules for rVisualautomation.

---

## 2.2.1 Design Goals

The Audio Mixer & Track Graph must:

1. Be **sample‑accurate and deterministic**
2. Scale from **single stereo track → multi‑track broadcast mix**
3. Guarantee **no blocking, no allocation** in the realtime audio thread
4. Preserve **audio immortality** under all non‑STOP conditions
5. Match **CasparCG‑class playout philosophy**

> ❗ Any implementation that compromises determinism or realtime safety is INVALID.

---

## 2.2.2 Conceptual Model (Caspar‑Style)

```
[Media Source]
      ↓
[Decode Thread (FFmpeg)]
      ↓ PCM float32
[Per‑Track RingBuffer]
      ↓
[AudioTrack Node]
      ↓
[Deterministic Mixer Graph]
      ↓
[Limiter / Safety]
      ↓
[Audio Output]
```

Key idea:

- **Tracks are independent producers**
- **Mixer is a deterministic reducer**
- **Audio thread only reads & mixes**

---

## 2.2.3 AudioTrack Lifecycle (MANDATORY)

### States

| State    | Meaning                            |
| -------- | ---------------------------------- |
| IDLE     | Allocated, no media attached       |
| LOADING  | Decode thread preparing buffers    |
| READY    | Buffer primed, awaiting start_time |
| ACTIVE   | Being mixed to output              |
| FINISHED | End reached, silence only          |
| RELEASED | Removed from graph                 |

### Rules

- State transitions are **commanded only by control thread**
- Audio thread **never mutates state**
- FINISHED → silence, never block

---

## 2.2.4 AudioTrack Data Structure

```cpp
struct AudioTrack final {
    std::atomic<bool> active;          // read‑only in audio thread
    std::atomic<bool> finished;

    float gain;                         // linear gain
    float pan;                          // −1.0 (L) .. +1.0 (R)

    uint64_t start_sample;              // absolute timeline

    LockFreeRingBuffer<float> pcm;      // interleaved stereo
};
```

### Invariants

- `pcm` is **SPSC lock‑free**
- `start_sample` never changes after READY
- Gain & pan may change atomically

---

## 2.2.5 Deterministic Track Ordering

Mixer must process tracks in **fixed order**:

1. Track creation index
2. No dynamic reordering during playback

Reason:

- Ensures **bit‑identical output** across runs
- Critical for as‑run logging & compliance

---

## 2.2.6 Mixer Execution Model (Realtime Thread)

### Pseudocode

```cpp
for (int i = 0; i < frames; ++i) {
    float mixL = 0.f;
    float mixR = 0.f;

    uint64_t currentSample = globalSampleCounter + i;

    for (auto& track : tracks) {
        if (!track.active) continue;
        if (currentSample < track.start_sample) continue;

        float l, r;
        if (track.pcm.tryRead(l, r)) {
            applyPan(track.pan, l, r);
            mixL += l * track.gain;
            mixR += r * track.gain;
        }
        // underrun → silence (NO BLOCK)
    }

    outL[i] = limiter(mixL);
    outR[i] = limiter(mixR);
}

globalSampleCounter += frames;
```

### Forbidden Actions

❌ Waiting for data
❌ Allocating memory
❌ Logging
❌ Locking mutex

---

## 2.2.7 Gain & Pan Law (Broadcast‑Safe)

### Gain

- Internal domain: **linear float32**
- UI dB → linear conversion occurs **outside audio thread**

### Pan

Equal‑power pan law:

```
L = cos((pan + 1) * π/4)
R = sin((pan + 1) * π/4)
```

Ensures no perceived loudness dip at center.

---

## 2.2.8 Silence‑Over‑Failure Rule

If any of the following occurs:

- Decode underrun
- Media corrupted
- Disk stall

➡️ Output **SILENCE**, not block, not glitch.

> Silence is ALWAYS preferable to audio dropout.

---

## 2.2.9 Limiter & Safety Stage

### Purpose

- Prevent clipping
- Protect downstream hardware

### Rules

- Simple soft limiter
- Stateless or bounded state
- No look‑ahead that blocks realtime

---

## 2.2.10 Multi‑Track Use Cases

Supported:

- Program track
- Background music
- Jingle / FX
- Voice‑over

All tracks obey same rules.

---

## 2.2.11 Failure Containment

| Failure          | Result                   |
| ---------------- | ------------------------ |
| One track stalls | That track silent only   |
| Decoder crash    | Track silent, mixer runs |
| UI crash         | Mixer runs               |
| Video crash      | Mixer runs               |

Audio graph must **never collapse globally**.

---

## 2.2.12 Validation Tests (MANDATORY)

1. Start 5 tracks staggered → verify deterministic mix
2. Force decode underrun → silence only
3. Kill UI thread → audio uninterrupted
4. Repeat playback 100x → bit‑identical result

---

## 2.2.13 Definition of DONE (Part 2.2)

✅ No blocking in audio thread
✅ Deterministic mix order
✅ Silence on underrun
✅ Stable under multi‑track load

Until all are met → **DO NOT PROCEED TO PART 2.3**.

---

📌 **This document is normative.**
Deviation is considered a defect, not a design alternative.

<a id="part-2-2b"></a>

# PART 2.2 — Audio Graph, Mixer, Channel Architecture (Caspar-Style)

### 2.2.1 Prinsip Desain Audio Graph

Audio Engine rVisualautomation mengadopsi **pull-based audio graph** seperti CasparCG:

- **Master Audio Clock** sebagai sumber waktu tunggal
- Semua node audio dipanggil berdasarkan kebutuhan frame audio
- Tidak ada callback OS sebagai clock utama

```
[AudioClock]
     ↓
[MasterMixer]
 ┌────┼────────┐
 │    │        │
[BG] [Video] [Mic]
```

### 2.2.2 Tipe Channel Audio

Setiap channel direpresentasikan sebagai objek `AudioChannel`:

- `BackgroundChannel` — backsound / playlist
- `VideoAudioChannel` — audio dari video FFmpeg
- `LiveInputChannel` — mic / line-in
- `SystemChannel` — jingles / SFX

Setiap channel memiliki:

- Gain
- Pan
- Mute / Solo
- Peak meter
- RMS meter

### 2.2.3 Master Mixer Architecture

**MasterMixer** bertanggung jawab:

- Menggabungkan semua channel
- Menjaga sample-accurate sync
- Menyediakan output buffer ke device

```cpp
class MasterMixer {
public:
    void mix(float* out, int frames);
    void addChannel(AudioChannel* ch);
};
```

### 2.2.4 Mixing Strategy

- Format internal: **float32 planar**
- Sample rate: 48kHz (broadcast standard)
- Channel layout: stereo / 5.1 ready

Mixing flow:

1. Pull buffer dari setiap channel
2. Apply gain & pan
3. Sum ke master buffer
4. Apply limiter

### 2.2.5 DSP Processing Chain

DSP diproses **per-channel** dan **post-mix**:

Per-channel:

- HPF / LPF
- Compressor
- Noise Gate

Master:

- EQ
- Multiband Compressor
- Brickwall Limiter

### 2.2.6 Threading Model

- `AudioRenderThread`
- Priority: **time-critical**
- Lock-free ring buffer

Tidak ada mutex di render path.

### 2.2.7 Sink & Output

Output audio dapat diarahkan ke:

- WASAPI (Windows)
- ALSA / PulseAudio (Linux)
- SDI (future)
- Streaming encoder (AAC / Opus)

### 2.2.8 Sink Interface

```cpp
class AudioSink {
public:
    virtual void write(const float* buffer, int frames) = 0;
};
```

### 2.2.9 Sync dengan Video Engine

- Audio clock = master
- Video frame ditarik berdasarkan audio PTS
- Tidak ada resampling realtime

### 2.2.10 Debug & Monitoring

- Audio underrun detector
- Drift monitor
- Per-channel latency meter

### 2.2.11 Checklist Implementasi

- [ ] AudioClock
- [ ] AudioChannel base
- [ ] MasterMixer
- [ ] DSP chain
- [ ] AudioSink WASAPI
- [ ] Metering UI binding

---

PART 2.2 ini adalah **fondasi kualitas audio premium** setara CasparCG.

Siap lanjut ke **PART 2.3 — FFmpeg Audio Decode → AudioChannel Integration**.

---

<a id="part-2-3"></a>

# PART 2.3 — FFmpeg Audio Decode → AudioChannel Integration (Caspar-Style)

### 2.3.1 Prinsip Fundamental (WAJIB DIPATUHI)

1. **Audio decode = non-blocking** (background thread)
2. **AudioClock = satu-satunya referensi waktu**
3. **Semua audio diubah ke float32 planar internal format**
4. **PTS tidak dipercaya mentah** → dinormalisasi ke AudioClock timeline
5. **Tidak ada push ke device** → device melakukan pull

Ini meniru arsitektur CasparCG secara langsung.

---

### 2.3.2 Alur Data Lengkap

```
Media File
  ↓
FFmpeg Demuxer (avformat)
  ↓
FFmpeg Audio Decoder (avcodec)
  ↓ AVFrame (audio)
Sample Convert / Resample (libswresample)
  ↓ float32 planar
AudioChannel::pushSamples()
  ↓
AudioMixer
  ↓
AudioOutputDevice (pull-based)
```

---

### 2.3.3 Struktur Data Inti

#### AudioSampleBlock

```cpp
struct AudioSampleBlock {
    std::vector<float> samples;   // interleaved per-channel blocks internally split
    int channels;
    int sampleRate;
    int64_t pts;                  // in AudioClock ticks
};
```

> Semua audio **HARUS** dikonversi ke `float32`.

---

### 2.3.4 FFmpeg Audio Decode Thread

#### AudioDecodeWorker.h

```cpp
class AudioDecodeWorker {
public:
    void open(const std::string& path);
    void start();
    void stop();

private:
    void decodeLoop();

    AVFormatContext* fmt = nullptr;
    AVCodecContext* codec = nullptr;
    SwrContext* swr = nullptr;
};
```

#### Decode Loop (Konseptual)

```cpp
while (running) {
    av_read_frame(fmt, &pkt);

    if (pkt.stream_index != audioStreamIndex)
        continue;

    avcodec_send_packet(codec, &pkt);

    while (avcodec_receive_frame(codec, frame) == 0) {
        // Convert → float32
        swr_convert(...);

        AudioSampleBlock block;
        block.samples = convertedSamples;
        block.channels = channels;
        block.sampleRate = sampleRate;
        block.pts = normalizePTS(frame->pts);

        audioChannel.pushSamples(block);
    }
}
```

---

### 2.3.5 PTS Normalization (KRITIKAL)

PTS dari FFmpeg **tidak boleh langsung dipakai**.

#### Formula

```
audioClockPTS = (framePTS * timebase) * sampleRate
```

Atau:

```cpp
int64_t samples = av_rescale_q(frame->pts, timeBase,
                               AVRational{1, sampleRate});
```

> Semua audio berada di domain **sample count**, bukan milliseconds.

---

### 2.3.6 AudioChannel Buffering Strategy

- Ring buffer berbasis **sample count**
- Minimum buffer: 100–200 ms
- Hard limit untuk mencegah memory leak

```cpp
class AudioChannel {
public:
    void pushSamples(const AudioSampleBlock& block);
    int pull(float* out, int requestedSamples);
};
```

> `pull()` dipanggil oleh AudioMixer / Device.

---

### 2.3.7 Sinkronisasi dengan Video (Preview & Program)

- VideoEngine **menanyakan AudioClock**
- Frame video dipilih berdasarkan `audioClock.currentSample()`
- Tidak pernah sebaliknya

🎯 **Audio adalah master timeline absolut**.

---

### 2.3.8 Checklist Validasi (Wajib LULUS)

- [ ] Audio tetap sinkron setelah 2 jam playback
- [ ] Tidak ada glitch saat seek
- [ ] Tidak ada blocking di decode thread
- [ ] Audio latency < 50 ms
- [ ] Video mengikuti audio, bukan sebaliknya

---

### 2.3.9 Kesimpulan PART 2.3

Jika bagian ini benar:

- Audio engine kamu **setara CasparCG**
- Aplikasi masuk kelas **broadcast-grade**
- Siap scaling ke SDI / NDI / Streaming

---

**END OF PART 2.3**

<a id="part-2-4"></a>

# PART 2.4 — AUDIO OUTPUT DEVICE (CASPARCG-STYLE)

## Tujuan Part Ini

Part 2.4 mendefinisikan **lapisan terakhir Audio Engine**: bagaimana sample audio yang sudah di-mix, clocked, dan deterministic **keluar ke hardware** dengan cara:

- Real-time safe
- Deterministic
- Tidak merusak AudioClock
- Tidak pernah mem-block engine

Audio Output **BUKAN** bagian dari logika engine.
Audio Output hanyalah **consumer dari AudioClock**.

---

## Prinsip Mutlak (Broadcast Law)

1. ❗ AudioClock adalah MASTER
2. ❗ Output device tidak pernah mengatur timing
3. ❗ Output device boleh gagal tanpa menghentikan engine
4. ❗ Callback audio harus real-time safe

> Jika output device crash, engine tetap hidup.

---

## Arsitektur Tingkat Tinggi

```
[ AudioClock ]
      ↓ pull
[ AudioMixer ]
      ↓ AudioBlock
[ AudioOutputDevice ]
      ↓ samples
[ OS / Driver / DAC ]
```

### Arah Kontrol

- AudioClock → memanggil Output
- Output **tidak pernah** memanggil balik engine

---

## Interface Inti

### AudioOutputDevice (Abstract)

```cpp
class AudioOutputDevice {
public:
    virtual ~AudioOutputDevice() = default;

    virtual bool open(int sampleRate,
                      int channels,
                      int framesPerBlock) = 0;

    virtual void start() = 0;
    virtual void stop() = 0;

    // REAL-TIME callback
    virtual void render(float* out,
                        int frames,
                        double clockTime) noexcept = 0;
};
```

### Aturan Interface

- `render()` dipanggil oleh **AudioClock thread**
- Tidak boleh melempar exception
- Tidak boleh blocking
- Tidak boleh allocate memory

---

## Implementasi Nyata (Windows)

### Pilihan API (Caspar-Style)

| API                | Status           |
| ------------------ | ---------------- |
| WASAPI (Exclusive) | ✅ Utama         |
| ASIO               | Opsional         |
| DirectSound        | ❌ Tidak dipakai |

### WASAPI Exclusive — Kenapa

- Latency rendah
- Clock stabil
- Sample-accurate
- Digunakan CasparCG

---

## Callback Model

### Pull-Based (WAJIB)

```cpp
void WasapiDevice::render(float* out,
                          int frames,
                          double clockTime) noexcept
{
    audioMixer.pull(out, frames, clockTime);
}
```

### Yang TERJADI di callback

- Mixer mengisi buffer
- Jika data kurang → silence
- Jika overload → drop frame

### Yang DILARANG

- ❌ mutex
- ❌ malloc / new
- ❌ Qt signal
- ❌ logging

---

## Buffering Strategy

### Fixed Block Size

- Frames per block: **128 – 256**
- Sample rate: **engine global** (48kHz)

### Tidak Ada Dynamic Buffer

- No adaptive latency
- No drift correction

> Drift diselesaikan oleh **AudioClock**, bukan device

---

## Failure Handling (WAJIB)

### Filosofi

> Audio output **bukan single point of failure**

### Failure Mode & Respon

| Masalah          | Respon Engine        |
| ---------------- | -------------------- |
| Device dicabut   | Switch ke NullOutput |
| Underrun         | Inject silence       |
| Callback telat   | Drop block           |
| Sample-rate beda | Resample internal    |

---

## NullOutputDevice

Digunakan saat:

- Tidak ada hardware
- Device crash
- Mode testing

```cpp
class NullOutputDevice : public AudioOutputDevice {
public:
    void render(float*, int frames, double) noexcept override {
        // consume clock, discard audio
    }
};
```

NullOutput:

- Menjaga clock tetap jalan
- Engine tetap deterministic

---

## Latency Budget

| Komponen       | Target    |
| -------------- | --------- |
| Device buffer  | ≤ 10 ms   |
| Mixer → output | ≤ 1 block |
| Total latency  | < 25 ms   |

Latency **TIDAK** dipakai untuk sync video.

---

## Kenapa TIDAK Pakai BASS / PortAudio

Masalah fundamental:

- Hidden buffering
- Internal clock
- Thread tidak terkendali
- Tidak bisa diuji deterministik

> Broadcast engine **harus tahu** kapan sample keluar DAC

---

## Hard Rules (Enforced)

- ❌ Qt Multimedia
- ❌ Audio engine pihak ketiga
- ❌ Device-driven clock
- ❌ Blocking wait
- ❌ Memory allocation di callback

✅ AudioClock owns time

---

## Status PART 2.4

- Audio Output Layer: **FINAL**
- Deterministic: ✅
- Broadcast-safe: ✅
- CasparCG-aligned: ✅

Part ini **TERKUNCI**. Tidak boleh ditambah logika lain.

...

---

## PART 2.4.5 — Failure Modes & Broadcast‑Safe Behavior

### Design Principle

Audio output **must never** be a single point of failure. Device instability is common in broadcast environments (driver reset, USB glitch, sample‑rate renegotiation).

### Mandatory Rules

- Audio engine **continues running** even if output device fails
- Failure results in **silence injection**, not engine stop
- Recovery must be **automatic**, no UI intervention

### Failure Scenarios & Response

| Scenario                 | Engine Response                          |
| ------------------------ | ---------------------------------------- |
| Device unplugged         | Switch to NullOutput, keep clock running |
| Buffer underrun          | Inject silence frame, log once           |
| Sample‑rate mismatch     | Resample internally, never block         |
| Callback missed deadline | Drop audio block, continue               |

### NullOutput Device

A special sink used as fallback:

- Consumes audio blocks
- Discards samples
- Maintains timing callbacks

---

## PART 2.4.6 — Output Latency Budget

### Latency Target (Caspar‑Style)

- Device buffer: **≤ 10 ms**
- Mixer → device: **≤ 1 block**
- Total audio latency: **< 25 ms**

### Latency Is NOT Used For Sync

- Video follows AudioClock
- Latency is constant, predictable
- No dynamic latency compensation

---

## PART 2.4.7 — Why NOT BASS / PortAudio Abstraction

### Why CasparCG Avoids 3rd‑Party Audio Engines

- Hidden buffering
- Internal resampling
- Uncontrolled threads
- Clock hijacking

### Caspar Philosophy (Adopted)

> "We want to know exactly when a sample hits the DAC"

Your engine therefore:

- Owns the clock
- Owns the buffers
- Owns timing

---

## PART 2.4.8 — Hard Rules (Enforced)

- ❌ No Qt audio APIs
- ❌ No blocking in callback
- ❌ No mutex in callback
- ❌ No heap allocation
- ❌ No device‑driven clock

✅ Only pure sample consumption

---

## PART 2.4 FINAL STATUS

Audio Output Layer is now:

- Deterministic
- Recoverable
- Broadcast‑safe
- CasparCG‑grade

This layer is **LOCKED**. No further logic may be added here.

<a id="part-2-5"></a>

# PART 2.5 — AUDIO ENGINE PUBLIC API & CONTRACT (CASPARCG-STYLE)

Dokumen ini MENGUNCI kontrak resmi Audio Engine rVisualautomation.
Ini adalah batas keras antara Audio Engine (real-time core) dan dunia luar (VideoEngine, Transport, UI, Playlist).

Jika kontrak ini dilanggar → sistem TIDAK LAGI dianggap broadcast-grade.

---

## 1. FILOSOFI API (NON-NEGOTIABLE)

Audio Engine adalah:

- Real-time system
- Deterministic
- Single master clock

Audio Engine BUKAN:

- Media player
- UI-driven
- Event-driven

Konsekuensi:

- Audio Engine **tidak pernah** menunggu siapa pun
- Dunia luar hanya boleh **mengirim intent**, bukan perintah waktu

---

## 2. LAYER PEMANGGIL (WHO MAY CALL WHAT)

| Layer Pemanggil     | Boleh              | Dilarang       |
| ------------------- | ------------------ | -------------- |
| VideoEngine         | Submit frame PTS   | Mengatur waktu |
| TransportController | Play / Stop intent | Pause clock    |
| PlaylistController  | Schedule           | Direct play    |
| UI / QML            | Read-only state    | Call engine    |

Audio Engine hanya expose **API sempit dan kaku**.

---

## 3. AUDIO ENGINE STATE MODEL

```text
STOPPED → PRIMED → RUNNING → DRAINING → STOPPED
```

Penjelasan:

- STOPPED: engine idle
- PRIMED: graph siap, clock belum jalan
- RUNNING: audio clock aktif
- DRAINING: EOS flushing

Tidak ada PAUSE STATE.
Pause = gain = 0 (silence), clock tetap jalan.

---

## 4. PUBLIC API (HEADER CONTRACT)

```cpp
class AudioEngine {
public:
    // lifecycle
    void prepare();
    void start();
    void stop();

    // graph
    AudioNodeHandle createNode(AudioNodeDesc);
    void connect(AudioNodeHandle src, AudioNodeHandle dst);

    // playback
    void submitAudio(AudioNodeHandle node,
                     const AudioFrame& frame);

    // control
    void setMasterGain(float linear);

    // clock
    int64_t currentSampleTime() const;
    double currentTimeSeconds() const;
};
```

Tidak ada:

- seek()
- pause()
- blocking call

---

## 5. THREADING CONTRACT

| Method      | Thread         |
| ----------- | -------------- |
| submitAudio | Decode thread  |
| start/stop  | Control thread |
| render()    | Audio callback |

Rules:

- Audio callback **TIDAK BOLEH** mutex
- Audio callback **TIDAK BOLEH** malloc
- Audio callback **TIDAK BOLEH** Qt

---

## 6. CLOCK OWNERSHIP

AudioClock dimiliki penuh oleh Audio Engine.

Dunia luar hanya boleh:

- Read current time
- Align video frame

Video mengikuti audio.
Bukan sebaliknya.

---

## 7. ERROR & FAILURE CONTRACT

| Kondisi     | Respon            |
| ----------- | ----------------- |
| Underflow   | Inject silence    |
| Decode lag  | Drop frame        |
| Output lost | Switch NullDevice |
| Graph error | Continue clock    |

Audio Engine **tidak pernah throw exception**.

---

## 8. DATA OWNERSHIP

- AudioFrame ownership berpindah ke engine saat submit
- Engine bebas drop
- Caller tidak boleh reuse buffer

---

## 9. VALIDATION CHECKLIST (TRAE AI MUST PASS)

- [ ] Audio tetap jalan tanpa video
- [ ] Clock tidak berhenti saat mute
- [ ] UI freeze tidak mempengaruhi audio
- [ ] Device unplug tidak crash

Jika satu gagal → implementasi DITOLAK.

---

## 10. STATUS

PART 2.5 adalah KONTRAK FINAL.
Setelah ini:

- Implementasi boleh berjalan paralel
- API tidak boleh berubah tanpa breaking version

NEXT:
PART 2.6 — Broadcast Stress Test & Certification

<a id="part-2-6"></a>

# PART 2.6 — Audio Engine Stress Test, Failure Matrix & Certification Rules

> **Status:** FINAL — NON‑NEGOTIABLE
> **Audience:** Core Engine Developer, QA, Technical Director
> **Scope:** Audio Engine rVisualautomation (CasparCG‑Style)

Dokumen ini mendefinisikan **uji ketahanan, skenario kegagalan, dan aturan sertifikasi** untuk memastikan Audio Engine rVisualautomation **layak siaran (broadcast‑grade)**.

Jika satu saja poin di dokumen ini gagal → **ENGINE DINYATAKAN TIDAK SIAP ON‑AIR**.

---

## 2.6.1 Prinsip Utama Sertifikasi

Audio Engine **bukan sekadar modul software**, melainkan **mesin siaran**.

Maka:

1. **Audio tidak boleh berhenti kecuali diperintah eksplisit**
2. **Tidak ada crash yang dibenarkan saat audio aktif**
3. **Kesalahan sistem lain TIDAK BOLEH mempengaruhi audio**
4. **Perilaku harus deterministik dan dapat direproduksi**

Semua pengujian di bawah ini dilakukan **tanpa UI logic dependency**.

---

## 2.6.2 Mandatory 24‑Hour Soak Test (WAJIB)

### Tujuan

Membuktikan bahwa Audio Engine:

- Tidak memory leak
- Tidak clock drift
- Tidak mengalami jitter atau glitch
- Tidak degradasi performa

### Setup

- Sample rate: **48.000 Hz (locked)**
- Output: WASAPI Exclusive / ASIO
- Media: 20–50 file audio/video acak
- Loop mode aktif

### Skenario

| Test                | Aksi                      | Durasi |
| ------------------- | ------------------------- | ------ |
| Continuous playback | Playlist loop nonstop     | 24 jam |
| Random order        | Shuffle playlist          | 24 jam |
| Silence insertion   | Track kosong tiap 5 menit | 24 jam |

### Kriteria LULUS

- Audio **tidak pernah berhenti**
- `clockSeconds()` **monotonic naik**
- Tidak ada gap > 1 sample
- CPU audio thread stabil

### Kondisi GAGAL

- Audio restart
- Clock lompat mundur
- Click / pop terdengar

---

## 2.6.3 Audio Immortality Test (TEST PALING KRITIS)

### Skenario

1. Jalankan playback audio
2. **Kill paksa**:
   - Video Engine
   - Preview Engine
   - UI Thread

3. Biarkan Audio Engine berjalan **10–30 menit**

### Ekspektasi

- Audio tetap berjalan
- Output device tetap aktif
- Clock tetap akurat

### FAIL jika:

- Audio berhenti
- Audio reset
- Callback terputus

📌 **Jika test ini gagal → ENGINE DITOLAK**

---

## 2.6.4 Decode Overload & Buffer Underrun Test

### Tujuan

Menguji isolasi antara decode dan render audio.

### Skenario

- Decode FFmpeg diperlambat artifisial
- Disk I/O ditahan
- File rusak dimuat

### Ekspektasi

| Kondisi       | Perilaku Audio         |
| ------------- | ---------------------- |
| Decode lambat | Audio lanjut (silence) |
| File rusak    | Track diskip           |
| Buffer kosong | Silence, NO STOP       |

❌ **Audio tidak boleh menunggu decode**

---

## 2.6.5 Output Device Failure Test

### Skenario

- Cabut audio interface saat playback
- Disable device di OS

### Ekspektasi

1. Audio Engine mendeteksi error
2. Clock **tetap jalan**
3. Output masuk mode RECOVERY
4. Reconnect device → audio lanjut

### FAIL jika:

- Engine crash
- Clock reset

---

## 2.6.6 Thread Safety & Realtime Rule Verification

### Audit Checklist (Audio Thread)

❌ DILARANG:

- `malloc / new`
- `std::vector::push_back`
- Logging
- Mutex / lock
- Qt call
- Exception

### Cara Verifikasi

- Instrumentasi build `AUDIO_RT_CHECK`
- Assert runtime

Jika satu violation terjadi → **ENGINE INVALID**

---

## 2.6.7 Failure Behavior Matrix (FINAL)

| Failure Event | Audio         | Clock | Video  | UI   |
| ------------- | ------------- | ----- | ------ | ---- |
| Video crash   | RUN           | RUN   | DEAD   | OK   |
| UI freeze     | RUN           | RUN   | RUN    | DEAD |
| GPU lost      | RUN           | RUN   | BLACK  | WARN |
| Decode stall  | RUN (silence) | RUN   | FREEZE | WARN |
| Device unplug | RUN (recover) | RUN   | RUN    | WARN |

Audio **selalu RUN**.

---

## 2.6.8 Deterministic Replay Test

### Skenario

- Play media A 100x
- Catat:
  - Start sample
  - End sample
  - Duration

### Syarat LULUS

- Nilai **identik 100%**
- Tidak tergantung FPS / UI

---

## 2.6.9 Certification Checklist (ENGINE‑LEVEL)

Engine dianggap **Broadcast‑Certified** jika:

- [ ] 24h soak test PASS
- [ ] Audio immortality PASS
- [ ] Decode failure isolated
- [ ] Output recovery PASS
- [ ] No RT violation
- [ ] Deterministic verified

Jika satu item FAIL → **TIDAK BOLEH RELEASE**

---

## 2.6.10 Release Gate (FINAL LOCK)

🚫 **DILARANG:**

- Menambah fitur baru
- Mengubah API Audio Engine
- Mengintegrasikan UI logic

Sebelum semua test di atas **PASS 100%**.

---

## FINAL STATEMENT

Audio Engine rVisualautomation **dianggap layak siaran** hanya jika:

> Audio dapat berjalan sendiri, selamanya, tanpa peduli apa yang terjadi pada sistem lain.

Ini bukan standar aplikasi multimedia.

Ini standar **MESIN SIARAN**.

🟢 **STATUS: FINAL — CERTIFICATION READY**

<a id="part-3"></a>

# PART 3 — VIDEO ENGINE (CASPAR-STYLE)

> **Status:** FINAL / NON-NEGOTIABLE
> **Audience:** Core Engine Developers, Video Pipeline Architects
> **Purpose:** Mendefinisikan Video Engine rVisualautomation yang sepenuhnya mengadopsi filosofi CasparCG: _audio-driven, frame-accurate, non-blocking, broadcast-safe_.

---

## 3.1 Fundamental Philosophy (WAJIB)

Video Engine **BUKAN player**.
Video Engine adalah **frame renderer** yang _menjawab pertanyaan waktu_:

> “Pada detik audio ke-T, frame apa yang harus ditampilkan?”

### Non-Negotiable Rules

1. **Video is SLAVE**
   - Tidak punya clock sendiri
   - Tidak boleh menentukan waktu

2. **Audio is ABSOLUTE MASTER**
   - Semua render berbasis `audio_clock_seconds`

3. **Video may drop frames**
   - Audio tidak pernah menunggu

4. **No blocking, no waiting**
   - Render loop HARUS non-blocking

Jika satu aturan dilanggar → **engine TIDAK broadcast-grade**.

---

## 3.2 CasparCG Comparison Mapping

| CasparCG Concept | rVisualautomation Equivalent  |
| ---------------- | ----------------------------- |
| Channel          | Program Video Engine Instance |
| Producer         | VideoFrameScheduler           |
| Consumer         | OpenGL Render Target          |
| Frame            | GPU Texture (RGBA / NV12)     |
| Audio Clock      | AudioEngine::clockSeconds()   |

📌 Kita meniru **arsitektur**, bukan sekadar API.

---

## 3.3 High-Level Architecture

```
Media File
   ↓
FFmpeg Decode Thread
   ↓ AVFrame (YUV/NV12)
Color Convert / Upload
   ↓
GPU Frame Queue (PTS-indexed)
   ↓
Render Scheduler (audio-time driven)
   ↓
OpenGL Draw Call
```

Semua komponen **punya tanggung jawab tunggal**.

---

## 3.4 Thread Model (STRICT)

| Thread        | Tanggung Jawab                    | Boleh Block |
| ------------- | --------------------------------- | ----------- |
| Decode Thread | FFmpeg decode                     | ✅ YES      |
| Upload Thread | AVFrame → GPU Texture             | ⚠️ LIMITED  |
| Render Thread | Draw frame berdasarkan audio time | ❌ NO       |
| UI Thread     | Display state                     | ❌ NO       |

### Larangan Keras

- Render thread memanggil FFmpeg
- Render thread melakukan disk I/O
- Render thread sleep / wait

---

## 3.5 Decode Layer (FFmpeg)

### Tanggung Jawab

- `av_read_frame`
- `avcodec_send_packet`
- `avcodec_receive_frame`

### Output

- `AVFrame*` dengan:
  - PTS valid
  - Format YUV420 / NV12

### Rules

- Decode **lebih cepat dari realtime**
- Jika decode lambat → frame drop (di video, bukan audio)

---

## 3.6 Frame Time Mapping (CORE LOGIC)

### Formula WAKTU MUTLAK

```cpp
int64_t frameIndex = floor(audioTimeSeconds * fps);
```

Atau berbasis PTS:

```cpp
double frameTime = framePTS / timebase;
if (frameTime <= audioTime) render(frame);
```

📌 **AudioTime adalah satu-satunya input waktu**.

---

## 3.7 Frame Queue Design (CRITICAL)

### Properties

- Lock-free / minimal-lock
- Indexed by PTS or frameIndex
- Finite size (misal 2–5 detik buffer)

### Overflow Strategy

- DROP frame tertua
- Tidak pernah block decode thread

📌 Ini kunci agar video **tidak membunuh audio**.

---

## 3.8 Render Scheduler (Caspar-Style)

```cpp
void VideoEngine::renderAt(double audioTime) {
    Frame f = frameQueue.getClosest(audioTime);
    if (!f.valid) {
        renderFallback(); // black / last frame
        return;
    }
    draw(f.texture);
}
```

### Rules

- Tidak boleh `sleep()`
- Tidak boleh `wait()`
- Tidak boleh retry blocking

---

## 3.9 OpenGL Rendering Rules

### Allowed

- Persistent GL context
- Pre-allocated textures
- Double / Triple buffering

### Forbidden

- Creating GL context per frame
- glFinish() di render loop
- Upload texture synchronous di render

📌 Semua upload berat harus **di luar render critical path**.

---

## 3.10 Failure Behavior (MANDATORY)

| Failure Event       | Expected Result         |
| ------------------- | ----------------------- |
| Decode stall        | Video freeze, audio RUN |
| GPU reset           | Black frame, audio RUN  |
| Corrupt video file  | Skip video, audio RUN   |
| Render thread crash | Restart render only     |

❌ Audio STOP = FAIL TOTAL.

---

## 3.11 Preview vs Program Isolation

| Aspect       | Program Engine | Preview Engine |
| ------------ | -------------- | -------------- |
| Clock Source | AudioEngine    | Internal       |
| Fail impact  | NONE           | Local only     |
| Purpose      | ON AIR         | Cue / Inspect  |

📌 Preview **boleh jelek**, Program **HARUS abadi**.

---

## 3.12 Migration Strategy (GStreamer → FFmpeg)

### Phase A — Parallel Engine

- FFmpeg VideoEngine berjalan paralel
- Output offscreen

### Phase B — Shadow Compare

- Bandingkan durasi, drift, frame accuracy

### Phase C — Program Switch

- Program = FFmpeg
- Preview = GStreamer

### Phase D — Cleanup

- Remove GStreamer dari Program path

---

## 3.13 Definition of DONE (Video Engine)

✅ Video Engine dianggap **broadcast-ready** jika:

- Audio tidak pernah menunggu video
- Frame drop tidak mempengaruhi audio
- Video bisa crash tanpa audio stop
- Render deterministic berbasis audio clock

Jika belum → **DILARANG lanjut fitur lain**.

---

## 3.14 Final Verdict

Dengan arsitektur ini:

- rVisualautomation **setara CasparCG** secara filosofi
- Video freeze **tidak lagi fatal**
- Root cause freeze (blocking pipeline) **hilang secara desain**

📌 Ini bukan optimasi — ini **rekonstruksi arsitektur broadcast**.

<a id="part-4"></a>

# PART 4 — Transport Controller & Master Orchestration (Audio‑Driven)

## Status

**FINAL / BROADCAST‑GRADE / EXECUTION DOCUMENT**
Dokumen ini mendefinisikan _otak pusat_ rVisualautomation. Semua engine (Audio, Video, Graphics, Automation) **TIDAK BOLEH** saling mengontrol langsung. **Satu‑satunya sumber kebenaran waktu = Audio Engine Clock.**

Dokumen ini **wajib dipatuhi** oleh traeAI saat implementasi.

---

## 4.1 Filosofi Inti (Caspar‑Style Orchestration)

Prinsip absolut:

1. **Audio is Immortal**
   - Audio tidak pernah berhenti kecuali user menekan STOP.
   - Semua engine lain boleh restart tanpa memengaruhi audio.

2. **TransportController (TC) = Konduktor, BUKAN Clock**
   - TC tidak menghitung waktu.
   - TC hanya _membaca_ waktu dari Audio Engine.

3. **No Cross‑Engine Coupling**
   - Video tidak tahu playlist.
   - Playlist tidak tahu OpenGL.
   - Semua komunikasi melalui TC.

4. **Deterministic Broadcast**
   - Keputusan yang sama → hasil yang sama.
   - Tidak ada logic berbasis sleep(), delay(), atau timer UI.

---

## 4.2 Posisi TransportController dalam Sistem

```
[ Audio Engine (MASTER CLOCK) ]
              │ audioTimeSeconds()
              ▼
      [ TransportController ]
        │        │        │
        ▼        ▼        ▼
 [ Video ]  [ Graphics ]  [ Automation ]
```

TransportController **tidak pernah**:

- Decode media
- Render frame
- Mix audio

TransportController **hanya**:

- Membaca waktu audio
- Menentukan state global
- Mengirim perintah deterministik

---

## 4.3 State Machine TransportController

### Global Transport States

| State   | Makna Broadcast              |
| ------- | ---------------------------- |
| STOPPED | Engine idle total            |
| LOADING | Prepare media, no output     |
| READY   | Media siap, belum play       |
| PLAYING | ON AIR                       |
| PAUSED  | Freeze time (audio paused)   |
| SEEKING | Jump time deterministik      |
| ERROR   | Non‑fatal, audio tetap hidup |

⚠️ **STOPPED dan ERROR tidak boleh mematikan Audio Device kecuali fatal hardware error.**

---

## 4.4 Time Authority Contract

TransportController **WAJIB** menggunakan kontrak berikut:

```
AudioTime = audioEngine.getTimeSeconds();
```

Larangan mutlak:

- ❌ std::chrono sebagai master
- ❌ QTimer untuk sync
- ❌ sleep_for untuk pacing

Semua engine lain menerima:

```
EngineTime = TransportController::currentTime();
```

Dimana `currentTime()` = passthrough AudioTime.

---

## 4.5 Command Flow (Play Example)

### Saat User Menekan PLAY

1. UI → TC: requestPlay()
2. TC:
   - reset internal state
   - set state = PLAYING

3. TC → AudioEngine: start()
4. TC loop:
   - read audioTime
   - evaluate automation
   - issue video frame requests

⚠️ Video **tidak pernah** dipanggil start(). Video hanya merespons time.

---

## 4.6 Frame Orchestration Logic

TransportController menjalankan loop deterministik:

```
while (state == PLAYING) {
  t = audioEngine.getTimeSeconds();

  videoEngine.presentFrameAt(t);
  graphicsEngine.renderAt(t);
  automationEngine.tick(t);
}
```

Catatan:

- Tidak ada blocking call
- Tidak ada retry logic di TC
- Engine harus idempotent

---

## 4.7 Error Isolation Policy

| Komponen Gagal    | Dampak        | Tindakan TC |
| ----------------- | ------------- | ----------- |
| Video Decode      | Frame drop    | Continue    |
| OpenGL Crash      | Video restart | Continue    |
| Graphics Bug      | Layer off     | Continue    |
| Automation Error  | Skip cue      | Continue    |
| Audio Device Lost | **FATAL**     | STOP        |

Audio failure = satu‑satunya kondisi fatal.

---

## 4.8 Preview vs Program Handling

TransportController mengelola **dua timeline independen**:

- PROGRAM (ON AIR)
- PREVIEW (OFF AIR)

Aturan:

- Preview boleh pause / seek
- Program **tidak pernah pause otomatis**
- Kedua timeline tetap membaca audio clock yang sama

---

## 4.9 Threading Rules

TransportController:

- Single logical thread
- Real‑time priority (di bawah audio)
- Tidak boleh lock mutex > 1 ms

Engine:

- Bebas multithread
- Tidak boleh memanggil TC dari thread lain

---

## 4.10 C++ Skeleton Interface (Kontrak)

```cpp
class TransportController {
public:
    void play();
    void stop();
    void pause();
    void seek(double seconds);

    void tick(); // dipanggil high‑frequency

    double currentTime() const;

private:
    AudioEngine* audio;
    VideoEngine* video;
    GraphicsEngine* graphics;
    AutomationEngine* automation;

    TransportState state;
};
```

Implementasi **tidak boleh** menyimpan waktu sendiri.

---

## 4.11 Definition of DONE (PART 4)

PART 4 dianggap selesai jika:

- Audio tetap jalan saat video crash
- Tidak ada timer selain audio
- Seek menghasilkan output deterministik
- 24 jam play tanpa drift
- Engine restart tanpa STOP

Jika semua terpenuhi → **Broadcast‑Certified**.

---

## NEXT PART

➡️ **PART 5 — Playlist, Scheduler & Deterministic Automation (Broadcast Logic)**

Ketik: **“Lanjut PART 5”**

<a id="part-5"></a>

# PART 5 — Playlist, Scheduler & Deterministic Automation (Broadcast-Grade)

Dokumen ini mendefinisikan **sistem automasi siaran deterministik** untuk rVisualautomation, setara (dan kompatibel secara filosofi) dengan sistem broadcast profesional.

Fokus utama PART 5:

- Playlist engine **bukan sekadar queue**
- Mendukung **radio feel + TV discipline**
- Aman untuk **24/7 unattended broadcast**
- 100% sinkron dengan **Audio Master Clock (PART 2)**

---

## 5.1 Prinsip Dasar Automasi Broadcast Profesional

Automasi broadcast **bukan event-based**, tetapi **time-authoritative**.

### Prinsip Mutlak

- ⏱️ **Waktu audio = kebenaran tunggal**
- Video, grafis, dan UI **mengikuti audio**, bukan sebaliknya
- Tidak ada "best effort timing"

> Jika audio meleset → sistem gagal broadcast

---

## 5.2 Model Playlist (Bukan Queue)

Playlist direpresentasikan sebagai **timeline deterministik**, bukan FIFO queue.

### Struktur PlaylistItem

```
PlaylistItem
 ├─ id
 ├─ type (MEDIA | LIVE | GRAPHIC | COMMAND)
 ├─ source_uri
 ├─ planned_start_time (audio time)
 ├─ planned_duration
 ├─ hard_out_time (opsional)
 ├─ transition
 ├─ audio_profile
 ├─ video_profile
 └─ safety_flags
```

### Jenis Item

| Type    | Fungsi                        |
| ------- | ----------------------------- |
| MEDIA   | File video/audio              |
| LIVE    | Input live (mic, SDI, stream) |
| GRAPHIC | Lower third, bumper           |
| COMMAND | Automation command            |

---

## 5.3 Scheduler Engine

Scheduler bertugas **mengunci waktu**, bukan mengeksekusi media.

### Scheduler Responsibilities

- Menghitung start time absolut
- Menghitung overlap & gap
- Menentukan auto-next atau wait
- Menjaga hard-time event (jingle jam, ad break)

### Mode Scheduler

| Mode      | Deskripsi             |
| --------- | --------------------- |
| HARD_TIME | Tidak boleh meleset   |
| SOFT_TIME | Bisa bergeser         |
| FOLLOW    | Ikuti item sebelumnya |

---

## 5.4 Cue & Transition Logic

### Cue Types

- START
- END
- FADE_OUT
- CUT
- OVERLAP

### Transition Definition

```
Transition
 ├─ type (CUT | MIX | DIP)
 ├─ duration_ms
 ├─ audio_curve
 └─ video_curve
```

Transition dieksekusi **berdasarkan audio clock**, bukan UI timer.

---

## 5.5 Auto-Next Deterministic Logic

Auto-next **tidak dipicu oleh EOS video**, tapi oleh:

- Planned duration tercapai
- Audio clock mencapai target

### Pseudocode

```
if audioClock >= item.planned_end_time:
    scheduler.prepare(nextItem)
    transport.crossfade()
```

---

## 5.6 Error Containment & Safety

Broadcast system **tidak boleh berhenti**.

### Safety Rules

- Jika video gagal → audio tetap jalan
- Jika media corrupt → fallback clip
- Jika engine overload → drop video, bukan audio

### Fallback Strategy

```
PRIMARY → SECONDARY → EMERGENCY LOOP
```

---

## 5.7 Live Assist Mode (Operator-Friendly)

Playlist engine mendukung **manual override tanpa merusak timeline**.

### Operator Actions

- Skip item
- Extend current item
- Insert emergency clip

Semua override **non-destructive** terhadap scheduler.

---

## 5.8 Integration Contract

Playlist & Scheduler **tidak boleh langsung mengontrol engine**.

### Kontrak

- Scheduler → TransportController
- Transport → AudioEngine (master)
- Transport → VideoEngine (slave)

Tidak ada UI → Engine langsung.

---

## 5.9 Deterministic Guarantee

Jika input sama + playlist sama → output **harus identik**.

Digunakan untuk:

- Audit siaran
- Legal logging
- Post-broadcast analysis

---

## 5.10 Output untuk PART 6

PART 5 menghasilkan:

- Playlist JSON schema
- Scheduler runtime rules
- Transport command contract

➡️ PART 6 akan fokus ke **UI Control Surface & Operator Workflow**

<a id="part-6"></a>

# PART 6 — UI Control Surface & Operator Workflow (Broadcast Console)

SECTION 6.1 — PHILOSOPHY: UI IS A CONSOLE, NOT AN APP

- UI berfungsi sebagai control surface, bukan logic holder
- Tidak ada business logic di QML
- Semua tombol = command ke Controller
- Semua indikator = state dari Engine
- UI boleh crash, Engine TIDAK boleh mati

Golden Rule:
"If QML freezes, audio must stay ON AIR."

---

SECTION 6.2 — OPERATOR MODES

6.2.1 Operator Roles

- ON-AIR Operator (Live control)
- Producer (Prepare rundown)
- Engineer (Diagnostics only)

UI Mode switching:

- Does NOT affect engine state
- Only affects visible controls

---

SECTION 6.3 — PROGRAM vs PREVIEW DISCIPLINE

Strict separation:

- PROGRAM bus: locked when ON AIR
- PREVIEW bus: always safe

Rules:

- No drag-drop directly to PROGRAM
- PROGRAM only accepts TAKE / CUT / AUTO
- PREVIEW accepts scrub, seek, loop

---

SECTION 6.4 — TRANSPORT CONTROLS (SAFE)

Mandatory controls:

- TAKE (Preview → Program)
- CUT (Immediate switch)
- AUTO (Clock-based switch)
- HOLD (Freeze timeline, audio continues)
- PANIC (Hard mute + black frame)

Design constraints:

- TAKE requires confirmation if ON AIR
- PANIC always available (hardware-key ready)

---

SECTION 6.5 — VISUAL FEEDBACK (BROADCAST GRADE)

Required indicators:

- ON AIR (Red, hardware style)
- Audio Level (Peak + RMS)
- Clock (Audio master time)
- Next Event Countdown
- Dropped Video Frames counter

Forbidden:

- Animated UI blocking render thread
- Any polling >10Hz from QML

---

SECTION 6.6 — INPUT DEVICES & HARDWARE

Supported control surfaces:

- Keyboard shortcuts (deterministic)
- MIDI controllers
- StreamDeck
- GPIO (future)

Rule:

- Hardware input → Controller → Engine
- Never hardware → QML logic

---

SECTION 6.7 — FAILURE MODES & DEGRADED UI

If UI freezes:

- AudioEngine continues
- VideoEngine continues
- Watchdog logs UI stall

If Engine degrades:

- UI shows ALERT
- Operator allowed PANIC only

---

SECTION 6.8 — QT / QML IMPLEMENTATION RULES

Allowed in QML:

- Property binding
- Signal display
- Simple animations (opacity only)

Forbidden in QML:

- Thread creation
- Timers controlling engine
- Media playback
- Blocking calls

---

SECTION 6.9 — STATE FLOW (ONE WAY)

Engine → Controller → UI
UI → Command → Controller → Engine

No back-channel
No polling abuse

---

SECTION 6.10 — TEST SCENARIOS (MANDATORY)

- UI crash while ON AIR → audio must continue
- Rapid TAKE spam → no duplicate events
- High CPU load → video drops, audio stable
- Operator error → engine rejects unsafe command

---

END OF PART 6

Status: FINAL / BROADCAST CONSOLE READY

<a id="part-7"></a>

# PART 7 — FULL C++ SKELETON (Qt 6, Caspar-Style Engine)

Dokumen ini adalah **kerangka C++ FINAL** untuk rVisualautomation.

Tujuan PART 7:

- Memberikan **struktur project siap compile**
- Menjadi **kontrak keras** antara arsitektur (PART 1–6) dan implementasi kode
- Menjadi **input langsung untuk traeAI** tanpa interpretasi bebas

---

## 7.1 Prinsip Desain (WAJIB)

1. **Engine > UI**
   Engine **tidak pernah** bergantung pada QML/UI

2. **Audio Clock = Master Clock**
   Semua subsistem sync ke AudioEngineClock

3. **No GStreamer, No BASS**
   FFmpeg + Custom Engine ONLY

4. **Deterministic Threading**
   Tidak ada logic realtime di UI thread

---

## 7.2 Struktur Folder FINAL

```
rVisualautomation/
├─ CMakeLists.txt
├─ main.cpp
│
├─ core/
│  ├─ clock/
│  │  ├─ AudioClock.h
│  │  └─ AudioClock.cpp
│  │
│  ├─ audio/
│  │  ├─ AudioEngine.h
│  │  ├─ AudioEngine.cpp
│  │  ├─ AudioMixer.h
│  │  ├─ AudioMixer.cpp
│  │  ├─ AudioBus.h
│  │  └─ AudioBus.cpp
│  │
│  ├─ video/
│  │  ├─ VideoEngine.h
│  │  ├─ VideoEngine.cpp
│  │  ├─ VideoDecoder.h
│  │  ├─ VideoDecoder.cpp
│  │  ├─ VideoRenderer.h
│  │  └─ VideoRenderer.cpp
│  │
│  ├─ transport/
│  │  ├─ TransportController.h
│  │  └─ TransportController.cpp
│  │
│  ├─ playlist/
│  │  ├─ PlaylistController.h
│  │  └─ PlaylistController.cpp
│  │
│  └─ engine/
│     ├─ EngineFacade.h
│     └─ EngineFacade.cpp
│
├─ ui/
│  ├─ qml/
│  └─ UiBridge.h
│
└─ thirdparty/
   ├─ ffmpeg/
   └─ glad/
```

---

## 7.3 main.cpp (ENTRY POINT)

```cpp
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include "core/engine/EngineFacade.h"

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);

    EngineFacade engine;
    engine.initialize();

    QQmlApplicationEngine qml;
    qml.rootContext()->setContextProperty("Engine", &engine);
    qml.load(QUrl("qrc:/ui/qml/Main.qml"));

    return app.exec();
}
```

---

## 7.4 EngineFacade (SATU-SATUNYA ENTRY UI)

```cpp
class EngineFacade : public QObject
{
    Q_OBJECT
public:
    explicit EngineFacade(QObject* parent = nullptr);

    Q_INVOKABLE void load(const QString& file);
    Q_INVOKABLE void play();
    Q_INVOKABLE void stop();

private:
    AudioEngine m_audio;
    VideoEngine m_video;
    TransportController m_transport;
};
```

📌 UI **tidak pernah** memanggil engine lain secara langsung.

---

## 7.5 AudioClock (MASTER CLOCK)

```cpp
class AudioClock
{
public:
    void start();
    void stop();
    int64_t nowSamples() const;
    double nowSeconds() const;
};
```

- Presisi sample-based
- Tidak tergantung OS timer

---

## 7.6 AudioEngine (CASPAR-STYLE)

```cpp
class AudioEngine
{
public:
    void initialize(AudioClock* clock);
    void load(const QString& file);
    void play();
    void stop();

    AudioMixer* mixer();
};
```

Tanggung jawab:

- Decode FFmpeg audio
- Mixing internal
- Output realtime

---

## 7.7 VideoEngine

```cpp
class VideoEngine
{
public:
    void initialize(AudioClock* masterClock);
    void load(const QString& file);
    void play();
    void stop();
};
```

📌 Video **tidak punya clock sendiri**

---

## 7.8 TransportController

```cpp
class TransportController
{
public:
    void play();
    void stop();
};
```

- Mengorkestrasi Audio + Video
- Tidak melakukan render

---

## 7.9 Thread Model (FIXED)

| Thread              | Fungsi                |
| ------------------- | --------------------- |
| Audio Thread        | Decode + Mix + Output |
| Video Decode Thread | FFmpeg decode         |
| Video Render Thread | OpenGL GPU            |
| UI Thread           | QML only              |

---

## 7.10 Status PART 7

✔ Skeleton compile-ready
✔ Struktur produksi
✔ Cocok untuk traeAI
✔ Tidak ada dependency eksperimental

---

➡️ PART 7 **SELESAI DAN FINAL**

Selanjutnya:

- PART 8 — traeAI EXECUTION PROMPT
- PART 9 — Broadcast Certification & Burn-in

<a id="part-8"></a>

# PART 8 — traeAI Execution Prompt (STRICT MODE)

> **Status:** FINAL / LOCKED
> **Audience:** traeAI, Lead Engineer (Supervisor)
> **Purpose:** Menjadi _single executable instruction_ untuk traeAI dalam membangun rVisualautomation **tanpa interpretasi bebas**.
>
> ⚠️ **Dokumen ini bersifat absolut.** Jika terjadi konflik antara logika traeAI dan dokumen ini, **dokumen ini MENANG**.

---

## 8.0 EXECUTION PHILOSOPHY (WAJIB DIPATUHI)

traeAI **BUKAN** co-architect.
traeAI **BUKAN** designer.
traeAI **ADALAH EKSEKUTOR TEKNIS**.

### Prinsip Eksekusi

1. **NO IMPROVISATION**
   - Jangan menambah fitur
   - Jangan menyederhanakan arsitektur
   - Jangan mengganti teknologi

2. **ENGINE FIRST**
   - AudioEngine → DONE sebelum fitur lain
   - VideoEngine → DONE sebelum UI polish

3. **FAIL FAST, FIX PROPERLY**
   - Jika satu test gagal → STOP
   - Jangan lanjut ke part berikutnya

4. **BROADCAST MENTALITY**
   - Stabilitas > performa
   - Determinisme > fleksibilitas

---

## 8.1 GLOBAL HARD RULES (NON-NEGOTIABLE)

### ❌ FORBIDDEN

- GStreamer sebagai Program Output
- BASS / Qt Multimedia / PortAudio
- QTimer / QElapsedTimer untuk playback
- Video-driven clock
- Mutex di audio callback
- Allocation di audio thread
- Sinkronisasi via FPS

### ✅ MANDATORY

- FFmpeg (decode audio + video)
- Custom Audio Engine (float32)
- Audio = Master Clock
- Lock-free ring buffer
- OpenGL renderer
- Qt hanya sebagai UI shell

---

## 8.2 ORDER OF IMPLEMENTATION (WAJIB URUT)

traeAI **HARUS** mengikuti urutan ini. Tidak boleh lompat.

### STEP 1 — Project Skeleton

**Deliverable:**

- CMakeLists.txt build sukses
- Qt app launch (blank window)

**Files:**

```
/CMakeLists.txt
/src/main.cpp
/src/AppContext.h
```

❌ Jika build gagal → STOP

---

### STEP 2 — AudioEngine Core (CRITICAL)

**Goal:** Audio bisa play WAV 24 jam nonstop.

**Implement:**

- AudioEngine
- AudioClock (samplesRendered)
- WASAPI Exclusive output

**Validation Test:**

- Loop audio 24 jam
- Kill UI → audio tetap jalan

❌ Jika audio stop → STOP

---

### STEP 3 — FFmpeg Audio Decode Layer

**Goal:** Decode file audio → AudioEngine buffer

**Rules:**

- Decode thread boleh block
- Audio thread tidak boleh tahu FFmpeg

**Validation:**

- Multiple format decode
- Sample rate unify

---

### STEP 4 — TransportController

**Goal:** Single source of truth

**Rules:**

- Tidak punya clock sendiri
- Hanya membaca AudioClock

**Validation:**

- clockSeconds() monotonic

---

### STEP 5 — VideoEngineFFmpeg (Caspar-Style)

**Goal:** Render frame mengikuti audio clock

**Rules:**

- Tidak ada sleep
- Drop frame diperbolehkan

**Validation:**

- Kill VideoEngine → audio aman

---

### STEP 6 — Playlist & Automation Core

**Goal:** Deterministic playout

**Rules:**

- Semua durasi berbasis sample

---

### STEP 7 — UI Binding (LAST)

**Goal:** UI sebagai observer

**Rules:**

- UI tidak mempengaruhi engine timing

---

## 8.3 FILE CREATION POLICY

traeAI **WAJIB**:

- Membuat file satu per satu
- Menjelaskan fungsi file
- Tidak membuat mega-file

### Contoh Benar

- AudioEngine.h / .cpp
- AudioMixer.h / .cpp

### Contoh Salah

- engine.cpp (isi semua)

---

## 8.4 TEST GATE (HARUS LULUS)

| Gate | Test           | Expected       |
| ---- | -------------- | -------------- |
| G1   | Audio 10 menit | No glitch      |
| G2   | Kill UI        | Audio RUN      |
| G3   | Kill Video     | Audio RUN      |
| G4   | Reload media   | Clock reset OK |

Jika satu gagal → **REJECT BUILD**

---

## 8.5 LOGGING RULE

- Audio thread: NO LOG
- Decode thread: OK
- UI thread: OK

Logging hanya untuk diagnosis.

---

## 8.6 traeAI RESPONSE FORMAT (WAJIB)

Setiap respon traeAI HARUS:

1. Menyebutkan STEP
2. Menyebutkan file dibuat
3. Menyebutkan test yang harus dijalankan

### Template Respon traeAI

```
[STEP X — Name]
Files Created:
- file1
- file2

Tests:
- test1
- test2
```

---

## 8.7 AUTHORITY & OVERRIDE

- Dokumen ini > semua asumsi traeAI
- Jika ambigu → TANYA
- Jika ragu → STOP

---

## 8.8 FINAL DECLARATION

Dengan mengikuti PART 8 ini:

- rVisualautomation **akan** memiliki engine kelas broadcast
- Audio akan **immortal**
- Sistem **layak dijual secara profesional**

> **Ini bukan tutorial. Ini kontrak eksekusi.**

🟢 **STATUS: FINAL — EXECUTION LOCKED**

<a id="part-9"></a>

# PART 9 — STRESS TEST & BURN‑IN (24/7)

> **Status:** FINAL — NON‑NEGOTIABLE
> **Audience:** Core Engineer, QA, Deployment Engineer
> **Purpose:** Membuktikan bahwa rVisualautomation layak ON‑AIR 24/7 seperti sistem broadcast kelas CasparCG.

---

## 9.1 Filosofi Stress Test Broadcast

Stress test **BUKAN** sekadar mencari bug.
Stress test adalah **pembuktian determinisme, imunitas audio, dan ketahanan sistem**.

Prinsip utama:

- Jika sistem **lulus 24/7**, maka operator boleh percaya.
- Jika **gagal sekali**, sistem **belum layak siaran**.

📌 **Aturan keras:**

> Tidak ada fitur baru sebelum semua test PART 9 lulus.

---

## 9.2 Kategori Stress Test

| Kategori              | Tujuan                       | Status Lulus |
| --------------------- | ---------------------------- | ------------ |
| Audio Immortality     | Audio tidak pernah mati      | WAJIB        |
| Clock Stability       | Tidak ada drift              | WAJIB        |
| Memory Stability      | Tidak leak                   | WAJIB        |
| Video Fault Tolerance | Video boleh mati             | WAJIB        |
| UI Abuse              | UI tidak mempengaruhi engine | WAJIB        |

---

## 9.3 Test 1 — 24‑Hour Continuous Playback

### Setup

- Playlist: minimal 50 item video
- Total durasi loop ≥ 4 jam
- Mode: AUTO LOOP

### Prosedur

1. Start playback
2. Biarkan berjalan **24 jam nonstop**
3. Jangan restart aplikasi

### Monitoring (WAJIB)

- Audio clock (sample counter)
- Output audio (ears + meter)
- Memory usage (working set)

### PASS Criteria

- Audio **tidak berhenti, tidak glitch**
- Clock monotonic
- RAM stabil (±5%)

### FAIL Criteria

- Audio restart
- Clock reset
- Memory naik terus

---

## 9.4 Test 2 — Video Crash Injection

### Prosedur

1. Playback aktif
2. Force crash VideoEngine:
   - Kill render thread
   - Simulate decoder failure

### Expected Behavior

| Komponen | Result         |
| -------- | -------------- |
| Audio    | **RUN**        |
| Clock    | **RUN**        |
| Video    | BLACK / FREEZE |
| UI       | Warning        |

❌ Jika audio berhenti → **FAIL TOTAL**

---

## 9.5 Test 3 — UI Abuse Test

### Prosedur

- Spam klik Play / Pause
- Resize window agresif
- Drag panel
- Force QML GC

### Expected

- Audio tidak terganggu
- Video tetap mengikuti clock
- UI boleh lag

📌 UI crash ≠ system failure

---

## 9.6 Test 4 — Disk & Decode Stress

### Prosedur

- Putar media bitrate tinggi
- Simulasikan disk delay
- Corrupt file injection

### Expected

- Audio tetap berjalan (silence OK)
- Video skip atau freeze
- Tidak deadlock

---

## 9.7 Test 5 — Clock Drift Verification

### Metode

- Log:
  - samples_rendered
  - wall clock

- Hitung drift setiap 10 menit

### PASS

- Drift = **0** (sample accurate)

---

## 9.8 Burn‑In Certification

Sistem dianggap **BROADCAST‑CERTIFIED** jika:

- Semua test lulus
- Tidak ada restart manual
- Log bersih

Dokumentasi wajib:

- Log audio clock
- Screenshot meter
- Checklist QA ditandatangani

---

<a id="part-10"></a>

# PART 10 — PROFESSIONAL OUTPUT (SDI / NDI / STREAMING)

> **Status:** FINAL — BROADCAST GRADE
> **Audience:** Engine Architect, Integrator
> **Purpose:** Menjadikan rVisualautomation layak masuk infrastruktur broadcast profesional.

---

## 10.1 Prinsip Output Broadcast

1. Output adalah **perpanjangan engine**, bukan fitur tambahan
2. Output **tidak boleh mempengaruhi audio clock**
3. Semua output bersifat **slave**

---

## 10.2 SDI Output (Broadcast‑Grade)

### Filosofi

SDI adalah **gold standard** broadcast.
Digunakan untuk:

- TV Lokal
- LPPL
- Studio Master Control

### Arsitektur

```
VideoEngine (GPU Frame)
   ↓
SDI Frame Mapper
   ↓
SDI Card (DeckLink / AJA)
```

### Rules

- Audio embedded dari **AudioEngine PCM**
- Video timestamp mengikuti audio clock
- Jika SDI device error → fallback BLACK

### Referensi

- Blackmagic DeckLink SDK
- CasparCG SDI consumer

---

## 10.3 NDI Output

### Tujuan

- Studio IP‑based
- Multi‑room
- Low‑latency

### Arsitektur

```
VideoEngine Frame
   ↓
NDI Sender
   ↓
Network
```

### Rules

- Audio dari AudioEngine (float → int16)
- NDI clock mengikuti audio time
- Packet drop ≠ engine failure

📌 NDI adalah **output**, bukan engine driver

---

## 10.4 Streaming Output (RTMP / SRT)

### Filosofi

Streaming adalah **consumer endpoint**, bukan broadcast master.

### Arsitektur

```
AudioEngine PCM ─┐
                 ├─> FFmpeg Mux → Network
VideoEngine GPU ─┘
```

### Rules

- Encoding async
- Drop frame diperbolehkan
- Audio tidak boleh stall

---

## 10.5 Output Priority Matrix

| Output         | Priority | Notes     |
| -------------- | -------- | --------- |
| Audio Hardware | 1        | MASTER    |
| SDI            | 2        | Broadcast |
| NDI            | 3        | Studio    |
| Streaming      | 4        | Consumer  |

Jika resource terbatas → **Streaming dikorbankan lebih dulu**

---

## 10.6 Failure Matrix Output

| Failure       | Audio | SDI   | NDI   | Stream  |
| ------------- | ----- | ----- | ----- | ------- |
| GPU reset     | RUN   | BLACK | BLACK | DROP    |
| Network down  | RUN   | OK    | DROP  | DROP    |
| Encoder crash | RUN   | OK    | OK    | RESTART |

---

## 10.7 Definition of DONE (Output)

✅ SDI / NDI / Streaming tidak mempengaruhi audio
✅ Audio tetap master clock
✅ Output crash ≠ engine crash

📌 **Jika satu output bisa menjatuhkan audio → design INVALID**

---

🟢 **STATUS PART 9 & PART 10: FINAL — BROADCAST LOCKED**

Tidak boleh dilompati.
PART 11 hanya boleh dimulai setelah seluruh PART ini LULUS QA.

<a id="part-11"></a>

# PART 11 — Deployment Blueprint & Reference Implementation

> **Status:** FINAL — BROADCAST-GRADE
> **Audience:** System Integrator, Broadcast Engineer, Deployment Engineer
> **Scope:** Production deployment, reference topology, and operational hardening

---

## 11.1 Purpose & Positioning

PART 11 mendefinisikan **cara MENJALANKAN rVisualautomation di dunia nyata** dengan standar setara:

- **CasparCG playout server** (engine-first)
- **Zetta Radio Automation** (mission-critical audio automation)
- **vMix** (desktop-oriented video production)

rVisualautomation **menggabungkan ketiganya**, dengan prinsip:

> **Audio-deterministic seperti Zetta, video-engineered seperti CasparCG, dan deployable seperti vMix.**

---

## 11.2 Reference Deployment Models

### Model A — Visual Radio (Primary Target)

```
[ Media Storage ]
        ↓
[ rVisualautomation Engine ]
   ├─ AudioEngine (MASTER)
   ├─ VideoEngine (FFmpeg + GL)
   ├─ Playlist / Scheduler
   └─ UI (Local)
        ↓
[ Audio Out ] → FM / Streaming
[ Video Out ] → YouTube / IPTV / LED
```

**Characteristics:**

- Single machine
- Audio master
- Video slave
- 24/7 capable

Equivalent to:

- Zetta + simple video playout

---

### Model B — CasparCG-Style Split Architecture

```
[ UI Client ]
     ↓ TCP/IPC
[ rVisualautomation Engine ]
   ├─ Audio Engine
   ├─ Video Engine
   └─ Automation Core
     ↓
[ SDI / NDI / Stream Output ]
```

**Characteristics:**

- Engine isolated
- UI crash-safe
- Headless capable

Equivalent to:

- CasparCG Server + Client

---

### Model C — vMix-Style Desktop Production

```
[ Operator UI + Engine ]
        ↓
[ GPU Render ]
        ↓
[ Streaming / Recording ]
```

**Characteristics:**

- All-in-one
- Controlled operator workflow
- Not for careless use

Equivalent to:

- vMix workstation

---

## 11.3 Hardware Blueprint (Certified)

### 11.3.1 CPU

| Use Case     | Recommendation   |
| ------------ | ---------------- |
| Radio Visual | i7 / Ryzen 7     |
| TV / LPPL    | Xeon / Ryzen Pro |

Rules:

- CPU decode **mandatory** for determinism
- GPU decode optional, never required

---

### 11.3.2 GPU

| Vendor     | Status       | Notes             |
| ---------- | ------------ | ----------------- |
| NVIDIA     | ✅ Mandatory | Stable OpenGL     |
| AMD        | ⚠️ Limited   | Test required     |
| Intel iGPU | ❌ Forbidden | Non-deterministic |

GPU responsibilities:

- Texture upload
- Scaling
- Compositing

❌ GPU must never affect audio

---

### 11.3.3 Audio Interface

Mandatory:

- Dedicated interface (USB / PCIe)
- ASIO or WASAPI Exclusive

Forbidden:

- Shared system audio
- HDMI audio as master

Equivalent to:

- Zetta broadcast audio chain

---

## 11.4 Operating System Hardening (Windows)

### 11.4.1 Power & Performance

- High Performance plan
- Disable CPU parking
- Disable USB suspend

---

### 11.4.2 Forbidden Software

- Screen recorder
- Game overlay
- RGB controller
- Auto-updater

Rule:

> If it hooks GPU or audio → **REMOVE**

---

## 11.5 Software Topology

```
rVisualautomation.exe
 ├─ AudioEngine.dll
 ├─ VideoEngine.dll
 ├─ AutomationCore.dll
 ├─ UI.qml
 └─ config/
     ├─ audio.yaml
     ├─ video.yaml
     └─ output.yaml
```

Rules:

- Config explicit
- No hidden defaults

---

## 11.6 Reference Implementation Mapping

### Audio (Zetta Reference)

| Zetta          | rVisualautomation  |
| -------------- | ------------------ |
| Audio Clock    | AudioEngine Clock  |
| Playout Engine | AudioTrack + Mixer |
| Automation     | PlaylistController |

---

### Video (CasparCG Reference)

| CasparCG       | rVisualautomation        |
| -------------- | ------------------------ |
| FFmpeg Decoder | FFmpeg Decode Thread     |
| Frame Consumer | Video Render Thread      |
| Channel        | Program / Preview Engine |

---

### Desktop UX (vMix Reference)

| vMix     | rVisualautomation |
| -------- | ----------------- |
| Local UI | Qt/QML UI         |
| Presets  | Playlists         |
| Outputs  | Stream / SDI      |

---

## 11.7 Deployment Procedure (Step-by-Step)

### Step 1 — Bare Metal Validation

- Boot clean OS
- Verify audio interface stability
- Verify GPU driver

---

### Step 2 — Engine Install

- Copy binaries
- Lock dependency versions
- Disable auto-update

---

### Step 3 — Audio First Test

- Run AudioEngine only
- Loop sine wave 24h
- Verify no drift

---

### Step 4 — Video Attachment

- Attach VideoEngine
- Kill Video thread intentionally
- Audio must continue

---

### Step 5 — UI Attachment

- Attach UI
- Kill UI process
- Engine must continue

---

## 11.8 Acceptance Criteria (Non-Negotiable)

Deployment **FAILS** if:

- Audio stops
- Clock jumps
- Video blocks audio
- UI controls engine timing

Deployment **PASSES** only if:

- 24h soak pass
- Failure injection pass
- Operator SOP trained

---

## 11.9 What This Is NOT

- Not OBS replacement
- Not casual streamer
- Not hobby software

---

## 11.10 Final Deployment Statement

If PART 11 is followed correctly:

- rVisualautomation behaves like **CasparCG server**
- Operates like **Zetta automation**
- Feels deployable like **vMix**

> **At this point, rVisualautomation is BROADCAST-READY.**

---

**END OF PART 11 — DEPLOYMENT BLUEPRINT**

<a id="part-12"></a>

# PART 12 — SOP OPERATOR & BROADCAST WORKFLOW

Dokumen ini mendefinisikan **Standard Operating Procedure (SOP)** resmi untuk pengoperasian rVisualautomation dalam konteks **siaran profesional 24/7**, dengan rujukan praktik terbaik dari **Zetta Radio Automation, CasparCG, dan vMix**. Dokumen ini bersifat **normatif & operasional**, bukan konseptual.

---

## 12.1 Prinsip Operasional Utama (Non-Negotiable)

1. **Operator ≠ Engineer**
   - Operator tidak boleh mengatur buffer, engine, clock, atau device.
   - Semua engine state harus _pre-locked_ sebelum siaran.

2. **One-Click On-Air**
   - Masuk siaran maksimal 1 aksi.
   - Tidak ada konfigurasi teknis saat ON AIR.

3. **Fail-Safe First**
   - Silence ≠ Crash
   - Drop frame ≠ Stop audio

4. **Deterministic Workflow**
   - Tidak ada aksi ambigu.
   - Semua tombol punya efek tunggal dan dapat diprediksi.

---

## 12.2 Role Definition

### 12.2.1 Operator / Penyiar

- Menjalankan playlist
- Trigger clip / bumper / visual
- Mengontrol mic ON/OFF
- Mengawasi preview & program

❌ Tidak boleh:

- Mengganti audio device
- Mengubah sample rate
- Restart engine

### 12.2.2 Producer / Content Director

- Menyiapkan rundown
- Mengatur urutan konten
- Menentukan overlay grafis

### 12.2.3 Technical Operator (Shift Engineer)

- Monitoring engine health
- Menangani recovery ringan
- Mengaktifkan backup path

---

## 12.3 Workflow Harian (Daily Broadcast Flow)

### 12.3.1 Pre-Broadcast (T-30 Menit)

Checklist wajib:

- [ ] Audio Engine: LOCKED @ 48kHz
- [ ] Video Engine: GPU READY
- [ ] Clock Source: INTERNAL MASTER
- [ ] Playlist: VALID
- [ ] Preview OK

Jika satu FAIL → **BROADCAST DITUNDA**

---

### 12.3.2 Go Live Procedure (ON AIR)

1. Operator klik **ARM SYSTEM**
2. Sistem melakukan auto-check (≤ 3 detik)
3. Tombol **GO LIVE** aktif
4. Tekan **GO LIVE**
5. Status berubah menjadi **ON AIR (LOCKED)**

Saat ON AIR:

- UI konfigurasi DISABLE
- Engine tidak bisa restart

---

## 12.4 Playlist & Rundown Operation

### 12.4.1 Playlist Rules

- Semua asset harus:
  - Sample rate valid
  - Duration terdeteksi
  - No missing frame

- Playlist bersifat **immutable saat ON AIR**

### 12.4.2 Manual Override

Allowed:

- Skip
- Fade Out
- Emergency Clip

Forbidden:

- Load media baru
- Ganti engine mode

---

## 12.5 Visual Radio Workflow

### 12.5.1 Preview vs Program

- Preview:
  - Bebas eksplorasi
  - Tidak memengaruhi output

- Program:
  - Deterministic
  - Frame-accurate

### 12.5.2 Camera & Visual Source

- Camera switching hanya via PREVIEW → TAKE
- No direct cut ke PROGRAM

---

## 12.6 Emergency SOP

### 12.6.1 Silence Detection

Jika silence > threshold:

1. Auto-play emergency loop
2. Log event
3. Alarm visual

### 12.6.2 Engine Fault

- Audio engine tetap running
- Video engine boleh restart
- Output audio tidak boleh drop

---

## 12.7 Shift Handover SOP

Checklist serah terima:

- [ ] Status ON/OFF AIR
- [ ] Playlist aktif
- [ ] Event log bersih
- [ ] Backup system READY

---

## 12.8 Logging & Audit

Wajib dicatat:

- ON AIR / OFF AIR
- Error event
- Manual override
- Emergency trigger

Log bersifat:

- Append-only
- Timestamped
- Tidak bisa dihapus operator

---

## 12.9 Forbidden Actions (ABSOLUTE)

❌ Restart OS saat ON AIR
❌ Cabut audio device
❌ Ganti GPU
❌ Update driver
❌ Remote desktop tanpa izin

---

## 12.10 Acceptance Criteria PART 12

PART 12 dinyatakan **LULUS** jika:

- Operator baru bisa siaran < 30 menit training
- Tidak ada crash akibat human error
- Semua emergency SOP berhasil diuji

Jika tidak → **DEPLOYMENT DITOLAK**

---

**END OF PART 12 — SOP OPERATOR & BROADCAST WORKFLOW**

<a id="part-13"></a>

# PART 13 — Operational Monitoring & NOC Dashboard (Broadcast-Grade)

## 13.1 Tujuan Sistem Monitoring

Sistem monitoring rVisualautomation dirancang untuk:

- Menjamin **ON-AIR CONTINUITY 24/7**
- Mendeteksi kegagalan SEBELUM terdengar / terlihat oleh pemirsa
- Memberi visibilitas real-time ke operator, engineer, dan NOC
- Mendukung forensic analysis (post-incident)

❗ Monitoring **BUKAN UI operator**. Ini adalah **system observability layer**.

---

## 13.2 Prinsip Broadcast Monitoring (Non-Negotiable)

- **Read-only** → Monitoring tidak boleh memodifikasi engine state
- **Low-overhead** → Tidak mengganggu real-time pipeline
- **Deterministic metrics** → Bukan logging verbose
- **Audio-first** → Audio health lebih penting dari video

---

## 13.3 Monitoring Architecture Overview

```
[ Audio Engine ] ---- metrics ----\
[ Video Engine ] ---- metrics ----- > [ Monitoring Bus ] --> [ NOC Dashboard ]
[ Playlist ] ------- metrics ----/

[ System ] ---------- metrics ----> [ Alert Engine ] --> SMS / Email / NOC
```

Tidak ada direct UI polling ke engine.

---

## 13.4 Monitoring Bus (Internal Telemetry Layer)

### Fungsi

- Mengumpulkan metrics dari semua engine
- Mengagregasi snapshot tiap interval tetap
- Publish ke dashboard & alert system

### Implementasi

- Thread terpisah
- Lock-free ring buffer
- Fixed-size struct snapshot

### Contoh Snapshot Struct

```
struct EngineHealthSnapshot {
    uint64_t timestamp_ns;

    // Audio
    double audio_clock_drift_ms;
    bool audio_underrun;
    float audio_peak_db;

    // Video Program
    double video_frame_latency_ms;
    int dropped_frames;
    bool video_render_alive;

    // Video Preview
    bool preview_active;

    // System
    float cpu_usage;
    float ram_usage;
    float gpu_usage;
};
```

---

## 13.5 Audio Monitoring (HIGHEST PRIORITY)

### Metrics Wajib

- Audio clock drift (ns precision)
- Buffer underrun count
- DSP overload
- Output silence detection

### Alarm Threshold

| Metric          | Threshold | Severity |
| --------------- | --------- | -------- |
| Underrun > 0    | Immediate | CRITICAL |
| Silence > 500ms | Immediate | CRITICAL |
| DSP overload    | >1%       | WARNING  |

---

## 13.6 Video Monitoring (Program Out)

### Metrics

- Render loop heartbeat
- Frame latency
- Dropped frame count
- GPU context alive

### Rules

- Video freeze > 250ms = CRITICAL
- Dropped frames OK jika audio sehat

---

## 13.7 Playlist & Automation Monitoring

### Metrics

- Current item ID
- Next item preload state
- Unexpected state transitions
- Duplicate trigger detection

### Detection Logic

- State machine mismatch → WARNING
- Duplicate play trigger → ERROR

---

## 13.8 System Resource Monitoring

### Metrics

- CPU total & per-thread
- RAM usage
- GPU usage
- Disk IO (media read latency)

### Rule

- Monitoring hanya baca OS counters
- Tidak ada active probing

---

## 13.9 Alert Engine

### Severity Levels

- INFO → log only
- WARNING → dashboard highlight
- CRITICAL → operator + NOC

### Output

- On-screen banner
- Syslog
- Email / Telegram / SMS gateway

---

## 13.10 NOC Dashboard Layout

### Panels

1. Global ON-AIR Status (Green / Yellow / Red)
2. Audio Health Panel (PRIMARY)
3. Program Video Health
4. Playlist State
5. System Resource Graph
6. Alert Timeline

---

## 13.11 Operator vs NOC View

| Role     | Access                |
| -------- | --------------------- |
| Operator | Read-only, minimal    |
| Engineer | Full metrics          |
| NOC      | Aggregated multi-node |

---

## 13.12 Failure Scenarios & Visibility

| Failure        | Detection | Action           |
| -------------- | --------- | ---------------- |
| Audio underrun | <10ms     | Panic alert      |
| Video freeze   | heartbeat | Restart renderer |
| Playlist hang  | timeout   | Auto-skip        |

---

## 13.13 Logging vs Monitoring

- Monitoring = real-time state
- Logging = post-mortem only
- Jangan campur

---

## 13.14 Broadcast Rule Enforcement

- Monitoring tidak boleh memanggil play/stop
- Tidak ada Qt signal ke engine
- Semua read via atomic snapshot

---

## 13.15 Deliverables PART 13

- EngineHealthSnapshot struct
- MonitoringBus thread
- AlertEngine
- NOC Dashboard UI spec
- SOP alert response mapping

---

**PART 13 — LOCKED (Broadcast-Grade)**

<a id="part-14"></a>

# PART 14 — Broadcast Readiness Certification Checklist (ON-AIR GATE)

Dokumen ini adalah **GERBANG SERTIFIKASI FINAL** sebelum rVisualautomation dinyatakan:

- Layak ON-AIR
- Layak 24/7
- Layak dijual sebagai sistem profesional & premium

Tidak lulus = **TIDAK BOLEH ON-AIR**.

---

## 14.1 Filosofi Sertifikasi Broadcast

- Checklist ini **binary** (PASS / FAIL)
- Tidak ada "cukup baik"
- Semua item wajib lulus
- Berdasarkan praktik **TV playout, radio nasional, master control room**

---

## 14.2 ENGINE CORE CERTIFICATION

### 14.2.1 Audio Engine (MASTER CLOCK)

| Item                    | Kriteria PASS                 |
| ----------------------- | ----------------------------- |
| Audio clock             | High-precision monotonic (ns) |
| Audio buffer            | Tidak underrun 24 jam         |
| DSP                     | Deterministic, lock-free      |
| Silence detect          | < 500ms                       |
| Audio thread            | Dedicated, RT-safe            |
| Audio never waits video | YA                            |

❌ FAIL jika:

- Audio glitch terdengar
- Clock drift > ±1ms

---

### 14.2.2 Video Engine (Program)

| Item             | Kriteria PASS       |
| ---------------- | ------------------- |
| Decode           | FFmpeg frame decode |
| Render           | GPU/OpenGL isolated |
| Freeze tolerance | Drop frame OK       |
| Render loop      | Heartbeat alive     |
| Audio blocking   | TIDAK               |

❌ FAIL jika:

- Program Out freeze
- Render thread blocking

---

### 14.2.3 Preview Video Engine

| Item              | Kriteria PASS              |
| ----------------- | -------------------------- |
| Pipeline          | Terpisah dari Program      |
| Failure isolation | Tidak mempengaruhi Program |
| Sync              | Best-effort                |

---

## 14.3 THREADING & CONCURRENCY

| Item          | PASS                    |
| ------------- | ----------------------- |
| UI thread     | Tidak menyentuh engine  |
| gst/ffmpeg    | Tidak dipanggil dari UI |
| Blocking wait | Tidak ada               |
| Atomic state  | Semua shared state      |

---

## 14.4 PLAYLIST & AUTOMATION

| Item              | PASS          |
| ----------------- | ------------- |
| Single sequencer  | YA            |
| Duplicate trigger | Impossible    |
| Auto-next         | Deterministic |
| Panic stop        | Immediate     |

---

## 14.5 MONITORING & NOC

| Item                | PASS           |
| ------------------- | -------------- |
| Monitoring bus      | Read-only      |
| Audio alert         | Immediate      |
| Video freeze detect | <250ms         |
| Alert severity      | INFO/WARN/CRIT |

---

## 14.6 FAILURE & RECOVERY

| Scenario      | Expected        |
| ------------- | --------------- |
| Media corrupt | Skip + continue |
| GPU reset     | Audio continues |
| Disk hiccup   | Buffer survive  |
| App restart   | <10s recovery   |

---

## 14.7 LONG RUN TEST (BURN-IN)

| Test   | PASS      |
| ------ | --------- |
| 24h    | No glitch |
| 72h    | No freeze |
| 7 days | Stable    |

---

## 14.8 OPERATOR SAFETY

| Item           | PASS         |
| -------------- | ------------ |
| UI misclick    | Cannot crash |
| Double play    | Ignored      |
| Emergency stop | Works        |

---

## 14.9 PERFORMANCE BASELINE

| Metric        | Minimum  |
| ------------- | -------- |
| Audio latency | <10ms    |
| Video latency | <1 frame |
| CPU           | <70%     |
| RAM           | Stable   |

---

## 14.10 SECURITY & STABILITY

| Item                 | PASS |
| -------------------- | ---- |
| No dynamic code      | YA   |
| No scripting runtime | YA   |
| Deterministic build  | YA   |

---

## 14.11 CERTIFICATION SIGN-OFF

| Role          | Name | Date |
| ------------- | ---- | ---- |
| Lead Engineer |      |      |
| Broadcast Ops |      |      |
| QA            |      |      |

---

## 14.12 FINAL VERDICT

☑ ALL PASS → **BROADCAST READY**

❌ ANY FAIL → **DO NOT GO ON AIR**

---

**PART 14 — LOCKED / FINAL GATE**

<a id="part-15"></a>

# PART 15 — MASTER PROMPT traeAI

## TUJUAN DOKUMEN

Dokumen ini adalah **PROMPT EKSEKUSI FINAL** untuk traeAI agar:

- Mengimplementasikan rVisualautomation **end‑to‑end**
- Patuh 100% pada **PART 1–14**
- Tidak melakukan improvisasi arsitektur
- Menghasilkan **software broadcast‑grade profesional** setara CasparCG / vMix / Zetta

Dokumen ini **harus ditempel utuh** ke traeAI. Tidak boleh dipotong.

---

## KONTRAK EKSEKUSI WAJIB

traeAI **WAJIB**:

1. Mengikuti blueprint PART 1–14 tanpa pengecualian
2. Menggunakan **FFmpeg + OpenGL + custom audio engine**
3. TIDAK menggunakan:
   - GStreamer
   - BASS
   - Qt Multimedia untuk playback

4. Menjaga **audio sebagai master clock**
5. Menjamin deterministik, realtime‑safe, dan crash‑resistant

Jika terjadi konflik implementasi → **Blueprint menang**.

---

## STRUKTUR EKSEKUSI WAJIB

traeAI harus mengeksekusi dalam urutan berikut:

### STEP 1 — Core Foundation

- Setup project Qt 6 (CMake)
- Enable C++20
- Isolasi Engine vs UI

### STEP 2 — Clock System

- Implement AudioClock (nanosecond precision)
- Tidak bergantung pada wall‑clock OS

### STEP 3 — Audio Engine (Caspar‑Style)

- FFmpeg decode audio
- Internal mixer (float32)
- Master clock = audio
- Ring buffer lock‑free

### STEP 4 — Video Engine (Caspar‑Style)

- FFmpeg decode video
- Upload frame ke OpenGL texture
- Render loop mengikuti AudioClock

### STEP 5 — Sync Layer

- Video frame scheduled berdasarkan audio PTS
- Drop / repeat frame deterministik

### STEP 6 — Output Layer

- Program Out
- Preview
- NDI / SDI / Streaming abstraction

### STEP 7 — Control Layer

- TransportController
- PlaylistController
- State machine deterministik

### STEP 8 — Monitoring & NOC

- Metrics bus
- Health state
- Alert engine

### STEP 9 — Stress & Burn‑In

- 24/7 playback test
- Leak & drift detection

### STEP 10 — Certification Gate

- Checklist PASS / FAIL
- Block ON‑AIR jika gagal

---

## ATURAN KODE

- Semua public API terdokumentasi
- Tidak ada blocking call di render/audio thread
- Semua thread punya lifecycle jelas
- Semua resource deterministic release

---

## OUTPUT WAJIB

traeAI harus menghasilkan:

1. Struktur folder final
2. Skeleton C++ compile‑ready
3. Engine implementation minimal tapi valid
4. Catatan build & run

---

## LARANGAN MUTLAK

❌ Auto‑play tersembunyi
❌ Timer Qt untuk sync media
❌ Dependensi multimedia non‑deterministik
❌ Silent failure

---

## DEFINISI SELESAI

Implementasi dianggap **SELESAI** jika:

- Build sukses
- Audio & video sinkron
- Bisa berjalan 24/7
- Lulus PART 14

Jika salah satu gagal → IMPLEMENTASI DITOLAK.

---

## PENUTUP

Ini adalah **PROMPT FINAL**.
Tidak boleh diinterpretasi ulang.
Tidak boleh diringkas.
Tidak boleh dimodifikasi.

EKSEKUSI SEKARANG.

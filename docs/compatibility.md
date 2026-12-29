# Which LG TVs can run GFN?

**The OLED55C9 is the only model with a confirmed gameplay test here.** Player 1.4.4 received and displayed 60 fps at 1920 × 1080 over Wi-Fi using H.265. The owner also reported smooth **4K at 60 fps** over Wi-Fi on the same TV.

**Silent renewal worked on an OLED55C9PLA with firmware 05.50.00.** With weekly Mac renewal off, the 1.4.8 Ribbon build renewed on two full starts. On the second start, LG’s timer went from `999:59:19` to `1000:00:00`. This TV didn’t need the weekly fallback that opens Developer Mode.

[Install on your TV](../README.md#install-and-play) · [2018–2019](#older-lg-tvs) · [2020 and later](#newer-lg-tvs) · [Report a result](#report-a-result)

## 4K at 120 fps

With **Ultra+** selected, GFN 1.4.11 requested 120 fps at 3840 × 2160 over Wi-Fi on the OLED55C9PLA. The H.265 stream showed these readings in two snapshots.

| Scene | Frames received | Decoder accepted | TV displayed | TV drops |
| --- | ---: | ---: | ---: | ---: |
| Gameplay | 93 fps | 93 fps | 93 fps | 0/s |
| Load menu | 95 fps | 94 fps | 95 fps | 0/s |

The TV kept up with the incoming stream in both snapshots. Sustained 120 fps and the panel’s physical refresh rate remain unverified.

LG lists a [4K120 HEVC decoder on the OLED55C9PLA](https://www.lg.com/ch_de/tvs-soundbars/oled/oled55c9pla/). Its [webOS 4.5 media guide](https://webostv.developer.lge.com/develop/specifications/video-audio-45) documents 4K60. The C9 is outside [NVIDIA’s official 4K120 TV list](https://nvidia.custhelp.com/app/answers/detail/a_id/5410). Ultra+ requests 120 fps through the native player. [Check the frame counters](wifi.md#check-4k120) to see what the session delivers.

## Find your series

1. On older LG TVs, open **Settings → All Settings → General → About This TV**. Look for **webOS TV Version**. The software or firmware number is a separate field. [LG’s version guide](https://webostv.developer.lge.com/faq/general-how-check-platform-version-my-tv)
2. Use the model code on the label. For example, `OLED55C9PLA` is a **C9** and `65UM7400PDA` is a **UM74**. The first digits give the screen size. Keep the full code when reporting a result.
3. Check the exceptions below. The installer displays the TV’s details but does not check whether its video decoder works. The final check is playing a game.

## Older LG TVs

These are the **webOS 4.x families worth testing**. Each entry covers multiple sizes and regional suffixes. Only the exact model above has a confirmed result here.

| Model year | OLED | LCD series prefixes |
| --- | --- | --- |
| 2019 · webOS 4.5 | B9, C9, E9, R9, W9, Z9 | SM81, SM82, SM85, SM86, SM90, SM95, SM98, SM99 |
| 2018 · webOS 4.0 | B8, C8, E8, G8, W8 | SK80, SK81, SK85, SK90, SK95, UK62, UK63, UK64, UK65, UK67, UK75, UK77 |

### Check these exceptions first

- **2019 Realtek boards `k5lp` and `k3lp`** are unsupported by this build. One example is the **65UM7400PDA**. It needs a [decoder access workaround](https://github.com/Maurxp/GFNwebOS/blob/v1.4.3/docs/TECHNICAL-NOTES.md#2019-tvs-with-a-realtek-board-k5lp-k3lp) that [this project disables](../tv/c9.patch). The app can close at launch. Treat UM69, UM70, UM71, UM73, UM74, UM75, UM76 and UM80 as uncertain until the board is identified. The installer shows the model name when available, so **Connect** alone may leave the board unknown.
- **Check the installed OS** on UK60, UK61 and SK79. For example, LG lists the US UK6190 with webOS 4.0 and Italian UK61 models with 3.5. Skip any set running **webOS 3.x or earlier**, including 2016 and 2017 OLEDs.
- **HD and Full HD sets** such as LK54, LK57, LK59, LK61, LK62, LM57, LM62 and LM63 have limited evidence. Some run webOS 4.x, but decoder and controller support are unknown.

The family names and OS versions come from [LG US](https://www.lg.com/us/support/hbo-max-lg-tv), [LG Italy](https://www.lg.com/it/supporto/supporto-prodotto/risoluzione-anomalie/help-library/cs-CT52001071-20152546412584/) and the [LG G8 specifications](https://www.lg.com/de/tvs-und-soundbars/oled/oled65g8/). These lists identify hardware and software versions. LG has not certified this community app.

## Newer LG TVs

**Check LG Apps for GeForce NOW first.** [LG’s list of TVs with the official app](https://www.lg.com/us/support/help-library/lg-tv-nvidia-geforce-now-compatible-tvs-CT10000018-20152438861512) includes select models from 2020 onward.

The [upstream player](https://github.com/Maurxp/GFNwebOS/blob/v1.4.3/README.md#supported-tvs) targets webOS 4 and newer. These families may run the C9 build, but all are unverified here. The C9 presets disable AV1 and keep 1440p at up to 60 fps. For 4K, see [Ultra and Ultra+](wifi.md#check-4k120).

| Model year | OLED families | Other series to check |
| --- | --- | --- |
| 2020 | BX, CX, GX, RX, WX, ZX | NANO, UN, SM8050, UM7050 |
| 2021 | A1, B1, C1, G1, R1, Z1 | QNED, NANO, UP |
| 2022 | A2, B2, C2, CS, G2, Z2, ART90, LX1Q | QNED, NANO, UQ |
| 2023 | A3, B3, C3, G3, M3, Z3 | QNED, NANO, UR |
| 2024 | B4, C4, G4, M4, [T4](https://www.lg.com/us/tvs/lg-oled77t4pua-oled-4k-tv) | QNED, NANO, UT |
| 2025 | B5, C5, G5, M5 | QNED, NANO, UA |
| 2026 | B6, C6, G6, T6, W6 | QNED, Micro RGB, NU |

LG reuses model names. For example, a [2016 C6](https://www.lg.com/us/tvs/lg-OLED55C6P-oled-4k-tv) and a **2026 C6** belong to different platform generations. Check the [webOS version](https://webostv.developer.lge.com/develop/specifications/web-api-and-web-engine) on your set. Regional lineups differ. This guide groups series using LG’s [platform and model tables](https://www.lg.com/us/support/help-library/how-to-use-airplay-what-lg-tvs-support-airplay-2--20151097893431) and the regional lists above.

## Report a result

Try **Balanced** in a game for a minute, then press **Red** on the LG remote. [Open a GitHub issue](https://github.com/jongstra/geforce-now-for-webos/issues/new) with the full model code, webOS and firmware versions, whether the app opened, the stream resolution and displayed fps, and how the audio and controller worked. Reports of failed launches are useful too.

Omit serial numbers, IP addresses, passphrases, sign-in codes and personal screenshots.

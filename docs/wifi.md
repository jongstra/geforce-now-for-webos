# Picture settings and Wi-Fi troubleshooting

Start with **Balanced**. Open **Settings → Picture → C9 preset** in GFN. Changes take effect when you start a new game session. Press **Red** on the LG remote during a game to show or hide stats. The **Stream** line gives the session profile. It can show the requested settings when the server omits details.

## Pick a preset

The membership, game, server and TV can limit the stream. Each bitrate is a ceiling. All presets start with HDR off.

| Preset | Requested stream | Limit | Use |
| --- | --- | ---: | --- |
| Light | 1080p60 H.265 | 20 Mbps | Check whether less traffic helps |
| Balanced | 1080p60 H.265 | 30 Mbps | First run |
| Motion | 1080p120 H.265 | 40 Mbps | Compare responsiveness if eligible |
| Detail | 1440p60 H.265 | 40 Mbps | Sharper picture |
| Ultra | 4K60 H.265 | 50 Mbps | Sharp picture at 60 fps |
| Ultra+ | 4K120 H.265 | 50 Mbps | High frame rate at 4K |
| Direct | 1080p60 H.264 | 30 Mbps | Request the NDL decoder, with Starfish fallback if it cannot open |

## Check 4K120

1. End the current session. In **Settings → Picture → C9 preset**, move right from **Ultra** to **Ultra+**. This saves the new profile. It uses the same 50 Mbps maximum as Ultra, with HDR off.
2. Start a fresh session with a game that can exceed 60 fps. Set the in-game frame cap to 120 or higher. Move the camera during gameplay and press **Red** on the LG remote.
3. Look for **3840 × 2160**. Watch the rates below for 30 seconds. They sample slightly different times, so look for a consistent gap. These readings cannot measure the game engine’s frame rate or the panel’s refresh rate.

| Reading in 1.4.11 | What to check |
| --- | --- |
| **Frames received** | Complete compressed frames assembled before the video queue. If all three rates stay below 120, keep Ultra+ selected and lower the game’s internal render scale in the same scene. A rise points to game rendering load. |
| **Decoder accepted** | Frames the TV decoder took. If fewer frames reach it than were received, check **Video gap / queue** and try Motion for comparison. |
| **TV displayed** | Frames the TV reports presenting. If it trails accepted frames and **TV drops** rises, compare with Motion or Ultra. |
| **Long feed gaps** | How often decoder submissions were more than 1.5 frame intervals apart (12.5 ms at 120 fps). Slower sources can cause gaps even with zero TV drops. |

In 1.4.10, **Frames arriving** meant decoder acceptance and **Late frames** combined feed gaps and TV drops.

If Ultra+ is missing, check your membership in **Settings → My account**. The player looks for a C9 or a decoder advertising 4K120 HEVC, a 50 Mbps bitrate option and a plan that allows this resolution and rate when reported. If only 60 frames arrive, check the game and session before changing Wi-Fi. If 120 arrive but fewer are shown, try **Motion** at 1080p120 to compare decoder load.

If the TV rejects the 4K120 decoder at startup and GFN reports a switch to 4K60, launch the game again. For stutters or a softer picture, select **Ultra** manually and start a new session.

## If the picture or sound stutters

A Mac and TV can behave differently on the same router. The wireless hardware, band and antenna placement differ. Low ping and zero packet loss at one instant can coexist with long pauses between packets. A stream labeled 1080p60 can look very soft when the service reduces the bitrate or the actual frame rate falls.

[Upstream notes](https://github.com/Maurxp/GFNwebOS/blob/v1.4.3/docs/TECHNICAL-NOTES.md#wi-fi) describe 235 ms receive gaps on a C9. Pausing Wi-Fi Direct discovery helped on a different 2019 LG model. The same fix is worth testing here. It pauses Screen Share discovery while leaving ordinary Wi-Fi connected, where the firmware permits this.

### First test

1. Try a strong **5 GHz Wi-Fi** connection for the TV, as [NVIDIA recommends](https://www.nvidia.com/en-us/geforce-now/system-reqs/). If the router combines both bands under one name, check its client list to see which band the TV uses. Pick the 5 GHz network on the TV if the router offers separate names. Avoid changing router-wide settings during the first run.
2. Start the same game with **Balanced**, SDR and TV Game mode enabled. Use a scene with camera movement and continuous sound. Play for a minute, then press the red button on the remote. Watch for 30 seconds. Close the overlay for a second subjective test.
3. During a skip note **Wi-Fi Direct**, **Peak packet gap**, **Video gap / queue**, **Audio gap / queue**, **Audio underruns**, **Frames received**, **Decoder accepted**, **TV displayed** and **Display lag**. A phone photo is enough. Omit account details and codes. Avoid grabbing the screen over the network during the test.

### Reading the result

| Observation | Next experiment |
| --- | --- |
| Wi-Fi Direct shows Paused or Already off | Discovery was off at the startup check. Compare the packet gap with each hitch. |
| Pause requested or Unavailable | The TV did not confirm the pause. Close Screen Share. If your firmware offers a Screen Share Listen Mode control, try disabling it during gameplay. |
| Packet gaps over 80 ms repeat alongside audio and video gaps | Try Light at the same resolution. Check the TV's signal and band. If possible, move the access point closer or test another locally permitted 5 GHz channel. A socket gap includes server pacing, network transit and local scheduling, so this alone cannot isolate the router. |
| Small packet gaps but a large video queue or high display lag | Compare Direct with Balanced in a new session. Check the actual TV picture mode. A missing lag reading is unknown. Different decoders may report different metrics. |
| Stable 60 fps, small gaps, clear audio | Try Motion for responsiveness, then Detail or Ultra for resolution. Check the actual negotiated stream each time. |

**Peak packet gap** is the longest observed break between video datagrams over roughly eight seconds. **Video gap / queue** shows the largest gap between compressed frames and the longest wait before the decoder, using recent five-second buckets. **Audio gap / queue** shows the largest recent gap between compressed audio packets and the current estimated software queue in milliseconds. **Audio underruns** counts queue starvation during this session. Display lag estimates part of TV processing. It excludes controller input, network travel, server rendering and some display processing. There is no single end-to-end delay reading here.

If the problem persists, record the TV model suffix and firmware, the connection band, the same-scene results and which presets were tried. Change one variable at a time.

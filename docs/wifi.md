# Picture settings and Wi-Fi troubleshooting

Start with **Balanced**. Open **Settings → Picture → C9 preset** in GFN C9 Test. Changes take effect when you start a new game session. Press **Red** on the LG remote during a game to show or hide stats. The **Stream** line shows the resolution you actually received.

## Pick a preset

The membership, game, server and TV can limit the stream. Each bitrate is a ceiling. All presets start with HDR off.

| Preset | Requested stream | Limit | Use |
| --- | --- | ---: | --- |
| Light | 1080p60 H.265 | 20 Mbps | Check whether less traffic helps |
| Balanced | 1080p60 H.265 | 30 Mbps | First run |
| Motion | 1080p120 H.265 | 40 Mbps | Compare responsiveness if eligible |
| Detail | 1440p60 H.265 | 40 Mbps | Sharper picture |
| Ultra | 4K60 H.265 | 50 Mbps | Highest resolution, potentially higher latency |
| Direct | 1080p60 H.264 | 30 Mbps | Request the NDL decoder, with Starfish fallback if it cannot open |

## If the picture or sound stutters

A Mac and TV can behave differently on the same router. The wireless hardware, band and antenna placement differ. Low ping and zero packet loss at one instant can coexist with long pauses between packets. A stream labeled 1080p60 can look very soft when the service reduces the bitrate or the actual frame rate falls.

[Upstream notes](https://github.com/Maurxp/GFNwebOS/blob/v1.4.3/docs/TECHNICAL-NOTES.md#wi-fi) describe 235 ms receive gaps on a C9. Pausing Wi-Fi Direct discovery helped on a different 2019 LG model. The same fix is worth testing here. It pauses Screen Share discovery while leaving ordinary Wi-Fi connected, where the firmware permits this.

### First test

1. Try a strong **5 GHz Wi-Fi** connection for the TV, as [NVIDIA recommends](https://www.nvidia.com/en-us/geforce-now/system-reqs/). If the router combines both bands under one name, check its client list to see which band the TV uses. Pick the 5 GHz network on the TV if the router offers separate names. Avoid changing router-wide settings during the first run.
2. Start the same game with **Balanced**, SDR and TV Game mode enabled. Use a scene with camera movement and continuous sound. Play for a minute, then press the red button on the remote. Watch for 30 seconds. Close the overlay for a second subjective test.
3. During a skip note **Wi-Fi Direct**, **Peak packet gap**, **Video gap / queue**, **Audio gap / queue**, **Audio underruns**, **Frames arriving**, **Frames the TV shows** and **Display lag**. A phone photo is enough. Omit account details and codes. Avoid grabbing the screen over the network during the test.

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

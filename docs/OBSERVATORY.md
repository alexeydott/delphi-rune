# Observatory worksheet

In the Win64 Field Atlas, choose **Возможности → Рабочий лист → Обсерватория**.
For normal startup the Atlas requests Auto. To show decoded video, choose Auto on a machine that promotes to a GPU compositor, or launch `RuneGuiDemo.exe --gpu`. The CPU-only painter cannot present live video; other controls still work. An explicitly set `RUNE_CPU_FIRST` is respected unless a command-line switch overrides it. The generic bridge keeps its CPU default, so other applications that need Media must opt in to Auto or GPU.

The status below the worksheet title stays visible while you scroll. The
**Тема** utility remains at the top. Choosing System, Light or Dark changes
the controls, not your chart selection, notes, graph or the pixels of the video.

| Station surface | Try it | What Delphi does |
| --- | --- | --- |
| **Свет на станции** | Select **Полдень** in the chart. The three readings are 18, 76 and 32 lux. | Reads a stable category key, not a translated caption, and updates the Markdown summary as well as the status. |
| **Правило выборки** | Edit the sample. **Ctrl+Enter** (or leaving the editor) commits the buffer; **Esc** discards the draft. Then **Принять запись** accepts it for this session; **Защитить текст** makes the real code editor read-only. | Keeps the accepted text apart from the draft. The summary counts Unicode code points; the sample is never executed or written to disk. |
| **Сводка станции** | Activate the inline **Карточка станции** link. The **Внешняя справка** example is intentionally refused. | Handles only the known local station action and shows its coordinates. The second link uses the reserved site name example.invalid; no browser, network request, shell or file association is used. |
| **Прохождение маяка** | Press Play yourself, pause, or seek from the blue period through amber to green. | Receives transport requests and **separate** decoder-status events. Leaving the worksheet pauses requested playback; coming back does not start it. |
| **Схема телеметрии** | Select and drag **Фильтр**. The initial directed graph connects **Датчик → Фильтр → Журнал**; the journal also has an unused raw-data input. | Reads the native gesture, stable node/port IDs and committed graph state. The status shows selection, new coordinates or the updated connection count. |

**Исходный пример** restores the readings, editor, graph and stopped playhead.
Nothing in the worksheet changes an Atlas file or the operating system theme.
The FMX layout lives in `delphi/demo/RuneObservatory.fmx`; the application
logic is in `RuneObservatory.pas`. The rich surfaces render in Rune, not in
five substitute FMX controls. See the [widget contracts](CONTROLS-WAVE5.md)
and [typed Pascal API](CONTROLS-RICH-PASCAL.md).

## The local recording

The packaged clip is `atlas-samples/observatory-transit.mp4` on Windows, or
`media-samples/observatory-transit.mp4` in the Linux Pascal package. The
Win64 Atlas itself is not a Linux executable.

- 20,225 bytes; SHA-256 `8968f5079fc9869c932c2085caccfabd5ca0640b44f11fcd3508298aaa719789`.
- One H.264 Baseline video track, 192 × 108, YUV420p, 12 fps, 60 frames,
  exactly 5 s; **no audio track**. The demo supplies the bytes of this
  fixed local file, not a URL or a path read from the document. If it is missing
  or has been replaced, the worksheet shows a diagnostic and its other controls
  continue to work. Use the SDK to author a different media source.
- The moving light, terrain, fixed frame mark and exposure strip are generated
  specifically for this project from numeric geometry. No outside footage,
  personal files, fonts, sound or third-party artwork were incorporated.
  Existing component licenses in `licenses/` still apply to their respective
  components. This fixture does not establish a new license for the repository.
- From the checkout, `python -B tests/fixtures/generate_observatory_clip.py --verify`
  probes the track and decodes all 60 frames to compare them against the
  authored pixels. `--generate` recreates the sample with a local FFmpeg
  build providing libx264. Encoder versions may produce different H.264
  bytes; recheck every frame and update the package pin deliberately if the
  checked-in clip is ever replaced. FFmpeg and ffprobe are not required to
  launch the packaged demo.
- Windows playback uses the system media backend; Linux playback requires
  a working GStreamer runtime with an MP4 demuxer and an H.264 decoder.
  A successful transport request is not proof of decoding. A missing source
  or a backend/codec error is reported rather than advancing a pretend
  video. The sample never starts by itself or opens an audio device.

## What the noninteractive check covers

`RuneGuiDemo.exe --selftest` uses the same canonical application, installed
assets and bridge. It checks all five native descriptors alongside the
earlier sixteen, verifies the media bytes with the playhead stopped, edits
and accepts an in-memory Unicode note, changes permissions and graph
geometry, then resets them. It does not open a window or prove playback,
mouse/keyboard interactions, visible pixels or presentation timing.
Those need separate tests against the actual window and OS media backend.

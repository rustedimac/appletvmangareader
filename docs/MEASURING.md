# Measuring speed

How to see how long the app's heavy work takes, before and after a change.
The ranked list of speed work is in the speed audit (linked from the
tracker row T-perf-audit); this page is about measuring it.

## Timing markers (signposts)

`MangaCore/Diagnostics/Signposts.swift` puts named intervals in Instruments'
**Points of Interest** track (subsystem `com.rustedimac.MangaReader`). When
nothing is recording they cost a few nanoseconds, so they stay in release
builds.

| Interval | Where | What it times |
| --- | --- | --- |
| Image download | `ImagePipeline.fetch` | One page or poster download, one attempt |
| Disk cache read | `DiskImageCache.data(for:)` | Reading a cached page from Caches |
| Book download | `LocalArchiveCache.downloadFile` | A whole CBZ/CBR/EPUB/PDF saved to disk (OPDS, Calibre, Folder) |
| Archive unpack | `LocalArchiveCache.pages(for:transport:)` | Writing a downloaded archive's pages to Caches |
| Image decode | `ImageDecoder.decode` | ImageIO downsample plus the display-format copy |
| Border crop | `PageCropCache.crop` | Finding a page's white or black margins |
| Picture clean-up | `PictureProcessor.process` | Page Tone, Noise Reduction, upscale and sharpen on the GPU |

To record: Xcode > Product > Profile, pick **Time Profiler** or **Animation
Hitches**, add the **Points of Interest** instrument, then read or scroll a
chapter. Use `Signposts.interval("Name") { … }` for new work and add it to the
table.

## Tests that time things

`ImageDecodePerformanceTests` (MangaCore) decodes a code-drawn grayscale
page with `XCTClockMetric` and `XCTMemoryMetric`. There are no baselines:
compare runs on the same machine (the Mac queue), not with a device.

## Display format

Pages and posters are decoded into 32-bit BGRA sRGB (`DisplayReady`), the
format Core Animation shows without converting. To check a screen for
images that still get converted: Simulator > Debug > **Color Copied
Images**; anything tinted is converted on the main thread when drawn.

## On a device

- Vertical reader: the Frame Rate Meter (Settings > Diagnostics) once #170 lands.
- iPhone and iPad: MetricKit can report hitch rate, launch time and memory
  from real use. Not on tvOS.

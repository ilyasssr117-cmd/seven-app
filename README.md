# SEVEN

Native SwiftUI app (iOS 17+) using the orange SEVEN identity, responsive video cards,
constrained iPad layouts, a floating glass dock, grouped settings, and light/dark
appearance support.

## Pages

- **Home:** mixed source feed, date-aware newest ordering when sources expose a
  published date, most-viewed ordering, and pagination.
- **Search:** relevance, newest (using available published dates), and duration
  ordering across fetched pages.
- **Watch:** AVPlayer controls, 16:9 adaptive player, double-tap skip zones,
  playback quality selection, fullscreen playback, autoplay-next related item,
  save/later, and MP4 downloads when the source provides a downloadable MP4.
- **Model:** persistent Follow state, a Following list in Library, and the native Share sheet.
- **Categories:** adaptive category grid.
- **Library:** Saved, Later, History, and playable/deletable local Downloads.
- **Settings:** source toggles, Wi-Fi/mobile playback quality, autoplay, skip
  interval, Wi-Fi-only downloads, download quality, device authentication,
  app-switcher privacy, private history mode, and appearance.

## Download limitations

HLS-only streams cannot be saved as MP4 by the current downloader. If an HLS
source also provides an MP4 fallback, that fallback is available for download.
The selected download quality is used when the source exposes multiple MP4
variants. Wi-Fi-only downloads are enforced using the current network interface.

## Build

Open `SEVEN.xcodeproj`, select scheme `SEVEN`, and build for an iOS 17+ device or
simulator. The source files were syntax-parsed during this update, but a full
Xcode build and on-device UI/network testing still need to be performed in an
Apple development environment.

Build retrigger: previous run failed before runner acquisition (GitHub infrastructure), code was not compiled.

# SEVEN

Native SwiftUI app (iOS 17+, tested target iPhone XS / iOS 18.7) for the seven
audited sources, in the identity of the user's HTML prototype: orange
#FF7A00/#C25400, #F2F2F7 background, floating glass dock, 20pt cards,
44pt capsule chips, grouped settings with orange toggles, Face ID lock,
dark mode.

Pages: Home (mixed newest + pagination), Search (all sources, ranked),
Watch (own AVPlayer: play/pause, accumulating double-tap skip, seek bar,
quality menu, landscape fullscreen, download MP4, save/later, model,
tags, related), Model, Categories, Library (saved/later/history/downloads),
Settings (per-source toggles, quality, downloads, privacy, appearance).

Extraction (only audit-proven methods, no embeds shown):
- KVS get_file MP4 (3 sources)
- kau API + Dean-Edwards unpack -> HLS (1 source)
- voe decode -> HLS/MP4 (1 source)
- xtremestream proto_api + AES-128-CBC segment engine via
  AVAssetResourceLoader (1 source)
- Hidden WKWebView captures the direct m3u8, played in own player (1 source)

Source names never appear in the UI (Source 1-7 in Settings).

Build: open SEVEN.xcodeproj, scheme SEVEN, bundle com.seven.app.
Not compiled in the authoring environment (no Swift SDK): CI/device
verification still required, especially the hidden-WebView capture and
the AES segment engine on device.

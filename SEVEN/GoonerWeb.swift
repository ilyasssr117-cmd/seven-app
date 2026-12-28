import Foundation
import WebKit
import UIKit

// GoonerSimps: only a byse iframe (proven 6/6 pages). A real browser passes
// byse attestation and produces a direct m3u8 (user-verified). We load the
// embed in a hidden WKWebView, hook fetch/XHR + performance entries, capture
// the m3u8 URL, then play it in our own AVPlayer.
@MainActor
final class GoonerWeb: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<URL, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var candidates: [URL] = []
    private var pickTask: Task<Void, Never>?

    static func stream(for item: VideoItem) async throws -> StreamInfo {
        // Fetch the post page (intermittent JS challenge; retry) and find byse embed.
        var embed: String?
        for attempt in 0..<8 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 2_000_000_000) }
            if let html = try? await Net.html(item.pageURL, referer: "https://goonersimps.com/"),
               let m = RX.first("(?:data-src|src)=\"((?:https?:)?//byse[^\"]+/e/[^\"]+)\"", in: html) {
                embed = m[1]
                break
            }
        }
        let embedFull = embed?.hasPrefix("//") == true ? "https:" + (embed ?? "") : embed
        guard let embed = embedFull, let embedURL = URL(string: embed) else {
            throw AppError.message("Player page unavailable, retry")
        }
        let hunter = GoonerWeb()
        let m3u8 = try await hunter.capture(embedURL: embedURL, referer: item.pageURL)
        return StreamInfo(url: m3u8, isHLS: true, referer: embed)
    }

    private func capture(embedURL: URL, referer: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            continuation = cont
            let config = WKWebViewConfiguration()
            config.allowsInlineMediaPlayback = true
            config.mediaTypesRequiringUserActionForPlayback = []
            let hook = """
            (function(){
              function send(u){ try{ if(u){ var s=new URL(String(u), location.href).href; if(s.indexOf('.m3u8')!==-1){ window.webkit.messageHandlers.m3u8.postMessage(s); } } }catch(e){} }
              var of = window.fetch;
              if(of){ window.fetch = function(){ var a=arguments[0]; send(typeof a==='string'?a:(a&&a.url)); return of.apply(this, arguments); }; }
              var oo = XMLHttpRequest.prototype.open;
              XMLHttpRequest.prototype.open = function(m,u){ send(u); return oo.apply(this, arguments); };
              try{ performance.setResourceTimingBufferSize(1000); }catch(e){}
              setInterval(function(){
                try{ performance.getEntriesByType('resource').forEach(function(e){ send(e.name); }); }catch(e){}
                try{ document.querySelectorAll('video').forEach(function(v){ send(v.currentSrc); send(v.src); if(v.paused){ v.muted=true; v.play(); } }); }catch(e){}
                try{ var b=document.querySelector('[class*=play],button'); if(b){ b.click(); } }catch(e){}
              }, 800);
            })();
            """
            config.userContentController.addUserScript(
                WKUserScript(source: hook, injectionTime: .atDocumentStart,
                             forMainFrameOnly: false))
            config.userContentController.add(self, name: "m3u8")
            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 180),
                               configuration: config)
            wv.navigationDelegate = self
            wv.customUserAgent = Net.ua
            wv.alpha = 0.01
            wv.isUserInteractionEnabled = false
            webView = wv
            if let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first?.windows.first {
                window.addSubview(wv)
            }
            var req = URLRequest(url: embedURL)
            req.setValue(referer, forHTTPHeaderField: "Referer")
            wv.load(req)
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 45_000_000_000)
                self?.finish(.failure(AppError.message("Stream capture timed out, retry")))
            }
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard let cont = continuation else { return }
        continuation = nil
        timeoutTask?.cancel()
        pickTask?.cancel()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "m3u8")
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        cont.resume(with: result)
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let s = message.body as? String, s.contains(".m3u8"),
              let url = URL(string: s), !candidates.contains(url) else { return }
        candidates.append(url)
        // Collect briefly, then prefer a master playlist over variants/ads.
        pickTask?.cancel()
        pickTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !self.candidates.isEmpty else { return }
            let best = self.candidates.first(where: { $0.absoluteString.contains("master") })
                ?? self.candidates.first(where: { !$0.absoluteString.contains("ad") })
                ?? self.candidates[0]
            self.finish(.success(best))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Nudge playback in case the player waits for interaction.
        webView.evaluateJavaScript(
            "document.querySelectorAll('video').forEach(function(v){ v.muted=true; v.play(); });" +
            "var b=document.querySelector('button'); if(b){ b.click(); }",
            completionHandler: nil)
    }
}

extension GoonerWeb {
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(AppError.message("Player page failed to load, retry")))
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        finish(.failure(AppError.message("Player page failed to load, retry")))
    }
}

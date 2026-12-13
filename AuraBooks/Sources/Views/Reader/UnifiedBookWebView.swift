import SwiftUI
import WebKit

enum BookContentSource: Equatable {
    case epubFile(fileURL: URL, rootDir: URL)
    case htmlString(html: String, chapterToken: String)
}

struct WebReaderCommand: Equatable {
    enum Kind: Equatable {
        case turnPage(Int)      // +1 or -1
        case jumpRatio(Double)
        case jumpFragment(String)
        case highlightTTS(String)
        case findKeyword(String)
        case clearSelection
    }
    let id = UUID()
    let kind: Kind
}

private final class WeakUnifiedScriptProxy: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

struct UnifiedBookWebView: UIViewRepresentable {
    let source: BookContentSource
    let chapterIndex: Int
    let settingsSignature: String
    let annotations: [ReaderAnnotation]
    let command: WebReaderCommand?

    let initialScrollRatio: Double?
    let initialFragment: String?
    let initialHighlightKeyword: String?

    let onTapCenterChrome: () -> Void
    let onPageOrScrollUpdate: (_ currentPage: Int, _ totalPages: Int, _ ratio: Double) -> Void
    let onRequestChapterDelta: (_ delta: Int) -> Void
    let onNavigateEPUBFile: (_ url: URL, _ fragment: String?) -> Void
    let onSelectionChanged: (_ selectedText: String) -> Void
    let onPlainTextExtracted: (_ text: String) -> Void
    let onTapExistingAnnotation: (_ annotationId: UUID) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onTapCenterChrome: onTapCenterChrome,
            onPageOrScrollUpdate: onPageOrScrollUpdate,
            onRequestChapterDelta: onRequestChapterDelta,
            onNavigateEPUBFile: onNavigateEPUBFile,
            onSelectionChanged: onSelectionChanged,
            onPlainTextExtracted: onPlainTextExtracted,
            onTapExistingAnnotation: onTapExistingAnnotation
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        let proxy = WeakUnifiedScriptProxy(context.coordinator)
        controller.add(proxy, name: "auraUnified")

        let config = WKWebViewConfiguration()
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        let bgColor = ReaderSettingsStore.shared.effectiveUIBackgroundColor
        webView.backgroundColor = bgColor
        webView.scrollView.backgroundColor = bgColor
        webView.scrollView.bounces = false
        webView.navigationDelegate = context.coordinator

        context.coordinator.lastStyleSignature = settingsSignature
        context.coordinator.lastAnnotationsSignature = annotationsSignature(annotations)
        context.coordinator.currentAnnotations = annotations
        context.coordinator.pendingRatio = initialScrollRatio
        context.coordinator.pendingFragment = initialFragment
        context.coordinator.pendingKeyword = initialHighlightKeyword
        context.coordinator.loadedChapterKey = chapterKey()

        loadSource(into: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let newKey = chapterKey()
        let styleChanged = context.coordinator.lastStyleSignature != settingsSignature
        let annSig = annotationsSignature(annotations)
        let annChanged = context.coordinator.lastAnnotationsSignature != annSig

        context.coordinator.currentAnnotations = annotations

        if styleChanged {
            context.coordinator.lastStyleSignature = settingsSignature
            let bgColor = ReaderSettingsStore.shared.effectiveUIBackgroundColor
            webView.backgroundColor = bgColor
            webView.scrollView.backgroundColor = bgColor
        }

        if context.coordinator.loadedChapterKey != newKey {
            context.coordinator.loadedChapterKey = newKey
            context.coordinator.lastAnnotationsSignature = annSig
            context.coordinator.pendingRatio = initialScrollRatio
            context.coordinator.pendingFragment = initialFragment
            context.coordinator.pendingKeyword = initialHighlightKeyword
            loadSource(into: webView)
        } else {
            if styleChanged {
                context.coordinator.applyTypographyAndPaginationCSS(to: webView)
            }
            if annChanged {
                context.coordinator.lastAnnotationsSignature = annSig
                context.coordinator.applyAnnotationsJS(to: webView)
            }
        }

        if let command, context.coordinator.lastCommandId != command.id {
            context.coordinator.lastCommandId = command.id
            context.coordinator.execute(command: command.kind, on: webView)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "auraUnified")
    }

    private func chapterKey() -> String {
        switch source {
        case .epubFile(let fileURL, _):
            return "\(chapterIndex)::\(fileURL.path)"
        case .htmlString(_, let token):
            return "\(chapterIndex)::\(token)"
        }
    }

    private func annotationsSignature(_ list: [ReaderAnnotation]) -> String {
        list.map { "\($0.id.uuidString):\($0.colorHex):\($0.style):\($0.note)" }.joined(separator: "|")
    }

    private func loadSource(into webView: WKWebView) {
        switch source {
        case .epubFile(let fileURL, let rootDir):
            webView.loadFileURL(fileURL, allowingReadAccessTo: rootDir)
        case .htmlString(let html, _):
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var loadedChapterKey: String = ""
        var lastStyleSignature: String = ""
        var lastAnnotationsSignature: String = ""
        var lastCommandId: UUID?

        var pendingRatio: Double?
        var pendingFragment: String?
        var pendingKeyword: String?
        var currentAnnotations: [ReaderAnnotation] = []

        private var cachedFontURLPath: String = ""
        private var cachedFontFaceCSS: String = ""

        private let onTapCenterChrome: () -> Void
        private let onPageOrScrollUpdate: (Int, Int, Double) -> Void
        private let onRequestChapterDelta: (Int) -> Void
        private let onNavigateEPUBFile: (URL, String?) -> Void
        private let onSelectionChanged: (String) -> Void
        private let onPlainTextExtracted: (String) -> Void
        private let onTapExistingAnnotation: (UUID) -> Void

        init(
            onTapCenterChrome: @escaping () -> Void,
            onPageOrScrollUpdate: @escaping (Int, Int, Double) -> Void,
            onRequestChapterDelta: @escaping (Int) -> Void,
            onNavigateEPUBFile: @escaping (URL, String?) -> Void,
            onSelectionChanged: @escaping (String) -> Void,
            onPlainTextExtracted: @escaping (String) -> Void,
            onTapExistingAnnotation: @escaping (UUID) -> Void
        ) {
            self.onTapCenterChrome = onTapCenterChrome
            self.onPageOrScrollUpdate = onPageOrScrollUpdate
            self.onRequestChapterDelta = onRequestChapterDelta
            self.onNavigateEPUBFile = onNavigateEPUBFile
            self.onSelectionChanged = onSelectionChanged
            self.onPlainTextExtracted = onPlainTextExtracted
            self.onTapExistingAnnotation = onTapExistingAnnotation
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            applyTypographyAndPaginationCSS(to: webView)
            installEngineJS(to: webView)
            applyAnnotationsJS(to: webView)

            // Extract plain text for TTS & AI Companion
            webView.evaluateJavaScript("document.body ? document.body.innerText : ''") { [weak self] res, _ in
                if let txt = res as? String {
                    DispatchQueue.main.async {
                        self?.onPlainTextExtracted(txt)
                    }
                }
            }

            if let frag = pendingFragment, !frag.isEmpty {
                pendingFragment = nil
                execute(command: .jumpFragment(frag), on: webView)
            } else if let kw = pendingKeyword, !kw.isEmpty {
                pendingKeyword = nil
                execute(command: .findKeyword(kw), on: webView)
            } else if let ratio = pendingRatio, ratio > 0.01 {
                pendingRatio = nil
                execute(command: .jumpRatio(ratio), on: webView)
            } else {
                webView.evaluateJavaScript("window.__auraSyncPosition && window.__auraSyncPosition();", completionHandler: nil)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated,
                  let targetURL = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            if targetURL.isFileURL {
                let frag = targetURL.fragment
                DispatchQueue.main.async {
                    self.onNavigateEPUBFile(targetURL, frag)
                }
                decisionHandler(.cancel)
                return
            }

            if ["http", "https"].contains(targetURL.scheme?.lowercased() ?? "") {
                UIApplication.shared.open(targetURL)
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }

        @MainActor
        private func buildSettingsPayload() -> (css: String, isPaged: Bool, hPad: Int) {
            let s = ReaderSettingsStore.shared
            let isPaged = s.readingMode == .paged
            let hPad = Int(s.horizontalPadding)

            var customFontFace = ""
            if s.fontFamily == .custom, let fontURL = s.customFontURL {
                if cachedFontURLPath != fontURL.path {
                    cachedFontURLPath = fontURL.path
                    if let fontData = try? Data(contentsOf: fontURL) {
                        let b64 = fontData.base64EncodedString()
                        let fmt = fontURL.pathExtension.lowercased() == "otf" ? "opentype" : "truetype"
                        cachedFontFaceCSS = """
                        @font-face {
                          font-family: 'AuraCustomFont';
                          src: url('data:font/\(fmt);base64,\(b64)') format('\(fmt)');
                          font-display: swap;
                        }
                        """
                    } else {
                        cachedFontFaceCSS = ""
                    }
                }
                customFontFace = cachedFontFaceCSS
            }

            let align = s.justifyText ? "justify" : "left"
            let bgHex = s.effectiveBgHex
            let textHex = s.effectiveTextHex
            let accentHex = s.effectiveAccentHex
            let fontStack = s.fontFamily.cssFontStack

            let layoutCSS: String
            if isPaged {
                layoutCSS = """
                html {
                  background-color: \(bgHex) !important;
                  width: 100vw !important;
                  height: 100vh !important;
                  overflow-x: hidden !important;
                  overflow-y: hidden !important;
                  margin: 0 !important;
                  padding: 0 !important;
                }
                body {
                  background-color: \(bgHex) !important;
                  color: \(textHex) !important;
                  font-family: \(fontStack) !important;
                  font-size: \(Int(s.fontSize))px !important;
                  font-weight: \(s.fontWeight) !important;
                  line-height: \(s.lineHeight) !important;
                  letter-spacing: \(s.letterSpacing)px !important;
                  margin: 62px 0 62px 0 !important;
                  padding: 0 \(hPad)px !important;
                  height: calc(100vh - 124px) !important;
                  column-width: calc(100vw - \(hPad * 2)px) !important;
                  column-gap: \(hPad * 2)px !important;
                  column-fill: auto !important;
                  box-sizing: border-box !important;
                  overflow-y: hidden !important;
                  word-wrap: break-word !important;
                  -webkit-text-size-adjust: 100%;
                }
                """
            } else {
                layoutCSS = """
                html {
                  background-color: \(bgHex) !important;
                  width: 100vw !important;
                  overflow-x: hidden !important;
                  overflow-y: auto !important;
                  margin: 0 !important;
                  padding: 0 !important;
                }
                body {
                  background-color: \(bgHex) !important;
                  color: \(textHex) !important;
                  font-family: \(fontStack) !important;
                  font-size: \(Int(s.fontSize))px !important;
                  font-weight: \(s.fontWeight) !important;
                  line-height: \(s.lineHeight) !important;
                  letter-spacing: \(s.letterSpacing)px !important;
                  margin: 0 !important;
                  padding: 72px \(hPad)px 96px \(hPad)px !important;
                  max-width: 100vw !important;
                  overflow-x: hidden !important;
                  box-sizing: border-box !important;
                  word-wrap: break-word !important;
                  -webkit-text-size-adjust: 100%;
                }
                """
            }

            let commonCSS = """
            \(customFontFace)
            \(layoutCSS)
            body * {
              color: inherit !important;
              background-color: transparent !important;
              max-width: 100% !important;
              box-sizing: border-box !important;
            }
            a { color: \(accentHex) !important; text-decoration: none !important; }
            img, svg, figure {
              max-width: 100% !important;
              max-height: calc(100vh - 160px) !important;
              height: auto !important;
              border-radius: 8px;
              display: block;
              margin: 12px auto !important;
              break-inside: avoid;
            }
            h1, h2, h3, h4 {
              line-height: 1.38 !important;
              margin-top: 0.9em !important;
              margin-bottom: 0.55em !important;
              break-after: avoid;
            }
            p {
              margin-top: 0 !important;
              margin-bottom: \(Int(s.paragraphSpacing))px !important;
              text-indent: \(s.firstLineIndent)em !important;
              text-align: \(align) !important;
            }
            mark.aura-hl {
              border-radius: 3px;
              padding: 1px 0;
              color: inherit !important;
            }
            span.aura-tts-active {
              background-color: rgba(110, 231, 249, 0.25) !important;
              border-bottom: 2px solid \(accentHex) !important;
              border-radius: 3px;
            }
            """
            return (commonCSS, isPaged, hPad)
        }

        func applyTypographyAndPaginationCSS(to webView: WKWebView) {
            Task { @MainActor in
                let payload = self.buildSettingsPayload()
                let escaped = payload.css
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "`", with: "\\`")
                    .replacingOccurrences(of: "$", with: "\\$")

                let js = """
                (function() {
                  window.__auraIsPaged = \(payload.isPaged ? "true" : "false");
                  var s = document.getElementById('aura-reader-style');
                  if (!s) {
                    s = document.createElement('style');
                    s.id = 'aura-reader-style';
                    document.head.appendChild(s);
                  }
                  s.textContent = `\(escaped)`;
                  setTimeout(function() {
                    if (window.__auraSyncPosition) window.__auraSyncPosition();
                  }, 60);
                })();
                """
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        func applyAnnotationsJS(to webView: WKWebView) {
            let itemsPayload: [[String: String]] = currentAnnotations.map {
                [
                    "id": $0.id.uuidString,
                    "quote": $0.quote,
                    "color": $0.colorHex,
                    "style": $0.style
                ]
            }
            guard let jsonData = try? JSONSerialization.data(withJSONObject: itemsPayload),
                  let jsonStr = String(data: jsonData, encoding: .utf8) else { return }

            let js = "window.__auraApplyAnnotations && window.__auraApplyAnnotations(\(jsonStr));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func execute(command: WebReaderCommand.Kind, on webView: WKWebView) {
            switch command {
            case .turnPage(let delta):
                webView.evaluateJavaScript("window.__auraTurnPage && window.__auraTurnPage(\(delta));", completionHandler: nil)
            case .jumpRatio(let ratio):
                webView.evaluateJavaScript("window.__auraJumpRatio && window.__auraJumpRatio(\(ratio));", completionHandler: nil)
            case .jumpFragment(let frag):
                let esc = jsEscape(frag)
                webView.evaluateJavaScript("window.__auraJumpFragment && window.__auraJumpFragment('\(esc)');", completionHandler: nil)
            case .highlightTTS(let sentence):
                let esc = jsEscape(sentence)
                webView.evaluateJavaScript("window.__auraHighlightTTS && window.__auraHighlightTTS('\(esc)');", completionHandler: nil)
            case .findKeyword(let keyword):
                let esc = jsEscape(keyword)
                webView.evaluateJavaScript("window.__auraFindAndScroll && window.__auraFindAndScroll('\(esc)');", completionHandler: nil)
            case .clearSelection:
                webView.evaluateJavaScript("window.getSelection && window.getSelection().removeAllRanges();", completionHandler: nil)
            }
        }

        private func installEngineJS(to webView: WKWebView) {
            let js = """
            (function() {
              if (window.__auraEngineReady) return;
              window.__auraEngineReady = true;

              function getPageMetrics() {
                var w = Math.max(window.innerWidth, 1);
                if (window.__auraIsPaged) {
                  var totalW = Math.max(document.documentElement.scrollWidth, w);
                  var total = Math.max(1, Math.round(totalW / w));
                  var cur = Math.min(total - 1, Math.max(0, Math.round(document.documentElement.scrollLeft / w)));
                  var ratio = total > 1 ? (cur / (total - 1)) : 0;
                  return { page: cur, total: total, ratio: ratio };
                } else {
                  var maxY = document.documentElement.scrollHeight - window.innerHeight;
                  var ratio = maxY > 0 ? Math.min(Math.max(window.scrollY / maxY, 0), 1) : 0;
                  return { page: 0, total: 1, ratio: ratio };
                }
              }

              window.__auraSyncPosition = function() {
                var m = getPageMetrics();
                window.webkit.messageHandlers.auraUnified.postMessage({
                  type: 'metrics', page: m.page, total: m.total, ratio: m.ratio
                });
              };

              window.__auraGoToPage = function(pageIdx, smooth) {
                var w = Math.max(window.innerWidth, 1);
                var m = getPageMetrics();
                var target = Math.min(Math.max(0, pageIdx), m.total - 1);
                document.documentElement.scrollTo({
                  left: target * w,
                  behavior: smooth ? 'smooth' : 'auto'
                });
                setTimeout(window.__auraSyncPosition, smooth ? 260 : 40);
              };

              window.__auraTurnPage = function(delta) {
                if (!window.__auraIsPaged) {
                  window.scrollBy({ top: delta * window.innerHeight * 0.85, behavior: 'smooth' });
                  setTimeout(window.__auraSyncPosition, 260);
                  return;
                }
                var m = getPageMetrics();
                var next = m.page + delta;
                if (next < 0) {
                  window.webkit.messageHandlers.auraUnified.postMessage({ type: 'chapterDelta', delta: -1 });
                } else if (next >= m.total) {
                  window.webkit.messageHandlers.auraUnified.postMessage({ type: 'chapterDelta', delta: 1 });
                } else {
                  window.__auraGoToPage(next, true);
                }
              };

              window.__auraJumpRatio = function(ratio) {
                setTimeout(function() {
                  if (window.__auraIsPaged) {
                    var m = getPageMetrics();
                    var p = Math.round(ratio * Math.max(0, m.total - 1));
                    window.__auraGoToPage(p, false);
                  } else {
                    var maxY = document.documentElement.scrollHeight - window.innerHeight;
                    if (maxY > 0) window.scrollTo(0, maxY * ratio);
                    window.__auraSyncPosition();
                  }
                }, 90);
              };

              function scrollElementIntoView(el) {
                if (!el) return;
                setTimeout(function() {
                  if (window.__auraIsPaged) {
                    var rect = el.getBoundingClientRect();
                    var absLeft = rect.left + document.documentElement.scrollLeft;
                    var w = Math.max(window.innerWidth, 1);
                    var p = Math.floor(absLeft / w);
                    window.__auraGoToPage(p, true);
                  } else {
                    el.scrollIntoView({ behavior: 'smooth', block: 'center' });
                    setTimeout(window.__auraSyncPosition, 280);
                  }
                }, 70);
              }

              window.__auraJumpFragment = function(frag) {
                var el = document.getElementById(frag);
                scrollElementIntoView(el);
              };

              function findFirstTextNode(needle) {
                if (!needle || !document.body) return null;
                var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
                var node;
                var lowerNeedle = needle.toLowerCase();
                while ((node = walker.nextNode())) {
                  var val = node.nodeValue || '';
                  var idx = val.toLowerCase().indexOf(lowerNeedle);
                  if (idx !== -1) {
                    return { node: node, index: idx };
                  }
                }
                return null;
              }

              window.__auraFindAndScroll = function(keyword) {
                var hit = findFirstTextNode(keyword);
                if (!hit) return;
                var range = document.createRange();
                range.setStart(hit.node, hit.index);
                range.setEnd(hit.node, hit.index + keyword.length);
                var span = document.createElement('span');
                span.style.backgroundColor = 'rgba(253, 224, 71, 0.42)';
                span.style.borderRadius = '4px';
                try {
                  range.surroundContents(span);
                  scrollElementIntoView(span);
                  setTimeout(function() {
                    span.style.backgroundColor = 'transparent';
                  }, 2500);
                } catch(e) {
                  scrollElementIntoView(hit.node.parentElement);
                }
              };

              window.__auraHighlightTTS = function(sentence) {
                document.querySelectorAll('span.aura-tts-active').forEach(function(el) {
                  var parent = el.parentNode;
                  if (parent) {
                    parent.replaceChild(document.createTextNode(el.textContent || ''), el);
                    parent.normalize();
                  }
                });
                if (!sentence) return;
                var probe = sentence.slice(0, Math.min(sentence.length, 28));
                var hit = findFirstTextNode(probe);
                if (!hit) return;
                var len = Math.min(sentence.length, hit.node.nodeValue.length - hit.index);
                if (len <= 0) return;
                var range = document.createRange();
                range.setStart(hit.node, hit.index);
                range.setEnd(hit.node, hit.index + len);
                var span = document.createElement('span');
                span.className = 'aura-tts-active';
                try {
                  range.surroundContents(span);
                  scrollElementIntoView(span);
                } catch(e) {
                  scrollElementIntoView(hit.node.parentElement);
                }
              };

              window.__auraApplyAnnotations = function(items) {
                document.querySelectorAll('mark.aura-hl').forEach(function(el) {
                  var p = el.parentNode;
                  if (p) {
                    p.replaceChild(document.createTextNode(el.textContent || ''), el);
                    p.normalize();
                  }
                });
                if (!items || !items.length) return;
                items.forEach(function(item) {
                  var hit = findFirstTextNode(item.quote);
                  if (!hit) return;
                  var len = Math.min(item.quote.length, hit.node.nodeValue.length - hit.index);
                  if (len <= 0) return;
                  var range = document.createRange();
                  range.setStart(hit.node, hit.index);
                  range.setEnd(hit.node, hit.index + len);
                  var mark = document.createElement('mark');
                  mark.className = 'aura-hl';
                  mark.dataset.annId = item.id;
                  if (item.style === 'underline') {
                    mark.style.borderBottom = '2px solid ' + item.color;
                    mark.style.backgroundColor = 'transparent';
                  } else {
                    mark.style.backgroundColor = item.color + '55';
                  }
                  try {
                    range.surroundContents(mark);
                  } catch(e) {}
                });
              };

              // Touch swipe support for horizontal paged mode
              var startX = 0, startY = 0;
              document.addEventListener('touchstart', function(e) {
                if (e.touches && e.touches.length === 1) {
                  startX = e.touches[0].clientX;
                  startY = e.touches[0].clientY;
                }
              }, { passive: true });

              document.addEventListener('touchend', function(e) {
                if (!window.__auraIsPaged) return;
                var sel = window.getSelection ? window.getSelection().toString().trim() : '';
                if (sel.length > 0) return;
                if (e.changedTouches && e.changedTouches.length === 1) {
                  var dx = e.changedTouches[0].clientX - startX;
                  var dy = e.changedTouches[0].clientY - startY;
                  if (Math.abs(dx) > 48 && Math.abs(dx) > Math.abs(dy) * 1.4) {
                    window.__auraTurnPage(dx < 0 ? 1 : -1);
                  }
                }
              }, { passive: true });

              // Scroll tracking for vertical mode
              var scrollTimer = null;
              window.addEventListener('scroll', function() {
                if (window.__auraIsPaged) return;
                if (scrollTimer) clearTimeout(scrollTimer);
                scrollTimer = setTimeout(window.__auraSyncPosition, 200);
              }, { passive: true });

              // Selection change tracking
              var selTimer = null;
              document.addEventListener('selectionchange', function() {
                if (selTimer) clearTimeout(selTimer);
                selTimer = setTimeout(function() {
                  var sel = window.getSelection ? window.getSelection().toString().trim() : '';
                  if (sel.length > 0) {
                    window.webkit.messageHandlers.auraUnified.postMessage({ type: 'selection', text: sel });
                  } else {
                    window.webkit.messageHandlers.auraUnified.postMessage({ type: 'selectionCleared' });
                  }
                }, 160);
              });

              // 3-zone tap + existing highlight tap
              document.addEventListener('click', function(e) {
                if (e.target && e.target.closest('a')) return;
                var hl = e.target && e.target.closest('mark.aura-hl');
                if (hl && hl.dataset.annId) {
                  window.webkit.messageHandlers.auraUnified.postMessage({ type: 'annotationTap', id: hl.dataset.annId });
                  return;
                }
                var sel = window.getSelection ? window.getSelection().toString().trim() : '';
                if (sel.length > 0) return;

                if (window.__auraIsPaged) {
                  var w = Math.max(window.innerWidth, 1);
                  var ratioX = e.clientX / w;
                  if (ratioX < 0.24) {
                    window.__auraTurnPage(-1);
                    return;
                  } else if (ratioX > 0.76) {
                    window.__auraTurnPage(1);
                    return;
                  }
                }
                window.webkit.messageHandlers.auraUnified.postMessage({ type: 'tapCenter' });
              });
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            DispatchQueue.main.async {
                switch type {
                case "tapCenter":
                    self.onTapCenterChrome()
                case "metrics":
                    let page = body["page"] as? Int ?? 0
                    let total = body["total"] as? Int ?? 1
                    let ratio = body["ratio"] as? Double ?? 0
                    self.onPageOrScrollUpdate(page, total, ratio)
                case "chapterDelta":
                    let delta = body["delta"] as? Int ?? 0
                    if delta != 0 {
                        self.onRequestChapterDelta(delta)
                    }
                case "selection":
                    if let text = body["text"] as? String {
                        self.onSelectionChanged(text)
                    }
                case "selectionCleared":
                    self.onSelectionChanged("")
                case "annotationTap":
                    if let idStr = body["id"] as? String, let uuid = UUID(uuidString: idStr) {
                        self.onTapExistingAnnotation(uuid)
                    }
                default:
                    break
                }
            }
        }

        private func jsEscape(_ raw: String) -> String {
            raw
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "")
        }
    }
}

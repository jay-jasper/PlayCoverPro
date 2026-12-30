//
//  ProWebDownloadSniffer.swift
//  PlayCover
//

import AppKit
import SwiftUI
import WebKit

struct ProWebDownloadSnifferSheet: View {
    let taskItem: ProDownloadTaskItem
    /// A direct link that turned out to be a page continues where its redirects ended.
    private var startURL: URL { taskItem.resolvedURL ?? taskItem.appItem.downloadSpec.primaryURL }
    @State private var currentURLString: String = ""
    @State private var statusHint: String = "在网页中完成登录或点击下载按钮，系统会自动拦截直链并接管下载"

    var body: some View {
        ProGlassCanvas {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        ProGlassHeader(
                            icon: "safari.fill",
                            title: "下载链路嗅探器 — \(taskItem.appItem.name)",
                            subtitle: statusHint,
                            gradient: [
                                Color(red: 0.24, green: 0.56, blue: 0.99),
                                Color(red: 0.54, green: 0.34, blue: 0.98)
                            ]
                        )
                        Spacer(minLength: 10)
                        Button("复制链接") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(currentURLString, forType: .string)
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        Button("浏览器打开") {
                            if let url = URL(string: currentURLString) {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        Button("取消") {
                            ProDownloadEngine.shared.cancelSniffing(for: taskItem)
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: true))
                        .keyboardShortcut(.cancelAction)
                    }
                }
                .proGlassCard(cornerRadius: 16, padding: 12)
                .padding(.horizontal, 12)
                .padding(.top, 12)

                ProSnifferWebView(
                    initialURL: startURL,
                    currentURLString: $currentURLString,
                    statusHint: $statusHint,
                    onCaptured: { url, headers in
                        ProDownloadEngine.shared.completeSniffing(for: taskItem, url: url, headers: headers)
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .frame(minWidth: 860, minHeight: 620)
        .onAppear {
            currentURLString = startURL.absoluteString
        }
    }
}

private struct ProSnifferWebView: NSViewRepresentable {
    let initialURL: URL
    @Binding var currentURLString: String
    @Binding var statusHint: String
    let onCaptured: (URL, [String: String]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(currentURLString: $currentURLString, statusHint: $statusHint, onCaptured: onCaptured)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        webView.load(URLRequest(url: initialURL))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKDownloadDelegate {
        @Binding var currentURLString: String
        @Binding var statusHint: String
        let onCaptured: (URL, [String: String]) -> Void
        private var hasCaptured = false

        init(currentURLString: Binding<String>, statusHint: Binding<String>, onCaptured: @escaping (URL, [String: String]) -> Void) {
            self._currentURLString = currentURLString
            self._statusHint = statusHint
            self.onCaptured = onCaptured
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.evaluateJavaScript("document.body ? document.body.innerText.slice(0, 300) : ''") { result, _ in
                if let text = result as? String,
                   text.localizedCaseInsensitiveContains("Invalid app ID") || text.localizedCaseInsensitiveContains("404 Not Found") {
                    DispatchQueue.main.async {
                        self.statusHint = "⚠️ 该源的下载链接已失效（\(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))），建议关闭并在商店筛选「仅看直链可装」或切换其他源"
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            if let urlStr = webView.url?.absoluteString {
                DispatchQueue.main.async {
                    self.currentURLString = urlStr
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            guard let url = navigationResponse.response.url else {
                decisionHandler(.allow)
                return
            }

            let ext = url.pathExtension.lowercased()
            let http = navigationResponse.response as? HTTPURLResponse
            let disposition = http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
            let mime = navigationResponse.response.mimeType?.lowercased() ?? ""

            let isBinaryDownload = !navigationResponse.canShowMIMEType
                || disposition.contains("attachment")
                || ext == "ipa"
                || ext == "zip"
                || mime.contains("octet-stream")
                || mime.contains("zip")

            if isBinaryDownload {
                capture(url: url, from: webView)
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
            if let url = download.originalRequest?.url {
                capture(url: url, from: webView)
                download.cancel()
            }
        }

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            completionHandler(nil)
        }

        private func capture(url: URL, from webView: WKWebView) {
            guard !hasCaptured else { return }
            hasCaptured = true

            let referer = webView.url?.absoluteString ?? ""
            let ua = webView.customUserAgent ?? "Mozilla/5.0"

            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let host = url.host ?? ""
                let matching = cookies.filter { cookie in
                    ProCookieScope.matches(host: host, cookieDomain: cookie.domain)
                }
                let cookieHeader = matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                var headers: [String: String] = ["User-Agent": ua]
                if !referer.isEmpty { headers["Referer"] = referer }
                if !cookieHeader.isEmpty { headers["Cookie"] = cookieHeader }

                DispatchQueue.main.async {
                    self.onCaptured(url, headers)
                }
            }
        }
    }
}

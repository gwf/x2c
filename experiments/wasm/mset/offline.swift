// Optional macOS check. Stop a private loopback server before reopening
// MSet so a worker cannot silently fall back to a network fetch.
import AppKit
import WebKit

@main @MainActor struct OfflineCheck {
    enum Failure: Error { case missingAppDirectory, missingPort, renderTimedOut, wrongView, unchangedPalette }

    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task {
            do { try await run(); exit(0) }
            catch { print("Failed", error); exit(1) }
        }
        NSApplication.shared.run()
    }

    static func run() async throws {
        guard CommandLine.arguments.count == 2 else { throw Failure.missingAppDirectory }
        let server = Process(), port = Pipe()
        server.currentDirectoryURL = URL(fileURLWithPath: CommandLine.arguments[1])
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.arguments = ["python3", "-Bu", "-c", """
            import http.server
            class Handler(http.server.SimpleHTTPRequestHandler):
                def log_message(self, *args): pass
                def end_headers(self):
                    self.send_header('Cache-Control', 'no-store')
                    super().end_headers()
            site = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
            print(site.server_port)
            site.serve_forever()
            """]
        server.standardOutput = port
        try server.run()
        defer { if server.isRunning { server.terminate() } }
        let number = String(decoding: port.fileHandleForReading.availableData, as: UTF8.self)
        guard let portNumber = Int(number.trimmingCharacters(in: .newlines)),
              let url = URL(string: "http://127.0.0.1:\(portNumber)/") else { throw Failure.missingPort }

        let frame = NSMakeRect(0, 0, 390, 790)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        let web = WKWebView(frame: frame, configuration: config)
        window.contentView = web
        window.setFrameOrigin(NSMakePoint(-12000, -12000))
        window.orderBack(nil)
        defer { window.close() }

        func render(_ phase: String, after count: Int) async throws -> String {
            for _ in 0..<150 {
                try await Task.sleep(for: .milliseconds(200))
                if web.isLoading { continue }
                _ = try await web.takeSnapshot(configuration: nil)
                let result = try await web.evaluateJavaScript("""
                    (() => {
                        if (location.search !== '?test=\(phase)') return;
                        const f = document.querySelector('iframe')?.contentWindow;
                        const error = f?.document.querySelector('#viewer-error')?.textContent;
                        if (error) throw Error(error);
                        if (document.querySelector('#offline')?.textContent === 'Ready offline' &&
                            f?.performance.getEntriesByName('shared-done').length > \(count) &&
                            f.location.hash === location.hash) return location.hash;
                    })()
                    """)
                if let hash = result as? String, hash.hasPrefix("#view=") { return hash }
            }
            throw Failure.renderTimedOut
        }

        var saved: String?
        for phase in ["online", "offline"] {
            let target = url.appending(queryItems: [URLQueryItem(name: "test", value: phase)])
            web.load(URLRequest(url: target))
            let start = try await render(phase, after: 0)
            if let saved, saved != start { throw Failure.wrongView }
            _ = try await web.evaluateJavaScript(
                "document.querySelector('iframe').contentDocument.querySelector('#next').click()")
            saved = try await render(phase, after: 1)
            guard saved != start else { throw Failure.unchangedPalette }
            print(phase, "rendered", start, "and changed palette")
            if server.isRunning { server.terminate(); server.waitUntilExit() }
        }
    }
}

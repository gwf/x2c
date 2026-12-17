import SwiftUI
import WebKit

@main
struct Player: App {
    var body: some Scene {
        WindowGroup { Applications() }
        #if os(macOS)
        .defaultSize(width: 820, height: 740)
        #endif
    }
}

struct Applications: View {
    private let apps = (Bundle.main.urls(forResourcesWithExtension: "html", subdirectory: nil) ?? [])
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

    var body: some View {
        switch apps.count {
        case 0:
            Text("Copy an exported HTML file into the App folder and rebuild.")
        case 1:
            Export(url: apps[0])
        default:
            NavigationStack {
                List(apps, id: \.self) { url in
                    let name = url.deletingPathExtension().lastPathComponent
                    NavigationLink(name) {
                        Export(url: url).navigationTitle(name)
                    }
                }
                .navigationTitle("x2cui")
            }
        }
    }
}

private struct Export: View {
    let url: URL
    @State private var page: WebPage = {
        var config = WebPage.Configuration()
        config.websiteDataStore = .nonPersistent()
        return WebPage(configuration: config)
    }()

    var body: some View {
        WebView(page).onAppear {
            guard page.url == nil else { return }
            // Read just the selected file. WebKit needs no directory access.
            let html = try? String(contentsOf: url, encoding: .utf8)
            page.load(html: html ?? "Cannot read the bundled application.")
        }
    }
}

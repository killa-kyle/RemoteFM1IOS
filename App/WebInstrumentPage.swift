// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors

import RFMKit
import SwiftUI
import WebKit

enum WebInstrument: String, CaseIterable, Identifiable {
    case shrub = "SHRUB"
    case x0x = "X0X"

    var id: String { rawValue }
    var url: URL {
        switch self {
        case .shrub: URL(string: "https://shrub.audio/editor/")!
        case .x0x: URL(string: "https://charlesvestal.github.io/fm1-x0x/emu/")!
        }
    }
}

/// The site makes its own sound. Leave the firmware running on its timer, with no manager bridge to its flash.
struct WebInstrumentPage: View {
    let instrument: WebInstrument
    let player: CorePlayer
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    @State private var bankHint = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(instrument.rawValue).font(RFMFonts.ui(17, 700)).foregroundStyle(Palette.sheetText)
                Spacer()
                SheetButton("Done", accent: true) { dismiss() }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            if failed {
                Spacer()
                SheetNote("Could not load \(instrument.rawValue). Check your connection and try again.")
                SheetButton("Retry") { failed = false }
                Spacer()
            } else {
                if bankHint { SheetNote("In File, choose Browse Serum 1 Factory Presets.") }
                InstrumentSite(instrument: instrument, failed: $failed, bankHint: $bankHint)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .background(Palette.sheetBackground.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .onAppear { player.setWebInstrument(true) }
        .onDisappear { player.setWebInstrument(false) }
    }
}

private struct InstrumentSite: UIViewRepresentable {
    let instrument: WebInstrument
    @Binding var failed: Bool
    @Binding var bankHint: Bool

    func makeCoordinator() -> Coordinator { Coordinator(site: self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: instrument.url))
        return view
    }

    func updateUIView(_: WKWebView, context _: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.navigationDelegate = nil
        view.stopLoading()
        view.pauseAllMediaPlayback()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let site: InstrumentSite
        private var opened = false
        init(site: InstrumentSite) { self.site = site }

        func webView(_ view: WKWebView, didFinish _: WKNavigation!) {
            // Use the editor's File menu command. Presets are fetched by SHRUB as the player reaches them.
            guard !opened, site.instrument == .shrub, view.url == site.instrument.url else { return }
            opened = true
            // The editor fills the category after startup. Earlier clicks can be lost to its initial patch.
            view.callAsyncJavaScript("""
                const category = document.getElementById('preset-cat');
                const item = document.getElementById('s1factory');
                if (!category || !item) return false;
                const wait = () => new Promise(resolve => setTimeout(resolve, 100));
                for (let i = 0; i < 100 && !category.textContent.trim(); i++) await wait();
                if (!category.textContent.trim() || item.disabled) return false;
                item.click();
                for (let i = 0; i < 100 && !category.textContent.includes('/'); i++) await wait();
                return category.textContent.includes('/');
                """, arguments: [:], in: nil, in: .page) { [weak self] result in
                    self?.site.bankHint = (try? result.get() as? Bool) != true
                }
        }

        func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { site.failed = true }
        }

        func webView(_: WKWebView, didFail _: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { site.failed = true }
        }

        func webViewWebContentProcessDidTerminate(_: WKWebView) { site.failed = true }
    }
}

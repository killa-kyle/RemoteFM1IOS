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
            guard !opened, view.url == site.instrument.url else { return }
            opened = true
            switch site.instrument {
            case .shrub:
                view.callAsyncJavaScript(Self.shrub, arguments: [:], in: nil, in: .page) { [weak self] result in
                    self?.site.bankHint = (try? result.get() as? Bool) != true
                }
            case .x0x:
                view.callAsyncJavaScript(Self.x0x, arguments: [:], in: nil, in: .page, completionHandler: nil)
            }
        }

        // Wait for the initial patch before opening the bank. Use the menu directly, even for a distant
        // preset. Keep the selection in the site's WebKit storage and check its name in case the list moved.
        private static let shrub = """
            const category = document.getElementById('preset-cat');
            const name = document.getElementById('preset-name');
            const menu = document.getElementById('preset');
            const factory = document.getElementById('s1factory');
            if (!category || !name || !menu || !factory) return false;
            const key = 'rfm1.shrub.preset';
            let saved;
            try { saved = JSON.parse(localStorage.getItem(key)); } catch {}
            const waitFor = async ready => {
                for (let i = 0; i < 100 && !ready(); i++) await new Promise(r => setTimeout(r, 100));
                return ready();
            };
            const position = () => parseInt(category.textContent, 10);
            const serum = () => category.textContent.includes('/');
            if (!await waitFor(position)) return false;
            if (saved?.serum !== false) {
                factory.click();
                if (!await waitFor(serum)) return false;
            }
            if (saved?.name && name.textContent !== saved.name) {
                menu.click();
                const rows = [...document.querySelectorAll('.menu .menu-item')];
                const matches = row => row?.textContent.trim().split(/  +/).pop() === saved.name;
                const row = rows[saved.position - 1];
                const target = matches(row) ? row : rows.find(matches);
                if (target) target.click();
                else document.body.click();
            }
            new MutationObserver(() => {
                if (position() && name.textContent) {
                    localStorage.setItem(key, JSON.stringify({
                        position: position(), name: name.textContent, serum: serum()
                    }));
                }
            }).observe(menu, {childList: true, characterData: true, subtree: true});
            return true;
            """

        // X0X starts at pattern 1. After Switch on, turn PRESETS and listen for pattern announcements.
        // SAVE belongs to the player: changing patterns must never write the contents of a pattern.
        private static let x0x = """
            const pattern = document.getElementById('live-p');
            const knob = document.querySelector('[aria-label="PRESETS"]');
            const status = document.getElementById('status');
            if (!pattern || !knob || !status) return;
            const key = 'rfm1.x0x.pattern';
            const start = new MutationObserver(async () => {
                if (status.textContent.trim() !== 'On.') return;
                start.disconnect();
                const wait = () => new Promise(r => setTimeout(r, 80));
                await wait();
                const saved = Number(localStorage.getItem(key));
                if (Number.isInteger(saved) && saved <= 128) {
                    for (let n = 1; n < saved; n++) {
                        for (const type of ['keydown', 'keyup'])
                            knob.dispatchEvent(new KeyboardEvent(type, {key:'ArrowUp', code:'ArrowUp', bubbles:true}));
                        await wait();
                    }
                }
                new MutationObserver(() => {
                    const match = pattern.textContent.trim().match(/^pattern ([0-9]+)$/);
                    if (match) localStorage.setItem(key, match[1]);
                }).observe(pattern, {childList: true, characterData: true, subtree: true});
            });
            start.observe(status, {childList: true, characterData: true, subtree: true});
            """

        func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { site.failed = true }
        }

        func webView(_: WKWebView, didFail _: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { site.failed = true }
        }

        func webViewWebContentProcessDidTerminate(_: WKWebView) { site.failed = true }
    }
}

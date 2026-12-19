import SwiftUI

private struct ExternalLinkItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ContentView: View {
    @StateObject private var scriptManager = ScriptManager()
    @StateObject private var webViewStore = WebViewStore()

    @State private var showUtilitySheet = false
    @State private var externalLink: ExternalLinkItem?

    var body: some View {
        InstagramWebView(
            store: webViewStore,
            css: scriptManager.activeCSS,
            js: scriptManager.activeJS,
            scriptRevision: scriptManager.scriptRevision,
            onOpenExternalURL: { url in
                externalLink = ExternalLinkItem(url: url)
            }
        )
        .background(Color(.systemBackground).ignoresSafeArea())
        .task {
            await scriptManager.refreshRemoteScripts()
        }
        .onShake {
            showUtilitySheet = true
        }
        .sheet(isPresented: $showUtilitySheet) {
            UtilitySheetView(
                scriptManager: scriptManager,
                webViewStore: webViewStore
            )
            .presentationDetents([.medium])
        }
        .sheet(item: $externalLink) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
    }
}

private struct UtilitySheetView: View {
    @ObservedObject var scriptManager: ScriptManager
    @ObservedObject var webViewStore: WebViewStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLogoutConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                Section("État du filtre Instalite") {
                    LabeledContent("Source", value: scriptManager.sourceLabel)
                    LabeledContent("Version", value: "v\(scriptManager.scriptVersion)")
                    if let lastUpdated = scriptManager.lastUpdatedAt {
                        LabeledContent("Dernière synchro") {
                            Text(lastUpdated, style: .relative)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let status = scriptManager.lastStatusMessage {
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Actions") {
                    Button {
                        Task {
                            let changed = await scriptManager.refreshRemoteScripts()
                            if !changed {
                                webViewStore.reapplyScripts(
                                    css: scriptManager.activeCSS,
                                    js: scriptManager.activeJS
                                )
                            }
                        }
                    } label: {
                        HStack {
                            Label("Mettre à jour les scripts depuis GitHub", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if scriptManager.isUpdating {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(scriptManager.isUpdating)

                    Button {
                        webViewStore.reload()
                        dismiss()
                    } label: {
                        Label("Recharger Instagram", systemImage: "arrow.clockwise")
                    }

                    Button {
                        webViewStore.goHome()
                        dismiss()
                    } label: {
                        Label("Retour à l'accueil", systemImage: "house")
                    }

                    Button {
                        Task {
                            await webViewStore.clearWebCache(includeCookies: false)
                            dismiss()
                        }
                    } label: {
                        Label("Vider le cache (sans déconnexion)", systemImage: "trash")
                    }
                }

                Section("Dépannage") {
                    Button {
                        scriptManager.resetToBundledScripts()
                    } label: {
                        Label("Revenir aux scripts embarqués", systemImage: "arrow.uturn.backward")
                    }

                    Button(role: .destructive) {
                        showLogoutConfirmation = true
                    } label: {
                        Label("Réinitialiser la session (déconnexion)", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("Instalite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog(
                "Effacer les cookies et se déconnecter d'Instagram ?",
                isPresented: $showLogoutConfirmation,
                titleVisibility: .visible
            ) {
                Button("Se déconnecter", role: .destructive) {
                    Task {
                        await webViewStore.clearWebCache(includeCookies: true)
                        dismiss()
                    }
                }
                Button("Annuler", role: .cancel) {}
            }
        }
    }
}

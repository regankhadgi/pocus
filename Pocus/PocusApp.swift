import SwiftUI

@main
@MainActor
struct PocusApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(PocusMacDelegate.self) private var mac
    #else
    @StateObject private var controller = TimerController()
    #endif

    var body: some Scene {
        #if os(macOS)
        Window("Pocus", id: PocusMacDelegate.windowID) {
            MacDashboard(delegate: mac)
                .frame(minWidth: 410, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 950, height: 710)
        #else
        WindowGroup {
            Dashboard(controller: controller)
        }
        #endif
    }
}

#if os(macOS)
private struct MacDashboard: View {
    @Environment(\.openWindow) private var openWindow
    @State private var showingPhoneSync = false
    let delegate: PocusMacDelegate

    var body: some View {
        Dashboard(controller: delegate.controller, onPhoneSync: delegate.controller.containerIdentifier == nil
            ? { showingPhoneSync = true }
            : nil)
            .environmentObject(delegate.macFocus)
            .sheet(isPresented: $showingPhoneSync) {
                WiFiSyncSheet(server: delegate.wifiSync)
            }
            .onAppear {
                delegate.openDashboard = { [openWindow] in
                    openWindow(id: PocusMacDelegate.windowID)
                }
            }
    }
}
#endif

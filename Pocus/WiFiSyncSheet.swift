#if os(macOS)
import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct WiFiSyncSheet: View {
    @ObservedObject var server: WiFiSyncServer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("iPhone Wi-Fi sync")
                .font(.system(.title, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            if let url = server.pairingURL {
                Text("Scan with your iPhone Camera. Keep Pocus running on your Mac and both devices on the same Wi-Fi.")
                    .foregroundStyle(.secondary)
                if let graphic = qrCode(for: url) {
                    Image(nsImage: graphic)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 172, height: 172)
                        .padding(12)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("QR code for the iPhone companion")
                        .frame(maxWidth: .infinity)
                }
                Text("Anyone with this link on your network can control the timer and see focus history.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Copy link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    }
                    Button("New link") { server.renewLink() }
                    Spacer()
                    Button("Stop sharing", role: .destructive) { server.stop() }
                }
            } else {
                Text("Connect your iPhone and Mac to the same private Wi-Fi network to share the timer and focus history.")
                    .foregroundStyle(.secondary)
                if let error = server.error {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                Button(server.isStarting ? "Starting…" : "Start Wi-Fi sync") { server.start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(server.isStarting)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 410)
    }

    private func qrCode(for url: URL) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let output = filter.outputImage?.transformed(by: .init(scaleX: 8, y: 8)),
              let graphic = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: graphic, size: output.extent.size)
    }
}
#endif

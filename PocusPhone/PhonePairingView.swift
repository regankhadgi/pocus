import AVFoundation
import SwiftUI
import UIKit
import Vision
import VisionKit

struct PhonePairingView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var scanning = false
    @State private var problem: String?

    let isPaired: Bool
    let connect: (WiFiPairing) -> Void
    let disconnect: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("On your Mac, open Pocus, select iPhone, and start Wi-Fi sync. Connect both devices to the same private Wi-Fi.")
                        .foregroundStyle(.secondary)
                    if DataScannerViewController.isSupported {
                        Button {
                            Task { await beginScanning() }
                        } label: {
                            Label("Scan Mac pairing code", systemImage: "qrcode.viewfinder")
                        }
                    }
                } header: {
                    Text("Pair with your Mac")
                }
                Section {
                    TextField("Paste the Pocus pairing link", text: $input)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { accept(input) }
                    Button("Connect") { accept(input) }
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let problem {
                    Text(problem).foregroundStyle(.orange)
                }
                if isPaired {
                    Button("Disconnect from Mac", role: .destructive, action: disconnect)
                }
            }
            .navigationTitle(isPaired ? "Pairing" : "Pocus")
            .toolbar {
                if isPaired {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            NavigationStack {
                PairingScanner(onMatch: { link in
                    scanning = false
                    accept(link)
                }, onFailure: {
                    scanning = false
                    problem = "The camera is unavailable. Paste the pairing link from Pocus on your Mac."
                })
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Scan Pocus QR code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { scanning = false }
                    }
                }
            }
        }
    }

    private func beginScanning() async {
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        default: allowed = false
        }
        if allowed, DataScannerViewController.isAvailable {
            problem = nil
            scanning = true
        } else {
            problem = "Allow camera access in Settings, or paste the pairing link."
        }
    }

    private func accept(_ link: String) {
        guard let pairing = WiFiPairing(link) else {
            problem = "Use the pairing link shown in Pocus on your Mac."
            return
        }
        problem = nil
        connect(pairing)
    }
}

private struct PairingScanner: UIViewControllerRepresentable {
    let onMatch: (String) -> Void
    let onFailure: () -> Void

    func makeUIViewController(context: Context) -> ScannerHost {
        ScannerHost(onMatch: onMatch, onFailure: onFailure)
    }

    func updateUIViewController(_ viewController: ScannerHost, context: Context) {}

    final class ScannerHost: UIViewController, DataScannerViewControllerDelegate {
        private let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                         recognizesMultipleItems: false,
                                                         isHighlightingEnabled: true)
        private let onMatch: (String) -> Void
        private let onFailure: () -> Void
        private var finished = false

        init(onMatch: @escaping (String) -> Void, onFailure: @escaping () -> Void) {
            self.onMatch = onMatch
            self.onFailure = onFailure
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { return nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            scanner.delegate = self
            addChild(scanner)
            scanner.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(scanner.view)
            NSLayoutConstraint.activate([
                scanner.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                scanner.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                scanner.view.topAnchor.constraint(equalTo: view.topAnchor),
                scanner.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
            scanner.didMove(toParent: self)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            do { try scanner.startScanning() } catch { onFailure() }
        }

        override func viewWillDisappear(_ animated: Bool) {
            scanner.stopScanning()
            super.viewWillDisappear(animated)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !finished else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item,
                   let link = barcode.payloadStringValue, WiFiPairing(link) != nil {
                    finished = true
                    scanner.stopScanning()
                    onMatch(link)
                    return
                }
            }
        }
    }
}

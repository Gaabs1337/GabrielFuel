import SwiftUI
import AVFoundation

struct BarcodeScannerView: View {
    let onScan: (String) -> Void
    /// External control: parent flips this off when presenting a sheet over the scanner
    /// (portion picker, "not found" dialog) and back on when the sheet dismisses. The
    /// AVCaptureSession is paused while inactive so the live feed doesn't keep running
    /// behind the modal sheet — was the root cause of the "video bleibt offen" bug.
    @Binding var isActive: Bool
    /// Called when the user cancels an in-flight product lookup from the overlay.
    var onCancelLookup: (() -> Void)? = nil
    @State private var coordinator: ScannerCoordinator?
    @State private var torchOn: Bool = false
    @State private var lastScanned: String?
    @State private var isProcessing: Bool = false
    /// True when camera access is denied/restricted — drives the explainer overlay.
    /// Previously the session setup just bailed silently and users saw a black
    /// screen that looked like a crash.
    @State private var cameraDenied: Bool = false

    var body: some View {
        ZStack {
            ScannerRepresentable(coordinator: $coordinator, onScan: handleScan)
                .ignoresSafeArea()

            // Overlay
            GeometryReader { geo in
                let scanRect = CGRect(
                    x: geo.size.width * 0.1,
                    y: geo.size.height * 0.3,
                    width: geo.size.width * 0.8,
                    height: geo.size.height * 0.25
                )
                ScanOverlay(rect: scanRect)
            }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button(action: toggleTorch) {
                        Image(systemName: torchOn ? "bolt.fill" : "bolt.slash.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .padding(12)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                    .padding()
                }
            }

            // Full-screen "Suche Produkt…" overlay while the OFF lookup is in flight.
            // Covers the (now frozen) camera preview so the user never sees a stale feed
            // before the portion sheet is presented.
            if isProcessing {
                Color.black.opacity(0.65)
                    .ignoresSafeArea()
                VStack(spacing: 16) {
                    ProgressView("Suche Produkt…")
                        .tint(.white)
                        .foregroundStyle(.white)
                        .padding(20)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    Button("Abbrechen") { cancelLookup() }
                        .font(.appHeadline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                }
            }

            if cameraDenied {
                Color.black.ignoresSafeArea()
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.white.opacity(0.7))
                    Text("Kein Kamerazugriff")
                        .font(.appHeadline)
                        .foregroundStyle(.white)
                    Text("Erlaube GabrielFuel den Kamerazugriff in den Einstellungen, um Barcodes zu scannen.")
                        .font(.appCaption)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button("Einstellungen öffnen") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.appHeadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.top, 8)
                }
            }
        }
        .onChange(of: isActive) { _, nowActive in
            if nowActive {
                coordinator?.startSession()
                // Allow re-scanning the same barcode after the user dismisses the sheet.
                lastScanned = nil
                isProcessing = false
            } else {
                setTorch(false)
                coordinator?.stopSession()
            }
        }
        .onAppear { checkCameraAuthorization() }
        .onDisappear {
            setTorch(false)
            coordinator?.stopSession()
        }
    }

    /// Surfaces denied camera access instead of failing silently; requests access
    /// on first use and (re)starts the capture session once it's granted.
    private func checkCameraAuthorization() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraDenied = false
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    cameraDenied = !granted
                    if granted { coordinator?.startAfterPermissionGranted() }
                }
            }
        default:
            cameraDenied = true
        }
    }

    private func cancelLookup() {
        isProcessing = false
        lastScanned = nil
        coordinator?.startSession()
        onCancelLookup?()
    }

    private func handleScan(_ barcode: String) {
        guard barcode != lastScanned, !isProcessing else { return }
        lastScanned = barcode
        isProcessing = true
        // Freeze the live preview the instant we have a hit so the user isn't staring
        // at a still-active camera while the OFF lookup runs / portion sheet opens.
        coordinator?.stopSession()
        let gen = UIImpactFeedbackGenerator(style: .heavy)
        gen.impactOccurred()
        onScan(barcode)
    }

    private func toggleTorch() {
        setTorch(!torchOn)
    }

    private func setTorch(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video),
              device.hasTorch else {
            torchOn = false
            return
        }
        let targetMode: AVCaptureDevice.TorchMode = on ? .on : .off
        guard device.isTorchModeSupported(targetMode) else {
            torchOn = false
            return
        }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.torchMode = targetMode
            torchOn = on
        } catch {
            // Device busy / lock unavailable — leave the torch state unchanged.
        }
    }
}

struct ScanOverlay: View {
    let rect: CGRect

    var body: some View {
        Canvas { context, size in
            // Dim everything outside scan rect
            var path = Path(CGRect(origin: .zero, size: size))
            path.addRect(rect)
            context.fill(path, with: .color(.black.opacity(0.5)), style: .init(eoFill: true))

            // Corner brackets
            let len: CGFloat = 20
            let corners: [(CGPoint, [(CGFloat, CGFloat)])] = [
                (CGPoint(x: rect.minX, y: rect.minY), [(len, 0), (0, len)]),
                (CGPoint(x: rect.maxX, y: rect.minY), [(-len, 0), (0, len)]),
                (CGPoint(x: rect.minX, y: rect.maxY), [(len, 0), (0, -len)]),
                (CGPoint(x: rect.maxX, y: rect.maxY), [(-len, 0), (0, -len)])
            ]
            for (origin, directions) in corners {
                for (dx, dy) in directions {
                    var p = Path()
                    p.move(to: origin)
                    p.addLine(to: CGPoint(x: origin.x + dx, y: origin.y + dy))
                    context.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 3))
                }
            }
        }
    }
}

// MARK: - UIViewRepresentable

/// Custom UIView that keeps the AVCaptureVideoPreviewLayer filling its bounds
/// after any layout pass (e.g. device rotation, sheet resizing).
class ScannerContainerView: UIView {
    var previewLayer: AVCaptureVideoPreviewLayer?

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}

struct ScannerRepresentable: UIViewRepresentable {
    @Binding var coordinator: ScannerCoordinator?
    let onScan: (String) -> Void

    func makeCoordinator() -> ScannerCoordinator {
        ScannerCoordinator(onScan: onScan)
    }

    func makeUIView(context: Context) -> ScannerContainerView {
        let view = ScannerContainerView()
        let c = context.coordinator
        DispatchQueue.main.async { coordinator = c }
        c.setupSession(in: view)
        return view
    }

    func updateUIView(_ uiView: ScannerContainerView, context: Context) {
        // Frame is kept current via ScannerContainerView.layoutSubviews.
    }
}

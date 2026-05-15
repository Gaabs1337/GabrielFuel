import SwiftUI
import AVFoundation

struct BarcodeScannerView: View {
    let onScan: (String) -> Void
    @State private var coordinator: ScannerCoordinator?
    @State private var torchOn: Bool = false
    @State private var lastScanned: String?
    @State private var isProcessing: Bool = false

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
                if isProcessing {
                    ProgressView("Suche Produkt…")
                        .padding()
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.bottom)
                }
            }
        }
    }

    private func handleScan(_ barcode: String) {
        guard barcode != lastScanned, !isProcessing else { return }
        lastScanned = barcode
        isProcessing = true
        let gen = UIImpactFeedbackGenerator(style: .heavy)
        gen.impactOccurred()
        onScan(barcode)
        // Reset after delay
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await MainActor.run {
                isProcessing = false
                lastScanned = nil
            }
        }
    }

    private func toggleTorch() {
        guard let device = AVCaptureDevice.default(for: .video),
              device.hasTorch else { return }
        try? device.lockForConfiguration()
        torchOn.toggle()
        device.torchMode = torchOn ? .on : .off
        device.unlockForConfiguration()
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

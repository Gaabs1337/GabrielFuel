import Foundation
import AVFoundation
import UIKit

class ScannerCoordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    let onScan: (String) -> Void
    private var captureSession: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    /// Kept so the session can be configured lazily once camera permission arrives
    /// (setup runs in makeUIView, which can precede the user's permission answer).
    private weak var hostView: UIView?

    init(onScan: @escaping (String) -> Void) {
        self.onScan = onScan
    }

    func setupSession(in view: UIView) {
        hostView = view
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        configureSession()
    }

    /// Called after the user grants camera access mid-flow: builds the session that
    /// `setupSession` skipped and starts it.
    func startAfterPermissionGranted() {
        configureSession()
        startSession()
    }

    private func configureSession() {
        guard captureSession == nil, let view = hostView else { return }
        let session = AVCaptureSession()

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
        output.metadataObjectTypes = [.ean8, .ean13, .upce, .code128]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        // If the host view is our ScannerContainerView, give it a reference so
        // layoutSubviews can keep the frame current across rotations.
        if let container = view as? ScannerContainerView {
            container.previewLayer = layer
        }

        // Only publish a fully-configured session — a half-built one (input guard
        // failed) used to leave `captureSession` non-nil and start an empty feed.
        captureSession = session

        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }

    /// Pauses the capture session — used after a successful scan so the live preview
    /// freezes while the portion-picker sheet is presented. Safe to call from main.
    func stopSession() {
        guard let session = captureSession, session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            session.stopRunning()
        }
    }

    /// Resumes the capture session after a sheet dismissal. No-op if already running.
    func startSession() {
        guard let session = captureSession, !session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let barcode = obj.stringValue else { return }
        onScan(barcode)
    }

    deinit {
        captureSession?.stopRunning()
    }
}

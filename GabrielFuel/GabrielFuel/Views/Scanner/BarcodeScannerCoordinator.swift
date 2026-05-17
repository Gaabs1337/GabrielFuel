import Foundation
import AVFoundation
import UIKit

class ScannerCoordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    let onScan: (String) -> Void
    private var captureSession: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?

    init(onScan: @escaping (String) -> Void) {
        self.onScan = onScan
    }

    func setupSession(in view: UIView) {
        let session = AVCaptureSession()
        captureSession = session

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

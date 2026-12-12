import Foundation
import AVFoundation
import UIKit

class ScannerCoordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    var onScan: (String) -> Void
    private let sessionQueue = DispatchQueue(label: "com.gabrielfuel.scanner.session", qos: .userInitiated)
    private var captureSession: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    /// Kept so the session can be configured lazily once camera permission arrives
    /// (setup runs in makeUIView, which can precede the user's permission answer).
    private weak var hostView: UIView?
    private var isConfiguring = false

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
    }

    private func configureSession() {
        guard captureSession == nil, !isConfiguring, let view = hostView else { return }
        isConfiguring = true
        let session = AVCaptureSession()

        sessionQueue.async { [weak self, weak view] in
            guard let self else { return }
            session.beginConfiguration()
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                session.commitConfiguration()
                DispatchQueue.main.async { self.isConfiguring = false }
                return
            }
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                DispatchQueue.main.async { self.isConfiguring = false }
                return
            }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            let supported = output.availableMetadataObjectTypes
            let desired: [AVMetadataObject.ObjectType] = [.ean8, .ean13, .upce, .code128]
            output.metadataObjectTypes = desired.filter { supported.contains($0) }
            session.commitConfiguration()

            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else {
                    session.stopRunning()
                    return
                }
                let layer = AVCaptureVideoPreviewLayer(session: session)
                layer.videoGravity = .resizeAspectFill
                layer.frame = view.bounds
                view.layer.addSublayer(layer)
                self.previewLayer = layer
                if let container = view as? ScannerContainerView {
                    container.previewLayer = layer
                }
                self.captureSession = session
                self.isConfiguring = false
            }

            session.startRunning()
        }
    }

    /// Pauses the capture session — used after a successful scan so the live preview
    /// freezes while the portion-picker sheet is presented. Safe to call from main.
    func stopSession() {
        let session = captureSession
        sessionQueue.async { [weak self] in
            guard let active = session ?? self?.captureSession, active.isRunning else { return }
            active.stopRunning()
        }
    }

    /// Resumes the capture session after a sheet dismissal. No-op if already running.
    func startSession() {
        let session = captureSession
        sessionQueue.async { [weak self] in
            guard let active = session ?? self?.captureSession, !active.isRunning else { return }
            active.startRunning()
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
        let session = captureSession
        let queue = sessionQueue
        queue.async {
            if session?.isRunning == true {
                session?.stopRunning()
            }
        }
    }
}

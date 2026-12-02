import AVFoundation
import SwiftUI
import UIKit

/// Park yeri fotoğrafı: önce kamera iznine bakar, izin yoksa nedenini söyler; varsa kamerayı açar.
/// Tam ekran açılmalı (`fullScreenCover`): kamera yarım sayfa (sheet) içinde bazı cihazlarda siyah görünür.
struct CameraCaptureView: View {
    let onPick: (UIImage) -> Void
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)
    @Environment(\.dismiss) private var dismiss

    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        Group {
            if !hasCamera || status == .authorized {
                CameraPicker(onPick: onPick)
                    .ignoresSafeArea()
            } else if status == .notDetermined {
                ProgressView()
                    .task {
                        _ = await AVCaptureDevice.requestAccess(for: .video)
                        status = AVCaptureDevice.authorizationStatus(for: .video)
                    }
            } else {
                ContentUnavailableView {
                    Label("Kamera izni kapalı", systemImage: "camera.fill")
                } description: {
                    Text("Park yerinin fotoğrafını çekebilmem için Ayarlar'dan Yol Arkadaşı'na kamera izni ver.")
                } actions: {
                    Button("Ayarları aç") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Kapat") { dismiss() }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            // Ayarlardan dönünce izni yeniden oku.
            status = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }
}

/// Kamerayla tek fotoğraf çeker (simülatörde kamera olmadığı için galeri açılır).
struct CameraPicker: UIViewControllerRepresentable {
    let onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPick(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

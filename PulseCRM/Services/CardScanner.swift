import SwiftUI
import Vision
import VisionKit
import PhotosUI

/// OCR визиток: камера (VisionKit) или фото из галереи → текст → ИИ разбирает в контакт.
enum TextRecognizer {
    static func recognize(_ image: UIImage) async throws -> String {
        guard let cgImage = image.cgImage else { throw AIError("Не удалось прочитать изображение") }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ru-RU", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation)
            try handler.perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: "\n")
        }.value
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

struct DocumentCameraView: UIViewControllerRepresentable {
    let onScan: (UIImage) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan, onCancel: onCancel) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: (UIImage) -> Void
        let onCancel: () -> Void
        init(onScan: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onScan = onScan
            self.onCancel = onCancel
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount > 0 else { onCancel(); return }
            onScan(scan.imageOfPage(at: 0))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onCancel() }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { onCancel() }
    }
}

/// Лист «Скан визитки»: снимает или выбирает фото, распознаёт текст, ИИ возвращает контакт.
struct CardScanSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AIService.self) private var ai
    let onResult: (CaptureResult.Person) -> Void

    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var working = false
    @State private var status = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay {
                            if working {
                                RoundedRectangle(cornerRadius: 16).fill(.black.opacity(0.35))
                                ScanLine()
                            }
                        }
                } else {
                    Image(systemName: "person.text.rectangle")
                        .font(.system(size: 64))
                        .foregroundStyle(Theme.aiGradient)
                        .padding(.top, 30)
                    Text("Сфотографируйте визитку — ИИ сам заполнит контакт")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }

                if working {
                    HStack { ThinkingDots(); Text(status).font(.subheadline) }
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center) }

                Spacer()

                VStack(spacing: 12) {
                    if VNDocumentCameraViewController.isSupported {
                        Button { showCamera = true } label: {
                            Label("Сканировать камерой", systemImage: "camera.viewfinder")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                                .foregroundStyle(.white)
                                .background(Theme.aiGradient, in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Выбрать фото", systemImage: "photo.on.rectangle")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .disabled(working)
            }
            .padding()
            .background(Theme.background)
            .navigationTitle("Скан визитки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
            .fullScreenCover(isPresented: $showCamera) {
                DocumentCameraView { scanned in
                    showCamera = false
                    Task { await process(scanned) }
                } onCancel: {
                    showCamera = false
                }
                .ignoresSafeArea()
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        await process(img)
                    }
                }
            }
        }
    }

    private func process(_ img: UIImage) async {
        image = img
        working = true
        error = nil
        defer { working = false }
        do {
            status = "Распознаю текст…"
            let text = try await TextRecognizer.recognize(img)
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                error = "На фото не найден текст. Попробуйте ещё раз при хорошем освещении."
                return
            }
            status = "ИИ разбирает визитку…"
            let result = try await ai.provider.parseCapture(text, source: .businessCard, knownContacts: [])
            Haptics.success()
            onResult(result.contact)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ScanLine: View {
    @State private var y: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(LinearGradient(colors: [.clear, Theme.pink, .clear], startPoint: .leading, endPoint: .trailing))
                .frame(height: 3)
                .shadow(color: Theme.pink, radius: 8)
                .offset(y: y * geo.size.height)
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.2).repeatForever()) { y = 1 }
                }
        }
    }
}

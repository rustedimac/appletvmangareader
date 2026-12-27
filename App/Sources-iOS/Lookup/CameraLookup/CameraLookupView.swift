import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import MangaCore

/// Camera Look Up (docs/LOOKUP.md, "Camera Look Up"): a photo of a printed
/// page, taken with the camera or picked from Photos, opens here; a tap on
/// Japanese text opens the same Look Up panel as the reader, on the bubble
/// under the finger. The photo is kept in memory only, never saved, and
/// nothing leaves the device. iPhone and iPad.
struct CameraLookupView: View {
    /// The Mac: a picture chosen or dropped, instead of a photo.
    var picture: Data?
    var onClose: () -> Void
    @Environment(AppModel.self) private var model
    @State private var lookup: LookupSession?
    @State private var photo: CameraPhoto?
    @State private var showsCamera = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var showsPicker = false
    /// The camera is off for this app (Settings > Privacy).
    @State private var cameraDenied = false
    /// Under a tap: Look Up is reading there.
    @State private var reading: CGPoint?
    @State private var note: Note? = .hint

    enum Note: Equatable {
        case hint, nothingThere, photoFailed
    }

    static var canTakePhotos: Bool { !Platform.isMac && UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let photo, let lookup {
                CameraPhotoPage(photo: photo, lookup: lookup, reading: reading) { tapped($0, in: photo, lookup) }
                    .padding(.top, Size.minTarget + Space.l)
                    .padding(.bottom, Space.xxl + Space.l)
            } else {
                // Scrolls only where it doesn't fit (large text).
                ViewThatFits(in: .vertical) {
                    start
                    ScrollView { start }
                }
            }
        }
        .overlay(alignment: .bottom) { noteLine }
        // Hidden while the panel is open: the page moves up under them on
        // iPhone, and on a wide iPad they would sit over the side panel's
        // close button. The panel's own close comes first.
        .overlay(alignment: .top) {
            if lookup?.isPanelPresented != true {
                HStack {
                    ModalCloseButton(action: close)
                        .accessibilityIdentifier("cameraLookup.close")
                    Spacer()
                    if photo != nil { newPhotoMenu }
                }
                .padding(.horizontal, Space.m)
                .padding(.top, Space.s)
            }
        }
        .lookupPanel(lookup)
        // No status bar over the photo, as in Camera: the page moves up to
        // clear the panel and would slide under the clock.
        .statusBarHidden()
        .closesOnEscape(close)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showsCamera) {
            CameraCapture { image in
                showsCamera = false
                if let image { Task { await use(.camera(image)) } }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showsPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    note = .photoFailed
                    return
                }
                await use(.data(data))
            }
        }
        .task {
            // Runs again when the camera's cover closes: keep the session
            // that holds the photo.
            guard lookup == nil else { return }
            let session = LookupSession(isGuest: model.isGuest)
            session.languageSetting = model.defaultReaderSettings.lookUpLanguage
            // A language picked here becomes the default, as in the reader.
            session.onChooseLanguage = { [model] language in
                model.setDefaultReaderSettings(model.defaultReaderSettings.with(\.lookUpLanguage, language))
            }
            lookup = session
            if let picture { await use(.data(picture)) }
            if UITestingSeed.cameraLookUpSample {
                await use(.data(DemoJapanesePage.pngData(page: 0, size: CGSize(width: DemoMangaServer.japanesePage.width,
                                                                                height: DemoMangaServer.japanesePage.height))))
            }
        }
        .onChange(of: lookup?.isPanelPresented) { _, open in
            if open == true { note = nil }
        }
    }

    // MARK: Start

    /// Before a photo: what this is, and the two ways to get one.
    private var start: some View {
        VStack(spacing: Space.l) {
            Image(panelName: "camera")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Look Up a Printed Page")
                .font(AppFont.ui(.title3, weight: .semibold))
            Text(DeviceName.words("Take a photo of a page with Japanese text, then tap a speech bubble to look up its words. The photo stays on this device and isn\u{2019}t saved."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Size.messageText)
            VStack(spacing: Space.m) {
                if Self.canTakePhotos {
                    Button(action: takePhoto) {
                        Label("Take Photo", panelImage: "camera").frame(maxWidth: .infinity)
                    }
                    .filledButtonStyle()
                    .disabled(cameraDenied)
                    .accessibilityIdentifier("cameraLookup.takePhoto")
                }
                Button { showsPicker = true } label: {
                    Label("Choose Photo", panelImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("cameraLookup.choosePhoto")
            }
            .controlSize(.large)
            .frame(maxWidth: Size.messageText)
            if cameraDenied {
                VStack(spacing: Space.s) {
                    Text("Camera access is off for ato\u{3002}Reader.")
                        .foregroundStyle(.secondary)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .accessibilityIdentifier("cameraLookup.openSettings")
                }
            }
        }
        .padding(Space.xl)
    }

    /// Over the photo: take or choose another one.
    private var newPhotoMenu: some View {
        Menu {
            if Self.canTakePhotos {
                Button(action: takePhoto) { Label("Take Photo", panelImage: "camera") }
                    .disabled(cameraDenied)
            }
            Button { showsPicker = true } label: { Label("Choose Photo", panelImage: "photo.on.rectangle") }
        } label: {
            Image(panelName: "camera")
                .font(AppFont.ui(.body, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .foregroundStyle(.primary)
        .glassChrome(in: Circle())
        .accessibilityLabel("New Photo")
        .accessibilityIdentifier("cameraLookup.newPhoto")
    }

    /// One quiet line under the photo: how to use it, or why a tap found nothing.
    @ViewBuilder
    private var noteLine: some View {
        if let note, photo != nil || note == .photoFailed, lookup?.isPanelPresented != true {
            Text(Self.text(note))
                .font(AppFont.ui(.subheadline))
                .multilineTextAlignment(.center)
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
                .infoPlate(in: Capsule())
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.m)
                .accessibilityIdentifier("cameraLookup.note")
        }
    }

    static func text(_ note: Note) -> String {
        switch note {
        case .hint: return DeviceName.words("Tap Japanese text to look it up.")
        case .nothingThere: return DeviceName.words("No Japanese text there. Tap a speech bubble, or take the photo closer in good light.")
        case .photoFailed: return "That photo couldn\u{2019}t be opened."
        }
    }

    // MARK: Actions

    private func close() {
        lookup?.dismiss()
        onClose()
    }

    /// Asks for the camera the first time; a refusal shows the way to Settings.
    private func takePhoto() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: showsCamera = true
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in
                    cameraDenied = !granted
                    if granted { showsCamera = true }
                }
            }
        default: cameraDenied = true
        }
    }

    /// Shrinks the photo off the main thread, then shows it.
    private func use(_ source: CameraPhoto.Source) async {
        guard let picture = await Task.detached(priority: .userInitiated, operation: { CameraPhoto(source) }).value else {
            note = .photoFailed
            return
        }
        lookup?.dismiss()
        photo = picture
        note = .hint
        lookup?.register(page: picture.id, source: .image(picture.image))
        if UIAccessibility.isVoiceOverRunning, let lookup {
            Task { await lookup.recognizeForVoiceOver(page: picture.id) }
        }
    }

    /// A tap on the photo: on Japanese text, Look Up opens on its bubble;
    /// elsewhere the panel closes, or the line says nothing was found.
    private func tapped(_ point: CGPoint, in photo: CameraPhoto, _ lookup: LookupSession) {
        guard reading == nil, let spot = lookup.spot(atScreen: point) else { return }
        reading = point
        Task {
            let hit = await lookup.read(at: spot)
            reading = nil
            guard self.photo?.id == photo.id else { return }
            if let hit {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                lookup.select(hit)
            } else if lookup.isPanelPresented {
                lookup.dismiss()
            } else {
                note = .nothingThere
            }
        }
    }
}

/// A photo for Camera Look Up: upright and at most `maxPixels` on its long
/// side, so a 48 MP photo reads as fast as a manga page. Memory only.
struct CameraPhoto: Equatable, @unchecked Sendable {
    let id: String
    let image: CGImage

    static let maxPixels = 2400

    enum Source: @unchecked Sendable {
        /// A file from Photos: decoded straight to the small size (ImageIO),
        /// never in full.
        case data(Data)
        /// The camera's photo, already decoded by the system.
        case camera(UIImage)
    }

    init?(_ source: Source) {
        let image: CGImage?
        switch source {
        case .data(let data):
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.maxPixels,
            ]
            image = CGImageSourceCreateWithData(data as CFData, nil)
                .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
        case .camera(let photo):
            let width = photo.size.width * photo.scale, height = photo.size.height * photo.scale
            guard width > 0, height > 0 else { return nil }
            let scale = min(1, CGFloat(Self.maxPixels) / max(width, height))
            let size = CGSize(width: (width * scale).rounded(), height: (height * scale).rounded())
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            // Drawing applies the photo's orientation, so the picture is upright.
            image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                photo.draw(in: CGRect(origin: .zero, size: size))
            }.cgImage
        }
        guard let image else { return nil }
        self.id = "camera:\(UUID().uuidString)"
        self.image = image
    }

    static func == (a: CameraPhoto, b: CameraPhoto) -> Bool { a.id == b.id }
}

/// The photo fitted to the screen, with Look Up's marks over it (the held
/// bubble, the selected word), as a reader page has.
private struct CameraPhotoPage: View {
    let photo: CameraPhoto
    let lookup: LookupSession
    let reading: CGPoint?
    var onTap: (CGPoint) -> Void

    var body: some View {
        GeometryReader { proxy in
            let size = fitted(in: proxy.size)
            Image(decorative: photo.image, scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .topLeading) { LookupPageOverlay(lookup: lookup, page: photo.id, size: size) }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Photo")
                .accessibilityIdentifier("cameraLookup.photo")
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .global) { onTap($0) }
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .overlay {
            if reading != nil {
                ProgressView()
                    .controlSize(.large)
                    .padding(Space.l)
                    .infoPlate(in: Circle())
                    .accessibilityIdentifier("cameraLookup.reading")
            }
        }
    }

    private func fitted(in room: CGSize) -> CGSize {
        let w = CGFloat(photo.image.width), h = CGFloat(photo.image.height)
        guard w > 0, h > 0, room.width > 0, room.height > 0 else { return .zero }
        let scale = min(room.width / w, room.height / h)
        return CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
    }
}

/// The system camera, for one photo.
private struct CameraCapture: UIViewControllerRepresentable {
    var onDone: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (UIImage?) -> Void
        init(onDone: @escaping (UIImage?) -> Void) { self.onDone = onDone }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onDone(nil) }
    }
}

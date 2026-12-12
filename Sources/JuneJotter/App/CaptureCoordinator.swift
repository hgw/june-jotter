import AppKit

/// 撮影の流れをまとめる。撮ったあとの動作も、ここで設定に従って決める
@MainActor
final class CaptureCoordinator {
    private var busy = false
    private var regionSelector: RegionSelector?
    private var windowPicker: WindowPicker?

    func run(_ action: CaptureAction) {
        guard !busy else { return }
        guard CaptureService.ensurePermission() else { return }
        busy = true
        Task {
            switch action {
            case .region: await captureRegion(prompt: "範囲を撮ります") { self.deliver($0) }
            case .ocr: await captureRegion(prompt: "文字を読み取る範囲を選びます") { self.recognize($0) }
            case .window: await captureWindow()
            case .fullScreen: await captureFullScreen()
            }
        }
    }

    private func captureRegion(prompt: String, then handle: @escaping (CapturedImage) -> Void) async {
        do {
            let snapshots = try await CaptureService.snapshotAllDisplays()
            let selector = RegionSelector()
            regionSelector = selector
            selector.begin(snapshots: snapshots, prompt: prompt) { [weak self] result in
                self?.regionSelector = nil
                self?.busy = false
                if let result { handle(result) }
            }
        } catch {
            fail(error)
        }
    }

    private func captureWindow() async {
        do {
            let candidates = try await CaptureService.pickableWindows()
            let picker = WindowPicker()
            windowPicker = picker
            picker.begin(candidates: candidates) { [weak self] picked in
                guard let self else { return }
                self.windowPicker = nil
                guard let picked else { self.busy = false; return }
                Task {
                    do {
                        let image = try await CaptureService.capture(window: picked)
                        self.busy = false
                        self.deliver(image)
                    } catch {
                        self.fail(error)
                    }
                }
            }
        } catch {
            fail(error)
        }
    }

    private func captureFullScreen() async {
        do {
            let snapshots = try await CaptureService.snapshotAllDisplays()
            let mouse = NSEvent.mouseLocation
            let snapshot = snapshots.first { $0.screen.frame.contains(mouse) } ?? snapshots[0]
            busy = false
            deliver(CapturedImage(image: snapshot.image, scale: snapshot.scale))
        } catch {
            fail(error)
        }
    }

    private func deliver(_ captured: CapturedImage) {
        switch SettingsStore.shared.settings.afterCapture {
        case .preview:
            PreviewManager.shared.show(captured)
        case .copy:
            if ImageOutput.copy(captured.image) {
                Announcer.notify("画像をコピーしました")
            } else {
                Announcer.notify("コピーできませんでした")
            }
        case .save:
            if let url = ImageOutput.saveAndAnnounce(captured.image) {
                Announcer.notify("保存しました", body: url.lastPathComponent)
            }
        }
    }

    private func recognize(_ captured: CapturedImage) {
        Task {
            do {
                let text = try await TextRecognizer.recognize(captured.image)
                if text.isEmpty {
                    Announcer.notify("文字が見つかりませんでした")
                    return
                }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                Announcer.notify("\(text.count) 文字をコピーしました", body: String(text.prefix(80)))
            } catch {
                Announcer.notify("文字を読み取れませんでした")
            }
        }
    }

    private func fail(_ error: Error) {
        busy = false
        Announcer.notify("撮影できませんでした", body: error.localizedDescription)
    }
}

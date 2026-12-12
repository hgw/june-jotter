import Foundation
import Testing
@testable import JuneJotter

struct SettingsTests {
    @Test func 書き出した設定を読み戻せる() throws {
        var s = AppSettings()
        s.palette = ["#112233", "#445566"]
        s.afterCapture = .copy
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(back == s)
    }

    @Test func 欠けた項目は初期値で補う() throws {
        let json = #"{"afterCapture":"save"}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(AppSettings.self, from: json)
        #expect(s.afterCapture == .save)
        #expect(s.palette == AppSettings.defaultPalette)
    }

    @Test func 使えない値は初期値に戻す() {
        var s = AppSettings()
        s.saveDirectory = "/nonexistent/dir"
        s.palette = ["red", "#12345", "#abcdef"] + Array(repeating: "#000000", count: 30)
        s.shortcuts.region = Shortcut(keyCode: 1, modifiers: 0, key: "S")
        let clean = s.sanitized()
        #expect(clean.saveDirectory == AppSettings.defaultSaveDirectory)
        #expect(clean.palette.first == "#ABCDEF")
        #expect(clean.palette.count == AppSettings.paletteLimit.upperBound)
        #expect(clean.shortcuts.region == .defaultRegion)
    }

    @Test func 初期のショートカットは重ならない() {
        let all = CaptureAction.allCases.map { Shortcuts()[$0] }
        #expect(Set(all).count == all.count)
        #expect(Shortcut.defaultRegion.display == "⌥⇧4")
    }

    @MainActor @Test func ファイル名は日時の形() {
        var c = DateComponents()
        c.year = 2026; c.month = 12; c.day = 12; c.hour = 10; c.minute = 45; c.second = 30
        let date = Calendar.current.date(from: c)!
        #expect(ImageOutput.fileName(date: date) == "June Jotter 2026-12-12 10.45.30")
    }
}

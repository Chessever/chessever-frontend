import XCTest

/// Drives the whole watch Simulator by hand, watch face and Smart Stack
/// included: no command-line tool can. Runs only when /tmp/watch-remote exists.
/// Write one command per line to /tmp/watch-remote/in, for example
/// `tap 0.5 0.9`, `press 0.5 0.5 1.5`, `swipe 0.5 0.95 0.5 0.3`, `flick 0 0.5 0.9 0.5`, `crown 0.5`,
/// `home`, `launch -follow 1`, `see`, `shot name`, `end`; answers go to `out`.
final class RemoteControl: XCTestCase {
    @MainActor func testRemote() throws {
        let folder = URL(fileURLWithPath: "/tmp/watch-remote"), input = folder.appending(path: "in"), output = folder.appending(path: "out")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: folder.path))
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel"), app = XCUIApplication()
        let end = Date.now + 900
        func say(_ text: String) { try? text.write(to: output, atomically: true, encoding: .utf8) }
        say("ready")
        while Date.now < end {
            guard let text = try? String(contentsOf: input, encoding: .utf8), !text.isEmpty else { usleep(200_000); continue }
            try? FileManager.default.removeItem(at: input)
            var answer = ""
            for line in text.split(separator: "\n") {
                let word = line.split(separator: " ").map(String.init), n = word.dropFirst().compactMap(Double.init)
                func at(_ i: Int) -> XCUICoordinate { system.coordinate(withNormalizedOffset: CGVector(dx: n[i], dy: n[i + 1])) }
                switch word[0] {
                case "tap": at(0).tap()
                case "press": at(0).press(forDuration: n[2])
                case "swipe": at(0).press(forDuration: 0.05, thenDragTo: at(2))
                case "flick": at(0).press(forDuration: 0, thenDragTo: at(2), withVelocity: .fast, thenHoldForDuration: 0)
                case "crown": XCUIDevice.shared.rotateDigitalCrown(delta: n[0], velocity: 0.6)
                case "home": XCUIDevice.shared.press(.home)
                case "launch": app.launchArguments = Array(word.dropFirst()); app.launch()
                case "wait": usleep(UInt32(n[0] * 1_000_000))
                case "see":
                    answer += system.debugDescription.split(separator: "\n").filter { $0.contains("label: '") }.prefix(70).joined(separator: "\n") + "\n"
                case "shot":
                    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appending(path: "\(word[1]).png"))
                case "end": say(answer + "bye"); return
                default: answer += "unknown \(line)\n"
                }
            }
            say(answer + "done")
        }
    }
}

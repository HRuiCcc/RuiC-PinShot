import Cocoa

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

if CommandLine.arguments.contains("--self-test") {
    SelfTest.run()
}

let delegate = AppDelegate()
app.delegate = delegate

if let demoIndex = CommandLine.arguments.firstIndex(of: "--demo"),
   demoIndex + 1 < CommandLine.arguments.count {
    let demoName = CommandLine.arguments[demoIndex + 1]
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
        (NSApp.delegate as? AppDelegate)?.runDemo(demoName)
    }
}

app.run()

import AppKit

let app = NSApplication.shared
let delegate = PulseDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()

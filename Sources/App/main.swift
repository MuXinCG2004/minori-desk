import AppKit

let resources = Bundle.main.resourceURL!.appendingPathComponent("Sprites", isDirectory: true)
let art = try PetArt(resources: resources)

if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--render" {
    try Preview.render(art, to: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
} else if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--gifs" {
    try GIFPreview.render(art, to: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let controller = PetController(art: art)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

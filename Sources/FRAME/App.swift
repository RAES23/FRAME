import SwiftUI
import CoreImage
import UniformTypeIdentifiers

@main struct FrameApp: App {
    var body: some Scene {
        WindowGroup("FRAME") {
            Editor().frame(minWidth: 940, minHeight: 620).preferredColorScheme(.dark).tint(.indigo)
        }
    }
}

let ratios: [(String, Double)] = [("Free", 0), ("1:1", 1), ("4:3", 4.0 / 3), ("3:4", 0.75),
    ("16:9", 16.0 / 9), ("9:16", 9.0 / 16), ("3:2", 1.5), ("2:3", 2.0 / 3)]

struct Editor: View {
    @State var source: Source?
    @State var edit = Edit()
    @State var preview: CGImage?
    @State var time = 0.0
    @State var start = 0.0
    @State var end = 0.0
    @State var still = 0.0
    @State var grid = 3.0
    @State var opacity = 0.6
    @State var ratio = 0.0
    @State var playing = false
    @State var importing = false
    @State var busy = false
    @State var status = "Drop a GIF or video here"
    @State var origin: CGRect?
    let timer = Timer.publish(every: 1.0 / 15, on: .main, in: .common).autoconnect()

    var body: some View {
        HSplitView {
            viewer
            inspector
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.gif, .movie]) { result in
            if case .success(let url) = result { load(url) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }

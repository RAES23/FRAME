import SwiftUI
import UniformTypeIdentifiers

@main struct FrameApp: App {
    var body: some Scene { WindowGroup("FRAME") { Editor().frame(minWidth: 940, minHeight: 620).preferredColorScheme(.dark).tint(.indigo) } }
}

struct Editor: View {
    @State var source: Source?
    @State var edit = Edit()
    @State var preview: CGImage?
    @State var time = 0.0, start = 0.0, end = 0.0, still = 0.0, grid = 3.0, opacity = 0.6, ratio = 0.0
    @State var playing = false, importing = false, busy = false
    @State var status = "Drop a GIF or video here"
    @State var origin: CGRect?
    let timer = Timer.publish(every: 1.0 / 15, on: .main, in: .common).autoconnect()

    var body: some View {
        HSplitView {
            VStack {
                ZStack {
                    if let p = preview {
                        Image(decorative: edit.colourOnly(p), scale: 1).resizable().scaledToFit().overlay(cropLayer)
                    } else { Text(status).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding()
                if let s = source {
                    HStack {
                        Button { playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill") }.keyboardShortcut(.space, modifiers: [])
                        Button { step(-1) } label: { Image(systemName: "backward.frame") }.keyboardShortcut(.leftArrow, modifiers: [])
                        Button { step(1) } label: { Image(systemName: "forward.frame") }.keyboardShortcut(.rightArrow, modifiers: [])
                        Slider(value: $time, in: 0...s.duration)
                        Text(String(format: "%.2f / %.2f s  frame %d", time, s.duration, Int(time * 30))).monospacedDigit()
                    }
                    HStack {
                        Button("Set Start") { start = min(time, end - 0.1) }.keyboardShortcut("i", modifiers: [])
                        Button("Set End") { end = max(time, start + 0.1) }.keyboardShortcut("o", modifiers: [])
                        Button("Set Still") { still = time }
                        Text(String(format: "Clip %.2f–%.2f s, still %.2f s", start, end, min(max(still, start), end))).monospacedDigit()
                    }
                }
            }.padding()
            Form {
                Button("Open…") { importing = true }.keyboardShortcut("o")
                Picker("Aspect", selection: $ratio) {
                    ForEach([("Free", 0.0), ("1:1", 1), ("4:3", 4.0/3), ("3:4", 0.75), ("16:9", 16.0/9), ("9:16", 9.0/16), ("3:2", 1.5), ("2:3", 2.0/3)], id: \.1) { Text($0.0).tag($0.1) }
                }.onChange(of: ratio) { _ in resetCrop() }
                Button("Reset Crop") { ratio = 0; resetCrop() }
                Stepper("Grid \(Int(grid))×\(Int(grid))", value: $grid, in: 1...12)
                LabeledContent("Grid opacity") { Slider(value: $opacity, in: 0...1) }
                LabeledContent("Brightness") { Slider(value: $edit.bright, in: -0.5...0.5) }
                LabeledContent("Contrast") { Slider(value: $edit.contrast, in: 0.5...1.5) }
                LabeledContent("Saturation") { Slider(value: $edit.saturation, in: 0...2) }
                Button("Reset Adjustments") { edit = Edit(crop: edit.crop) }
                Button("Save Live Photo to Photos", action: export).buttonStyle(.borderedProminent).disabled(source == nil || busy).keyboardShortcut("e")
                if busy { ProgressView() }
                Text(source == nil ? "" : status).font(.caption)
            }.padding().frame(width: 290)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.gif, .movie]) { if case .success(let u) = $0 { load(u) } }
        .dropDestination(for: URL.self) { urls, _ in urls.first.map(load) != nil }
        .onChange(of: time) { _ in refresh() }
        .onReceive(timer) { _ in if playing { time = time + 1.0 / 15 >= end ? start : time + 1.0 / 15 } }
    }

    var cropLayer: some View {
        GeometryReader { g in
            let c = edit.crop
            let r = CGRect(x: c.minX * g.size.width, y: c.minY * g.size.height, width: c.width * g.size.width, height: c.height * g.size.height)
            Path { p in
                p.addRect(r)
                for i in 1..<max(Int(grid), 1) {
                    let x = r.minX + r.width * Double(i) / grid, y = r.minY + r.height * Double(i) / grid
                    p.move(to: .init(x: x, y: r.minY)); p.addLine(to: .init(x: x, y: r.maxY))
                    p.move(to: .init(x: r.minX, y: y)); p.addLine(to: .init(x: r.maxX, y: y))
                }
            }.stroke(.white.opacity(opacity), lineWidth: 1)
            Color.white.opacity(0.001).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY).gesture(drag(g.size, resize: false))
            Circle().fill(.white).frame(width: 16, height: 16).position(x: r.maxX, y: r.maxY).gesture(drag(g.size, resize: true))
        }
    }
    func drag(_ size: CGSize, resize: Bool) -> some Gesture {
        DragGesture(coordinateSpace: .global).onChanged { v in
            let o = origin ?? edit.crop; origin = o
            var c = o
            let dx = v.translation.width / size.width, dy = v.translation.height / size.height
            if resize {
                c.size.width = min(max(o.width + dx, 0.1), 1 - o.minX)
                c.size.height = min(max(o.height + dy, 0.1), 1 - o.minY)
                if ratio > 0 {
                    let k = size.width / size.height / ratio
                    c.size.height = c.width * k
                    if c.maxY > 1 { c.size.height = 1 - o.minY; c.size.width = c.height / k }
                }
            } else {
                c.origin.x = min(max(o.minX + dx, 0), 1 - o.width)
                c.origin.y = min(max(o.minY + dy, 0), 1 - o.height)
            }
            edit.crop = c
        }.onEnded { _ in origin = nil }
    }
    func resetCrop() {
        var w = 1.0, h = 1.0
        if ratio > 0, let p = preview {
            h = Double(p.width) / Double(p.height) / ratio
            if h > 1 { w = 1 / h; h = 1 }
        }
        edit.crop = CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }
    func step(_ n: Double) { guard let s = source else { return }; playing = false; time = min(max(time + n / 30, 0), s.duration) }
    func refresh() { Task { preview = try? await source?.frame(time) } }
    func load(_ url: URL) {
        Task { do {
            let s = try await Source(url: url)
            source = s; time = 0; start = 0; still = 0; end = min(s.duration, 3); edit = Edit(); ratio = 0; playing = false
            preview = try await s.frame(0); status = ""
        } catch { status = error.localizedDescription } }
    }
    func export() {
        guard let s = source else { return }
        busy = true; playing = false; status = "Exporting…"
        let e = edit, a = start, b = end, k = min(max(still, start), end - 1.0 / 30)
        Task.detached {
            var result = "Saved to Photos"
            do { try await LivePhoto.export(s, edit: e, start: a, end: b, still: k) } catch { result = "Export failed: \(error.localizedDescription)" }
            let message = result
            await MainActor.run { status = message; busy = false }
        }
    }
}

let previewContext = CIContext()
extension Edit {
    func colourOnly(_ image: CGImage) -> CGImage {
        var e = self; e.crop = CGRect(x: 0, y: 0, width: 1, height: 1)
        let out = e.apply(CIImage(cgImage: image))
        return previewContext.createCGImage(out, from: out.extent) ?? image
    }
}

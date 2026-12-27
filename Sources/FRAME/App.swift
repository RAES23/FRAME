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
            load(url)
            return true
        }
        .onChange(of: time) { _ in refresh() }
        .onReceive(timer) { _ in tick() }
    }

    var viewer: some View {
        VStack {
            ZStack {
                if let p = preview {
                    Image(decorative: edit.colourOnly(p), scale: 1).resizable().scaledToFit().overlay(cropLayer)
                } else {
                    Text(status).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            if let s = source {
                transport(s)
                trimRow
            }
        }
        .padding()
    }

    func transport(_ s: Source) -> some View {
        HStack {
            Button { playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill") }
                .keyboardShortcut(.space, modifiers: [])
            Button { step(-1) } label: { Image(systemName: "backward.frame") }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button { step(1) } label: { Image(systemName: "forward.frame") }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Slider(value: $time, in: 0...s.duration)
            Text(String(format: "%.2f / %.2f s  frame %d", time, s.duration, Int(time * 30))).monospacedDigit()
        }
    }

    var trimRow: some View {
        HStack {
            Button("Set Start") { start = max(0, min(time, end - 0.1)) }.keyboardShortcut("i", modifiers: [])
            Button("Set End") { end = max(time, start + 0.1) }.keyboardShortcut("o", modifiers: [])
            Button("Set Still") { still = time }
            Text(String(format: "Clip %.2f–%.2f s, still %.2f s", start, end, min(max(still, start), end))).monospacedDigit()
        }
    }

    var inspector: some View {
        Form {
            cropControls
            colourControls
            Button("Save Live Photo to Photos") { export() }
                .buttonStyle(.borderedProminent)
                .disabled(source == nil || busy)
                .keyboardShortcut("e")
            if busy { ProgressView() }
            Text(source == nil ? "" : status).font(.caption)
        }
        .padding()
        .frame(width: 290)
    }

    @ViewBuilder var cropControls: some View {
        Button("Open…") { importing = true }.keyboardShortcut("o")
        Picker("Aspect", selection: $ratio) {
            ForEach(ratios, id: \.0) { item in Text(item.0).tag(item.1) }
        }
        .onChange(of: ratio) { _ in resetCrop() }
        Button("Reset Crop") { ratio = 0; resetCrop() }
        Stepper("Grid \(Int(grid))×\(Int(grid))", value: $grid, in: 1...12)
        LabeledContent("Grid opacity") { Slider(value: $opacity, in: 0...1) }
    }

    @ViewBuilder var colourControls: some View {
        LabeledContent("Brightness") { Slider(value: $edit.bright, in: -0.5...0.5) }
        LabeledContent("Contrast") { Slider(value: $edit.contrast, in: 0.5...1.5) }
        LabeledContent("Saturation") { Slider(value: $edit.saturation, in: 0...2) }
        Button("Reset Adjustments") { edit = Edit(crop: edit.crop) }
    }

    var cropLayer: some View {
        GeometryReader { g in
            let r = cropRect(g.size)
            gridPath(r).stroke(Color.white.opacity(opacity), lineWidth: 1)
            Color.white.opacity(0.001)
                .frame(width: r.width, height: r.height)
                .position(x: r.midX, y: r.midY)
                .gesture(drag(g.size, resize: false))
            Circle().fill(Color.white)
                .frame(width: 16, height: 16)
                .position(x: r.maxX, y: r.maxY)
                .gesture(drag(g.size, resize: true))
        }
    }

    func cropRect(_ size: CGSize) -> CGRect {
        let c = edit.crop
        return CGRect(x: c.minX * size.width, y: c.minY * size.height,
                      width: c.width * size.width, height: c.height * size.height)
    }

    func gridPath(_ r: CGRect) -> Path {
        var p = Path()
        p.addRect(r)
        let count = max(Int(grid), 1)
        for i in 1..<max(count, 2) where count > 1 {
            let part = CGFloat(i) / CGFloat(count)
            let x = r.minX + r.width * part
            let y = r.minY + r.height * part
            p.move(to: CGPoint(x: x, y: r.minY))
            p.addLine(to: CGPoint(x: x, y: r.maxY))
            p.move(to: CGPoint(x: r.minX, y: y))
            p.addLine(to: CGPoint(x: r.maxX, y: y))
        }
        return p
    }

    func drag(_ size: CGSize, resize: Bool) -> some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { v in move(v.translation, size, resize) }
            .onEnded { _ in origin = nil }
    }

    func move(_ t: CGSize, _ size: CGSize, _ resize: Bool) {
        let o = origin ?? edit.crop
        origin = o
        var c = o
        let dx: CGFloat = t.width / size.width
        let dy: CGFloat = t.height / size.height
        if resize {
            c.size.width = min(max(o.width + dx, 0.1), 1 - o.minX)
            c.size.height = min(max(o.height + dy, 0.1), 1 - o.minY)
            if ratio > 0 {
                let k: CGFloat = size.width / size.height / CGFloat(ratio)
                c.size.height = c.width * k
                if c.maxY > 1 {
                    c.size.height = 1 - o.minY
                    c.size.width = c.height / k
                }
            }
        } else {
            c.origin.x = min(max(o.minX + dx, 0), 1 - o.width)
            c.origin.y = min(max(o.minY + dy, 0), 1 - o.height)
        }
        edit.crop = c
    }

    func resetCrop() {
        var w = 1.0
        var h = 1.0
        if ratio > 0, let p = preview {
            h = Double(p.width) / Double(p.height) / ratio
            if h > 1 {
                w = 1 / h
                h = 1
            }
        }
        edit.crop = CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }

    func tick() {
        guard playing else { return }
        let next = time + 1.0 / 15
        time = next >= end ? start : next
    }

    func step(_ n: Double) {
        guard let s = source else { return }
        playing = false
        time = min(max(time + n / 30, 0), s.duration)
    }

    func refresh() {
        Task { preview = try? await source?.frame(time) }
    }

    func load(_ url: URL) {
        Task {
            do {
                let s = try await Source(url: url)
                let first = try await s.frame(0)
                source = s
                time = 0
                start = 0
                still = 0
                end = min(s.duration, 3)
                edit = Edit()
                ratio = 0
                playing = false
                preview = first
                status = ""
            } catch {
                status = error.localizedDescription
            }
        }
    }

    func export() {
        guard let s = source else { return }
        busy = true
        playing = false
        status = "Exporting…"
        let e = edit
        let a = start
        let b = end
        let k = min(max(still, start), end - 1.0 / 30)
        Task {
            do {
                try await LivePhoto.export(s, edit: e, start: a, end: b, still: k)
                status = "Saved to Photos"
            } catch {
                status = "Export failed: \(error.localizedDescription)"
            }
            busy = false
        }
    }
}

let previewContext = CIContext()

extension Edit {
    func colourOnly(_ image: CGImage) -> CGImage {
        var e = self
        e.crop = CGRect(x: 0, y: 0, width: 1, height: 1)
        let out = e.apply(CIImage(cgImage: image))
        return previewContext.createCGImage(out, from: out.extent) ?? image
    }
}

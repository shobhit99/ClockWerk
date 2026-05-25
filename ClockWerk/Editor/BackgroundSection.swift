import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
struct BackgroundSection: View {
    @ObservedObject var viewModel: EditorViewModel
    @State private var selectedTab: Tab = .gradient

    enum Tab: String, CaseIterable, Identifiable {
        case wallpaper = "Wallpaper"
        case gradient = "Gradient"
        case color = "Color"
        case image = "Image"
        var id: Self { self }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Background").font(.headline)

            Picker("", selection: $selectedTab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch selectedTab {
            case .wallpaper: wallpaperGrid
            case .gradient:  gradientGrid
            case .color:     colorPicker
            case .image:     imagePicker
            }

            HStack {
                Text("Blur").font(.callout).frame(width: 60, alignment: .leading)
                Slider(value: blurBinding, in: 0...1,
                       onEditingChanged: { editing in
                    if editing { viewModel.beginMutation("Change Background Blur") }
                    else { viewModel.endMutation() }
                })
            }
        }
        .onAppear { selectedTab = tabForCurrentStyle() }
    }

    private var wallpaperGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(BackgroundLibrary.wallpapers) { wp in
                let isSelected = isSelectedWallpaper(id: wp.id)
                Image(wp.assetCatalogName)
                    .resizable()
                    .aspectRatio(16/9, contentMode: .fill)
                    .frame(height: 36)
                    .clipped()
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                    )
                    .onTapGesture {
                        viewModel.mutate("Set Wallpaper") { $0.background = .wallpaper(id: wp.id) }
                    }
            }
        }
    }

    private func isSelectedWallpaper(id: String) -> Bool {
        if case .wallpaper(let current) = viewModel.project.background { return current == id }
        return false
    }

    private var gradientGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(BackgroundLibrary.gradients) { g in
                let isSelected = isSelectedGradient(id: g.id)
                LinearGradient(
                    gradient: Gradient(stops: g.stops.map { Gradient.Stop(color: $0.color.asSwiftUIColor, location: $0.position) }),
                    startPoint: angleToStart(g.angleDegrees),
                    endPoint: angleToEnd(g.angleDegrees)
                )
                .aspectRatio(16/9, contentMode: .fill)
                .frame(height: 36)
                .cornerRadius(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                )
                .onTapGesture {
                    viewModel.mutate("Set Gradient") { $0.background = .gradient(id: g.id) }
                }
            }
        }
    }

    private func isSelectedGradient(id: String) -> Bool {
        if case .gradient(let current) = viewModel.project.background { return current == id }
        return false
    }

    private func angleToStart(_ degrees: Double) -> UnitPoint {
        let r = degrees * .pi / 180
        return UnitPoint(x: 0.5 - 0.5 * cos(r), y: 0.5 - 0.5 * sin(r))
    }
    private func angleToEnd(_ degrees: Double) -> UnitPoint {
        let r = degrees * .pi / 180
        return UnitPoint(x: 0.5 + 0.5 * cos(r), y: 0.5 + 0.5 * sin(r))
    }

    private var colorPicker: some View {
        VStack(alignment: .leading) {
            ColorPicker("Background color", selection: colorBinding, supportsOpacity: false)
                .labelsHidden()
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: {
                if case .color(let r, let g, let b, let a) = viewModel.project.background {
                    return Color(red: r, green: g, blue: b, opacity: a)
                }
                return .black
            },
            set: { newColor in
                let nsColor = NSColor(newColor).usingColorSpace(.sRGB) ?? .black
                viewModel.mutate("Set Background Color") { $0.background = .color(
                    r: Double(nsColor.redComponent),
                    g: Double(nsColor.greenComponent),
                    b: Double(nsColor.blueComponent),
                    a: Double(nsColor.alphaComponent)
                ) }
            }
        )
    }

    private var imagePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if case .image = viewModel.project.background {
                Text("Custom image selected").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No custom image").font(.caption).foregroundStyle(.secondary)
            }
            Button("Choose file…") {
                let panel = NSOpenPanel()
                panel.canChooseFiles = true
                panel.canChooseDirectories = false
                panel.allowsMultipleSelection = false
                panel.allowedContentTypes = [.image]
                if panel.runModal() == .OK, let url = panel.url {
                    if let bookmark = try? url.bookmarkData(options: [.withSecurityScope]) {
                        viewModel.mutate("Set Background Image") { $0.background = .image(bookmarkData: bookmark) }
                    }
                }
            }
        }
    }

    private func tabForCurrentStyle() -> Tab {
        switch viewModel.project.background {
        case .wallpaper: return .wallpaper
        case .gradient:  return .gradient
        case .color:     return .color
        case .image:     return .image
        case .none:      return .gradient
        }
    }

    private var blurBinding: Binding<Double> {
        Binding(get: { viewModel.project.backgroundBlur },
                set: { newValue in viewModel.change { $0.backgroundBlur = newValue } })
    }
}

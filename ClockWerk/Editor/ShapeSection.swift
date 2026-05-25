import SwiftUI

@MainActor
struct ShapeSection: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shape").font(.headline)

            // Padding
            HStack {
                Text("Padding").font(.callout).frame(width: 80, alignment: .leading)
                Slider(value: paddingBinding, in: 0...0.2)
                Button("Reset") { viewModel.project.padding = 0.08 }.controlSize(.small)
            }

            // Corner radius
            HStack {
                Text("Corner").font(.callout).frame(width: 80, alignment: .leading)
                Slider(value: cornerBinding, in: 0...40)
                Button("Reset") { viewModel.project.cornerRadius = 12 }.controlSize(.small)
            }

            // Shadow
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Drop shadow", isOn: shadowEnabledBinding)
                if viewModel.project.shadow.enabled {
                    HStack {
                        Text("Radius").font(.callout).frame(width: 80, alignment: .leading)
                        Slider(value: shadowRadiusBinding, in: 0...64)
                    }
                    HStack {
                        Text("Opacity").font(.callout).frame(width: 80, alignment: .leading)
                        Slider(value: shadowOpacityBinding, in: 0...1)
                    }
                }
            }
        }
    }

    private var paddingBinding: Binding<Double> {
        Binding(get: { viewModel.project.padding },
                set: { viewModel.project.padding = $0 })
    }
    private var cornerBinding: Binding<Double> {
        Binding(get: { viewModel.project.cornerRadius },
                set: { viewModel.project.cornerRadius = $0 })
    }
    private var shadowEnabledBinding: Binding<Bool> {
        Binding(get: { viewModel.project.shadow.enabled },
                set: { viewModel.project.shadow.enabled = $0 })
    }
    private var shadowRadiusBinding: Binding<Double> {
        Binding(get: { viewModel.project.shadow.radius },
                set: { viewModel.project.shadow.radius = $0 })
    }
    private var shadowOpacityBinding: Binding<Double> {
        Binding(get: { viewModel.project.shadow.opacity },
                set: { viewModel.project.shadow.opacity = $0 })
    }
}

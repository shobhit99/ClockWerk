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
                Slider(value: paddingBinding, in: 0...0.2,
                       onEditingChanged: { editing in
                    if editing { viewModel.beginMutation("Change Padding") }
                    else { viewModel.endMutation() }
                })
                Button("Reset") {
                    viewModel.mutate("Reset Padding") { $0.padding = 0.08 }
                }.controlSize(.small)
            }

            // Corner radius
            HStack {
                Text("Corner").font(.callout).frame(width: 80, alignment: .leading)
                Slider(value: cornerBinding, in: 0...40,
                       onEditingChanged: { editing in
                    if editing { viewModel.beginMutation("Change Corner Radius") }
                    else { viewModel.endMutation() }
                })
                Button("Reset") {
                    viewModel.mutate("Reset Corner Radius") { $0.cornerRadius = 12 }
                }.controlSize(.small)
            }

            // Shadow
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Drop shadow", isOn: shadowEnabledBinding)
                if viewModel.project.shadow.enabled {
                    HStack {
                        Text("Radius").font(.callout).frame(width: 80, alignment: .leading)
                        Slider(value: shadowRadiusBinding, in: 0...64,
                               onEditingChanged: { editing in
                            if editing { viewModel.beginMutation("Change Shadow Radius") }
                            else { viewModel.endMutation() }
                        })
                    }
                    HStack {
                        Text("Opacity").font(.callout).frame(width: 80, alignment: .leading)
                        Slider(value: shadowOpacityBinding, in: 0...1,
                               onEditingChanged: { editing in
                            if editing { viewModel.beginMutation("Change Shadow Opacity") }
                            else { viewModel.endMutation() }
                        })
                    }
                }
            }
        }
    }

    private var paddingBinding: Binding<Double> {
        Binding(get: { viewModel.project.padding },
                set: { newValue in viewModel.change { $0.padding = newValue } })
    }
    private var cornerBinding: Binding<Double> {
        Binding(get: { viewModel.project.cornerRadius },
                set: { newValue in viewModel.change { $0.cornerRadius = newValue } })
    }
    private var shadowEnabledBinding: Binding<Bool> {
        Binding(get: { viewModel.project.shadow.enabled },
                set: { newValue in viewModel.mutate("Toggle Shadow") { $0.shadow.enabled = newValue } })
    }
    private var shadowRadiusBinding: Binding<Double> {
        Binding(get: { viewModel.project.shadow.radius },
                set: { newValue in viewModel.change { $0.shadow.radius = newValue } })
    }
    private var shadowOpacityBinding: Binding<Double> {
        Binding(get: { viewModel.project.shadow.opacity },
                set: { newValue in viewModel.change { $0.shadow.opacity = newValue } })
    }
}

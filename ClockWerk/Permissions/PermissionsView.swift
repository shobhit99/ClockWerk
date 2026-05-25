import SwiftUI

struct PermissionsView: View {
    @ObservedObject var coordinator: PermissionsCoordinator
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Permissions").font(.title2).bold()
            Text("ClockWerk needs these to record. You can revoke them later in System Settings.")
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                row(.screenRecording, status: coordinator.snapshot.screenRecording) {
                    coordinator.requestScreenRecording()
                }
                row(.microphone, status: coordinator.snapshot.microphone) {
                    Task { await coordinator.requestMicrophone() }
                }
                row(.accessibility, status: coordinator.snapshot.accessibility) {
                    coordinator.openSettings(for: .accessibility)
                }
                row(.camera, status: coordinator.snapshot.camera) {
                    Task { await coordinator.requestCamera() }
                }
            }

            HStack {
                Spacer()
                Button(coordinator.overallStatus == .blocked ? "Continue Later" : "Continue") {
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func row(
        _ kind: PermissionsCoordinator.Kind,
        status: PermissionsCoordinator.Status,
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            Image(systemName: statusIcon(status))
                .foregroundStyle(statusColor(status))
                .imageScale(.large)
                .frame(width: 24)
            VStack(alignment: .leading) {
                Text(kind.displayName).font(.headline)
                Text(kind.isRequired ? "Required" : "Optional")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if status != .granted {
                Button("Grant", action: action)
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }

    private func statusIcon(_ s: PermissionsCoordinator.Status) -> String {
        switch s {
        case .granted: return "checkmark.circle.fill"
        case .denied: return "xmark.circle.fill"
        case .notDetermined: return "questionmark.circle"
        }
    }
    private func statusColor(_ s: PermissionsCoordinator.Status) -> Color {
        switch s {
        case .granted: return .green
        case .denied: return .red
        case .notDetermined: return .secondary
        }
    }
}

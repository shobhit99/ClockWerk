import SwiftUI
import AppKit
import Metal

/// SwiftUI wrapper around `MetalPreviewNSView`. Calls `onRender(texture, size)` ~60 times/sec.
struct MetalPreviewView: NSViewRepresentable {
    let device: any MTLDevice
    let onRender: @MainActor (any MTLTexture, CGSize) -> Void

    func makeNSView(context: Context) -> MetalPreviewNSView {
        let view = MetalPreviewNSView(device: device)
        view.onRender = onRender
        return view
    }

    func updateNSView(_ nsView: MetalPreviewNSView, context: Context) {
        nsView.onRender = onRender
    }
}

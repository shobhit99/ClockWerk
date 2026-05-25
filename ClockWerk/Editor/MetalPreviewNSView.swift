import AppKit
import Metal
import QuartzCore

/// An NSView hosting a CAMetalLayer + display link that drives renders.
@MainActor
final class MetalPreviewNSView: NSView {

    private let metalLayer = CAMetalLayer()
    private var displayLink: CADisplayLink?

    var onRender: (@MainActor (any MTLTexture, CGSize) -> Void)?
    let device: any MTLDevice

    init(device: any MTLDevice) {
        self.device = device
        super.init(frame: .zero)
        wantsLayer = true
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        layer = metalLayer
        layerContentsRedrawPolicy = .duringViewResize
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            startDisplayLink()
        } else {
            stopDisplayLink()
        }
    }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        let size = bounds.size
        metalLayer.drawableSize = CGSize(width: size.width * scale, height: size.height * scale)
        metalLayer.contentsScale = scale
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        // macOS 14+: NSView.displayLink(target:selector:)
        let link = self.displayLink(target: self, selector: #selector(onTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func onTick(_ link: CADisplayLink) {
        guard let drawable = metalLayer.nextDrawable() else { return }
        let texture = drawable.texture
        let size = metalLayer.drawableSize
        onRender?(texture, size)
        drawable.present()
    }
}

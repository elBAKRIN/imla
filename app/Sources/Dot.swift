import AppKit
import SwiftUI

final class Live: ObservableObject {
    enum Step { case listening, finishing, done, note }
    @Published var step = Step.listening
    /// ما قيل حتى الآن كُتب وثبت كله.
    @Published var settled = false
    @Published var note = ""
    @Published var level: CGFloat = 0
    var stop: () -> Void = {}
}

/// دائرة أسفل الشاشة، ولمسها يوقف الإملاء. حمراء ما دام يسمع أو يكتب أو يضبط الكلام، وخضراء حين يثبت كله فيُرسل.
/// الكلام نفسه يُكتب في الخانة لا هنا.
struct DotView: View {
    @ObservedObject var live: Live

    private var green: Bool { live.step == .done || live.step == .listening && live.settled }
    private var color: Color { green ? Color(red: 0.13, green: 0.68, blue: 0.33) : Color(red: 0.93, green: 0.16, blue: 0.16) }

    var body: some View {
        Group {
            if live.step == .note {
                Text(live.note)
                    .font(.system(size: 14, weight: .medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .frame(maxWidth: 400)
            } else {
                Button(action: live.stop) {
                    ZStack {
                        Circle().fill(color.opacity(0.25)).frame(width: 44, height: 44).scaleEffect(1 + 0.75 * live.level)
                        Circle().fill(color).frame(width: 44, height: 44)
                            .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                        switch live.step {
                        case .finishing: ProgressView().controlSize(.small).colorScheme(.dark)
                        case .done: Image(systemName: "checkmark").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                        default: RoundedRectangle(cornerRadius: 3.5).fill(.white).frame(width: 14, height: 14)
                        }
                    }
                    .frame(width: 84, height: 84)
                    .contentShape(Circle().inset(by: 18))
                    .animation(.easeOut(duration: 0.12), value: live.level)
                    .animation(.easeOut(duration: 0.15), value: green)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(green ? t("اكتمل النص", "Text is ready") : t("إيقاف الإملاء", "Stop dictation"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
    }
}

final class DotPanel {
    let live = Live()
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.contentView = NSHostingView(rootView: DotView(live: live))
        return p
    }()

    func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let size = live.step == .note ? NSSize(width: 440, height: 110) : NSSize(width: 84, height: 84)
        panel.setFrame(NSRect(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.minY + 10, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

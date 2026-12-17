import AppKit
import SFSafeSymbols
import SwiftUI

private enum PinOption: CaseIterable {
    case frame, piercing, stubborn

    var title: LocalizedStringResource {
        switch self {
        case .frame: "Frame"
        case .piercing: "Piercing"
        case .stubborn: "Stubborn"
        }
    }

    var symbol: SFSymbol {
        switch self {
        case .frame: .insetFilledRectangle
        case .piercing:
            if #available(macOS 26.0, *) { .pointerArrow }
            else { SFSymbol(rawValue: "cursorarrow") }
        case .stubborn: .lockFill
        }
    }

    @MainActor func enabled(in state: PinState) -> Bool {
        switch self {
        case .frame: state.isFramed
        case .piercing: state.isPiercing
        case .stubborn: state.isStubborn
        }
    }

    var subtitle: LocalizedStringResource {
        switch self {
        case .frame: "solid backing"
        case .piercing: "clicks pass through"
        case .stubborn: "image visible only on this Desktop"
        }
    }

    func width(in expansion: ToolbarExpansion) -> CGFloat {
        switch self {
        case .frame: expansion.frame
        case .piercing: expansion.piercing
        case .stubborn: expansion.stubborn
        }
    }

    @MainActor func binding(for pin: PinController) -> Binding<Bool> {
        Binding { enabled(in: pin.state) } set: { value in
            guard value != enabled(in: pin.state) else { return }
            switch self {
            case .frame: pin.toggleFrame()
            case .piercing: pin.togglePiercing()
            case .stubborn: pin.toggleStubborn()
            }
        }
    }
}

struct PinOptionsMenu: View {
    let controller: PinController

    func makeMenu() -> NSMenu {
        let menu = NSHostingMenu(rootView: self)
        menu.update()
        // macOS 27 can hide a menu item's image even when SwiftUI supplies one.
        #if compiler(>=6.4)
            if #available(macOS 27.0, *) {
                for item in menu.items { item.preferredImageVisibility = .visible }
            }
        #endif
        return menu
    }

    var body: some View {
        ForEach(PinOption.allCases, id: \.self) { option in
            Toggle(isOn: option.binding(for: controller)) {
                Label { Text(String(localized: option.title)) } icon: { Image(systemSymbol: option.symbol) }
                Text(String(localized: option.subtitle))
            }
        }
    }
}

struct PinOptionsButton: View {
    let controller: PinController
    @State private var hovering = false
    @State private var tracking = false

    var body: some View {
        let active = PinOption.allCases.filter { $0.enabled(in: controller.state) }
        Button(action: showMenu) {
            HStack(spacing: 0) {
                Image(systemSymbol: .ellipsis).font(.system(size: 11, weight: .semibold))
                OptionIcons(state: controller.state)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(.primary.opacity(hovering || tracking ? 0.18 : 0.10), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("More"))
        .accessibilityValue(Text(
            verbatim: active.map { String(localized: $0.title) }
                .formatted(.list(type: .and))
        ))
        .onHover { inside in
            hovering = inside
            controller.setHint(inside ? .more : nil)
        }
    }

    private func showMenu() {
        if controller.isEditingNumber { controller.endEditingNumber() }
        guard let toolbar = controller.chrome?.frame else { return }
        controller.setHint(nil)
        controller.isShowingOptions = true
        tracking = true
        let menu = PinOptionsMenu(controller: controller).makeMenu()
        let point = CGPoint(x: toolbar.maxX - menu.size.width, y: toolbar.minY - 4)
        let selected = menu.popUp(positioning: nil, at: point, in: nil)
        tracking = false
        controller.isShowingOptions = false
        controller.manager?.optionsClosed(for: controller, selected: selected)
    }

    private struct OptionIcons: View {
        let state: PinState

        var body: some View {
            ForEach(PinOption.allCases, id: \.self) { option in
                let width = option.width(in: state.toolbarExpansion)
                let progress = width / ToolbarExpansion.optionWidth
                Image(systemSymbol: option.symbol)
                    .font(.system(size: 10, weight: .medium))
                    .fixedSize()
                    .scaleEffect(0.55 + 0.45 * progress)
                    .opacity(progress)
                    .frame(width: width)
                    .accessibilityHidden(true)
            }
        }
    }
}

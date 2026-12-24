//
//  ToolbarHint.swift
//  Pinnest
//

import AppKit
import Foundation
import SFSafeSymbols
import SwiftUI
import TranslateKit

enum ToolbarHint: Hashable {
    case copy
    case crop
    case direction(DirectionTool)
    case reset
    case metric(PinMetric)
    case more

    @MainActor
    func label(percent: String = "1000") -> Text {
        switch self {
        case .copy:
            (Self.pointer + Text(verbatim: " ") + Self
                .localized("Copy to clipboard") + Text(verbatim: " / ") +
                Self.symbol(.handPinch) + Text(verbatim: " ") + Self.localized("Drag as image file"))
                .bold()
        case .crop:
            (Self.pointer + Text(verbatim: " ") + Self.localized("Crop"))
                .bold()
        case let .direction(tool):
            (Self.pointer + Text(verbatim: " ") + Self.localized(tool.label(shift: false)) +
                Text(verbatim: " / ") + Self.symbol(.shift) + Text(verbatim: " ") +
                Self.pointer + Text(verbatim: " ") + Self.localized(tool.label(shift: true)))
                .bold()
        case .reset:
            (Self.pointer + Text(verbatim: " ") + Self.localized("Reset size, rotation & opacity"))
                .bold()
        case let .metric(metric):
            (Text(metric.title) + Text(verbatim: " \(percent)%")).bold() +
                Text(verbatim: " — ") + Self.symbol(.arrowUpAndDown) + Text(verbatim: " ") +
                Self.localized("drag, or click to type")
        case .more:
            Text(TK.Action.more).bold()
        }
    }

    var plainText: String {
        func string(_ resource: LocalizedStringResource) -> String {
            String(localized: resource)
        }

        switch self {
        case .copy: return "\(string("Copy to clipboard")) / \(string("Drag as image file"))"
        case .crop: return string("Crop")
        case let .direction(tool):
            return "\(string(tool.label(shift: false))) / Shift + \(string(tool.label(shift: true)))"
        case .reset: return string("Reset size, rotation & opacity")
        case let .metric(metric): return "\(string(metric.title)) — \(string("drag, or click to type"))"
        case .more: return TK.Action.more
        }
    }

    private static func localized(_ resource: LocalizedStringResource) -> Text {
        Text(String(localized: resource))
    }

    private static func symbol(_ symbol: SFSymbol) -> Text {
        Text(Image(systemSymbol: symbol))
    }

    /// `pointer.arrow.rays` is the unfilled click pointer requested for hints. Before
    /// macOS 26 the same glyph is named `cursorarrow.rays`.
    private static var pointer: Text {
        let names = ["pointer.arrow.rays", "cursorarrow.rays"]
        let name = names.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil }
            ?? "cursorarrow.rays"
        return symbol(SFSymbol(rawValue: name))
    }
}

import SwiftUI
import UIKit

// Identity from the user's prototype: orange #FF7A00 / #C25400,
// backgrounds #F2F2F7 / #F6EFF4, ink #17121A, gray #63636B,
// floating glass dock, 20pt cards, 44pt capsule chips.
enum T {
    static let orange = Color(red: 1.0, green: 0.478, blue: 0.0)          // #FF7A00
    static let orangeDeep = Color(red: 0.761, green: 0.329, blue: 0.0)    // #C25400
    static let ink = Color(red: 0.090, green: 0.071, blue: 0.102)         // #17121A
    static let gray = Color(red: 0.388, green: 0.388, blue: 0.420)        // #63636B
    static let danger = Color(red: 0.753, green: 0.149, blue: 0.110)      // #C0261C

    static func bg(_ dark: Bool) -> Color {
        dark ? Color(red: 0.055, green: 0.043, blue: 0.063)
             : Color(red: 0.949, green: 0.949, blue: 0.969)               // #F2F2F7
    }
    static func card(_ dark: Bool) -> Color {
        dark ? Color(red: 0.110, green: 0.090, blue: 0.122)
             : .white
    }
    static func text(_ dark: Bool) -> Color {
        dark ? Color(red: 0.965, green: 0.937, blue: 0.957)               // #F6EFF4
             : ink
    }
    static func separator(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.12)
             : Color(red: 0.898, green: 0.898, blue: 0.918)               // #E5E5EA
    }
}

struct Chip: View {
    let title: String
    var selected: Bool = false
    var action: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? T.ink : T.text(scheme == .dark))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(selected ? T.orange : T.card(scheme == .dark).opacity(0.85),
                            in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(selected ? 0 : 0.25), lineWidth: 0.5))
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PageTitle: View {
    let title: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(title)
            .font(.system(size: 34, weight: .bold))
            .kerning(-0.5)
            .foregroundStyle(T.text(scheme == .dark))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GroupHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(T.gray)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 6)
    }
}

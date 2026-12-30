import Foundation
import SwiftUI

/// Which kind of device the app runs on.
enum Platform {
    static var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    static var isPad: Bool { !isTV && !isPhoneModel }
    static var isPhone: Bool { !isTV && isPhoneModel }

    /// Read from the hardware name, so it can be asked from any thread.
    private static let isPhoneModel: Bool = {
        #if os(tvOS)
        return false
        #else
        let name = modelName()
        return name.hasPrefix("iPhone") || name.hasPrefix("iPod")
        #endif
    }()

    private static func modelName() -> String {
        // The simulator reports the Mac's hardware, and the real model here.
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size + 1)
        sysctlbyname("hw.machine", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }
}

/// Sizes shared by every screen.
enum Theme {
    static var screenPadding: CGFloat { Platform.isTV ? 60 : (Platform.isPad ? 20 : 16) }
    static var gridSpacing: CGFloat { Platform.isTV ? 40 : 16 }
    static var posterWidth: CGFloat { Platform.isTV ? 220 : (Platform.isPad ? 150 : 108) }
    static var landscapeWidth: CGFloat { Platform.isTV ? 300 : (Platform.isPad ? 220 : 160) }
    static var cornerRadius: CGFloat { Platform.isTV ? 16 : 10 }

    static var posterColumns: [GridItem] {
        [GridItem(.adaptive(minimum: posterWidth), spacing: gridSpacing, alignment: .top)]
    }

    static var landscapeColumns: [GridItem] {
        [GridItem(.adaptive(minimum: landscapeWidth), spacing: gridSpacing, alignment: .top)]
    }
}

extension View {
    func tvFocusSection() -> some View {
        #if os(tvOS)
        return self.focusSection()
        #else
        return self
        #endif
    }

    func cardButtonStyle() -> some View {
        #if os(tvOS)
        return self.buttonStyle(.card)
        #else
        return self.buttonStyle(.plain)
        #endif
    }

    func onExit(perform action: @escaping () -> Void) -> some View {
        #if os(tvOS)
        return self.onExitCommand(perform: action)
        #else
        return self
        #endif
    }

    func screenPadding() -> some View {
        self.padding(.horizontal, Theme.screenPadding)
    }

    func inlineTitle() -> some View {
        #if os(iOS)
        return self.navigationBarTitleDisplayMode(.inline)
        #else
        return self
        #endif
    }
}

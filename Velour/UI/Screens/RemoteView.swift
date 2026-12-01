import SwiftUI

struct RemoteView: View {
    @Environment(RemoteSession.self) private var session
    @Binding var tab: VelourTab
    @State private var showKeyboard = false
    @State private var showInputs = false
    @State private var showSettings = false

    var body: some View {
        GeometryReader { geo in
            // Everything except the dial has a fixed height; the dial takes what's left.
            // header 70 · chip 66 · button row 102 · rockers 136 · tab bar 104 · spacing 24
            let fixed: CGFloat = 70 + 66 + 102 + 136 + 104 + 24
            let dial = min(290, max(170, geo.size.height - fixed))
            VStack(spacing: 0) {
                ScreenHeader(number: 1, plain: "The", italic: "Remote") {
                    HeaderButton(icon: "keyboard", label: "Keyboard") { showKeyboard = true }
                    HeaderButton(icon: "gearshape", label: "Settings") { showSettings = true }
                }

                ConnectionChip(session: session) { tab = .rooms }
                    .padding(.top, 20)

                HStack {
                    CaptionedButton(icon: "power", caption: "Power", finish: .accent) { session.press(.power) }
                    Spacer()
                    CaptionedButton(icon: "rectangle.on.rectangle", caption: "Source") {
                        if session.inputs.isEmpty { session.press(.input) } else { showInputs = true }
                    }
                    Spacer()
                    CaptionedButton(icon: "line.3.horizontal", caption: "Menu") { session.press(.menu) }
                    Spacer()
                    CaptionedButton(icon: "speaker.slash", caption: "Mute") { session.press(.mute) }
                }
                .padding(.horizontal, 26)
                .padding(.top, 22)

                Spacer(minLength: 12)
                NavigationDial(size: dial) { session.press($0) }
                Spacer(minLength: 12)

                HStack(alignment: .top) {
                    Rocker(title: "Vol", upIcon: "plus", downIcon: "minus",
                           up: { session.press(.volumeUp) }, down: { session.press(.volumeDown) })
                    Spacer()
                    VStack(spacing: 14) {
                        HStack(spacing: 18) {
                            CaptionedButton(icon: "arrow.uturn.backward", caption: "Back", size: 54) { session.press(.back) }
                            CaptionedButton(icon: "house", caption: "Home", size: 54) { session.press(.home) }
                        }
                    }
                    Spacer()
                    Rocker(title: "CH", upIcon: "chevron.up", downIcon: "chevron.down",
                           up: { session.press(.channelUp) }, down: { session.press(.channelDown) })
                }
                .padding(.horizontal, 26)

                Spacer(minLength: 104) // room for the floating tab bar
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .sheet(isPresented: $showKeyboard) { KeyboardSheet() }
        .sheet(isPresented: $showInputs) { InputsSheet() }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }
}

/// Rewind · play/pause · fast-forward row.
struct MediaStrip: View {
    @Environment(RemoteSession.self) private var session

    var body: some View {
        HStack(spacing: 14) {
            pill("backward.fill", "Rewind") { session.press(.rewind) }
            pill("playpause.fill", "Play or pause", gold: true) { session.press(.playPause) }
            pill("forward.fill", "Fast forward") { session.press(.fastForward) }
        }
        .padding(.horizontal, 26)
    }

    private func pill(_ icon: String, _ label: String, gold: Bool = false, action: @escaping () -> Void) -> some View {
        VelourButton(finish: gold ? .accent : .metal, shape: AnyShape(Capsule()), accessibility: label, action: action) {
            Image(systemName: icon).font(.system(size: 17))
        }
        .frame(height: 52)
    }
}

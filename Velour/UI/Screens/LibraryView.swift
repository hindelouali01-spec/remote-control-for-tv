import SwiftUI

struct LibraryView: View {
    @Environment(RemoteSession.self) private var session
    @Binding var tab: VelourTab
    @State private var query = ""
    @State private var searching = false
    @State private var lastLaunched: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    private var apps: [TVApp] {
        query.isEmpty ? session.apps : session.apps.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ScreenHeader(number: 3, plain: "The", italic: "Library") {
                    HeaderButton(icon: searching ? "xmark" : "magnifyingglass", label: "Search apps") {
                        withAnimation { searching.toggle(); if !searching { query = "" } }
                    }
                }

                if searching {
                    TextField("", text: $query, prompt: Text("Search apps").foregroundStyle(Theme.textMuted))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 18).frame(height: 46)
                        .background(Capsule().fill(Theme.surface))
                        .overlay(Capsule().strokeBorder(Theme.hairline))
                        .padding(.horizontal, 26).padding(.top, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                ConnectionChip(session: session) { tab = .rooms }
                    .padding(.top, 20)

                SectionHeader(title: "Collection").padding(.horizontal, 26).padding(.top, 26).padding(.bottom, 14)

                if apps.isEmpty {
                    emptyApps
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(apps) { app in
                            Button {
                                lastLaunched = app.id
                                session.launch(app)
                            } label: {
                                AppTile(app: app, highlighted: app.id == lastLaunched)
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                    }
                    .padding(.horizontal, 26)
                }

                if session.capabilities.contains(.inputs) {
                    SectionHeader(title: "Source").padding(.horizontal, 26).padding(.top, 28).padding(.bottom, 14)
                    InputChips()
                }

                SectionHeader(title: "Dial").padding(.horizontal, 26).padding(.top, 28).padding(.bottom, 14)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                    ForEach([1, 2, 3, 4, 5, 6, 7, 8, 9, 0], id: \.self) { n in
                        VelourButton(shape: AnyShape(Capsule()), accessibility: "\(n)", action: { session.press(.number(n)) }) {
                            Text("\(n)").font(Theme.display(22)).foregroundStyle(Theme.text)
                        }
                        .frame(height: 50)
                    }
                }
                .padding(.horizontal, 26)

                Spacer(minLength: 140)   // room for the tab bar
            }
        }
        .refreshable { await session.refreshLibrary() }
    }

    private var emptyApps: some View {
        Card {
            VStack(spacing: 8) {
                Text(session.state.isConnected ? "No apps reported" : "Connect a TV to see its apps")
                    .font(Theme.display(19, italic: true))
                    .foregroundStyle(Theme.text)
                Text(session.state.isConnected ? "Pull down to refresh." : "Your apps appear here once you're connected.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
        }
        .padding(.horizontal, 26)
    }
}

struct InputChips: View {
    @Environment(RemoteSession.self) private var session
    @State private var selected: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(session.inputs) { input in
                    Button {
                        selected = input.id
                        session.switchInput(input)
                    } label: {
                        Text(input.name)
                            .font(.system(size: 13, weight: selected == input.id ? .semibold : .regular))
                            .foregroundStyle(selected == input.id ? Theme.ink : Theme.textMuted)
                            .padding(.horizontal, 22)
                            .frame(height: 50)
                            .background(Capsule().fill(selected == input.id ? AnyShapeStyle(Theme.accentLinear) : AnyShapeStyle(Theme.metalFill)))
                            .overlay(Capsule().strokeBorder(selected == input.id ? .clear : Theme.hairline))
                            .shadow(color: selected == input.id ? Theme.accent.opacity(0.28) : .clear, radius: 12, y: 6)
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }
            .padding(.horizontal, 26)
        }
    }
}

struct InputsSheet: View {
    @Environment(RemoteSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            VelourBackground()
            VStack(alignment: .leading, spacing: 20) {
                Text("Source").font(Theme.display(30, italic: true)).foregroundStyle(Theme.text).padding(.horizontal, 26)
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(session.inputs) { input in
                            Button {
                                session.switchInput(input)
                                dismiss()
                            } label: {
                                Card(radius: 20) {
                                    HStack {
                                        Image(systemName: "cable.connector.horizontal").foregroundStyle(Theme.accent)
                                        Text(input.name).foregroundStyle(Theme.text)
                                        Spacer()
                                    }
                                    .padding(18)
                                }
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                    }
                    .padding(.horizontal, 26)
                }
            }
            .padding(.top, 30)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
    }
}

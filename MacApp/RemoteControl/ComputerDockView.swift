import SwiftUI

/// The row of computers on the screen's edge. Click one to control it.
struct ComputerDockView: View {
    @ObservedObject var service: RemoteControlService
    @ObservedObject var dock: ComputerDockController

    var body: some View {
        let edge = dock.placement.edge
        let layout = edge.isVertical
            ? AnyLayout(VStackLayout(spacing: DockMetrics.spacing))
            : AnyLayout(HStackLayout(spacing: DockMetrics.spacing))

        layout {
            ForEach(service.computers) { computer in
                ComputerTile(computer: computer, service: service, dock: dock)
            }
            addButton
        }
        .padding(edge.isVertical ? .vertical : .horizontal, DockMetrics.end(floating: dock.placement.floating != nil))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dockGlass(in: DockShape(placement: dock.placement))
        .opacity(dock.isLifted ? 0.8 : 1)
        .animation(.easeOut(duration: 0.15), value: dock.isLifted)
    }

    private var addButton: some View {
        Menu {
            if service.available.isEmpty {
                Text("No computers found")
                Text("Plug a Deck USB receiver into the other computer, or open Deck there")
            } else {
                Section("Add a Computer") {
                    ForEach(service.available, id: \.self) { receiver in
                        Button(receiver) { service.add(receiver) }
                    }
                }
            }
            Divider()
            Text("Drag the dock to move it")
            Button("Hide Dock") { service.isEnabled = false }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: DockMetrics.addButton, height: DockMetrics.addButton)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: DockMetrics.addButton, height: DockMetrics.addButton)
        .accessibilityLabel("Add a Computer")
    }
}

// MARK: - Tile

private struct ComputerTile: View {
    let computer: RemoteComputer
    @ObservedObject var service: RemoteControlService
    @ObservedObject var dock: ComputerDockController
    @State private var isEditing = false
    @State private var isHovered = false

    private var isLive: Bool { service.phase == .live(computer.receiver) }
    private var isConnecting: Bool { service.phase == .connecting(computer.receiver) }
    private var isNearby: Bool { service.nearby[computer.receiver] != nil }

    var body: some View {
        ComputerIcon(computer: computer, size: DockMetrics.tile)
            .opacity(isNearby || isLive || isConnecting ? 1 : 0.4)
            .overlay {
                RoundedRectangle(cornerRadius: DockMetrics.tile * 0.28 + 4, style: .continuous)
                    .strokeBorder(computer.tint.color, lineWidth: 2.5)
                    .padding(-5)
                    .opacity(isLive ? 1 : 0)
            }
            .overlay {
                if isConnecting {
                    ProgressView().controlSize(.small).tint(.white)
                        .frame(width: DockMetrics.tile, height: DockMetrics.tile)
                        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: DockMetrics.tile * 0.28, style: .continuous))
                }
            }
            .scaleEffect(isHovered && !isLive ? 1.08 : 1)
            .animation(.snappy(duration: 0.2), value: isHovered)
            .animation(.snappy(duration: 0.25), value: isLive)
            .contentShape(Rectangle())
            .onHover { inside in
                isHovered = inside
                dock.hover(computer, inside)
            }
            .onTapGesture { service.toggle(computer) }
            .contextMenu {
                Button("Edit…") {
                    NSApp.activate(ignoringOtherApps: true)
                    isEditing = true
                }
                Button("Remove from Dock", role: .destructive) { service.remove(computer) }
            }
            .popover(isPresented: $isEditing) {
                ComputerEditor(computer: computer) { service.update($0) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: computer.name))
            .accessibilityAddTraits(isLive ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { service.toggle(computer) }
    }
}

struct ComputerIcon: View {
    let computer: RemoteComputer
    let size: CGFloat

    var body: some View {
        Image(systemName: computer.symbol)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(computer.tint.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

// MARK: - Editor

private struct ComputerEditor: View {
    @State var computer: RemoteComputer
    let onChange: (RemoteComputer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ComputerIcon(computer: computer, size: 40)
                TextField("Name", text: $computer.name)
                    .textFieldStyle(.roundedBorder)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 6), count: 8), spacing: 6) {
                ForEach(RemoteComputer.symbols, id: \.self) { symbol in
                    Button { computer.symbol = symbol } label: {
                        Image(systemName: symbol)
                            .frame(width: 28, height: 28)
                            .background(.primary.opacity(computer.symbol == symbol ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text(verbatim: symbol))
                }
                ForEach(RemoteComputer.Tint.allCases, id: \.self) { tint in
                    Button { computer.tint = tint } label: {
                        Circle().fill(tint.color.gradient)
                            .frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(.primary, lineWidth: 2).padding(-4)
                                .opacity(computer.tint == tint ? 0.6 : 0))
                            .frame(width: 28, height: 28)
                    }
                    .accessibilityLabel(Text(verbatim: tint.rawValue))
                }
            }
            .buttonStyle(.plain)
            Text(verbatim: computer.receiver)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .onChange(of: computer) { _, new in
            var saved = new
            // An emptied name falls back to the receiver's own
            if saved.name.trimmingCharacters(in: .whitespaces).isEmpty { saved.name = saved.receiver }
            onChange(saved)
        }
    }
}

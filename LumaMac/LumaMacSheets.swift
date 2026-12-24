//
//  LumaMacSheets.swift
//  Luma macOS
//

import SwiftUI

struct LumaMacAddHostSheet: View {
    @ObservedObject var coordinator: LumaMacHostCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Host Manually")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(LumaPalette.textPrimary)

            Text("Enter your PC's IP address or hostname (e.g. 192.168.1.50 or gaming-pc.local).")
                .font(.system(size: 13))
                .foregroundColor(LumaPalette.textSecondary)

            TextField("Host IP or hostname", text: $address)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    coordinator.addHostManually(address: address)
                }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(coordinator.isAddingHost ? "Connecting…" : "Add Host") {
                    coordinator.addHostManually(address: address)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || coordinator.isAddingHost)
            }
        }
        .padding(22)
        .frame(width: 400)
        .background(LumaPalette.sheetBackground)
    }
}

struct LumaMacPairingSheet: View {
    let prompt: LumaMacPairingPrompt
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Pair with \(prompt.hostName)")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(LumaPalette.textPrimary)

            Text("Enter this 4-digit PIN in Sunshine or Apollo on your PC:")
                .font(.system(size: 13))
                .foregroundColor(LumaPalette.textSecondary)
                .multilineTextAlignment(.center)

            Text(prompt.pin)
                .font(.system(size: 40, weight: .bold, design: .monospaced))
                .tracking(10)
                .foregroundColor(LumaPalette.activeText)
                .padding(.vertical, 12)
                .padding(.horizontal, 24)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumaPalette.activeFill))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(LumaPalette.activeBorder, lineWidth: 1))

            Button("Dismiss", action: onCancel)
        }
        .padding(26)
        .frame(width: 360)
        .background(LumaPalette.sheetBackground)
    }
}

struct LumaMacHostSettingsSheet: View {
    let host: TemporaryHost
    @Environment(\.dismiss) private var dismiss

    @State private var targetDisplay: HostTargetDisplay
    @State private var displayStrategy: HostDisplayStrategy
    @State private var customResolutions: [HostCustomResolution]
    @State private var selectedIndex: Int
    @State private var newWidth = "2560"
    @State private var newHeight = "1440"

    init(host: TemporaryHost) {
        self.host = host
        let prefs = DataManager().hostDisplayPreferences(for: host)
        _targetDisplay = State(initialValue: prefs.target)
        _displayStrategy = State(initialValue: prefs.strategy)
        _customResolutions = State(initialValue: prefs.customResolutions)
        _selectedIndex = State(initialValue: prefs.selectedResolutionIndex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(host.name) Display Settings")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(LumaPalette.textPrimary)

            VStack(alignment: .leading, spacing: 8) {
                Text("Target Display")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(LumaPalette.textSecondary)
                LumaSegmentedBar(
                    options: HostTargetDisplay.allCases.map { SettingsPickerOption(value: $0, title: $0.title) },
                    selection: $targetDisplay
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Display Strategy")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(LumaPalette.textSecondary)
                LumaSegmentedBar(
                    options: HostDisplayStrategy.allCases.map { SettingsPickerOption(value: $0, title: $0.title) },
                    selection: $displayStrategy
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Custom Host Resolution Override")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(LumaPalette.textSecondary)
                Picker("Resolution", selection: $selectedIndex) {
                    Text("Use Global Setting").tag(-1)
                    ForEach(Array(customResolutions.enumerated()), id: \.offset) { idx, item in
                        Text(item.title).tag(idx)
                    }
                }
                .labelsHidden()

                HStack(spacing: 8) {
                    TextField("Width", text: $newWidth)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                    Text("×")
                        .foregroundColor(LumaPalette.textTertiary)
                    TextField("Height", text: $newHeight)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                    Button("Add") {
                        if let w = Int32(newWidth), let h = Int32(newHeight), w > 0, h > 0 {
                            let res = HostCustomResolution(width: w, height: h)
                            if !customResolutions.contains(res) {
                                customResolutions.append(res)
                                selectedIndex = customResolutions.count - 1
                            }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    var prefs = DataManager().hostDisplayPreferences(for: host)
                    prefs.target = targetDisplay
                    prefs.strategy = displayStrategy
                    prefs.customResolutions = customResolutions
                    prefs.selectedResolutionIndex = selectedIndex
                    DataManager().saveHostDisplayPreferences(prefs, for: host)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460)
        .background(LumaPalette.sheetBackground)
    }
}

struct LumaMacHostOptionsSheet: View {
    let host: TemporaryHost
    @ObservedObject var coordinator: LumaMacHostCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(host.name)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(LumaPalette.textPrimary)

            if let addr = host.activeAddress ?? host.address {
                Text(addr)
                    .font(.system(size: 12.5))
                    .foregroundColor(LumaPalette.textSecondary)
                    .lumaTabularDigits()
            }

            Divider()

            if host.pairState == .paired {
                Button("Refresh Apps") {
                    coordinator.lumaRefreshApps(for: host)
                    dismiss()
                }
            } else {
                Button("Pair with PIN") {
                    dismiss()
                    coordinator.lumaPairHost(host)
                }
            }

            Button("Wake PC (Wake-on-LAN)") {
                coordinator.lumaWake(host)
                dismiss()
            }

            Button("Host Display Settings…") {
                dismiss()
                coordinator.lumaOpenHostSettings(host)
            }

            Button("Remove Host", role: .destructive) {
                coordinator.removeHost(host)
                dismiss()
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding(.top, 6)
        }
        .padding(22)
        .frame(width: 340)
        .background(LumaPalette.sheetBackground)
    }
}

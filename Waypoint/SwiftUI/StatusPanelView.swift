//
//  StatusPanelView.swift
//  Waypoint
//

import SwiftUI

struct StatusPanelView: View {
    @State private var rows: [StatusSummary.Row] = []
    @State private var groups: [GroupMonitor.Group] = []
    @State private var switches: [String] = []
    @State private var confirmingRestore = false
    @State private var restoring = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if rows.isEmpty {
                ProgressView()
            }
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: symbol(for: row.level))
                        .foregroundStyle(color(for: row.level))
                    Text(row.title)
                    Spacer()
                    Text(row.value)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
            if !groups.isEmpty {
                Divider()
                Text("Automatic groups").font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(groups) { group in
                            VStack(alignment: .leading) {
                                Text("\(group.id): \(group.node)")
                                Text(group.latency).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        ForEach(switches, id: \.self) { line in
                            Text(line).font(.caption).foregroundStyle(.orange)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 160)
            }
            Divider()
            HStack {
                Button("Copy Diagnostics") {
                    AppDelegate.shared.copyDiagnostics()
                }
                Spacer()
                if restoring {
                    ProgressView().controlSize(.small)
                }
                Button("Restore Network…") {
                    confirmingRestore = true
                }
                .disabled(restoring)
            }
        }
        .padding(20)
        .frame(width: 360)
        .confirmationDialog("Restore your network?", isPresented: $confirmingRestore) {
            Button("Restore", role: .destructive) {
                restoring = true
                Task {
                    await AppDelegate.shared.restoreNetwork()
                    restoring = false
                }
            }
        } message: {
            Text("This turns off Enhanced Mode and the system proxy, restores your DNS and restarts the core.")
        }
        // Cancelled when the view goes away.
        .task {
            while !Task.isCancelled {
                rows = StatusSummary.rows(for: await AppDelegate.shared.diagnosticsState())
                await GroupMonitor.shared.refresh()
                groups = GroupMonitor.shared.groups
                switches = GroupMonitor.shared.log.switches.map {
                    "\($0.at.formatted(date: .omitted, time: .shortened))  \($0.group): \($0.from) → \($0.to)"
                }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    private func symbol(for level: StatusSummary.Level) -> String {
        switch level {
        case .good: "checkmark.circle.fill"
        case .problem: "exclamationmark.triangle.fill"
        case .inactive: "minus.circle"
        }
    }

    private func color(for level: StatusSummary.Level) -> Color {
        switch level {
        case .good: .green
        case .problem: .orange
        case .inactive: .secondary
        }
    }
}

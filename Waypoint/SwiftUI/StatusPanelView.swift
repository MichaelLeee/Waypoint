//
//  StatusPanelView.swift
//  Waypoint
//

import SwiftUI

struct StatusPanelView: View {
    @State private var rows: [StatusSummary.Row] = []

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
            Divider()
            Button("Copy Diagnostics") {
                AppDelegate.shared.copyDiagnostics()
            }
        }
        .padding(20)
        .frame(width: 360)
        // Cancelled when the view goes away.
        .task {
            while !Task.isCancelled {
                rows = StatusSummary.rows(for: await AppDelegate.shared.diagnosticsState())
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

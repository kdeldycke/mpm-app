import MPMKit
import SwiftUI

/// The menubar item: a package box with the outdated count, mirroring the
/// plugin's `🎁↑N` / `📦✓` / `⚠️` states with SF Symbols.
struct MenuBarLabel: View {
    let snapshot: OutdatedSnapshot?
    let isRefreshing: Bool
    /// An upgrade runs, in the panel or in Terminal.
    let isUpgrading: Bool
    let hasError: Bool

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: symbolName)
            if let count = badgeCount {
                Text(verbatim: "\(count)")
            }
        }
        .accessibilityLabel(accessibilityText)
    }

    private var badgeCount: Int? {
        guard let snapshot, snapshot.totalOutdated > 0 else {
            return nil
        }
        return snapshot.totalOutdated
    }

    private var symbolName: String {
        // An up arrow marks a control that upgrades, never a state: see
        // AGENTS.md.
        if isUpgrading {
            return "hourglass"
        }
        if isRefreshing {
            return "shippingbox.circle"
        }
        if hasError {
            return "exclamationmark.triangle"
        }
        if badgeCount != nil {
            return "shippingbox.fill"
        }
        return "shippingbox"
    }

    private var accessibilityText: String {
        if isUpgrading {
            return "mpm, upgrading packages"
        }
        if isRefreshing {
            return "mpm, checking for outdated packages"
        }
        if let count = badgeCount {
            return "mpm, \(count) outdated packages"
        }
        return "mpm, all packages up to date"
    }
}

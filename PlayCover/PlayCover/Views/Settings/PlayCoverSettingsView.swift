//
//  SettingsView.swift
//  PlayCover
//
//  Created by Andrew Glaze on 7/16/22.
//

import Sparkle
import SwiftUI

struct PlayCoverSettingsView: View {
    @ObservedObject var updaterViewModel: UpdaterViewModel
    @EnvironmentObject var storeVM: StoreVM
    @State private var selectedTab: Tabs = .updates

    private enum Tabs: String, CaseIterable, Hashable {
        case updates, ipasource, keyCover, install, uninstall

        var title: String {
            switch self {
            case .updates: return NSLocalizedString("preferences.tab.updates", comment: "")
            case .ipasource: return NSLocalizedString("preferences.tab.ipasource", comment: "")
            case .keyCover: return "KeyCover"
            case .install: return NSLocalizedString("preferences.tab.install", comment: "")
            case .uninstall: return NSLocalizedString("preferences.tab.uninstall", comment: "")
            }
        }

        var icon: String {
            switch self {
            case .updates: return "square.and.arrow.down"
            case .ipasource: return "list.bullet"
            case .keyCover: return "key.fill"
            case .install: return "arrow.down.app"
            case .uninstall: return "trash.square"
            }
        }
    }

    var body: some View {
        ProGlassCanvas {
            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    ForEach(Tabs.allCases, id: \.self) { tab in
                        let isSelected = selectedTab == tab
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                selectedTab = tab
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(tab.title)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .foregroundColor(isSelected ? .white : .primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Group {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    colors: [
                                                        Color(red: 0.25, green: 0.56, blue: 1.0),
                                                        Color(red: 0.48, green: 0.36, blue: 0.98)
                                                    ],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                    } else {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(Color.primary.opacity(0.05))
                                    }
                                }
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .proGlassCard(cornerRadius: 14, padding: 0)

                Group {
                    switch selectedTab {
                    case .updates:
                        UpdateSettings(updaterViewModel: updaterViewModel)
                    case .ipasource:
                        IPASourceSettings()
                            .environmentObject(storeVM)
                    case .keyCover:
                        KeyCoverSettings.shared
                    case .install:
                        InstallSettings.shared
                    case .uninstall:
                        UninstallSettings.shared
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .proGlassCard(cornerRadius: 16, padding: 12)
            }
            .padding(18)
        }
        .frame(minWidth: 560, minHeight: 420)
    }
}

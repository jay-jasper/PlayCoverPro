//
//  KeymapView.swift
//  PlayCover
//
//  Created by TheMoonThatRises on 7/6/24.
//

import SwiftUI

enum KeymapNameValidation {
    case malformed, duplicate, empty, valid
}

struct KeymapView: View {

    @Binding var showKeymapSheet: Bool

    @StateObject var viewModel: KeymapViewVM

    var body: some View {
        ProGlassCanvas {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Group {
                        if let image = viewModel.appIcon {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                        } else {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.secondary.opacity(0.14))
                                .overlay(ProgressView().scaleEffect(0.6))
                        }
                    }
                    .frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.white.opacity(0.35), lineWidth: 0.75)
                    )

                    Text(String(format: NSLocalizedString("keymap.title", comment: ""), viewModel.app.name))
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .proGlassCard(cornerRadius: 14, padding: 0)
                .task(priority: .userInitiated) {
                    viewModel.appIcon = viewModel.cache.readImage(forKey: viewModel.app.info.bundleIdentifier)
                }

                List(selection: $viewModel.selectedKeymap) {
                    ForEach(
                        viewModel.keymapURLS,
                        id: \.self
                    ) { keymap in
                        HStack {
                            Text(keymap.deletingPathExtension().lastPathComponent)

                            Spacer()

                            if keymap == viewModel.defaultKm {
                                ProGlassPill(text: NSLocalizedString("keymap.default", comment: ""), color: .blue)
                            }
                        }
                        .contextMenu {
                            Group {
                                if keymap != viewModel.defaultKm {
                                    Button(NSLocalizedString("settings.defaultKm", comment: ""),
                                           systemImage: "star",
                                           action: {viewModel.setDefaultKeymap(keymap: keymap)}
                                    )
                                    Divider()
                                }
                                Button(NSLocalizedString("settings.renameKm", comment: ""),
                                       systemImage: "pencil",
                                       action: {viewModel.showKeymapRename.toggle()}
                                )
                                if keymap != viewModel.defaultKm {
                                    Button(NSLocalizedString("settings.deleteKm", comment: ""),
                                           systemImage: "trash",
                                           action: {
                                        if !viewModel.app.keymapping.deleteKeymap(name: viewModel.kmName) {
                                            Log.shared.error(localized: "settings.deleteKmFailed", args: [viewModel.kmName])
                                        }
                                        viewModel.reloadKeymapCache()
                                    })
                                }
                                Button(NSLocalizedString("settings.resetKm", comment: ""),
                                       systemImage: "arrow.counterclockwise",
                                       action: {viewModel.app.keymapping.reset(name: viewModel.kmName)}
                                )
                            }
                            .onAppear {
                                viewModel.selectedKeymap = keymap
                            }
                        }
                    }
                    .onMove { src, dst in
                        viewModel.keymapURLS.move(fromOffsets: src, toOffset: dst)
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .proGlassCard(cornerRadius: 16, padding: 8)

                HStack(spacing: 8) {
                    Button(action: {
                        viewModel.showCreateKeymap.toggle()
                    }, label: {
                        Text("playapp.emptyKm")
                    })
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                    Spacer()

                    Button(action: {
                        viewModel.showKeymapImport.toggle()
                    }, label: {
                        Text("playapp.importKm")
                    })
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                    Button(action: {
                        viewModel.app.keymapping.exportKeymap(name: viewModel.kmName)
                    }, label: {
                        Text("playapp.exportKm")
                    })
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    .disabled(viewModel.selectedKeymap == nil)

                    Button(action: {
                        showKeymapSheet.toggle()
                    }, label: {
                        Text("button.Close")
                    })
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(18)
        }
        .frame(width: 540, height: 390)
        .onChange(of: viewModel.selectedKeymap) { _ in
            if let selectedKeymap = viewModel.selectedKeymap {
                viewModel.kmName = selectedKeymap.deletingPathExtension().lastPathComponent
            } else {
                viewModel.kmName = ""
            }
        }
        .sheet(isPresented: $viewModel.showKeymapImport) {
            KeymapNamerView(app: viewModel.app,
                            title: NSLocalizedString("keymap.title.import", comment: ""),
                            callback: { name in
                                viewModel.app.keymapping.importKeymap(name: name) { success in
                                    viewModel.reloadKeymapCache()

                                    if !success {
                                        Log.shared.error(localized: "alert.errorImportKm")
                                    }
                                }
                            },
                            keymapNamerSheet: $viewModel.showKeymapImport)
        }
        .sheet(isPresented: $viewModel.showKeymapRename) {
            KeymapNamerView(app: viewModel.app,
                            title: NSLocalizedString("keymap.title.rename", comment: ""),
                            callback: { name in
                                if viewModel.app.keymapping.renameKeymap(prevName: viewModel.kmName,
                                                                         newName: name) {
                                    viewModel.reloadKeymapCache()
                                } else {
                                    Log.shared.error(localized: "alert.errorRenameKm")
                                }
                            },
                            keymapNamerSheet: $viewModel.showKeymapRename)
        }
        .sheet(isPresented: $viewModel.showCreateKeymap) {
            KeymapNamerView(app: viewModel.app,
                            title: NSLocalizedString("keymap.title.empty", comment: ""),
                            callback: { name in
                                if viewModel.app.keymapping.createEmptyKeymap(name: name) {
                                    viewModel.reloadKeymapCache()
                                } else {
                                    Log.shared.error(localized: "alert.errorKmCreated")
                                }
                            },
                            keymapNamerSheet: $viewModel.showCreateKeymap)
        }
    }

}

struct KeymapNamerView: View {

    let app: PlayApp
    let title: String
    let callback: (String) -> Void

    @State var name = ""
    @State var nameValidationState: KeymapNameValidation = .empty

    @Binding var keymapNamerSheet: Bool

    var body: some View {
        ProGlassCanvas {
            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))

                TextField(text: $name) {
                    Text("keymap.sheet.name")
                }
                .textFieldStyle(.roundedBorder)

                HStack(spacing: 8) {
                    switch nameValidationState {
                    case .malformed:
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.red)
                        Text("preferences.popover.malformed.keymap")
                            .font(.system(size: 12))
                    case .duplicate:
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundColor(.red)
                        Text("preferences.popover.duplicate.keymap")
                            .font(.system(size: 12))
                    case .empty:
                        EmptyView()
                    case .valid:
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("preferences.popover.valid.keymap")
                            .font(.system(size: 12))
                    }

                    Spacer()

                    Button(action: {
                        keymapNamerSheet.toggle()
                    }, label: {
                        Text("button.Cancel")
                    })
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                    Button(action: {
                        callback(name)
                        keymapNamerSheet.toggle()
                    }, label: {
                        Text("button.Proceed")
                    })
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(![.valid].contains(nameValidationState))
                }
            }
            .padding(20)
        }
        .frame(width: 440, height: 160)
        .onChange(of: name) { newName in
            if newName.esc != newName {
                nameValidationState = .malformed
            } else if app.keymapping.hasKeymap(name: newName) {
                nameValidationState = .duplicate
            } else if newName.isEmpty {
                nameValidationState = .empty
            } else {
                nameValidationState = .valid
            }
        }
    }

}

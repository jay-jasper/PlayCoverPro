//
//  MainView.swift
//  PlayCover
//

import SwiftUI

struct MainView: View {
    @Environment(\.openURL) var openURL
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.controlActiveState) var controlActiveState

    @EnvironmentObject var apps: AppsVM
    @EnvironmentObject var store: StoreVM
    @EnvironmentObject var integrity: AppIntegrity

    @ObservedObject var keyCoverObserved = KeyCoverObservable.shared

    @Binding public var isSigningSetupShown: Bool

    @State private var selectedView: Int? = -1
    @State private var navWidth: CGFloat = 0
    @State private var viewWidth: CGFloat = 0
    @State private var collapsed: Bool = false
    @State private var showSourceFolders = true
    @State private var selectedBackgroundColor: Color = Color.accentColor
    @State private var selectedTextColor: Color = Color.black

    @ObservedObject private var URLObserved = URLObservable.shared
    @ObservedObject private var proUpdates = ProUpdateCenter.shared
    @ObservedObject private var proDownloads = ProDownloadEngine.shared

    var body: some View {
        GeometryReader { viewGeom in
            NavigationView {
                GeometryReader { sidebarGeom in
                    List {
                        NavigationLink(tag: 1, selection: $selectedView) {
                            AppLibraryView(selectedBackgroundColor: $selectedBackgroundColor,
                                                                       selectedTextColor: $selectedTextColor)
                        } label: {
                            Label("sidebar.appLibrary", systemImage: "square.grid.2x2")
                        }
                        NavigationLink(tag: 2, selection: $selectedView) {
                            IPALibraryView(storeVM: store,
                                           selectedBackgroundColor: $selectedBackgroundColor,
                                           selectedTextColor: $selectedTextColor)
                            .environmentObject(store)
                        } label: {
                            HStack {
                                Label("sidebar.ipaLibrary", systemImage: "arrow.down.circle")
                                Button {
                                    withAnimation {
                                        showSourceFolders.toggle()
                                    }
                                } label: {
                                    Image(systemName: showSourceFolders ? "chevron.up" : "chevron.down")
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if showSourceFolders {
                            let enabledSources: [SourceJSON] = StoreVM.shared.getEnabledSources()
                            ForEach(enabledSources, id: \.hashValue) { source in
                                    NavigationLink(tag: source.hashValue, selection: $selectedView) {
                                    IPASourceView(storeVM: store,
                                                  selectedBackgroundColor: $selectedBackgroundColor,
                                                  selectedTextColor: $selectedTextColor,
                                                  sourceName: source.name,
                                                  sourceApps: source.data)
                                    .environmentObject(store)
                                } label: {
                                    Label(source.name, systemImage: "folder")
                                        .font(.caption)
                                        .padding(.leading)
                                }
                            }
                        }

                        Section("PlayCover Pro") {
                            NavigationLink(tag: 101, selection: $selectedView) {
                                ProStoreView()
                            } label: {
                                Label("多源聚合商店", systemImage: "bag.fill")
                            }

                            NavigationLink(tag: 102, selection: $selectedView) {
                                ProDownloadCenterView()
                            } label: {
                                HStack {
                                    Label("下载中心", systemImage: "arrow.down.circle.fill")
                                    let activeCount = proDownloads.tasks.filter {
                                        $0.status == .downloading || $0.status == .sniffing || $0.status == .extracting
                                    }.count
                                    if activeCount > 0 {
                                        Spacer()
                                        Text("\(activeCount)")
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor.opacity(0.2))
                                            .cornerRadius(8)
                                    }
                                }
                            }

                            NavigationLink(tag: 103, selection: $selectedView) {
                                ProUpdateCenterView()
                                    .environmentObject(apps)
                            } label: {
                                HStack {
                                    Label("更新中心", systemImage: "arrow.triangle.2.circlepath")
                                    if !proUpdates.availableUpdates.isEmpty {
                                        Spacer()
                                        Text("\(proUpdates.availableUpdates.count)")
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Color.red.opacity(0.85))
                                            .foregroundColor(.white)
                                            .cornerRadius(8)
                                    }
                                }
                            }

                            NavigationLink(tag: 104, selection: $selectedView) {
                                ProToolboxView()
                                    .environmentObject(apps)
                            } label: {
                                Label("多开与交互增强", systemImage: "slider.horizontal.3")
                            }
                        }
                    }
                    .frame(minWidth: 150)
                    .toolbar {
                        ToolbarItem { // Sits on the left by default
                            Button {
                                toggleSidebar()
                            } label: {
                                Image(systemName: "sidebar.leading")
                            }
                        }
                    }
                    .onChange(of: sidebarGeom.size) { newSize in
                        navWidth = newSize.width
                    }
                    .onChange(of: colorScheme) { scheme in
                        if scheme == .dark {
                            selectedTextColor = .white
                        } else {
                            if controlActiveState == .inactive {
                                selectedTextColor = .black
                            } else {
                                selectedTextColor = .white
                            }
                        }
                    }
                    .onChange(of: controlActiveState) { state in
                        if state == .inactive {
                            if colorScheme == .light {
                                selectedTextColor = .black
                            }
                            selectedBackgroundColor = .secondary
                        } else {
                            if colorScheme == .light {
                                selectedTextColor = .white
                            }
                            selectedBackgroundColor = .accentColor
                        }
                    }
                    .onAppear {
                        if colorScheme == .dark {
                            selectedTextColor = .white
                        } else {
                            if controlActiveState == .inactive {
                                selectedTextColor = .black
                            } else {
                                selectedTextColor = .white
                            }
                        }
                    }
                }
                .background(SplitViewAccessor(sideCollapsed: $collapsed))
            }
            .onAppear {
                self.selectedView = URLObserved.type == .source ? 2 : 101
                ProMenuBarController.shared.start()
            }
            .toastOverlay {
                HStack {
                    var spacerWidth: CGFloat {
                        // space width changes depending on if it is liquid glass and its accompanying custom padding
                        #if compiler(>=6.2)
                        if #available(macOS 26.0, *) {
                            return navWidth + ToastView.toastGlassPadding
                        }
                        #endif
                        return navWidth
                    }

                    if !collapsed {
                        Spacer()
                            .frame(width: spacerWidth)
                    }
                    ToastView()
                        .environmentObject(ToastVM.shared)
                        .environmentObject(InstallVM.shared)
                        .environmentObject(DownloadVM.shared)
                        // add a max statement here to ensure that the width will never be negative
                        .frame(width: max(0, collapsed || viewWidth < navWidth ? viewWidth : (viewWidth - spacerWidth)))
                        .animation(.spring(), value: collapsed)
                }
            }
            .onChange(of: viewGeom.size) { newSize in
                viewWidth = newSize.width
            }
            .alert("alert.moveAppToApplications.title",
                   isPresented: $integrity.integrityOff) {
                Button("alert.moveAppToApplications.move", role: .cancel) {
                    integrity.moveToApps()
                }
                .tint(.accentColor)
                .keyboardShortcut(.defaultAction)
            } message: {
                Text("alert.moveAppToApplications.subtitle")
            }
            .sheet(isPresented: $isSigningSetupShown) {
                SignSetupView(isSigningSetupShown: $isSigningSetupShown)
            }
            .onChange(of: URLObserved.action) { _ in
                self.selectedView = URLObserved.type == .source ? 2 : self.selectedView
            }
            .sheet(isPresented: $keyCoverObserved.isKeyCoverUnlockingPromptShown) {
                KeyCoverUnlockingPrompt()
            }
        }
        .frame(minWidth: 675, minHeight: 330)
    }

    private func toggleSidebar() {
        NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
    }
}

struct SplitViewAccessor: NSViewRepresentable {
    @Binding var sideCollapsed: Bool

    func makeNSView(context: Context) -> some NSView {
        let view = MyView()
        view.sideCollapsed = _sideCollapsed
        return view
    }

    func updateNSView(_ nsView: NSViewType, context: Context) {}

    class MyView: NSView {
        var sideCollapsed: Binding<Bool>?
        weak private var controller: NSSplitViewController?
        private var observer: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            var sview = superview

            // Find split view through hierarchy
            // swiftlint:disable:next force_unwrapping
            while sview != nil, !sview!.isKind(of: NSSplitView.self) {
                sview = sview?.superview
            }
            guard let sview = sview as? NSSplitView else { return }

            controller = sview.delegate as? NSSplitViewController

            if let sideBar = controller?.splitViewItems.first {
                observer = sideBar.observe(\.isCollapsed, options: [.new]) { [weak self] _, change in
                    if let value = change.newValue {
                        self?.sideCollapsed?.wrappedValue = value
                    }
                }
            }
        }
    }
}

struct MainView_Previews: PreviewProvider {
    @State static var isSigningSetupShown = true

    static var previews: some View {
        MainView(isSigningSetupShown: $isSigningSetupShown)
            .environmentObject(InstallVM.shared)
            .environmentObject(AppsVM.shared)
            .environmentObject(StoreVM.shared)
            .environmentObject(AppIntegrity())
    }
}

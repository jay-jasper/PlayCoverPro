//
//  ToastView.swift
//  PlayCover
//

import SwiftUI

struct ToastView: View {
    public static let toastGlassPadding: CGFloat = 12

    @EnvironmentObject var toastVM: ToastVM
    @EnvironmentObject var installVM: InstallVM
    @EnvironmentObject var downloadVM: DownloadVM

    var body: some View {
        if toastVM.isShown {
            VStack(spacing: 10) {
                Spacer(minLength: 0)

                ForEach(toastVM.toasts, id: \.self) { toast in
                    HStack(spacing: 10) {
                        Image(systemName: iconName(for: toast.toastType))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(iconColor(for: toast.toastType))
                        Text(toast.toastDetails)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(2)
                        Spacer(minLength: 8)
                    }
                    .frame(maxWidth: 460)
                    .proGlassPanel(cornerRadius: 14, padding: 12)
                    .onAppear {
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: toast.timeRemaining * 1_000_000_000)
                            if !toastVM.toasts.isEmpty {
                                toastVM.toasts.removeFirst()
                            }
                        }
                    }
                }

                if installVM.inProgress {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "shippingbox.fill")
                                .foregroundColor(.accentColor)
                            Text(NSLocalizedString(installVM.status.rawValue, comment: ""))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            ProGlassPill(text: "\(Int(installVM.progress * 100))%", color: .blue)
                        }
                        ProGlassProgressBar(progress: installVM.progress)
                    }
                    .frame(maxWidth: 460)
                    .proGlassPanel(cornerRadius: 16, padding: 14)
                }

                if downloadVM.inProgress {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundColor(.cyan)
                            Text("\(NSLocalizedString(downloadVM.status.rawValue, comment: "")) \(downloadVM.storeAppData?.name ?? "")")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            ProGlassPill(text: "\(Int(downloadVM.progress * 100))%", color: .cyan)
                            if downloadVM.status == .downloading {
                                Button("取消") {
                                    DownloadApp(url: nil, app: nil, warning: nil).cancel()
                                }
                                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: true))
                            }
                        }
                        ProGlassProgressBar(progress: downloadVM.progress)
                    }
                    .frame(maxWidth: 460)
                    .proGlassPanel(cornerRadius: 16, padding: 14)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: toastVM.toasts.count)
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: installVM.inProgress)
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: downloadVM.inProgress)
        }
    }

    private func iconName(for type: ToastType) -> String {
        switch type {
        case .notice: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .network: return "wifi.exclamationmark"
        }
    }

    private func iconColor(for type: ToastType) -> Color {
        switch type {
        case .notice: return .blue
        case .error: return .orange
        case .network: return .purple
        }
    }
}

struct ToastView_Preview: PreviewProvider {
    static var previews: some View {
        ToastView()
            .environmentObject(ToastVM.shared)
            .environmentObject(InstallVM.shared)
            .environmentObject(DownloadVM.shared)
    }
}

//
//  ViewExtensions.swift
//  PlayCover
//

import SwiftUI

extension View {
    func toastOverlay<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        // Must float above the content. ToastView contains a flexible Spacer, so as a safe area bar
        // it would claim half of the window even when there is nothing to show.
        overlay(alignment: .bottom, content: content)
    }

    func toastBackground() -> some View {
        let view = self
            .padding()
            .frame(maxWidth: .infinity)

        // provide default padding for older systems, but for those with liquid glass available, add proper padding to
        // left, right, and bottom to ensure that the distance from the edges of the app are consistent and equal
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            return view.glassEffect(.regular, in: .containerRelative)
                .padding(ToastView.toastGlassPadding)
                .padding(.top)
        }
        #endif
        return view.background(.regularMaterial, in: .containerRelative)
            .padding()
    }
}

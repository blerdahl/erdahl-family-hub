import PDFKit
import SwiftUI

/// Read-only, pinch-zoomable PDFKit view. Shared by every in-app PDF preview
/// (pediatrician report, baby book) so there's exactly one PDF rendering
/// path to keep behavior consistent.
struct PDFKitRepresentable: UIViewRepresentable {
    var url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url {
            uiView.document = PDFDocument(url: url)
        }
    }
}

/// Identifies a generated PDF to show in `PDFViewerSheet`, for use with
/// `.fullScreenCover(item:)`.
struct PDFViewerTarget: Identifiable, Equatable {
    var url: URL
    var title: String
    var id: String { url.absoluteString }
}

/// Full-screen in-app viewer for a generated PDF: a "Done" button to
/// dismiss and a `ShareLink` so sending/printing still works, without ever
/// leaving the app just to glance at the file.
struct PDFViewerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var target: PDFViewerTarget

    var body: some View {
        NavigationStack {
            PDFKitRepresentable(url: target.url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(target.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: target.url)
                    }
                }
        }
    }
}

import SwiftUI

struct BookCoverView: View {
    let title: String
    let author: String
    let coverURL: URL?
    var cornerRadius: CGFloat = 14

    var body: some View {
        ZStack {
            fallbackCover

            if let coverURL {
                AsyncImage(url: coverURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity.animation(.easeInOut(duration: 0.25)))
                    case .empty, .failure:
                        EmptyView()
                    @unknown default:
                        EmptyView()
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.38),
                            Color.white.opacity(0.08),
                            Color.white.opacity(0.22)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
    }

    private var fallbackCover: some View {
        let palette = editorialPalette(for: title)
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [palette.0, palette.1],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 72, height: 72)
                .offset(x: 34, y: -38)

            VStack(alignment: .leading, spacing: 4) {
                Capsule()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 18, height: 2)
                Spacer()
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .serif))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Text(author)
                    .font(.system(size: 9, weight: .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }
            .padding(10)
        }
    }

    private func editorialPalette(for seed: String) -> (Color, Color) {
        let hash = abs(seed.hashValue) % 5
        switch hash {
        case 0:
            return (Color(red: 0.11, green: 0.19, blue: 0.31), Color(red: 0.06, green: 0.09, blue: 0.17))
        case 1:
            return (Color(red: 0.21, green: 0.14, blue: 0.30), Color(red: 0.08, green: 0.07, blue: 0.15))
        case 2:
            return (Color(red: 0.10, green: 0.23, blue: 0.24), Color(red: 0.05, green: 0.10, blue: 0.13))
        case 3:
            return (Color(red: 0.25, green: 0.18, blue: 0.15), Color(red: 0.09, green: 0.07, blue: 0.08))
        default:
            return (Color(red: 0.15, green: 0.17, blue: 0.24), Color(red: 0.07, green: 0.08, blue: 0.12))
        }
    }
}

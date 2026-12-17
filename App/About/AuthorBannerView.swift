import SwiftUI

struct AuthorBannerView: View {
    private let channelURL = URL(string: "https://t.me/iosfreedom")!

    var body: some View {
        Link(destination: channelURL) {
            HStack(spacing: 8) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 13, weight: .bold))

                Text("by Werpon tg @iosfreedom")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color.blue.opacity(0.85), Color.blue],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: Color.blue.opacity(0.3), radius: 6, x: 0, y: 3)
            )
        }
        .buttonStyle(FluidPressButtonStyle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

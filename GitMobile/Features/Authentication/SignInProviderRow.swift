import SwiftUI

struct SignInProviderRow: View {
    let image: Image
    let title: String
    let caption: String

    var body: some View {
        HStack(spacing: 12) {
            image
                .resizable()
                .scaledToFit()
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.appSubheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(caption)
                    .font(.appCaption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.appCaption2.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(.rect)
    }
}

import SwiftUI
import GeminiLiteCore

struct AccountSheet: View {
    @EnvironmentObject var account: NativeAccountStore
    private func dismiss() { account.showAccount = false }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(account.user == nil ? "Sign in to Gemini Lite" : "Your account").font(.ui(size: 20, weight: .semibold))
                Spacer()
                Button { account.cancel(); dismiss() } label: { Image(systemName: "xmark").frame(width: 24, height: 24) }.buttonStyle(.plain).accessibilityLabel("Close account").keyboardShortcut(.cancelAction)
            }
            if let user = account.user {
                HStack(spacing: 7) {
                    AccountAvatar(user: user, size: 40)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(user.displayName).font(.ui(size: 14, weight: .medium))
                        if let email = user.email, !email.isEmpty { Text(email).font(.ui(size: 12)).foregroundStyle(Design.muted) }
                        Text(user.id.hasPrefix("google_") ? "Google account" : "GitHub account").font(.ui(size: 11)).foregroundStyle(Design.muted)
                    }
                }
                Text("Your chats and canvases are saved on this Mac.").font(.ui(size: 12)).foregroundStyle(Design.muted)
                HStack { Button("Sign out on this Mac") { account.signOut() }.buttonStyle(QuietButtonStyle()).disabled(account.busy); Spacer(); Button("Done") { dismiss() }.buttonStyle(QuietButtonStyle()) }
            } else {
                Text("Continue in your browser with Google or GitHub. Account sign-in is separate from your Gemini API connection.").font(.ui(size: 12)).foregroundStyle(Design.muted).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    ForEach(AccountProvider.allCases, id: \.self) { provider in
                        Button { account.signIn(provider) } label: {
                            HStack(spacing: 10) {
                                ProviderLogo(provider: provider).frame(width: 25, height: 20)
                                Text("Continue with \(provider.title)").font(.ui(size: 13))
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.system(size: 11))
                            }.padding(.horizontal, 13).frame(height: 42)
                                .background(Design.subtle, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Design.border, lineWidth: 1))
                        }.buttonStyle(.plain).disabled(account.busy)
                    }
                }
                if account.busy {
                    HStack(alignment: .top, spacing: 9) {
                        ProgressView().controlSize(.small)
                        Text(account.status).font(.ui(size: 12)).foregroundStyle(Design.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        if account.waitingInBrowser { Button("Reopen browser") { account.reopenBrowser() }.buttonStyle(QuietButtonStyle()) }
                        Button("Cancel sign-in") { account.cancel() }.buttonStyle(QuietButtonStyle())
                    }
                }

            }
            if let error = account.error { Text(error).font(.ui(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }.padding(28).frame(width: 390)
            .background(Design.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.13), radius: 24, y: 8)
            .onDisappear { if account.busy { account.cancel() } }
    }
}

private struct ProviderLogo: View {
    let provider: AccountProvider
    private var logo: NSImage? {
        guard let url = Bundle.module.url(forResource: provider.rawValue, withExtension: provider == .google ? "png" : "svg", subdirectory: "ProviderIcons") else { return nil }
        return NSImage(contentsOf: url)
    }
    var body: some View {
        if let logo {
            Image(nsImage: logo).resizable().renderingMode(provider == .google ? .original : .template).scaledToFit().frame(width: 18, height: 18).foregroundStyle(Design.text).accessibilityHidden(true)
        }
    }
}

struct AccountAvatar: View {
    let user: AccountUser?
    let size: CGFloat
    private var imageURL: URL? {
        guard let value = user?.avatarURL, let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
    var body: some View {
        AsyncImage(url: imageURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle").resizable().scaledToFit().foregroundStyle(Design.muted)
            }
        }.frame(width: size, height: size).clipShape(Circle()).accessibilityLabel(user == nil ? "Account" : "Profile photo")
    }
}

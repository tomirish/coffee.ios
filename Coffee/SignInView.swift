import AuthenticationServices
import SwiftUI

/// The first screen, once: Sign in with Apple, then the app stays signed in until someone signs out.
struct SignInView: View {
    let account: Account
    @State private var nonce = Nonce.make()
    @State private var message: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("Coffee").font(.largeTitle.bold())
            Text("Sign in once and it stays signed in.")
                .foregroundStyle(.secondary)
            Spacer()
            SignInWithAppleButton(.signIn) { request in
                nonce = Nonce.make()
                request.nonce = Nonce.sha256(nonce)
            } onCompletion: { result in
                Task { await finish(result) }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 50)
            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(32)
        .background(Color(.systemGroupedBackground))
        .tint(.accentColor)
    }

    private func finish(_ result: Result<ASAuthorization, any Error>) async {
        switch result {
        case let .success(authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken, let token = String(data: data, encoding: .utf8)
            else {
                message = "Apple didn't send a sign-in. Try again."
                return
            }
            do {
                try await account.signInWithApple(idToken: token, nonce: nonce)
                message = nil
            } catch {
                message = "Couldn't sign in: \(error.localizedDescription)"
            }
        case let .failure(error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                message = "Couldn't sign in: \(error.localizedDescription)"
            }
        }
    }
}

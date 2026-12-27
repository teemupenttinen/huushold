import AuthenticationServices
import SwiftUI

struct ChatGPTConnectionView: View {
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.webAuthenticationSession) private var browser
    @Environment(\.openURL) private var openURL
    @State private var requestPlan = false
    @State private var confirmDisconnect = false
    @State private var welcome = false
    @AppStorage("chatgpt.planWelcomeShown") private var welcomed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(account.isConnected ? "ChatGPT connected" : "Sign in with ChatGPT")
                        .font(.display(29))
                    if account.isConnected {
                        Label(account.email ?? String(localized: "Signed in on this device"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.violet)
                    } else {
                        Text("Connecting is optional. Your household and shared notes stay with iCloud.")
                    }
                }
                if !account.isConfigured {
                    setupNote
                } else {
                    if account.supportsPlan { plan }
                    accountAction
                }
                if account.busy {
                    ProgressView("Updating connection…")
                } else if let message = account.message {
                    Text(message).foregroundStyle(Color.violet)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Label("What stays private", systemImage: "lock")
                        .font(.nest(18, .medium))
                    Text(
                        "Signing in doesn’t give Huushold access to your ChatGPT history or memories. Each person connects their own account."
                    )
                    if account.supportsPlan {
                        Text(
                            "When you choose to use your plan, Huushold sends your question and relevant context to OpenAI. Everyone in your household can see the questions and replies in Huushold."
                        )
                    }
                }
                .font(.nest(15))
            }
            .font(.nest(16))
            .padding(20)
            .foregroundStyle(Color.ink)
        }
        .background(Color.snow)
        .tint(Color.violet)
        .navigationTitle("ChatGPT")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onChange(of: account.canUsePlan) { _, enabled in
            if enabled && !welcomed {
                welcome = true
                welcomed = true
            }
        }
        .alert("Using your ChatGPT plan", isPresented: $welcome) {
            Button("Manage usage") { openURL(ChatGPTAccount.usageURL) }
            Button("Continue", role: .cancel) {}
        } message: {
            Text(
                "Eligible requests will count toward your ChatGPT plan. Review usage and set limits in ChatGPT settings."
            )
        }
        .confirmationDialog(
            "Disconnect ChatGPT on this device?", isPresented: $confirmDisconnect, titleVisibility: .visible
        ) {
            Button("Disconnect", role: .destructive) {
                Task { await account.disconnect() }
            }
        } message: {
            Text("Your household, notes and chats will stay in Huushold. You can also remove Huushold in ChatGPT settings.")
        }
    }

    private var setupNote: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Setup required", systemImage: "info.circle")
                .font(.nest(16, .semibold))
            Text(
                "This build needs an approved OpenAI client and a verified return link before you can sign in. You can keep using Huushold without connecting."
            )
            .font(.nest(15))
            Link(destination: URL(string: "https://developers.openai.com/siwc/native-mobile")!) {
                Label("View the iOS setup guide", systemImage: "arrow.up.right")
                    .font(.nest(15, .semibold))
                    .foregroundStyle(Color.violet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color.mist, in: RoundedRectangle(cornerRadius: 20))
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(
                "Use my ChatGPT plan",
                isOn: Binding(
                    get: { account.isConnected ? account.canUsePlan : requestPlan },
                    set: { enabled in
                        if account.isConnected {
                            Task { await account.setPlan(enabled, using: browser) }
                        } else {
                            requestPlan = enabled
                        }
                    }
                )
            )
            .font(.nest(16, .semibold))
            .disabled(account.busy)
            Text("Eligible Ask Huushold requests use your allowance or available credits. You can turn this off anytime.")
                .font(.nest(15))
            if account.isConnected {
                Link("Manage usage", destination: ChatGPTAccount.usageURL)
                    .foregroundStyle(Color.violet)
                    .font(.nest(15, .semibold))
            }
        }
        .padding(18)
        .background(Color.mist, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder private var accountAction: some View {
        if account.isConnected {
            Button("Disconnect ChatGPT", role: .destructive) { confirmDisconnect = true }
                .frame(minHeight: 44)
                .disabled(account.busy)
        } else {
            Button {
                Task { await account.signIn(using: browser, requestPlan: requestPlan) }
            } label: {
                Text("Continue with ChatGPT")
                    .font(.nest(16, .semibold))
                    .foregroundStyle(Color.paper)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Color.ink, in: Capsule())
            }
            .disabled(account.busy)
        }
    }
}

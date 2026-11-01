import SwiftUI

struct HuckleberryAccountSection: View {
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile

    @State private var email = ""
    @State private var password = ""

    var body: some View {
        Section {
            if jack.isSignedIn {
                LabeledContent("Signed in", value: jack.accountEmail ?? "Huckleberry")
                Button("Sign Out", role: .destructive) {
                    Task { await jack.signOut() }
                }
                .disabled(jack.isAuthenticating)
            } else {
                TextField("Huckleberry email", text: $email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .textContentType(.password)
                Button {
                    Task {
                        await jack.signIn(email: email, password: password)
                    }
                } label: {
                    if jack.isAuthenticating {
                        ProgressView()
                    } else {
                        Text("Sign In")
                    }
                }
                .disabled(signInDisabled)
            }
            if let message = jack.statusMessage, jack.statusIsError, !jack.isSignedIn {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("\(familyProfile.kidName) · Huckleberry")
        } footer: {
            Text("Read-only. Logging stays in Huckleberry.")
        }
        .onAppear {
            if email.isEmpty, let saved = jack.accountEmail {
                email = saved
            }
        }
        .onChange(of: jack.isSignedIn) { _, signedIn in
            if signedIn {
                password = ""
            }
        }
    }

    private var signInDisabled: Bool {
        jack.isAuthenticating
            || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || password.isEmpty
    }
}

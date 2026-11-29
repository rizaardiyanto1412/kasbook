import SwiftUI

/// Email + password sign-in (a device session), or the API token as a fallback. Same screen as the web app.
/// When the server allows sign-up, it also offers "Create an account".
struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var email = ""
    @State private var password = ""
    @State private var apiToken = ""
    @State private var useToken = false
    @State private var showServer = false
    @State private var busy = false
    @State private var error = ""
    @State private var hasPassword = true
    /// The server lets new people create an account (`signup` in /api/auth/status).
    @State private var signup = false
    @State private var creating = false
    @State private var confirm = ""
    /// The server whose status was last checked; nil until the first check.
    @State private var checkedServer: String?
    /// First the welcome page, then the form. People who signed in on this phone before skip the welcome.
    @State private var welcome = true

    static let defaultServer = "https://kasbook.rizaardiyanto.com"

    var body: some View {
        if welcome { welcomePage } else { form }
    }

    // MARK: Welcome

    private var welcomePage: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Aurora()
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Image("Logo").resizable().frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                            Text("Kasbook").font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, geo.safeAreaInsets.top + 10)
                        .arrive(0.05)
                        Text("Just say what\nyou spent.")
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .tracking(-0.8)
                            .foregroundStyle(.white)
                            .shadow(color: Color(red: 0.1, green: 0.1, blue: 0.4).opacity(0.25), radius: 10, y: 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 24)
                            .padding(.top, 26)
                            .arrive(0.12)
                        Spacer(minLength: 12)
                        LedgerDemo(currency: demoCurrency)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 28)
                    }
                }
                .frame(height: geo.size.height * 0.64 + geo.safeAreaInsets.top)
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 34, bottomTrailingRadius: 34, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Text("Kasbook turns a quick message into a tidy money book. Log by hand in a few taps, or let your AI assistant do it.")
                        .font(.system(size: 16))
                        .foregroundStyle(MM.fg2)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 26)
                .padding(.top, 26)
                .arrive(0.2)

                Spacer(minLength: 16)

                VStack(spacing: 10) {
                    if signup {
                        KasButton(title: "Create an account") { open(creating: true) }
                        KasButton(title: "I already have an account", kind: .secondary) { open(creating: false) }
                    } else {
                        KasButton(title: "Sign in") { open(creating: false) }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, max(geo.safeAreaInsets.bottom, 16) + 4)
                .arrive(0.32)
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: signup)
            }
            .ignoresSafeArea(edges: [.top, .bottom])
        }
        .background(MM.bg.ignoresSafeArea())
        .onAppear(perform: prepare)
        .task(id: server) { await checkStatus() }
    }

    /// The demo speaks in the viewer's own currency.
    private var demoCurrency: String {
        let c = Locale.current.currency?.identifier ?? "USD"
        return c.count == 3 ? c : "USD"
    }

    private func open(creating c: Bool) {
        creating = c
        useToken = !hasPassword && !c
        error = ""
        withAnimation(.easeInOut(duration: 0.2)) { welcome = false }
    }

    // MARK: Form

    private var form: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image("Logo")
                    .resizable()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: MM.accent.opacity(0.3), radius: 11, y: 8)
                    .padding(.bottom, 16)
                Text(creating && !useToken ? "Create your account" : "Welcome back")
                    .font(.system(size: 28, weight: .bold, design: .rounded)).tracking(-0.4).padding(.bottom, 6)
                    .contentTransition(.opacity)
                Text(hint).font(.system(size: 15)).foregroundStyle(MM.fg2).multilineTextAlignment(.center).lineSpacing(3).padding(.bottom, 28)
                if useToken {
                    InputField(placeholder: "API token", text: $apiToken, secure: true).submitLabel(.go).onSubmit(submit)
                } else if creating {
                    InputField(placeholder: "Email", text: $email, keyboard: .emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                    InputField(placeholder: "Password (at least 8 characters)", text: $password, secure: true)
                        .textContentType(.newPassword).padding(.top, 10)
                    InputField(placeholder: "Confirm password", text: $confirm, secure: true)
                        .textContentType(.newPassword).submitLabel(.go).onSubmit(submit).padding(.top, 10)
                } else {
                    InputField(placeholder: "Email", text: $email, keyboard: .emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                    InputField(placeholder: "Password", text: $password, secure: true)
                        .textContentType(.password).submitLabel(.go).onSubmit(submit).padding(.top, 10)
                }
                if showServer {
                    InputField(placeholder: "Server, e.g. https://kasbook.example.com", text: $server, keyboard: .URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().padding(.top, 10)
                }
                Group {
                    if busy { ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 54).background(MM.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous)) }
                    else { KasButton(title: creating && !useToken ? "Create account" : "Sign in", action: submit) }
                }
                .padding(.top, 14)
                Text(error).font(.system(size: 14)).foregroundStyle(MM.exp).multilineTextAlignment(.center).frame(minHeight: 20).padding(.top, 10)
                if signup && !useToken {
                    Button(creating ? "I have an account. Sign in" : "Create an account") {
                        creating.toggle()
                        confirm = ""
                        error = ""
                    }
                    .font(.system(size: 14.5)).foregroundStyle(MM.accent).padding(.vertical, 8).padding(.horizontal, 12).padding(.top, 6)
                }
                if showServer || useToken {
                    Button(useToken ? "Use email and password instead" : "Use API token instead") {
                        useToken.toggle()
                        creating = false
                        error = ""
                    }
                    .font(.system(size: 14.5)).foregroundStyle(MM.accent).padding(.vertical, 8).padding(.horizontal, 12).padding(.top, signup && !useToken ? 0 : 6)
                }
                Button(showServer ? "Use the Kasbook server" : "Use your own server") {
                    if showServer { server = Self.defaultServer; useToken = false }
                    showServer.toggle()
                }
                .font(.system(size: 14)).foregroundStyle(MM.fg3).padding(.vertical, 4).padding(.top, 8)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { h, _ in h }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(alignment: .top) {
            Aurora()
                .frame(height: 340)
                .mask(LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Button { withAnimation(.easeInOut(duration: 0.2)) { welcome = true; error = "" } } label: {
                    Icon("left", size: 24).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(MM.fg).accessibilityLabel("Back")
                Spacer()
            }
            .padding(.horizontal, 10)
        }
        .background(MM.bg)
        .onAppear(perform: prepare)
        .task(id: server) { await checkStatus() }
    }

    private func prepare() {
        if server.isEmpty { server = model.serverURL.isEmpty ? Self.defaultServer : model.serverURL }
        // A server other than ours: show the field so it can be changed back.
        if server != Self.defaultServer { showServer = true }
        if email.isEmpty { email = model.email }
        // Signed in on this phone before: straight to the form.
        if !model.email.isEmpty || model.errorMessage != nil { welcome = false }
        if let m = model.errorMessage { error = m; model.errorMessage = nil }
    }

    private func checkStatus() async {
        // Checked again whenever the server changes (after a short pause while typing).
        if checkedServer != nil {
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
        }
        checkedServer = server
        let st = server.isEmpty ? nil : try? await model.authStatus(server: server)
        if Task.isCancelled { return }
        hasPassword = st?.hasPassword ?? true
        signup = st?.signup ?? false
        if !signup { creating = false }
        // No password yet: the API token is the only way in, unless this person is creating an account.
        if !hasPassword && !creating { useToken = true }
    }

    private var hint: String {
        if useToken { return hasPassword ? "Sign in with your API token." : "No password is set yet. Sign in with the API token, then set one in Settings → Password." }
        if creating { return "Your book is private to your account." }
        return "Sign in to pick up where you left off."
    }

    private func submit() {
        guard !busy else { return }
        let create = creating && !useToken
        if useToken ? apiToken.isEmpty : email.isEmpty || password.isEmpty || (create && confirm.isEmpty) { error = "Fill in every field."; return }
        if create && password.count < 8 { error = "Use at least 8 characters for the password."; return }
        if create && password != confirm { error = "Passwords don't match."; return }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                if useToken { try await model.signIn(server: server, apiToken: apiToken) }
                else if create { try await model.register(server: server, email: email, password: password) }
                else { try await model.signIn(server: server, email: email, password: password) }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

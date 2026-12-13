import SwiftUI

/// Sign On: the mascot, a screen name, and the Sign On button.
struct SignOnScreen: View {
    @AppStorage("screenName") private var name = "Me"
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 6) {
                Art.image("critter-clear")?.resizable().interpolation(.high).scaledToFit().frame(width: 120)
                Text("SIM").font(.system(size: 44, weight: .heavy, design: .rounded)).foregroundStyle(Art.coral)
                Text("Slop Instant Messenger").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 6) {
                Text("Screen Name").font(.headline)
                TextField("Me", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($focused)
                    .onSubmit(signOn)
                    .padding(12)
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
                Text("Chats come from SIM on your Mac.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 28)

            Button(action: signOn) {
                VStack(spacing: 2) {
                    Art.image("signon")?.resizable().interpolation(.high).scaledToFit().frame(width: 64, height: 64)
                    Text("Sign On").font(.headline)
                }
                .foregroundStyle(.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 28)
            .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity)
        .background(Art.coral.opacity(0.12).ignoresSafeArea())
        .onTapGesture { focused = false }
    }

    private func signOn() {
        focused = false
        PhoneLink.shared.signOn(as: name)
    }
}

#Preview { SignOnScreen() }

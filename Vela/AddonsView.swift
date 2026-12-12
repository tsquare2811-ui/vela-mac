import SwiftUI

struct AddonsView: View {
    @ObservedObject private var store = AddonStore.shared
    @State private var urlText = ""
    @State private var installing = false
    @State private var message: String?
    @State private var isError = false

    var body: some View {
        ZStack {
            VelaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Addons")
                        .font(.largeTitle.bold())

                    HStack(spacing: 12) {
                        TextField("Paste addon manifest URL", text: $urlText)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { install() }
                        Button {
                            install()
                        } label: {
                            if installing {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Install")
                            }
                        }
                        .buttonStyle(.glass)
                        .disabled(installing || urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if let message {
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(isError ? Color.red : Color.green)
                    }

                    if store.addons.isEmpty {
                        Text("No addons installed yet. Paste a manifest URL above.")
                            .foregroundStyle(.secondary)
                    }

                    LazyVStack(spacing: 16) {
                        ForEach(store.addons) { addon in
                            AddonCard(addon: addon, store: store)
                        }
                    }
                }
                .padding(32)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func install() {
        let text = urlText
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, !installing else { return }
        installing = true
        message = nil
        Task {
            do {
                let name = try await store.install(urlString: text)
                message = "Installed \(name)"
                isError = false
                urlText = ""
            } catch {
                message = error.localizedDescription
                isError = true
            }
            installing = false
        }
    }
}

struct AddonCard: View {
    let addon: Addon
    @ObservedObject var store: AddonStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                RetryImage(url: addon.logo.flatMap { URL(string: $0) })
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 2) {
                    Text(addon.name).font(.headline)
                    if !addon.version.isEmpty {
                        Text("v\(addon.version)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    store.move(addon, by: -1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.glass)
                .disabled(store.addons.first?.id == addon.id)
                Button {
                    store.move(addon, by: 1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.glass)
                .disabled(store.addons.last?.id == addon.id)
                Toggle("", isOn: Binding(
                    get: { addon.enabled },
                    set: { _ in store.toggleEnabled(addon) }
                ))
                .labelsHidden()
                Button(role: .destructive) {
                    store.remove(addon)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.glass)
            }

            if !addon.details.isEmpty {
                Text(addon.details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            HStack(spacing: 8) {
                ForEach(addon.roles) { role in
                    let off = addon.disabledRoles.contains(role)
                    Button {
                        store.toggleRole(addon, role)
                    } label: {
                        Label(role.rawValue, systemImage: role.icon)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular, in: .capsule)
                    .opacity(off ? 0.4 : 1)
                }
            }
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .opacity(addon.enabled ? 1 : 0.6)
    }
}

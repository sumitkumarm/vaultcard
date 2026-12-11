import SwiftUI
import MessageUI

struct TransactionExportPresentation: Identifiable {
    let id = UUID()
    let rows: [TransactionExportRow]
}

private struct ExportAttachment: Identifiable {
    let id = UUID()
    let data: Data
    let fileName: String
    let mimeType: String
    let url: URL
    let recipient: String
}

struct TransactionExportView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("transactionExport.rememberedEmail") private var rememberedEmail = ""
    let rows: [TransactionExportRow]
    @State private var format = TransactionExportFormat.csv
    @State private var email = ""
    @State private var rememberEmail = false
    @State private var shareAttachment: ExportAttachment?
    @State private var mailAttachment: ExportAttachment?
    @State private var errorMessage: String?
    @State private var temporaryDirectories: [URL] = []
    @State private var hasLoadedPreferences = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Export \(rows.count) transaction\(rows.count == 1 ? "" : "s") matching your current search, filters, and sort order.")
                    Picker("Format", selection: $format) {
                        Text("CSV").tag(TransactionExportFormat.csv)
                        Text("Excel (.xlsx)").tag(TransactionExportFormat.xlsx)
                    }
                    .accessibilityIdentifier("activity.export.format")
                    Button("Share or Save File") { prepareExport(emailing: false) }
                        .accessibilityIdentifier("activity.export.share")
                }
                Section("Email a copy") {
                    TextField("Recipient email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("activity.export.email")
                    Toggle("Remember this email", isOn: $rememberEmail)
                        .accessibilityIdentifier("activity.export.remember")
                    Button("Compose in VaultCard") { prepareExport(emailing: true) }
                        .disabled(!validEmail || !MFMailComposeViewController.canSendMail())
                        .accessibilityIdentifier("activity.export.compose")
                    if !MFMailComposeViewController.canSendMail() {
                        Text("In-app email is unavailable because this iPhone has no configured Mail account. Add an account in iOS Mail settings to use the built-in composer. Share or Save File remains a separate option.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(VaultTheme.danger)
                }
            }
            .navigationTitle("Export Transactions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .onAppear {
            guard !hasLoadedPreferences else { return }
            hasLoadedPreferences = true
            email = rememberedEmail
            rememberEmail = !rememberedEmail.isEmpty
        }
        .onChange(of: rememberEmail) { _, remember in
            rememberedEmail = remember && validEmail ? trimmedEmail : ""
        }
        .onChange(of: email) { _, _ in
            if rememberEmail { rememberedEmail = validEmail ? trimmedEmail : "" }
        }
        .sheet(item: $shareAttachment) { attachment in
            TransactionShareView(url: attachment.url)
        }
        .sheet(item: $mailAttachment) { attachment in
            TransactionMailView(data: attachment.data, fileName: attachment.fileName,
                                mimeType: attachment.mimeType, recipient: attachment.recipient) { error in
                mailAttachment = nil
                if let error { errorMessage = error }
            }
        }
        .onDisappear {
            for directory in temporaryDirectories { try? FileManager.default.removeItem(at: directory) }
        }
    }

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validEmail: Bool {
        let parts = trimmedEmail.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".")
            && !trimmedEmail.contains(where: { $0.isWhitespace || $0 == "," || $0 == ";" })
    }

    private func prepareExport(emailing: Bool) {
        do {
            errorMessage = nil
            guard !emailing || MFMailComposeViewController.canSendMail() else {
                errorMessage = "In-app email is unavailable. Configure a Mail account on this iPhone first."
                return
            }
            if rememberEmail && validEmail { rememberedEmail = trimmedEmail }
            else if !rememberEmail { rememberedEmail = "" }
            let data = TransactionExporter.data(rows: rows, format: format)
            let fileName = "VaultCard-transactions.\(format == .csv ? "csv" : "xlsx")"
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            temporaryDirectories.append(directory)
            let url = directory.appendingPathComponent(fileName)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            let attachment = ExportAttachment(data: data, fileName: fileName,
                mimeType: format == .csv ? "text/csv" : "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                url: url, recipient: trimmedEmail)
            if emailing { mailAttachment = attachment }
            else { shareAttachment = attachment }
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct TransactionShareView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct TransactionMailView: UIViewControllerRepresentable {
    let data: Data
    let fileName: String
    let mimeType: String
    let recipient: String
    let completion: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([recipient])
        controller.setSubject("VaultCard transaction export")
        controller.setMessageBody("Attached are the selected transactions from VaultCard.", isHTML: false)
        controller.addAttachmentData(data, mimeType: mimeType, fileName: fileName)
        return controller
    }
    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}
    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let completion: (String?) -> Void
        init(completion: @escaping (String?) -> Void) { self.completion = completion }
        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            completion(error?.localizedDescription)
        }
    }
}

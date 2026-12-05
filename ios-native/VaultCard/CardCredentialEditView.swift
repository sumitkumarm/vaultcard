import SwiftUI

struct CardCredentialEditPresentation: Identifiable {
    let id = UUID()
    let credentials: CardCredentials
}

struct CardCredentialEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let cardID: String
    @State private var cardNumber: String
    @State private var expiry: String
    @State private var cvv: String
    @State private var errorMessage: String?

    init(cardID: String, credentials: CardCredentials) {
        self.cardID = cardID
        _cardNumber = State(initialValue: credentials.cardNumber)
        _expiry = State(initialValue: credentials.expiry)
        _cvv = State(initialValue: credentials.cvv)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Card number", text: $cardNumber)
                        .keyboardType(.numberPad)
                        .textContentType(.creditCardNumber)
                        .accessibilityIdentifier("detail.edit.number")
                    TextField("Expiry (MM/YY)", text: Binding(
                        get: { expiry }, set: { expiry = CardRules.formatExpiryInput($0) }
                    ))
                    .keyboardType(.numbersAndPunctuation)
                    .accessibilityIdentifier("detail.edit.expiry")
                    SecureField("CVV", text: $cvv)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("detail.edit.cvv")
                } header: {
                    Text("Card details")
                } footer: {
                    Text("Saving changes marks this card as Needs Refresh. Check its balance again to refresh the saved balance and transactions.")
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(VaultTheme.danger)
                        .accessibilityIdentifier("detail.edit.error")
                }
            }
            .navigationTitle("Edit Card")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try model.saveEditedCredentials(cardID: cardID, cardNumber: cardNumber,
                                                            expiry: expiry, cvv: cvv)
                            dismiss()
                        } catch { errorMessage = error.localizedDescription }
                    }
                    .accessibilityIdentifier("detail.edit.save")
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                cardNumber = ""
                expiry = ""
                cvv = ""
                dismiss()
            }
        }
    }
}

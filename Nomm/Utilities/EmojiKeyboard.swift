import SwiftUI
import UIKit

/// Zero-size UITextField that presents the system emoji keyboard.
/// Set `isPresented = true` to show it. `onEmoji` fires with the selected emoji
/// and the keyboard auto-dismisses.
struct EmojiKeyboard: UIViewRepresentable {
    @Binding var isPresented: Bool
    let onEmoji: (String) -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = EmojiTextField()
        field.textColor              = .clear
        field.tintColor              = .clear
        field.autocorrectionType     = .no
        field.smartQuotesType        = .no
        field.inputAssistantItem.leadingBarButtonGroups  = []
        field.inputAssistantItem.trailingBarButtonGroups = []
        field.delegate = context.coordinator
        return field
    }

    /// UITextField subclass that forces the emoji keyboard by overriding
    /// textInputMode. Works on iOS 17+ (where .emoji keyboard type is unavailable).
    private final class EmojiTextField: UITextField {
        override var textInputMode: UITextInputMode? {
            UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" }
        }
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        if isPresented && !uiView.isFirstResponder {
            // Retry up to 3 times — becomeFirstResponder can fail if the
            // view hierarchy hasn't settled (e.g. sheet detent animation).
            func attempt(_ remaining: Int) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    if uiView.becomeFirstResponder() || remaining <= 1 { return }
                    attempt(remaining - 1)
                }
            }
            attempt(3)
        } else if !isPresented && uiView.isFirstResponder {
            uiView.resignFirstResponder()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: EmojiKeyboard
        init(_ parent: EmojiKeyboard) { self.parent = parent }

        func textField(_ textField: UITextField,
                       shouldChangeCharactersIn range: NSRange,
                       replacementString string: String) -> Bool {
            guard !string.isEmpty else { return false }
            parent.onEmoji(string)
            DispatchQueue.main.async {
                textField.text = ""
                self.parent.isPresented = false
            }
            return false
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            parent.isPresented = false
        }
    }
}

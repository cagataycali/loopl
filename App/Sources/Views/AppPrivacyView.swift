import SwiftUI
import Loopl

/// Available offline, including before the user grants access to a service.
struct AppPrivacyView: View {
    @State private var savedNotes = NotesStore.all().count
    @State private var clearingNotes = false

    var body: some View {
        List {
            Section("On this device") {
                item("cpu", "Chat is local", "Downloaded models and Apple’s on-device model answer here. Ordinary chat does not send prompts to a third-party AI service. No account is required.")
                item("folder", "Your history", "Chats, attachments and tool results can be saved on this device. Delete conversations in History and downloaded models in Models.")
                item("note.text", "Remembered notes", "The remember tool keeps notes separately from chats. Deleting a conversation doesn’t delete these notes.")
                if savedNotes > 0 {
                    Button("Clear remembered notes (\(savedNotes))", role: .destructive) { clearingNotes = true }
                        .confirmationDialog("Delete all remembered notes from this device?", isPresented: $clearingNotes, titleVisibility: .visible) {
                            Button("Delete notes", role: .destructive) { NotesStore.save([:]); savedNotes = 0 }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This can’t be undone. Your saved conversations and any uploaded copies will remain.")
                        }
                }
            }
            Section("Only when you choose") {
                item("arrow.down.circle", "Hugging Face", "Model downloads, searches and update checks send model names or search terms and connection details such as your IP address to Hugging Face. A token is optional for public models. Sign out in Settings to remove it from Keychain.")
                item("square.and.arrow.up", "Share or train", "Only a separate approval can upload selected chats and included media to your private Hugging Face dataset. Another approval lets Hugging Face Jobs use a dataset for paid training. Manage and delete those copies in your Hugging Face account.")
                #if LOOPL_MESH
                item("antenna.radiowaves.left.and.right", "Share on Mesh", "Nearby devices see a temporary name, ID and program listing. One guest you approve can send questions, notes and supported photos. They receive encrypted replies and can keep a copy. A model can repeat details from its training, so avoid sharing one trained on private chats. Guest questions stay out of History. Stop sharing to end access.")
                #endif
                item("hand.raised", "Tools", "Review each web request and app link before it leaves loopl. A tool result may contain personal information. Apple can receive rounded coordinates to look up a place name when you approve. Offline mode blocks web requests and Hub access.")
                item("map", "Pictures, maps and links", "Review the site and address before loading a web picture or opening a chat link. A map preview can send the map area to Apple Maps. You choose whether to load it, even in a saved chat.")
            }
            Section {
                Link("Read the privacy policy", destination: URL(string: "https://loopl.dev/privacy/")!)
                Link("Hugging Face privacy policy", destination: URL(string: "https://huggingface.co/privacy")!)
                Link("Contact support", destination: URL(string: "https://loopl.dev/support/")!)
            }
        }
        .navigationTitle("Privacy & sharing")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func item(_ icon: String, _ title: String, _ text: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(.vertical, 5)
        } icon: { Image(systemName: icon).accessibilityHidden(true) }
        .accessibilityElement(children: .combine)
    }
}

import SwiftUI

struct ContentView: View {
    @State private var text = "The quick brown fox jumps over the lazy dog"
    @State private var stats: TextStats?
    private let analyzer = Analyzer(minWordLength: 1)

    var body: some View {
        Form {
            Section("Text") {
                TextField("Text", text: $text, axis: .vertical)
            }
            Section {
                Button("Analyze") { stats = analyzer.analyze(text: text) }
                Button("Analyze async") {
                    Task { stats = await analyzer.analyzeAsync(text: text) }
                }
            }
            if let stats {
                Section("Result from Rust") {
                    LabeledContent("Words", value: stats.words, format: .number)
                    LabeledContent("Characters", value: stats.characters, format: .number)
                    LabeledContent("Longest word", value: stats.longestWord ?? "None")
                }
            }
        }
    }
}

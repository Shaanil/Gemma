import SwiftUI

struct ExternalRecipePreview: View {
    @ObservedObject var importer: ExternalRecipeImport
    let cancel: () -> Void
    let approve: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text(importer.message).font(.headline)
            if let candidate = importer.candidate {
                Text(candidate.recipe.name).font(.title3.bold())
                Text(candidate.summary)
                Text("Source: \(candidate.source.title)\n\(candidate.source.url.absoluteString)")
                    .font(.caption).textSelection(.enabled)
                DisclosureGroup("Inspected excerpt") {
                    Text(candidate.source.snippet).font(.caption).textSelection(.enabled)
                }
                Text("Requested capabilities: \(candidate.requestedCapabilities.map(\.rawValue).joined(separator: ", "))")
                ForEach(Array(candidate.recipe.steps.enumerated()), id: \.offset) { index, step in
                    Text("\(index + 1). \(step.operation.rawValue): \(step.template)")
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
                Text("Required tests · exact output comparison").font(.subheadline.bold())
                ForEach(Array(candidate.tests.enumerated()), id: \.offset) { index, test in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Test \(index + 1) input: \(test.input)")
                        Text("Expected: \(test.expectedOutput.debugDescription)")
                        if let result = importer.results.first(where: { $0.id == index }) {
                            Text(result.passed ? "Passed" : "Failed")
                                .foregroundStyle(result.passed ? Color.green : Color.red)
                            Text("Actual: \(result.actualOutput?.debugDescription ?? "No output")")
                            if let error = result.error { Text(error).foregroundStyle(.red) }
                        }
                    }.font(.caption).textSelection(.enabled)
                }
                ForEach(candidate.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                if importer.phase == .awaitingApproval {
                    HStack {
                        Button("Cancel", action: cancel)
                        Button("Test & Create") { approve(candidate.id) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            if importer.phase == .testing || importer.phase == .extracting {
                HStack { ProgressView().controlSize(.small); Button("Cancel", action: cancel) }
            }
        }
    }
}

import Foundation
import Testing
@testable import CacheKit

struct SplashLibraryTests {
    private let target = "models--org--Model-GGUF", draft = "models--org--Draft"
    private let commit = CacheFixture.commit("a")

    private func install(_ name: String, files: [String: String], in cache: CacheFixture) throws {
        let id = name.replacing("/", with: "_")
        let entries = files.map { "\"\($0)\": {\"path\": \"\($1)\", \"bytes\": 1}" }.joined(separator: ", ")
        try cache.write("../splash/.resolved/\(id)/model.json", text: "{\"model\": \"\(name)\", \"files\": {\(entries)}}")
        try cache.link("../splash/\(name)", to: cache.base.appending(path: "splash/.resolved/\(id)").path)
    }

    /// Two variants of one repository that share a draft model.
    private func twoVariants() throws -> (CacheFixture, SplashLibrary) {
        let cache = try CacheFixture()
        try cache.add("M-Q4_K_M.gguf", etag: "q4", to: target, commit: commit)
        try cache.add("M-Q6_K.gguf", etag: "q6", to: target, commit: commit)
        try cache.add("README.md", etag: "readme", to: target, commit: commit)
        try cache.add("model.safetensors", etag: "draft", to: draft, commit: commit)
        for (variant, file) in [("Q4_K_M", "M-Q4_K_M.gguf"), ("Q6_K", "M-Q6_K.gguf")] {
            try install("org/Model-GGUF:\(variant)", files: [
                "target/\(file)": cache.hub.appending(path: "\(target)/snapshots/\(commit)/\(file)").path,
                "draft/model.safetensors": cache.hub.appending(path: "\(draft)/snapshots/\(commit)/model.safetensors").path,
                "config.json": "/elsewhere/config.json",
            ], in: cache)
        }
        return (cache, SplashLibrary(folder: cache.base.appending(path: "splash")))
    }

    @Test func readsInstallations() throws {
        let (cache, library) = try twoVariants()
        let models = library.models(hub: cache.hub)
        #expect(models.map(\.name) == ["org/Model-GGUF:Q4_K_M", "org/Model-GGUF:Q6_K"])
        #expect(models.allSatisfy { $0.repos == [RepoID(kind: .model, name: "org/Model-GGUF")] })
        #expect(models.allSatisfy { $0.draftRepos == [RepoID(kind: .model, name: "org/Draft")] })
    }

    @Test func skipsWhatItDoesNotUnderstand() throws {
        let (cache, library) = try twoVariants()
        try cache.write("../splash/.resolved/bad/model.json", text: "{\"files\": 1}")
        try cache.link("../splash/org/bad", to: cache.base.appending(path: "splash/.resolved/bad").path)
        try cache.link("../splash/org/dangling", to: "/nowhere")
        try install("org/elsewhere", files: ["target/a.gguf": "/elsewhere/models--org--x/snapshots/1/a.gguf"], in: cache)
        #expect(library.models(hub: cache.hub).count == 2)
        #expect(SplashLibrary(folder: cache.base.appending(path: "missing")).models(hub: cache.hub).isEmpty)
    }

    @Test func namesOnlyTheModelsADeletionBreaks() throws {
        let (cache, library) = try twoVariants()
        let snapshot = try cache.scanner.scan()
        let model = RepoID(kind: .model, name: "org/Model-GGUF"), helper = RepoID(kind: .model, name: "org/Draft")
        func broken(_ item: DeletionItem) -> [String] {
            let plan = snapshot.plan(for: [item])
            return library.models(hub: cache.hub).filter { $0.isBroken(by: plan, hub: cache.hub) }.map(\.name)
        }
        let both = ["org/Model-GGUF:Q4_K_M", "org/Model-GGUF:Q6_K"]
        #expect(broken(.files(model, paths: ["M-Q6_K.gguf"])) == ["org/Model-GGUF:Q6_K"])
        #expect(broken(.files(model, paths: ["README.md"])).isEmpty)
        #expect(broken(.repo(model)) == both)
        #expect(broken(.revision(model, commit: commit)) == both)
        #expect(broken(.repo(helper)) == both)
        #expect(broken(.unreferencedBlobs(model)).isEmpty)
    }
}

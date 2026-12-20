import Foundation
import Testing
@testable import CacheKit

@Suite struct MetadataTests {
    @Test func modelCardFrontMatter() {
        let card = FrontMatter(text: """
        ---
        license: other
        license_name: "my-license"
        base_model:
        - org/first
          - org/second
        tags: [a, 'b']
        extra: >-
          text: with colon
        widget:
          - src: x
            output:
              - nested
        pipeline_tag: text-generation
        ---
        license: not-this
        """)
        #expect(card["license"] == ["other"])
        #expect(card["license_name"] == ["my-license"])
        #expect(card["base_model"] == ["org/first", "org/second"])
        #expect(card["tags"] == ["a", "b"])
        #expect(card["extra"].isEmpty)
        #expect(card["pipeline_tag"] == ["text-generation"])
        #expect(FrontMatter(text: "# No header\nlicense: mit")["license"].isEmpty)
    }

    @Test func ggufHeader() throws {
        let data = GGUFWriter()
            .string("general.architecture", "llama")
            .array("tokenizer.ggml.tokens", ["a", "bc"])
            .uint32("llama.context_length", 8192)
            .data
        let header = try #require(GGUFHeader(data: data))
        #expect(header.string("general.architecture") == "llama")
        #expect(header.integer("llama.context_length") == 8192)
        // Any truncation keeps what was complete and never crashes.
        for length in 0..<data.count { _ = GGUFHeader(data: data.prefix(length)) }
        #expect(GGUFHeader(data: Data("GGUF".utf8) + Data(repeating: 0xFF, count: 64)) != nil)
        #expect(GGUFHeader(data: Data("nope".utf8)) == nil)
    }

    @Test(arguments: [
        ("UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf", "UD-Q4_K_M"),
        ("flint-UD-Q4_K_XL.gguf", "UD-Q4_K_XL"), ("mmproj-BF16.gguf", "BF16"),
        ("model-IQ3_XXS.gguf", "IQ3_XXS"), ("Qwen3-8B.Q8_0.gguf", "Q8_0"),
    ])
    func quantizationFromFileName(path: String, expected: String) {
        #expect(ModelFile(path: path).quantization == expected)
    }

    @Test func familiesIgnorePackagingOnly() {
        func family(_ name: String) -> String { RepoID(kind: .model, name: "x/" + name).familyName }
        #expect(family("Qwen4-35B-A3B-GGUF") == family("Qwen4-35B-A3B-DFlash2"))
        #expect(family("Qwen3.8-27B-4bit") == family("Qwen3.8-27B-GGUF"))
        #expect(family("Qwen3-8B") != family("Qwen3-4B"))
    }

    @Test func metadataAndBaseModelFromCachedFiles() throws {
        let cache = try CacheFixture()
        let commit = CacheFixture.commit("a")
        try cache.write("models--org--base/blobs/c", text: #"{"model_type": "llama", "max_position_embeddings": 4096}"#)
        try cache.add("config.json", etag: "c", to: "models--org--base", commit: commit)
        try cache.write("models--me--derived-4bit/blobs/c", text: #"{"model_type": "llama", "quantization": {"bits": 4, "group_size": 64}}"#)
        try cache.write("models--me--derived-4bit/blobs/r", text: "---\nbase_model: org/base\nlicense: mit\n---\n")
        try cache.add("config.json", etag: "c", to: "models--me--derived-4bit", commit: commit)
        try cache.add("README.md", etag: "r", to: "models--me--derived-4bit", commit: commit)
        try cache.write("models--me--derived-4bit/trees/\(commit).json",
                        text: #"{"format_version": 1, "files": {"model-Q8_0.gguf": {"size": 7}, "config.json": {"size": 1}}}"#)

        let scan = try cache.scanner.scan()
        let base = RepoID(kind: .model, name: "org/base"), derived = RepoID(kind: .model, name: "me/derived-4bit")
        let repo = try #require(scan.repo(derived))
        #expect(repo.metadata.format == .mlx)
        #expect(repo.metadata.quantizations == ["4-bit"])
        #expect(repo.metadata.license == "mit")
        #expect(repo.availableVariants.map(\.name) == ["Q8_0"])
        #expect(scan.repo(base)?.metadata.contextLength == 4096)
        #expect(scan.relationships(of: derived) == [Relationship(repo: base, kind: .baseModel)])
        #expect(scan.relationships(of: base) == [Relationship(repo: derived, kind: .derivative)])
    }

    @Test func typeAndExpertsFromCachedFiles() throws {
        let cache = try CacheFixture()
        let commit = CacheFixture.commit("a")
        func repo(_ name: String, _ files: [String: Data]) throws {
            for (index, (path, data)) in files.sorted(by: { $0.key < $1.key }).enumerated() {
                try cache.write("models--org--\(name)/blobs/e\(index)", data)
                try cache.add(path, etag: "e\(index)", to: "models--org--\(name)", commit: commit)
            }
        }
        func text(_ value: String) -> Data { Data(value.utf8) }
        let moe = GGUFWriter().string("general.architecture", "qwen4").string("general.type", "model")
            .uint32("qwen4.expert_count", 256).uint32("qwen4.expert_used_count", 8).data
        let projector = GGUFWriter().string("general.architecture", "clip").string("general.type", "mmproj").data

        try repo("vision-gguf", ["m-Q4_K_M.gguf": moe, "mmproj-BF16.gguf": projector])
        try repo("text-gguf", ["m-Q4_K_M.gguf": GGUFWriter().string("general.architecture", "llama").data])
        try repo("embed-gguf", ["m-F16.gguf": GGUFWriter().string("general.architecture", "bert").uint32("bert.pooling_type", 1).data])
        try repo("vision-mlx", ["config.json": text(#"{"architectures": ["XForConditionalGeneration"], "vision_config": {},"#
                                                     + #" "text_config": {"num_experts": 64, "num_experts_per_tok": 4}}"#)])
        try repo("text-mlx", ["config.json": text(#"{"architectures": ["LlamaForCausalLM"]}"#)])
        try repo("drafter", ["config.json": text(#"{"architectures": ["DFlash2DraftModel"], "dflash_config": {}}"#)])
        try repo("image", ["model_index.json": text(#"{"_class_name": "FluxPipeline"}"#)])
        try repo("video", ["model_index.json": text("{}"), "README.md": text("---\npipeline_tag: text-to-video\n---\n")])
        try repo("speech", ["config.json": text(#"{"architectures": ["WhisperForConditionalGeneration"]}"#),
                            "README.md": text("---\npipeline_tag: automatic-speech-recognition\n---\n")])
        try repo("unknown", ["config.json": text(#"{"architectures": ["BertModel"]}"#)])

        let scan = try cache.scanner.scan()
        func metadata(_ name: String) -> RepoMetadata? { scan.repo(RepoID(kind: .model, name: "org/" + name))?.metadata }
        let expected: [String: ModelType?] = [
            "vision-gguf": .vision, "text-gguf": .language, "embed-gguf": .embedding, "vision-mlx": .vision,
            "text-mlx": .language, "drafter": .draft, "image": .imageGeneration, "video": .videoGeneration,
            "speech": .audio, "unknown": nil,
        ]
        for (name, type) in expected { #expect(metadata(name)?.type == type, "\(name)") }
        #expect(metadata("vision-gguf")?.experts == 256)
        #expect(metadata("vision-gguf")?.activeExperts == 8)
        #expect(metadata("vision-mlx")?.experts == 64)
        #expect(metadata("vision-mlx")?.activeExperts == 4)
        #expect(metadata("text-mlx")?.isMixtureOfExperts == false)
    }

    @Test func lmStudioLibrary() throws {
        let cache = try CacheFixture()
        let repo = RepoID(kind: .model, name: "Org/Name")
        let folder = cache.hub.appending(path: "\(repo.folderName)/snapshots/x")
        try cache.write("../lms/.internal/model-index-cache.json", text: """
        {"models": [{"domain": "llm", "containingDirAbsolutePath": "\(folder.path)"},
                    {"domain": "embedding", "containingDirAbsolutePath": "/elsewhere/model"}]}
        """)
        try cache.write("../lms/.internal/model-data.json", text: """
        {"json": [["k", {"source": {"type": "huggingface", "owner": "org", "repo": "name"}, "lastLoadedTimestamp": 1000000}]]}
        """)
        let library = LMStudioLibrary(home: cache.base.appending(path: "lms"))
        #expect(library.entries(hub: cache.hub) == [LibraryEntry(repo: repo, role: "llm", lastLoaded: Date(timeIntervalSince1970: 1000))])
        #expect(LMStudioLibrary(home: cache.base).entries(hub: cache.hub).isEmpty)
    }

    @Test func scriptNames() {
        #expect(ProcessScanner.scriptName(arguments: ["-m", "mlx_lm.server", "--key", "secret"]) == "mlx_lm.server")
        #expect(ProcessScanner.scriptName(arguments: ["/venv/bin/generate", "--prompt", "x"]) == "generate")
        #expect(ProcessScanner.scriptName(arguments: ["-c", "print()"]) == nil)
        #expect(ProcessScanner.bundle(containing: URL(filePath: "/Applications/A.app/Contents/Helpers/B.app/Contents/MacOS/B"))?.path == "/Applications/A.app")
    }
}

private struct GGUFWriter {
    private var body = Data()
    private var count: UInt64 = 0

    var data: Data { Data("GGUF".utf8) + Self.raw(UInt32(3)) + Self.raw(UInt64(0)) + Self.raw(count) + body }

    private static func raw(_ value: some FixedWidthInteger) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private static func text(_ value: String) -> Data { raw(UInt64(value.utf8.count)) + Data(value.utf8) }

    private func adding(_ key: String, type: UInt32, _ value: Data) -> GGUFWriter {
        var copy = self
        copy.body += Self.text(key) + Self.raw(type) + value
        copy.count += 1
        return copy
    }
    func string(_ key: String, _ value: String) -> GGUFWriter { adding(key, type: 8, Self.text(value)) }
    func uint32(_ key: String, _ value: UInt32) -> GGUFWriter { adding(key, type: 4, Self.raw(value)) }
    func array(_ key: String, _ values: [String]) -> GGUFWriter {
        adding(key, type: 9, Self.raw(UInt32(8)) + Self.raw(UInt64(values.count)) + values.reduce(Data()) { $0 + Self.text($1) })
    }
}

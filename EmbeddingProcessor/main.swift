//
//  main.swift
//  EmbeddingProcessor
//
//  Created by Gabriel Lam on 15/10/2025.
//

import Foundation
import NaturalLanguage
import Dispatch

// This self-contained TextEmbedder wrapper is needed for the tool to run on macOS.
struct TextEmbeddingResult { let vector: [Float] }
enum TextEmbedderError: Error { case embeddingUnavailable(String) }

struct TextEmbedder {
    static let shared = TextEmbedder()
    private init() {}
    
    func embedding(for text: String) async throws -> TextEmbeddingResult {
        guard let embedding = NLEmbedding.sentenceEmbedding(for: .english) else {
            throw TextEmbedderError.embeddingUnavailable("The on-device embedding model could not be loaded on this Mac.")
        }
        
        guard let vectorDoubles = embedding.vector(for: text) else {
            throw TextEmbedderError.embeddingUnavailable("Failed to generate a vector for the given text.")
        }
        
        let vector = vectorDoubles.map { Float($0) }
        return TextEmbeddingResult(vector: vector)
    }
    
    func embeddings(for texts: [String]) async throws -> [TextEmbeddingResult] {
        try await withThrowingTaskGroup(of: (index: Int, result: TextEmbeddingResult).self, returning: [TextEmbeddingResult].self) { group in
            for (index, text) in texts.enumerated() {
                group.addTask {
                    let result = try await self.embedding(for: text)
                    return (index, result)
                }
            }
            var resultsByIndex: [(index: Int, result: TextEmbeddingResult)] = []
            resultsByIndex.reserveCapacity(texts.count)
            for try await pair in group {
                resultsByIndex.append(pair)
            }
            resultsByIndex.sort { $0.index < $1.index }
            return resultsByIndex.map { $0.result }
        }
    }
}


struct EmbeddingProcessor {
    
    static let projectRootPath = FileManager.default.currentDirectoryPath
    
    // --- CHANGE 1: Point to the new '/knowledge' folder ---
    static let knowledgeFolderPath = "\(projectRootPath)/sscc-2026/knowledge"
    static let outputJSONPath = "\(projectRootPath)/sscc-2026/vector_database.json"
    // -----------------------------------------------------------------
    
    static func main() async {
        print("Starting embedding process for all files in '\(knowledgeFolderPath)'...")

        let fileManager = FileManager.default
        var allVectorChunks: [VectorChunk] = []

        do {
            // --- CHANGE 2: Get all files in the directory ---
            let fileURLs = try fileManager.contentsOfDirectory(at: URL(fileURLWithPath: knowledgeFolderPath), includingPropertiesForKeys: nil)

            let markdownFileURLs = fileURLs
                .filter { $0.pathExtension == "md" }
                .filter { $0.deletingPathExtension().lastPathComponent.lowercased() != "test_knowledge" }

            guard !markdownFileURLs.isEmpty else {
                print("Error: No markdown (.md) files found in the knowledge folder.")
                return
            }
            
            print("Found \(markdownFileURLs.count) markdown file(s) to process.")

            // --- CHANGE 3: Loop through each file and process it ---
            for fileURL in markdownFileURLs {
                let fileNameWithExtension = fileURL.lastPathComponent
                let fileNameWithoutExtension = fileURL.deletingPathExtension().lastPathComponent
                print("\n--- Processing: \(fileNameWithExtension) ---")
                
                let content = try String(contentsOf: fileURL)
                let textChunks = chunk(content: content)
                
                guard !textChunks.isEmpty else {
                    print("No text chunks were generated for this file. Skipping.")
                    continue
                }
                
                print("Generated \(textChunks.count) text chunks. Now creating embeddings...")
                
                let embeddings = try await TextEmbedder.shared.embeddings(for: textChunks)
                
                for (text, embedding) in zip(textChunks, embeddings) {
                    let chunk = VectorChunk(
                        text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                        embedding: embedding.vector,
                        // Use the clean filename as the source
                        source: fileNameWithoutExtension
                    )
                    allVectorChunks.append(chunk)
                }
                print("Finished processing \(fileNameWithExtension).")
            }
            
            // --- CHANGE 4: Save the combined results from all files ---
            print("\n--- Finalizing ---")
            print("Total chunks from all files: \(allVectorChunks.count)")
            
            let jsonData = try JSONEncoder().encode(allVectorChunks)
            let outputURL = URL(fileURLWithPath: outputJSONPath)
            try jsonData.write(to: outputURL)
            
            print("✅ Successfully saved combined embedded data to:\n\(outputJSONPath)")

        } catch {
            print("❌ An error occurred during the process: \(error)")
        }
    }
    
    static func chunk(content: String) -> [String] {
        let maxCharactersPerChunk = 1000
        let sentenceOverlap = 2
        var textChunks: [String] = []
        
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = content
        let sentences = tokenizer.tokens(for: content.startIndex..<content.endIndex).map { String(content[$0]) }
        
        guard !sentences.isEmpty else { return [] }

        var currentChunkSentences: [String] = []
        var currentChunkLength = 0
        var sentenceIndex = 0

        while sentenceIndex < sentences.count {
            let sentence = sentences[sentenceIndex]
            if currentChunkLength + sentence.count > maxCharactersPerChunk && !currentChunkSentences.isEmpty {
                textChunks.append(currentChunkSentences.joined(separator: " "))
                let overlapStartIndex = max(0, currentChunkSentences.count - sentenceOverlap)
                currentChunkSentences = Array(currentChunkSentences[overlapStartIndex...])
            }
            currentChunkSentences.append(sentence)
            currentChunkLength = currentChunkSentences.joined(separator: " ").count
            sentenceIndex += 1
        }
        if !currentChunkSentences.isEmpty {
            textChunks.append(currentChunkSentences.joined(separator: " "))
        }
        return textChunks.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

// Top-level launcher because this file is named main.swift
Task {
    await EmbeddingProcessor.main()
}

// Keep the process alive until async work finishes
dispatchMain()

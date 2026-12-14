import AppKit
import SwiftUI

@main struct Preview {
    @MainActor static func main() throws {
        let _ = NSApplication.shared
        let directory = URL(fileURLWithPath: "Resources")
        let lexicon = try Lexicon(directory: directory)
        let card = SentenceCard(source: "We propose a new method for understanding long documents that combines retrieval with fine-grained visual reasoning.")
        let text = "我们提出了一种理解长文档的新方法，将检索与细粒度视觉推理相结合。"
        card.setFrameSize(card.update(text, maxHeight: 520))
        let window = DefinitionPanel()
        window.contentView = card
        window.setContentSize(card.frame.size)
        card.layoutSubtreeIfNeeded()
        if let bitmap = card.bitmapImageRepForCachingDisplay(in: card.bounds) {
            card.cacheDisplay(in: card.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/sentence.png"))
        }
        for term in ["ablation", "ephemeral", "overhead", "transformers", "attention"] {
            let view = DefinitionView(word: term, entry: lexicon.lookup(term))
            let renderer = ImageRenderer(content: view.padding(12))
            renderer.scale = 2
            if let image = renderer.cgImage {
                let bitmap = NSBitmapImageRep(cgImage: image)
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ".build/" + term + ".png"))
            }
        }
    }
}

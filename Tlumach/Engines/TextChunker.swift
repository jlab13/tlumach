import Foundation

/// Splits long text so no single request exceeds what an endpoint accepts.
/// Widths count UTF-16 code units — never fewer than the glyphs they cover —
/// and a cut never lands inside a surrogate pair.
enum TextChunker {
    /// Folds every line, then packs folded lines back together while they
    /// fit, which keeps a paragraph in one request instead of one per line.
    /// Chunks are rejoined with "\n": exact at line breaks, and a folded
    /// line only gains a newline where it was cut after a blank.
    static func chunks(_ text: String, width: Int) -> [String] {
        precondition(width > 1)
        let folded = text.split(separator: "\n", omittingEmptySubsequences: false)
            .flatMap { fold(Array(String($0).utf16), width: width) }

        var chunks: [String] = []
        var buffer: [UInt16]?
        for line in folded {
            if var current = buffer {
                if current.count + 1 + line.count <= width {
                    current.append(0x0A)
                    current.append(contentsOf: line)
                    buffer = current
                } else {
                    chunks.append(String(decoding: current, as: UTF16.self))
                    buffer = line
                }
            } else {
                buffer = line
            }
        }
        if let buffer, !(buffer.isEmpty && chunks.isEmpty && folded.count == 1) {
            chunks.append(String(decoding: buffer, as: UTF16.self))
        }
        return chunks
    }

    /// One line folded like `fold -s -w width`: break after the last blank
    /// inside the window so words survive, mid-word only when there is none.
    static func fold(_ line: [UInt16], width: Int) -> [[UInt16]] {
        var pieces: [[UInt16]] = []
        var rest = line[...]
        let space: UInt16 = 0x20
        while rest.count > width {
            let window = rest.prefix(width)
            var cut: Int
            if let blank = window.lastIndex(of: space) {
                cut = blank - rest.startIndex + 1
            } else {
                cut = width
                // Don't split a surrogate pair.
                if UTF16.isLeadSurrogate(rest[rest.startIndex + cut - 1]) { cut -= 1 }
            }
            pieces.append(Array(rest.prefix(cut)))
            rest = rest.dropFirst(cut)
        }
        pieces.append(Array(rest))
        return pieces
    }
}

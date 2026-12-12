// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An input, argument or rendering failure reported by ``GraphvizEngine``.
public enum GraphvizError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The graph was rejected: it isn't valid DOT, uses a link, image or file,
    /// asks for more work than the limits allow, or Graphviz couldn't lay it out.
    ///
    /// The diagnostic contains the reason and, when known, the position in the source.
    case parse(GraphvizDiagnostic)
    /// The source exceeds ``GraphvizEngine/maximumSourceLength``.
    case tooLong
    /// An option is invalid, such as a limit that isn't positive.
    case invalidOptions(String)
    /// The engine failed unexpectedly. The string is diagnostic text, not a stable code.
    case engine(String)

    /// A description of the error for logs and diagnostics.
    public var description: String {
        switch self {
        case .parse(let diagnostic): "Rejected graph: \(diagnostic)"
        case .tooLong: "The graph exceeds the maximum source length"
        case .invalidOptions(let message): "Invalid options: \(message)"
        case .engine(let message): "Graphviz failed: \(message)"
        }
    }
}

/// The reason a graph was rejected, with its position when known.
///
/// ``line`` and ``column`` are 1-based; ``column`` and ``utf16Offset`` count
/// UTF-16 code units, like `NSRange` and text views.
/// `String.Index(utf16Offset:in:)` converts the offset.
public struct GraphvizDiagnostic: Hashable, Sendable, Codable, CustomStringConvertible, ExpressibleByStringLiteral {
    /// The reason the graph was rejected.
    public var message: String
    /// The 1-based line of the problem in the source, if known.
    public var line: Int?
    /// The 1-based column of the problem in its line, in UTF-16 code units, if known.
    public var column: Int?
    /// The zero-based offset of the problem in the source, in UTF-16 code units, if known.
    public var utf16Offset: Int?

    /// Creates a diagnostic.
    /// - Parameters:
    ///   - message: The reason the graph was rejected.
    ///   - line: The 1-based line, if known.
    ///   - column: The 1-based column in UTF-16 code units, if known.
    ///   - utf16Offset: The zero-based offset in UTF-16 code units, if known.
    public init(message: String, line: Int? = nil, column: Int? = nil, utf16Offset: Int? = nil) {
        self.message = message
        self.line = line
        self.column = column
        self.utf16Offset = utf16Offset
    }

    /// Creates a diagnostic that has only a message.
    /// - Parameter value: The reason the graph was rejected.
    public init(stringLiteral value: String) {
        self.init(message: value)
    }

    /// Creates a diagnostic from a line and a column counted in UTF-8 bytes, as the
    /// bridge reports them, converting the column to UTF-16 code units.
    init(message: String, line: Int, byteColumn: Int, in source: String) {
        self.init(message: message)
        guard line > 0, byteColumn > 0 else { return }
        var currentLine = 1
        var lineStart = source.utf8.startIndex
        var index = source.utf8.startIndex
        while currentLine < line, index < source.utf8.endIndex {
            if source.utf8[index] == 0x0A {
                currentLine += 1
                lineStart = source.utf8.index(after: index)
            }
            index = source.utf8.index(after: index)
        }
        guard currentLine == line else { return }
        // UTF-16 units of the scalars before the one that contains the byte.
        var bytes = 0
        var units = 0
        for scalar in source[lineStart...].unicodeScalars {
            if scalar == "\n" { break }
            bytes += UTF8.width(scalar)
            if bytes > byteColumn - 1 { break }
            units += UTF16.width(scalar)
        }
        let lineStartUTF16 = source.utf16.distance(from: source.utf16.startIndex, to: lineStart)
        self.line = line
        self.column = units + 1
        self.utf16Offset = lineStartUTF16 + units
    }

    /// The message, preceded by the position when it's known.
    public var description: String {
        switch (line, column) {
        case let (line?, column?): "Line \(line), column \(column): \(message)"
        case let (line?, nil): "Line \(line): \(message)"
        default: message
        }
    }
}

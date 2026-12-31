import Foundation

/// Zero-dependency JSONC preprocessor that strips `//` line comments, `/* ... */` block comments,
/// and trailing commas before `}` or `]` while preserving exact 1-to-1 line and column numbers
/// (every stripped non-newline byte is replaced by ASCII space `0x20`).
public enum JSONCPreprocessor {
    public struct StripResult: Equatable, Sendable {
        public let jsonData: Data
        public let error: ProfileDiagnostic?
        public let hasComments: Bool

        public init(jsonData: Data, error: ProfileDiagnostic?, hasComments: Bool = false) {
            self.jsonData = jsonData
            self.error = error
            self.hasComments = hasComments
        }
    }

    public static func strip(_ input: String) -> StripResult {
        let bytes = Array(input.utf8)
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)

        let count = bytes.count
        var i = 0
        var line = 1
        var col = 1
        var inString = false
        var escaped = false
        var foundComment = false

        // Pass 1: strip comments while preserving newlines & string literals exactly
        while i < count {
            let b = bytes[i]

            if inString {
                out.append(b)
                if escaped {
                    escaped = false
                } else if b == 0x5C { // '\'
                    escaped = true
                } else if b == 0x22 { // '"'
                    inString = false
                }
                if b == 0x0A {
                    line += 1
                    col = 1
                } else {
                    col += 1
                }
                i += 1
                continue
            }

            if b == 0x22 { // '"'
                inString = true
                out.append(b)
                col += 1
                i += 1
                continue
            }

            if b == 0x2F, i + 1 < count { // '/'
                let next = bytes[i + 1]
                if next == 0x2F { // '//' line comment
                    foundComment = true
                    out.append(0x20)
                    out.append(0x20)
                    i += 2
                    col += 2
                    while i < count {
                        let cb = bytes[i]
                        if cb == 0x0A {
                            out.append(0x0A)
                            line += 1
                            col = 1
                            i += 1
                            break
                        } else if cb == 0x0D {
                            out.append(0x0D)
                            col += 1
                            i += 1
                        } else {
                            out.append(0x20)
                            col += 1
                            i += 1
                        }
                    }
                    continue
                } else if next == 0x2A { // '/*' block comment
                    foundComment = true
                    let startLine = line
                    let startCol = col
                    out.append(0x20)
                    out.append(0x20)
                    i += 2
                    col += 2
                    var closed = false
                    while i < count {
                        let cb = bytes[i]
                        if cb == 0x2A, i + 1 < count, bytes[i + 1] == 0x2F { // '*/'
                            out.append(0x20)
                            out.append(0x20)
                            i += 2
                            col += 2
                            closed = true
                            break
                        }
                        if cb == 0x0A {
                            out.append(0x0A)
                            line += 1
                            col = 1
                        } else if cb == 0x0D {
                            out.append(0x0D)
                            col += 1
                        } else {
                            out.append(0x20)
                            col += 1
                        }
                        i += 1
                    }
                    if !closed {
                        return StripResult(
                            jsonData: Data(out),
                            error: ProfileDiagnostic(
                                severity: .error,
                                path: "",
                                message: L10n.tr("diag.jsonc.unterminatedBlockComment"),
                                line: startLine,
                                column: startCol
                            ),
                            hasComments: true
                        )
                    }
                    continue
                }
            }

            out.append(b)
            if b == 0x0A {
                line += 1
                col = 1
            } else {
                col += 1
            }
            i += 1
        }

        // Pass 2: replace trailing commas before `}` or `]` with space (outside string literals)
        inString = false
        escaped = false
        var idx = 0
        while idx < out.count {
            let b = out[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if b == 0x5C {
                    escaped = true
                } else if b == 0x22 {
                    inString = false
                }
                idx += 1
                continue
            }
            if b == 0x22 {
                inString = true
                idx += 1
                continue
            }
            if b == 0x2C { // ','
                var lookahead = idx + 1
                while lookahead < out.count {
                    let lb = out[lookahead]
                    if lb == 0x20 || lb == 0x09 || lb == 0x0A || lb == 0x0D {
                        lookahead += 1
                    } else {
                        break
                    }
                }
                if lookahead < out.count, out[lookahead] == 0x7D || out[lookahead] == 0x5D { // '}' or ']'
                    out[idx] = 0x20
                }
            }
            idx += 1
        }

        return StripResult(jsonData: Data(out), error: nil, hasComments: foundComment)
    }

    /// Extracts best-effort `(line, column)` from Foundation `JSONSerialization` errors.
    public static func extractSyntaxDiagnostic(from error: Error, source: String) -> ProfileDiagnostic {
        let nsErr = error as NSError
        let debugDesc = (nsErr.userInfo[NSDebugDescriptionErrorKey] as? String) ?? nsErr.localizedDescription

        // Match patterns like "around line 12, column 5" or "line 12, column 5"
        if let regex = try? NSRegularExpression(pattern: #"line\s+(\d+),\s*column\s+(\d+)"#, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: debugDesc, range: NSRange(debugDesc.startIndex..., in: debugDesc)),
           let lineRange = Range(match.range(at: 1), in: debugDesc),
           let colRange = Range(match.range(at: 2), in: debugDesc),
           let lineNum = Int(debugDesc[lineRange]),
           let colNum = Int(debugDesc[colRange]) {
            return ProfileDiagnostic(
                severity: .error,
                path: "",
                message: L10n.tr("diag.jsonc.syntaxWithDesc", debugDesc),
                line: lineNum,
                column: colNum
            )
        }

        // Fallback: match "character N"
        if let regex = try? NSRegularExpression(pattern: #"character\s+(\d+)"#, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: debugDesc, range: NSRange(debugDesc.startIndex..., in: debugDesc)),
           let charRange = Range(match.range(at: 1), in: debugDesc),
           let charOffset = Int(debugDesc[charRange]) {
            let (l, c) = lineAndColumn(in: source, scalarOffset: charOffset)
            return ProfileDiagnostic(
                severity: .error,
                path: "",
                message: L10n.tr("diag.jsonc.syntaxWithDesc", debugDesc),
                line: l,
                column: c
            )
        }

        return ProfileDiagnostic(
            severity: .error,
            path: "",
            message: L10n.tr("diag.jsonc.syntaxColon", debugDesc)
        )
    }

    public static func lineAndColumn(in text: String, scalarOffset: Int) -> (line: Int, column: Int) {
        var line = 1
        var col = 1
        var idx = 0
        for scalar in text.unicodeScalars {
            if idx >= scalarOffset { break }
            if scalar == "\n" {
                line += 1
                col = 1
            } else {
                col += 1
            }
            idx += 1
        }
        return (line, col)
    }
}

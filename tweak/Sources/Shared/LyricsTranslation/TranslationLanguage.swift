import Foundation
import NaturalLanguage

@objc(SGTranslationLanguage)
final class SGTranslationLanguage: NSObject {
    private static let minimumScriptLetters = 2
    private static let minimumLineShare = 0.2
    private static let confidence = 0.8
    private enum Script: String, CaseIterable {
        case hangul, hiragana, katakana, han, latin
    }
    private static let scripts = Dictionary(uniqueKeysWithValues: Script.allCases.map {
        ($0, try! NSRegularExpression(pattern: "[\\p{script=\($0.rawValue)}&&\\p{L}]"))
    })
    private static let supported: Set<String> = ["ko", "ja", "zh", "en"]

    private struct Line {
        let native: Locale.Language?
        let languages: Set<String>
    }

    private let lines: [String: Line]
    private let target: Locale.Language
    private let ranked: [String]
    private let tags: [String: Locale.Language]
    private let nativeSource: Locale.Language?

    private static func key(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    init(_ texts: [String], target: Locale.Language, recognize: (String) -> (NLLanguage, Double)?) {
        self.target = target
        var lines = [String: Line]()
        var tags = [String: Locale.Language]()
        var votes = [String: Int]()
        var nativeVotes = [String: Int]()
        var distinct = [String]()
        var unrelated = false
        func confident(_ text: String) -> Locale.Language? {
            guard let (tag, chance) = recognize(text), chance >= Self.confidence, tag != .undetermined else { return nil }
            return Locale.Language(identifier: tag.rawValue)
        }
        for text in texts {
            let key = Self.key(text)
            guard lines[key] == nil, key.contains(where: \.isLetter) else { continue }
            distinct.append(key)
            let native = confident(key)
            let code = native?.languageCode?.identifier
            if let code, let native {
                if tags[code] == nil { tags[code] = native }
                if native.languageCode != target.languageCode { nativeVotes[code, default: 0] += 1 }
            }
            let range = NSRange(key.startIndex..., in: key)
            func count(_ script: Script) -> Int {
                Self.scripts[script]!.numberOfMatches(in: key, range: range)
            }
            let hangul = count(.hangul), kana = count(.hiragana) + count(.katakana)
            let han = count(.han), latin = count(.latin)
            var languages = Set<String>()
            if hangul >= Self.minimumScriptLetters { languages.insert("ko") }
            // Kanji in a kana line is Japanese, not a separate Chinese verse.
            if kana > 0 && kana + han >= Self.minimumScriptLetters {
                languages.insert("ja")
            } else if han >= Self.minimumScriptLetters && hangul == 0 {
                languages.insert(code == "ja" ? "ja" : "zh")
            }
            var latinCode = code
            if latin >= Self.minimumScriptLetters && hangul + kana + han > 0 {
                let words = key.replacingOccurrences(of: "[^\\p{Latin}']+", with: " ", options: .regularExpression)
                latinCode = confident(Self.key(words))?.languageCode?.identifier ?? code
            }
            if latin >= Self.minimumScriptLetters && latinCode == "en" { languages.insert("en") }
            if let code, !Self.supported.contains(code), languages.isEmpty { unrelated = true }
            for language in languages { votes[language, default: 0] += 1 }
            lines[key] = Line(native: native, languages: languages)
        }
        self.lines = lines
        self.tags = tags
        func ordered(_ counts: [String: Int]) -> [String] {
            counts.keys.sorted {
                if counts[$0] != counts[$1] { return counts[$0]! > counts[$1]! }
                return $0 < $1
            }
        }
        let substantial = ordered(votes).filter {
            let count = votes[$0]!
            return count >= 2 && Double(count) >= Double(lines.count) * Self.minimumLineShare
        }
        ranked = !unrelated && substantial.contains(where: { $0 != "en" }) ? substantial : []
        if let best = ordered(nativeVotes).first {
            nativeSource = tags[best]
        } else if !distinct.isEmpty, let (tag, _) = recognize(distinct.joined(separator: "\n")), tag != .undetermined {
            nativeSource = Locale.Language(identifier: tag.rawValue)
        } else {
            nativeSource = nil
        }
    }

    convenience init(_ texts: [String], target: Locale.Language) {
        let recognizer = NLLanguageRecognizer()
        self.init(texts, target: target) { text in
            recognizer.reset()
            recognizer.processString(text)
            return recognizer.languageHypotheses(withMaximum: 1).first.map { ($0.key, $0.value) }
        }
    }

    private var foreign: String? {
        ranked.first { $0 != target.languageCode?.identifier }
    }

    var source: Locale.Language? {
        guard let foreign else { return nativeSource }
        return tags[foreign] ?? Locale.Language(identifier: foreign)
    }

    func keep(_ text: String) -> Bool {
        guard let line = lines[Self.key(text)] else { return false }
        if let foreign, line.languages.contains(foreign) { return false }
        if !ranked.isEmpty, let code = target.languageCode?.identifier, line.languages == [code] { return true }
        return line.native?.languageCode == target.languageCode
    }

    @objc(analyze:target:foreign:detected:done:)
    static func analyze(_ texts: [String], target: String, foreign: Bool, detected: String?,
                        done: @escaping (Bool, String?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let language = Self(texts, target: Locale.Language(identifier: target))
            let answer = language.bulk(foreign: foreign, detected: detected)
            DispatchQueue.main.async { done(answer.0, answer.1) }
        }
    }

    func bulk(foreign: Bool, detected: String?) -> (Bool, String?) {
        if let detected, !Self.supported.contains(detected) { return (foreign, detected) }
        return (foreign || self.foreign != nil, ranked.first ?? detected)
    }
}

import Foundation
import NaturalLanguage

@main
struct TranslationLanguageCheck {
    static func main() {
        func expect(_ condition: Bool, _ name: String) {
            guard condition else { print("FAIL: \(name)"); exit(1) }
        }
        func analyze(_ texts: [String], to target: String, guesses: [String: NLLanguage] = [:],
                     weak: NLLanguage? = nil) -> SGTranslationLanguage {
            SGTranslationLanguage(texts, target: Locale.Language(identifier: target)) { text in
                if let guess = guesses[text] { return (guess, 0.95) }
                return weak.map { ($0, 0.45) }
            }
        }

        let korean = ["함께 걸어", "내일 다시", "꿈을 찾아"]
        let english = ["Come back to me", "Take my hand"]
        let refrain = Array(repeating: " TAKE MY HAND ", count: 8)
        let englishVotes: [String: NLLanguage] = ["come back to me": .english, "take my hand": .english]
        let song = korean + english + refrain
        let toEnglish = analyze(song, to: "en-US", guesses: englishVotes, weak: .english)
        expect(toEnglish.bulk(foreign: false, detected: "en") == (true, "ko"),
               "distinct Korean verses outweigh an English refrain for bulk rules")
        expect(toEnglish.source?.languageCode?.identifier == "ko", "uncertain Korean is the translation source")
        expect(toEnglish.keep(english[0]), "the target-language refrain stays intact")
        let toKorean = analyze(song, to: "ko-KR", guesses: englishVotes)
        expect(toKorean.source?.languageCode?.identifier == "en", "English is the source for a Korean listener")
        expect(toKorean.keep(korean[0]), "low-confidence Korean target lines are kept")

        let mixed = ["안녕 Come back to me", "내일 Take my hand"]
        var mixedGuesses = englishVotes
        mixedGuesses["안녕 come back to me"] = .english
        mixedGuesses["내일 take my hand"] = .english
        let inline = analyze(mixed, to: "en", guesses: mixedGuesses)
        expect(inline.source?.languageCode?.identifier == "ko" && !inline.keep(mixed[0]),
               "a confident English guess cannot hide Korean inside the line")
        let reverse = analyze(mixed, to: "ko", guesses: englishVotes)
        expect(reverse.source?.languageCode?.identifier == "en" && !reverse.keep(mixed[1]),
               "English segments count even if the whole line is uncertain")

        let japanese = ["星空を見て", "明日へ", "サヨナラ"]
        let chinese = ["春天就在眼前", "月光洒满小路"]
        let toChinese = analyze(japanese + chinese, to: "zh-Hant")
        expect(toChinese.bulk(foreign: false, detected: nil) == (true, "ja"),
               "kana and kanji distinguish Japanese from Han-only lines in bulk")
        expect(toChinese.keep(chinese[1]) && !toChinese.keep(japanese[1]),
               "a single kana with kanji is not Chinese target text")
        let toJapanese = analyze(japanese + chinese, to: "ja-JP")
        expect(toJapanese.source?.languageCode?.identifier == "zh", "Han-only verses are a foreign source")
        let kanji = analyze(["東京", "青空"], to: "ja", guesses: ["東京": .japanese, "青空": .japanese])
        expect(kanji.bulk(foreign: false, detected: "ja") == (false, "ja"),
               "confident Japanese Han-only lines do not create Chinese verses")
        let traditional = analyze(["樹上的鳥兒", "風中的聲音"] + english, to: "en",
                                  guesses: ["樹上的鳥兒": .traditionalChinese])
        expect(traditional.source?.script?.identifier == "Hant", "retain the native Chinese script variant")

        let four = korean + japanese + chinese + english
        let atThreshold = analyze(four + ["♪", "123", " "], to: "ja", guesses: englishVotes)
        expect(atThreshold.source?.languageCode?.identifier == "ko", "rank substantial non-target verses by line share")
        let ten = korean + ["a", "b", "c", "d", "e"] + chinese
        let fifth = analyze(ten + ["♪", " ", "123"], to: "ko")
        expect(fifth.bulk(foreign: false, detected: "ko").0, "one in five word lines is substantial")
        let rare = analyze(ten + ["f"], to: "ko")
        expect(!rare.bulk(foreign: false, detected: "ko").0, "isolated script below one fifth does not promote bulk")
        let noise = analyze(["안", "녕", "한번", " 한번 ", "♪"], to: "en")
        expect(noise.bulk(foreign: false, detected: nil) == (false, nil),
               "single characters and one repeated phrase are not a second language")
        expect(noise.bulk(foreign: true, detected: nil).0, "do not veto existing foreign evidence")
        expect(toEnglish.bulk(foreign: false, detected: "es") == (false, "es"),
               "leave unrelated detected languages to the existing bulk decision")

        let spanish = analyze(["Vuelve a casa", "Quiero verte"] + korean, to: "en",
                              guesses: ["vuelve a casa": .spanish, "quiero verte": .spanish])
        expect(spanish.source?.languageCode?.identifier == "es", "native unrelated-language votes remain eligible")
        let unknown = analyze(["hola", "mundo"], to: "fr", weak: .spanish)
        expect(unknown.source?.languageCode?.identifier == "es", "retain whole-song recognition when unsure")
        expect(analyze(["", "♪"], to: "ko").source == nil, "no source for wordless lyrics")
        print("PASS: mixed lyrics translation language")
    }
}

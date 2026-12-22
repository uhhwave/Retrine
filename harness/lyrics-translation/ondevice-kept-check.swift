import Foundation
import UIKit

@main
struct OnDeviceKeptCheck {
    @MainActor static func main() {
        typealias Answers = SGOnDeviceTranslation.ModelAnswers
        let empty = Answers(["", " \n\t "])
        guard empty.wanted.isEmpty, empty.result(failure: nil) == (["", ""], nil) else {
            print("FAIL empty model input"); exit(1)
        }
        var mixed = Answers(["same", " \n", "empty", "space", "refused", "formatted", "shortfall"])
        mixed.record(["same", "", "  \n\t ", nil, "  result "], at: mixed.wanted)
        guard mixed.wanted == [0, 2, 3, 4, 5, 6],
              mixed.before.map({ [$0.0, $0.1] }) == [["same", "same"], ["formatted", "  result "]],
              mixed.result(failure: nil) == (["same", "", "", "", "", "  result ", ""],
                  "Apple Intelligence left 4 of the song's 6 lines untranslated. Ask again to try those lines once more.") else {
            print("FAIL partial model answers or context"); exit(1)
        }
        var missing = Answers(["a", "b"])
        missing.record(["", " \t\n"], at: missing.wanted)
        let failure = NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "offline"])
        guard missing.before.isEmpty,
              missing.result(failure: nil) == (nil, "Apple Intelligence left 2 of the song's 2 lines untranslated. Ask again to try those lines once more."),
              missing.result(failure: failure) == (nil, "Apple Intelligence could not translate the song (offline).") else {
            print("FAIL missing model answers"); exit(1)
        }
        var complete = Answers(["a", "", "b"])
        complete.record(["a"], at: [0])
        complete.record([" B "], at: [2])
        guard complete.result(failure: nil) == (["a", "", " B "], nil), complete.before.count == 1 else {
            print("FAIL complete model answers"); exit(1)
        }
        var presentations = 0
        var late: (() -> Void)?
        SGAfterTransition(register: { late = $0; return false }, run: { presentations += 1 })
        late?()
        guard presentations == 1 else { print("FAIL duplicate transition presentation"); exit(1) }
        let lane = SGModelLane(timeout: .milliseconds(100))
        var replies: [String] = [], started: [String] = []
        lane.submit({ _ in
            await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in
                DispatchQueue.main.async {
                    started.append("held")
                    lane.submit({ _ in started.append("obsolete"); return ([], nil) }, progress: { _ in }, done: { result in
                        if result.0 == nil { replies.append("obsolete") }
                    })
                    lane.submit({ _ in started.append("latest"); return (["done"], nil) }, progress: { _ in }, done: { result in
                        if result.0 == ["done"] { replies.append("latest") }
                    })
                }
            }
            return (["stale"], nil)
        }, progress: { _ in }, done: { result in replies.append(result.0 == nil ? "held" : "stale") })
        let limit = Date().addingTimeInterval(60)
        while !replies.contains("latest") && limit.timeIntervalSinceNow > 0 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        guard replies == ["held", "obsolete", "latest"], started == ["held", "latest"] else {
            print("FAIL model lane: \(replies), \(started)"); exit(1)
        }
        let lines = ["The little blue robot walks through the garden with its friends.", "", "♪"]
        var finished = false
        var passed = false
        // The actual provider's same-language path must need neither downloaded languages nor a
        // TranslationSession. Its nonempty result is the existing saved-translation convention.
        SGOnDeviceTranslation.translate(lines, to: "en") { answer, error in
            passed = answer == lines && error == nil
            print("\(passed ? "PASS" : "FAIL") on-device keeps target-language text as a completed result")
            if let error { print(error) }
            finished = true
        }
        let deadline = Date().addingTimeInterval(60)
        while !finished && deadline.timeIntervalSinceNow > 0 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        if !finished { print("FAIL on-device completion timed out") }
        exit(finished && passed ? 0 : 1)
    }
}

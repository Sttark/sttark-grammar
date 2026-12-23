import Foundation

func expect(_ ok: Bool, _ what: String) {
    if !ok { print("FAIL: \(what)"); exit(1) }
}
func m(_ id: String) -> Model { Model(rawValue: "claude-" + id)! }

let now = [m("haiku-5-5"), m("haiku-4-5"), m("sonnet-5-5"), m("sonnet-5")]
let later = [m("haiku-5-6"), m("haiku-5-5"), m("sonnet-5-6"), m("sonnet-5-5")]

expect(Model.toUse(picked: nil, newestThen: nil, in: now) == m("sonnet-5-5"), "never picked: newest Sonnet")
expect(Model.toUse(picked: nil, newestThen: nil, in: later) == m("sonnet-5-6"), "never picked: follows a new Sonnet")
expect(Model.toUse(picked: m("haiku-5-5"), newestThen: m("haiku-5-5"), in: now) == m("haiku-5-5"), "a pick stays")
expect(Model.toUse(picked: m("haiku-5-5"), newestThen: m("haiku-5-5"), in: later) == m("haiku-5-6"), "Haiku moves to the new Haiku")
expect(Model.toUse(picked: m("sonnet-5-5"), newestThen: m("sonnet-5-5"), in: later) == m("sonnet-5-6"), "Sonnet moves to the new Sonnet")
expect(Model.toUse(picked: m("sonnet-5-5"), newestThen: m("sonnet-5-6"), in: later) == m("sonnet-5-5"), "an older model picked on purpose stays")
expect(Model.toUse(picked: m("sonnet-5"), newestThen: nil, in: later) == m("sonnet-5-6"), "a pick from before this rule moves to the newest")
expect(Model.toUse(picked: m("sonnet-5-7"), newestThen: m("sonnet-5-7"), in: later) == m("sonnet-5-7"), "never moves back to an older model")
expect(m("sonnet-5-10").isNewer(than: m("sonnet-5-9")) && m("sonnet-6").isNewer(than: m("sonnet-5-10")), "versions compare as numbers")
expect(m("haiku-4-5-20251001").version == "4.5", "a date isn't part of the version")
print("Models: all passed")

import Foundation

@main
enum BotTemplateTests {
    static func main() {
        let templates = BotTemplate.all
        precondition(!templates.isEmpty)
        precondition(Set(templates.map(\.id)).count == templates.count)
        precondition(!BotTemplate.needsConfirmation(previous: nil, name: " ", role: "", instructions: "\n", brief: ""))
        precondition(BotTemplate.needsConfirmation(previous: nil, name: "", role: "", instructions: "", brief: "My task"))

        for source in templates {
            let name = source.name
            precondition(source.avoidingNames([]).name == name)
            let numbered = source.avoidingNames([name, "\(name) 2", "\(name) 4"])
            precondition(numbered.name == "\(name) 3")
            precondition(numbered.id == source.id)
            let texts = [numbered.name, numbered.role, numbered.instructions, numbered.brief]
            func asks(_ fields: [String]) -> Bool {
                BotTemplate.needsConfirmation(previous: numbered, name: fields[0], role: fields[1],
                                              instructions: fields[2], brief: fields[3])
            }
            precondition(!asks(texts))
            precondition(!asks(["", "", "", ""]))
            for index in texts.indices {
                var edited = texts
                edited[index] = ""
                precondition(asks(edited))
            }
        }
        print("BotTemplateTests passed")
    }
}

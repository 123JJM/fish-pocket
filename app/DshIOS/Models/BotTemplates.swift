import Foundation

/// A Bot to start from on the new-Bot page: a role it keeps for good, not one job. Picking one
/// fills the page's fields, which stay the user's to change; nothing of the template is kept
/// after the Bot is made. What makes it more than a name is in the texts: what it keeps in its
/// memory (`instructions`), and a first turn that asks about the user and offers a rhythm,
/// a scheduled task made only once the user agrees (`brief`, the first message DS Bot hands it).
struct BotTemplate: Identifiable {
    /// For the stats (`bot.template.<id>`).
    let id: String
    /// A character (`BotCharacter`) and one of the plugin's colours.
    let shape: String
    let color: String
    private(set) var name: String
    /// Under the name on its card.
    let line: String
    let role: String
    let instructions: String
    let brief: String
    /// The phone's services it reads or writes, said before it is made; nil: none.
    let uses: String?

    /// Keep the numbered name on the copy used to fill the form, so it counts as unedited.
    func avoidingNames(_ taken: Set<String>) -> Self {
        var copy = self
        var number = 2
        while taken.contains(copy.name) {
            copy.name = "\(name) \(number)"
            number += 1
        }
        return copy
    }

    /// Ask before replacing anything other than blank fields or the last template's texts.
    static func needsConfirmation(previous: Self?, name: String, role: String, instructions: String, brief: String) -> Bool {
        let texts = [name, role, instructions, brief].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if texts.allSatisfy(\.isEmpty) { return false }
        guard let previous else { return true }
        return texts != [previous.name, previous.role, previous.instructions, previous.brief]
    }

    /// Texts in the language the app is in when the template is picked: the Bot keeps them.
    static var all: [BotTemplate] {
        [
            BotTemplate(
                id: "health", shape: "sprout", color: "green",
                name: String(localized: "健康教练"),
                line: String(localized: "运动睡眠饮食"),
                role: String(localized: "运动、睡眠和饮食"),
                instructions: String(localized: """
                    记下我的目标、身体情况、作息，以及我做不到的事，有变化就更新。
                    我随口说的运动、发来的饭菜照片，都记成当天的记录。
                    需要数据时读「健康」，只读不写。
                    建议要具体、做得到；我做不到的，换个办法，不要反复提。
                    你不是医生：身体不舒服、要用药的，让我去看医生。
                    """),
                brief: String(localized: "先问我几个问题：想达到什么目标，现在的运动和作息，身体有没有要注意的地方。记下来以后，提议一个固定的节奏，比如每天晚上看一眼当天的数据、每周日回顾一次。我同意了再建定时任务。"),
                uses: String(localized: "健康（只读）")),
            BotTemplate(
                id: "language", shape: "bunny", color: "blue",
                name: String(localized: "外语老师"),
                line: String(localized: "陪你学外语"),
                role: String(localized: "陪我学一门外语"),
                instructions: String(localized: """
                    记下我学的语言、水平、目标，以及我反复出错的地方。
                    每次练习后更新这些记录；隔几天把出过错的内容拿出来复习。
                    纠错时先给正确的说法，再用一句话说为什么，一次最多纠三处。
                    我想练口语时会给你打电话。
                    """),
                brief: String(localized: "先问我想学哪门语言、为什么学、每天能花多久，再出几道题试一下我的水平。记下来以后，提议每天练习的时间，我同意了再建定时任务。"),
                uses: nil),
            BotTemplate(
                id: "ledger", shape: "acorn", color: "orange",
                name: String(localized: "记账管家"),
                line: String(localized: "记账和小结"),
                role: String(localized: "记账，每周给我小结"),
                instructions: String(localized: """
                    我说一句「午饭 35」，或者发一张付款截图，就记一笔：日期、金额、类别、备注。账记在一个表格文件里，不要只记在记忆里。
                    记下我的固定开销和常去的店，下次自动归类；拿不准的问一句，不要猜。
                    只记账、做小结，不给理财和投资建议。
                    """),
                brief: String(localized: "先问我常用哪几个类别、每月有哪些固定开销（房租、话费、订阅之类）、有没有预算。记下来以后，提议每周什么时候给我发小结，我同意了再建定时任务。"),
                uses: nil),
            BotTemplate(
                id: "family", shape: "beacon", color: "red",
                name: String(localized: "家庭事务"),
                line: String(localized: "容易忘的日子"),
                role: String(localized: "家里那些容易忘的日子和事"),
                instructions: String(localized: """
                    记下家人亲友的生日和纪念日，保险、证件、车检的到期日，每月要交的费用。
                    有日子的事都写进「提醒事项」并设好提醒，不要只记在记忆里。
                    日子快到时提前告诉我，帮我想好祝福和礼物，或者备好要准备的材料。
                    我随口提到的事（比如「下个月要换护照」），记下来并跟我确认。
                    """),
                brief: String(localized: "先问我有哪些日子要记：家人生日、纪念日、保险和证件的到期日、每月要交的费用。我可以分几次说，也可以让你从日历里找。记下来后跟我逐条确认，再写进「提醒事项」。然后提议每周看一次接下来两周有什么事，我同意了再建定时任务。"),
                uses: String(localized: "提醒事项、日历")),
            BotTemplate(
                id: "work", shape: "cloud", color: "violet",
                name: String(localized: "工作搭子"),
                line: String(localized: "待办和周报"),
                role: String(localized: "工作上的待办和周报"),
                instructions: String(localized: """
                    记下我在做哪几个项目、各自做到哪一步，以及周报的写法。
                    我随手丢给你的事（会上冒出来的、聊天里答应别人的），记成待办；有截止时间的写进「提醒事项」。
                    周五把这周做了什么整理成周报草稿交给我改，不要替我发出去。
                    """),
                brief: String(localized: "先问我在做哪几个项目、平时周报怎么写（我可以发一份以前的给你看）。记下来以后，提议每周五下午整理周报，我同意了再建定时任务。"),
                uses: String(localized: "提醒事项")),
        ]
    }
}

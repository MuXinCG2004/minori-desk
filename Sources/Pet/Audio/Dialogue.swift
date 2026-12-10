struct Dialogue {
    let text: String
    let voiceCue: PetVoiceCue?

    init(_ text: String, voiceCue: PetVoiceCue? = nil) {
        self.text = text
        self.voiceCue = voiceCue
    }

    static let greeting = Dialogue("你好，我是实乃理！\n今天也一起在这里练习吧。")

    // These Chinese subtitles accompany the original Japanese voice cues.
    static let focusStart = Dialogue("把书放到一边，\n我们一起安静地写吧。", voiceCue: .focusStart)
    static let restStart = Dialogue("辛苦啦。收好纸笔，\n我来读一会儿书吧。", voiceCue: .restStart)
    static let restReading = Dialogue("我再读一会儿书。\n你也好好休息哦。", voiceCue: .restReading)
    static let restTea = Dialogue("喝一口茶。\n待会儿接着这页读。", voiceCue: .restTea)
    static let focusFinished = Dialogue("今天的专注时间结束啦。\n把它记进日记里吧！", voiceCue: .focusFinished)
    static let focusPaused = Dialogue("先休息一下吧。\n准备好了再继续。", voiceCue: .focusPaused)
    static let focusReminders = [
        Dialogue("先做眼前这一件。\n我也在这里学习哦。", voiceCue: .focusReminder),
        Dialogue("再专注一小会儿吧。\n到休息时间我会提醒你。", voiceCue: .focusTime),
        Dialogue("嘘，我也在写笔记呢。\n等休息了再聊吧。", voiceCue: .focusQuiet)
    ]

    // The two character slogans come from the Project SEKAI character profile.
    // The third quotation appears in the official MORE MORE JUMP! story retrospective.
    static let official = [
        Dialogue("要更加、更加、\n更加努力！"),
        Dialogue("要把更多、更多的希望\n传递给大家！"),
        Dialogue("和我们一起加油吧！")
    ]

    static func lines(for motion: Motion) -> [Dialogue] {
        switch motion {
        case .idle:
            return [restReading]
        case .wave:
            return [
                Dialogue("找到你啦！\n最起劲的那次挥手是给你的。"),
                Dialogue("我在这儿！\n今天又见到你啦。"),
                Dialogue("欸，你在给我加油吗？\n那我也给你加油！")
            ]
        case .practice:
            return [
                Dialogue("今天的练习日记。\n转身终于踩准拍子啦！"),
                Dialogue("把今天做到的事写下来，\n留给明天的我看。"),
                Dialogue("这一页先留一半，\n明天再记一件好事。")
            ]
        case .tea:
            return [
                Dialogue("这茶闻起来像春天。\n也给你留一杯哦。"),
                Dialogue("慢慢喝……啊，\n还能捧着杯子暖暖手呢。"),
                Dialogue("喝一口花茶，\n再从刚才那一拍继续吧。")
            ]
        case .nap:
            return [
                Dialogue("我就眯一小会儿。\n醒了接着练……"),
                Dialogue("呼……梦里转了一圈，\n这次没踩到裙摆。")
            ]
        case .cheer:
            return [
                Dialogue("给你加油！\n也分一点给明天的我。"),
                Dialogue("先迈出眼前这一步。\n我陪你一起！")
            ]
        case .stretch:
            return [
                Dialogue("伸伸胳膊，松松肩膀。\n啊，舒服多了！"),
                Dialogue("坐了好久呢。\n一起伸个懒腰吧。")
            ]
        }
    }
}

import Foundation

/// Where the technical part of a torrent's name begins: "Sintel.2010" and ".1080p.BluRay.x264-ORCA". The Minimal
/// table shows that part in grey. The name itself never changes, and when the place isn't clear the whole name is
/// the title.
///
/// First from the front, at a word like 1080p: films, series, anime, music. Then from the end, at a tag like
/// "(Digital)", "[GOG]" or "-CODEX": games, programs, books, comics. The same rule is in the design document, in
/// `Design/names.js`, where it was tested with lists of names. Change both together.
enum NameParts {
    /// The start of the name that says what it is.
    @MainActor
    static func title(of name: String) -> String {
        if let known = titles[name] { return known }
        if titles.count > 5000 { titles = [:] }
        let title = findTitle(of: name)
        titles[name] = title
        return title
    }

    @MainActor private static var titles: [String: String] = [:]

    static func findTitle(of name: String) -> String {
        // A name comes from someone else, and can be very long.
        guard name.utf16.count <= 300 else { return name }
        let front = cutFront(name as NSString)
        let title = cutEnd(front, wasCut: front.length < name.utf16.count) as String
        // Never in the middle of a character.
        guard name.hasPrefix(title) else { return name }
        return title
    }

    // MARK: - From the front

    private static func cutFront(_ name: NSString) -> NSString {
        // "WEB-DL" and "h.264" are one word.
        let words = word.ranges(in: name).map { (text: name.substring(with: $0).replacing(".", with: "", maxReplacements: 1), at: $0.location) }
        func isTechnical(_ index: Int) -> Bool { words.indices.contains(index) && (sure.matches(words[index].text) || likely.matches(words[index].text)) }
        func before(_ index: Int, _ length: Int) -> NSString {
            let start = max(0, words[index].at - length)
            return name.substring(with: NSRange(location: start, length: words[index].at - start)) as NSString
        }
        // A year, an episode or the start of a bracket right before a word.
        func isPlace(_ index: Int) -> Bool {
            openBracket.matches(before(index, 3)) || sign.matches(trimmed(name.substring(to: words[index].at)))
        }
        func isFirst(_ index: Int) -> Bool {
            // "WAV to FLAC", "Guide to x265".
            guard index > 0, !joiningWord.matches(before(index, 8)) else { return false }
            let text = words[index].text
            if sure.matches(text) { return true }
            guard likely.matches(text) else { return false }
            if isTechnical(index + 1) || isPlace(index) { return true }
            if index == words.count - 1 { return sound.matches(text) }
            return (maybe.matches(words[index + 1].text) || between.matches(words[index + 1].text)) && isTechnical(index + 2)
        }

        guard var start = words.indices.first(where: isFirst) else { return name }
        var back = start
        while back > 1, !(sound.matches(words[start].text) && language.matches(words[back - 1].text)),
              maybe.matches(words[back - 1].text) || capitals.matches(words[back - 1].text) {
            back -= 1
            if isPlace(back) { start = back }
        }

        let title = trimmed(name.substring(to: words[start].at))
        let rest = fileSize.removed(from: checksum.removed(from: name.substring(from: words[start].at) as NSString))
        if keeps.matches(rest) || year.ranges(in: rest).contains(where: { !(title as String).contains(rest.substring(with: $0)) }) { return name }
        // "Dashcam 1080p Rear": plain words after it, and nothing that says it is a film or an episode.
        if space.matches(name), !startsWithBracket.matches(name), !year.matches(title), !sign.matches(title),
           !words.indices.contains(where: { $0 > start && isTechnical($0) }),
           words[(start + 1)...].contains(where: { word in
               plainWord.matches(word.text) && !fileType.matches("." + word.text) && ![maybe, capitals, tag, tagCompany].contains { $0.matches(word.text) }
           }) { return name }
        // Only a group in brackets is no title, and neither is "HD".
        return hasLetters(title) && !onlyQuality.matches(title) ? title : name
    }

    // MARK: - From the end

    private static func cutEnd(_ name: NSString, wasCut: Bool) -> NSString {
        var text = fileType.removed(from: name), isCut = false
        func cut(to length: Int) -> Bool {
            let start = text.substring(to: length) as NSString
            guard hasLetters(start) else { return false }
            text = start
            isCut = true
            return true
        }

        if let length = lengthWithoutGroup(text, isBook: bookType.matches(name)) { _ = cut(to: length) }
        var goesOn = true
        while goesOn {
            goesOn = false
            if let start = tagsAtEnd(of: text) { goesOn = cut(to: start) }
            // A bracket that the first step left open: "(2019) [Vinyl 24-96".
            if !goesOn, let open = halfBracket.groups(in: text) {
                let content = text.substring(with: open[1])
                if isTag(content) || (wasCut && content.split(whereSeparator: { " ,/-".contains($0) }).allSatisfy { tagCompany.matches(String($0)) || ripper.matches(String($0)) }) {
                    goesOn = cut(to: open[0].location)
                }
            }
            if !goesOn, let end = lastWordAlone.ranges(in: text).first ?? (isCut && !space.matches(name) ? lastWord.ranges(in: text).first : nil),
               !joiningWord.matches(text.substring(to: end.location) + " " as NSString) {
                goesOn = cut(to: end.location)
            }
        }
        guard isCut else { return name }
        return (space.matches(name) ? looseEnd : looseEndWithDots).removed(from: text)
    }

    /// "Game.Name.v1.2-CODEX": words with dots, and one short word in capitals after the last hyphen.
    private static func lengthWithoutGroup(_ text: NSString, isBook: Bool) -> Int? {
        guard !isBook, !space.matches(text), let parts = groupAtEnd.groups(in: text) else { return nil }
        let start = text.substring(with: parts[1]), group = text.substring(with: parts[2])
        guard !notAGroup.matches(group), group.count(where: { $0.isASCII && $0.isUppercase }) >= 2,
              (start + group).contains(where: { $0.isASCII && $0.isLowercase }) else { return nil }
        let dots = (text as String).count { $0 == "." || $0 == "_" }, hyphens = (text as String).count { $0 == "-" }
        let looksLikeRelease = (hyphens == 1 && (dots > 2 || (dots > 0 && knownGroup.matches(group)))) || dots >= 3 * hyphens || yearAtEnd.matches(start)
        return looksLikeRelease ? parts[1].length : nil
    }

    /// Where the tags among the brackets at the end begin. A year or a volume after them stays, and so do they.
    private static func tagsAtEnd(of text: NSString) -> Int? {
        guard let all = bracketsAtEnd.ranges(in: text).first else { return nil }
        let brackets = bracket.allGroups(in: text.substring(with: all) as NSString)
        let contents = brackets.map { (text.substring(with: all) as NSString).substring(with: $0[1]) }
        var first = brackets.count
        for index in contents.indices.reversed() {
            let content = contents[index]
            if !isChecksum.matches(content), year.matches(content) { break }
            if keeps.matches(content) || onlyNumber.matches(content) { break }
            guard isTag(content) else { continue }
            // "(Digital) (Zone-Empire)" is a comic and who made it. After another tag an unknown bracket can matter: "(PDF) (Violin)".
            if index + 1 < first, !digital.matches(content.trimmingCharacters(in: .whitespaces)) { break }
            first = index
        }
        return first < brackets.count ? all.location + brackets[first][0].location : nil
    }

    private static func isTag(_ content: String) -> Bool {
        let content = content.trimmingCharacters(in: .whitespaces)
        if opusNumber.matches(content) { return false }
        if packer.matches(content) || isSum.matches(content) { return true }
        let words = content.split { " ,+/._-".contains($0) || $0.isWhitespace }.map(String.init)
        func isSure(_ word: String) -> Bool { tag.matches(word) || sure.matches(word) || likely.matches(word) }
        return words.contains(where: isSure) && words.allSatisfy { isSure($0) || tagCompany.matches($0) || maybe.matches($0) }
    }

    private static func hasLetters(_ text: NSString) -> Bool { letters.matches(groupInFront.removed(from: text)) }

    private static func trimmed(_ text: String) -> NSString {
        var text = text[...]
        while let last = text.last, " ._-–,+([{|/\t".contains(last) { text.removeLast() }
        return String(text) as NSString
    }
}

// MARK: - The words

private extension NameParts {
    static let word = Pattern(#"(?:h\.26[45]|web-?(?:dl-?rip|dl|rip)|hd-?dvd|blu-?ray|b[dr]-?rip|bd-?remux|hd-?rip|dvd-?(?:rip|scr|r)|dts-?(?:hd|x))(?![\p{L}\p{N}])|[\p{L}\p{N}'’+]+"#)

    /// One of these is enough.
    static let sure = Pattern(#"^(?:(?:240|360|480|540|576|720|1080|1440|2160|4320)p(?:\d\d)?|(?:480|576|1080)i(?:\d\d)?|(\d{3,4})x(?!\1)\d{3,4}|b[dr]-?rip|bd-?remux|web-?(?:dl-?rip|dl|rip)|(?:hd|sd|pd|u?hd)tv(?:rip)?|hd-?rip|hdcam|hdts|hdtc|hd-?dvd|predvd|telesync|hdlight|dvd-?(?:rip|scr|r|[59])|x26[45]|h26[45]|xvid|\d{2,3}kbps|hdr10\+?)$"#)
    /// These need another sign, because a title can have one too ("MP3 Converter"): a second technical word, a year or
    /// an episode before it, a bracket in front of it, or for some of them the end of the name.
    static let likely = Pattern(#"^(?:blu-?ray|hevc|avc|divx|av1|flac|alac|mp3|m4b|aac\d*|e?ac3|ddp?\d*|dts(?:-?(?:hd|x))?|l?pcm|truehd|atmos|(?:8|10)-?bit|sdr)$"#)
    static let sound = Pattern(#"^(?:flac|alac|mp3|m4b|aac\d*|\d{2,3}kbps|blu-?ray|divx)$"#)
    static let between = Pattern(#"^(?:\d+|ma|hd|x|bd)$"#)
    /// These only count between a year, an episode or a bracket and a technical word: "Charlotte's Web 1080p", but "1973 WEB 1080p".
    static let maybe = Pattern(#"^(?:web|uhd|4k|8k|hdr|dv|dovi|remux|proper|repack|rerip|internal|multi|hybrid|nf|amzn|dsnp|hmax|atvp|hc|ts|cam|ppv|dl|ita|eng|kor|kr|german|french|spanish|italian|russian|swedish|korean|japanese|dubbed|subbed)$"#)
    static let capitals = Pattern(#"^(?:BD|HQ|VOSTFR|ENGLISH|NORDIC|DUTCH|POLISH|CZECH|TURKISH|HINDI|PORTUGUESE|DANISH)$"#, ignoresCase: false)
    /// "Pimsleur German MP3": there the language is what it is about.
    static let language = Pattern(#"^(?:eng|ita|kor|german|french|spanish|italian|russian|swedish|korean|japanese|english)$"#)
    static let joiningWord = Pattern(#"(?<![\p{L}\p{N}])(?:to|the|of|a|an|and|or|vs|for|with|rip)[\s._]+$"#)

    static let year = Pattern(#"(?<!\d)(?:19|20)\d\d(?![\dx])"#, ignoresCase: false)
    static let yearAtEnd = Pattern(#"-(?:19|20)\d\d$"#)
    static let sign = Pattern(#"(?:(?<!\d)(?:19|20)\d\d|(?<![\p{L}\p{N}])s\d{1,2}(?:e\d+)*(?:-?e?\d+)?|\d{1,2}x\d{2}|(?:season|episode|saison|épisode|temporada)[ ._]\d{1,3})[)\]]?$"#)
    static let checksum = Pattern(#"[\[(](?=[0-9A-F]*[A-F])[0-9A-F]{8}[\])]"#)
    static let fileSize = Pattern(#"(?<![-\s])[-\s]*\d+(?:\.\d+)?\s?[GM]i?B\b"#)

    /// With one of these in the grey part the whole name stays: an episode, an edition, a version, a volume, or plain words.
    static let keeps = Pattern([
        #"(?<![\p{L}\p{N}])(?:s\d{1,2}(?:e\d+)?|e\d{1,3}|\d{1,2}x\d{2}|v\d+(?:\.\d+)*|\d+\.\d+\.\d+)(?![\p{L}\p{N}])"#,
        #"(?<![\p{L}\p{N}])(?:seasons?|series|episodes?|eps?|books?|disc|disk|cd|parts?|vol|volumes?|issues?|no|chapters?|ch|sections?|modules?|lessons?|lectures?|weeks?|days?|units?|levels?|acts?|tapes?|sides?|round|race|patch|update|build|cap|cap[ií]tulo|epis[oó]dio|épisodes?|temporada|saison|staffel|folge|stagione|sezon|tom[eo]|сезон|сери[яи]|часть|том|книга)[\s._:#(\-]*(?:\d|(?:one|two|three|ii+)(?!\p{L}))"#,
        #"\d(?:ª|\s?(?:сезон|сери|из\s?\d|of\s?\d))|[第全제][\d一二三四五六七八九十]|режисс|完全版|劇場版|剧场版|导演剪辑"#,
        #"[\s._]cut(?!\p{L})|extended|theatrical|unrated|uncut|uncensored|remaster|restored|imax|edition|criterion|open[\s._]matte|colou?rized|redux|anniversary|commentary|fan[\s._]edit|goty|dlc|deluxe|gold|ultimate|premium|omnibus|annual|tpb|compendium|highlights|discography|bonus|collection|complete[\s._]series|(?:duo|tri|quadri|antho)logy"#,
        #"(?<!\p{L})(?:live|mono|acoustic|ost|soundtrack|ovas?|movies?|portable|x64|x86|arm64|switch|ps[1-5]|converter|ripper|player|codec|encoder)(?!\p{L})|\d\s?albums|\d\s?cd\s*(?:[\])]|$)"#,
        #"[\])}][\s_]*[-#+]?[\s_]*\d|\s-\s\d{1,3}(?![\p{L}\d.])|[\[(]\d{1,3}[\])]|(?<![\d.])(?!(?:16|24|32)-(?:44|48|88|96|176|192))\d{1,3}\s?[-~+/]\s?\d{1,3}(?![\d.\p{L}])"#,
        #"\s[-–]\s+\p{L}+\s\p{L}|[\])}]\s*by\s|[\s._](?:and|the|from|for|with|to|in|vs)[\s._]"#
    ].joined(separator: "|"))

    // The tags at the end.
    static let fileType = Pattern(#"\.(?:mkv|mp4|avi|m4v|ts|mp3|flac|m4b|epub|pdf|mobi|azw3?|cb[rz7t]|djvu|zip|rar|7z|iso|dmg|pkg|exe|apk)$"#)
    static let bookType = Pattern(#"\.(?:epub|pdf|mobi|azw3?|djvu)$"#)
    /// A bracket is a tag when it has one of these, and nothing but such words and the next ones.
    static let tag = Pattern(#"^(?:epub|pdf|mobi|azw[348]?|cb[rz]|djvu|retail|digital|scans?|c2c|noads|gog|ape|wv|m4a|aac|ogg|opus|wav|dsd|lossless|v0|320|256|192|bd|bdmv|dvd|web|vinyl|\d\dbit|\d+(?:\.\d+)?k(?:hz|bps))$"#)
    static let tagCompany = Pattern(#"^(?:true|audio|dual|multi|sub|subs|subtitles?|esubs?|eng|english|rip|plus|itunes|cr|hi|res|log|cue|\d\d|\d+k|hq|bit|khz|kbps)$"#)
    static let ripper = Pattern(#"^(?:eac|sacd)$"#)
    /// ...or when it says who packed it. "(Digital-Empire)" is one too.
    static let packer = Pattern(#"^digital(?:$|\s*[-,+])|\b(?:re-?pack|repacklab|fitgirl|dodi|elamigos)\b"#)
    static let digital = Pattern(#"^(?:digital|c2c)"#)
    static let opusNumber = Pattern(#"^opus\s+\d{1,3}$"#)
    static let lastWord = Pattern(#"(?<![\s._\-])[\s._\-]+(?:e-?book|epub|mobi|azw3|true[ ._]?pdf|c2c|retail|read[ ._]?nfo|proper|repack|internal|cracked|regged|multilingual|multi\d+|bookware|incl[ ._](?:keygen|keymaker|patch|crack|serial)|lossless)$"#)
    static let lastWordAlone = Pattern(#"(?<![\s._\-])[\s._\-]+(?:epub|mobi|azw3|true[ ._]?pdf|c2c|re-?pack by \S+|(?:128|160|192|224|256|320) ?kbps)$|(?<=[)\]])\s*(?:192|256|320)$"#)
    static let groupAtEnd = Pattern(#"^(.*)-([A-Za-z0-9]{3,14})$"#)
    /// What stands after a hyphen too: a system, a processor, a disc, an edition.
    static let notAGroup = Pattern(#"^(?:x64|x86|arm64|amd64|mac|macos|win\w*|linux|android|nsw|switch|ps[1-5]|psp|wii|xbox\w*|dvd\d?|cd\d*|iso|usb|beta|alpha|rc\d*|lts|usa|eur|jpn|uk|eu|dlc|ost|hd|tv|ii+|iv|vi+|aarch64|arm|armhf|riscv\d*|cuda\d*|rocm|cpu|gpu|ltsc|oem|sdk|full|final|draft|raw|pdf|vr|demo|nsp|apk|goty|osx|macosx|ios|vst\d?|appimage|applesilicon|nas|roms?|com|ep|lp|live|ix|x[iv]+|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\d*|gnome|kde|xfce|mate|gguf)$"#)
    static let knownGroup = Pattern(#"^(?:codex|rune|flt|skidrow|reloaded|plaza|cpy|empress|hoodlum|tenoke|darksiders|simplex|razor1911|prophet|tinyiso|doge|kaos|p2p|goldberg|chronos|unleashed|venom|vitality|postmortem|bigbluebox|suxxors|dinobytes|lightforce|elamigos)$"#)

    static let bracketsAtEnd = Pattern(#"(?<![\s_.])(?:[\s_.]*[\[({][^\[\](){}]*[\])}])+$"#)
    static let bracket = Pattern(#"[\s_.]*[\[({]([^\[\](){}]*)[\])}]"#)
    static let halfBracket = Pattern(#"(?<!\s)\s*[\[(]([^\[\](){}]*)$"#)
    static let openBracket = Pattern(#"[(\[{]\s*$"#)
    static let startsWithBracket = Pattern(#"^[\[【]"#)
    static let groupInFront = Pattern(#"^(?:\s*[\[(【][^\])】]*(?:[\])】]|$))+"#)
    static let isChecksum = Pattern(#"^[0-9A-F]{8}$"#)
    static let isSum = Pattern(#"^(?=[0-9A-F]*[A-F])[0-9A-F]{8}$"#)
    static let onlyNumber = Pattern(#"^\s*#?\d+\s*$"#)
    static let onlyQuality = Pattern(#"^\s*(?:full hd|hd|4k|uhd)$"#)
    static let plainWord = Pattern(#"^\p{L}{3,}$"#)
    static let letters = Pattern(#"[\p{L}\p{N}]"#)
    static let space = Pattern(#"\s"#)
    static let looseEnd = Pattern(#"(?<![\s_,\-])[\s_,\-]+$"#)
    static let looseEndWithDots = Pattern(#"(?<![\s._,\-])[\s._,\-]+$"#)
}

/// `NSRegularExpression`, because Swift's own has no look back before macOS 15.
private struct Pattern: @unchecked Sendable {
    private let expression: NSRegularExpression

    init(_ pattern: String, ignoresCase: Bool = true) {
        // Only 0 to 9, not the digits of every script.
        expression = try! NSRegularExpression(pattern: pattern.replacing(#"\d"#, with: "[0-9]"), options: ignoresCase ? .caseInsensitive : [])
    }

    func matches(_ text: NSString) -> Bool { expression.firstMatch(in: text as String, range: NSRange(location: 0, length: text.length)) != nil }
    func matches(_ text: String) -> Bool { matches(text as NSString) }
    func ranges(in text: NSString) -> [NSRange] { allGroups(in: text).map { $0[0] } }
    func groups(in text: NSString) -> [NSRange]? { allGroups(in: text).first }
    func allGroups(in text: NSString) -> [[NSRange]] {
        expression.matches(in: text as String, range: NSRange(location: 0, length: text.length)).map { match in (0..<match.numberOfRanges).map(match.range(at:)) }
    }
    func removed(from text: NSString) -> NSString {
        expression.stringByReplacingMatches(in: text as String, range: NSRange(location: 0, length: text.length), withTemplate: "") as NSString
    }
}

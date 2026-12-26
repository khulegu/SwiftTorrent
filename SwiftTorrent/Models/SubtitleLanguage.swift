import Foundation

/// The language of a subtitle file, read from its name: "lit.srt", "Movie.en.forced.srt", "2_English.srt".
enum SubtitleLanguage {
    static func name(ofFile file: String) -> String? {
        let words = (file as NSString).deletingPathExtension.split { !$0.isLetter }.map(String.init)
        // The end counts: at the front stands the title, and that can be a word such as "It".
        for (index, word) in words.enumerated().reversed().prefix(4) {
            let isAlone = words.count == 1, small = word.lowercased()
            // "hi" also means: for people who hear badly. Then a language stands before it.
            if small == "hi", index > 0, language(words[index - 1], isAlone: false) != nil { continue }
            if let found = language(word, isAlone: isAlone) { return found }
            guard extras.contains(small) else { return nil }
        }
        return nil
    }

    /// The name of the first language of this Mac that is among these.
    static func preferred(among names: Set<String>) -> String? {
        Locale.preferredLanguages.lazy.compactMap { code in
            Locale(identifier: code).language.languageCode.flatMap { codes[$0.identifier] }
        }.first(where: names.contains)
    }

    private static func language(_ word: String, isAlone: Bool) -> String? {
        let small = word.lowercased()
        if let name = names[small] { return name }
        // A code is "en", "eng" or "ENG". With a capital in front it is a word of the title: "Let.Me.In".
        guard isAlone || word == small || word.count == 3 && word == word.uppercased() else { return nil }
        return codes[small]
    }

    private static let extras: Set<String> = ["forced", "sdh", "cc", "hi", "full", "foreign", "default", "sub", "subs", "simplified", "traditional", "latin", "american",
                                              "european", "br", "us", "gb", "uk", "tw", "cn", "hk"]

    /// Two letters, then three, some languages with two of those.
    private static let codes: [String: String] = {
        let list = "Albanian sq sqi alb,Arabic ar ara,Armenian hy hye arm,Azerbaijani az aze,Basque eu eus baq,Belarusian be bel,Bengali bn ben,Bosnian bs bos,"
            + "Bulgarian bg bul,Catalan ca cat,Chinese zh zho chi chs cht,Croatian hr hrv,Czech cs ces cze,Danish da dan,Dutch nl nld dut,English en eng,Estonian et est,"
            + "Filipino fil,Finnish fi fin,French fr fra fre,Galician gl glg,Georgian ka kat geo,German de deu ger,Greek el ell gre,Hebrew he heb,Hindi hi hin,"
            + "Hungarian hu hun,Icelandic is isl ice,Indonesian id ind,Italian it ita,Japanese ja jpn,Kazakh kk kaz,Korean ko kor,Latvian lv lav,Lithuanian lt lit,"
            + "Macedonian mk mkd mac,Malay ms msa may,Malayalam ml mal,Mongolian mn mon,Norwegian no nor nb nob nn nno,Persian fa fas per,Polish pl pol,Portuguese pt por pob,"
            + "Romanian ro ron rum,Russian ru rus,Serbian sr srp,Slovak sk slk slo,Slovenian sl slv,Spanish es spa,Swedish sv swe,Tamil ta tam,Telugu te tel,Thai th tha,"
            + "Turkish tr tur,Ukrainian uk ukr,Urdu ur urd,Vietnamese vi vie"
        var codes: [String: String] = [:]
        for line in list.split(separator: ",") {
            let words = line.split(separator: " ").map(String.init)
            for code in words.dropFirst() { codes[code] = words[0] }
        }
        return codes
    }()

    private static let names: [String: String] = Dictionary(uniqueKeysWithValues: Set(codes.values).map { ($0.lowercased(), $0) })
        .merging(["bokmal": "Norwegian", "bokmål": "Norwegian", "brazilian": "Portuguese", "farsi": "Persian", "castilian": "Spanish", "mandarin": "Chinese"]) { old, _ in old }
}

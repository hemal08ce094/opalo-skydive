// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation

/// The keyboard bridge types plain characters only, and Return could send a message early.
enum TypedText {
    static func plain(_ text: String) -> String {
        var line = text
        for (from,to) in ["’":"'","‘":"'","“":"\"","”":"\"","—":"-","–":"-","…":"...","•":"-"] { line = line.replacingOccurrences(of:from,with:to) }
        line = line.components(separatedBy:.whitespacesAndNewlines).joined(separator:" ").folding(options:.diacriticInsensitive,locale:nil)
        return String(line.unicodeScalars.filter { (32...126).contains($0.value) }).split(separator:" ").joined(separator:" ")
    }
    /// Emoji can go. Losing letters would change what was said.
    static func keepsLetters(_ text: String) -> Bool { plain(text).filter(\.isLetter).count >= text.filter(\.isLetter).count }
}

/// Everyday requests Siri already does well: alarms, timers, calls, reminders,
/// weather, music and switches. Siri asks before it sends anything.
enum SiriRequest {
    private static let starts = [
        "set a timer","set timer","start a timer","cancel the timer","cancel my timer","stop the timer","pause the timer","how long is left",
        "set an alarm","set alarm","wake me","turn off my alarm","turn off the alarm","cancel my alarm","delete my alarm",
        "remind me","set a reminder","add a reminder","create a reminder","show my reminders",
        "call ","facetime ","text ","message ","send a message","send a text","send a whatsapp","read my messages",
        "add an event","create an event","schedule ","what's on my calendar","what is on my calendar","what's my next","when is my next",
        "create a note","make a note","take a note","add a note",
        "what's the weather","what is the weather","how's the weather","will it rain","is it going to rain","what's the temperature","how hot","how cold",
        "what time is it","what's the time","what day is","what's the date",
        "turn the volume","turn up the volume","turn down the volume","set the volume","set volume","increase the volume","decrease the volume","mute",
        "set brightness","set the brightness","increase the brightness","decrease the brightness","turn up the brightness","turn down the brightness",
        "pause the music","pause music","stop the music","resume the music","next song","skip this song","skip song","previous song","what song",
        "take a selfie","take a photo","take a picture","translate ","convert ","calculate ","where am i","where is my","find my ","how do you say"
    ]
    private static let switches = ["flashlight","torch","wifi","wi fi","bluetooth","dark mode","light mode","low power mode","airplane mode","aeroplane mode",
        "do not disturb","focus","mobile data","cellular data","night shift","hotspot","silent mode","voiceover"]

    static func handles(_ request: String) -> Bool {
        let said = words(request).plain
        if starts.contains(where:{ said.hasPrefix($0) }) { return true }
        if said.hasPrefix("play ") { return said.split(separator:" ").count > 1 }
        for verb in ["turn on ","turn off ","switch on ","switch off ","enable ","disable ","turn "] where said.hasPrefix(verb) {
            return switches.contains { said.hasWords(of:$0) }
        }
        return false
    }

    /// Only switches and tools of the iPhone. Messages and calls go through their own apps, where Opalo can check them.
    static func isControl(_ request: String) -> Bool {
        let said = words(request).plain
        return handles(request) && !["call ","facetime ","text ","message ","send ","read my messages","delete "].contains { said.hasPrefix($0) }
    }

    /// Siri doesn’t need “please” or “can you”.
    static func words(_ request: String) -> String {
        var said = request.trimmingCharacters(in:CharacterSet(charactersIn:" ,.?!"))
        for start in ["hey siri","please","can you","could you","would you"] where said.lowercased().hasPrefix(start + " ") {
            said = String(said.dropFirst(start.count+1))
        }
        return said
    }
}

extension PhoneControl {
    /// A whole request that is only this control, so no model is needed.
    static func named(_ request: String) -> Self? {
        var said = request.plain
        for start in ["please ","can you ","could you ","opalo "] where said.hasPrefix(start) { said = String(said.dropFirst(start.count)) }
        if said.hasSuffix(" please") { said = String(said.dropLast(7)) }
        switch said {
        case "take a screenshot", "take screenshot", "screenshot", "screenshot this", "take a screenshot of this", "take a screenshot of this screen",
             "take a screenshot of this page", "take a screen shot", "capture the screen", "capture this screen": return .screenshot
        case "open control center", "open control centre", "open the control center", "open the control centre", "show control center", "show control centre": return .controlCenter
        case "open notifications", "show notifications", "show my notifications", "open my notifications", "open notification center", "open notification centre": return .notifications
        case "paste the screenshot", "paste screenshot", "paste that screenshot": return .pasteScreenshot
        case "volume up": return .volumeUp
        case "volume down": return .volumeDown
        case "lock my phone", "lock the phone", "lock my iphone", "lock the iphone", "lock the screen", "lock my screen": return .lock
        default: return nil
        }
    }
}

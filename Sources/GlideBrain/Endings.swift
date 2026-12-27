import Foundation
import GlideKit

/// A step that did not work, in words that help: what happened, then what to try. The names of our own inner steps never reach the user.
struct Stuck: Equatable {
    let title, detail: String

    init(_ step: String, _ why: String, _ l: Language) {
        func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        func named(_ p: String) -> String? { step.hasPrefix(p + " ") ? String(step.dropFirst(p.count + 1)) : nil }
        let other = say("Try again, or say it in other words.", "Réessayez, ou dites-le autrement.")
        if let (n, frozen) = Self.shut(why, of: step) {
            title = frozen ? say("\(n) is frozen", "\(n) ne répond plus") : say("\(n) is blocked", "\(n) est bloqué")
            detail = frozen ? say("Quit it and open it again, then try again.", "Quittez l’app et rouvrez-la, puis réessayez.")
                : say("Your own choices are in Settings, under Apps. Banks and password managers always stay blocked.", "Vos choix sont dans Réglages, sous Apps. Les banques et les gestionnaires de mots de passe restent toujours bloqués.")
            return
        }
        switch step {
        case "read", "wait", "move": (title, detail) = (why.hasSuffix(".") ? String(why.dropLast()) : why, other)        // the reason is already written for the user
        case "reflex": (title, detail) = (say("I tried this many times and it is still not done", "J’ai essayé plusieurs fois et ce n’est toujours pas fini"), say("Try again, or ask for one smaller step.", "Réessayez, ou demandez une étape plus petite."))
        case "no progress": (title, detail) = (say("I found no next step", "Je n’ai pas trouvé l’étape suivante"), other)
        case "grammar": (title, detail) = (say("I could not work out the next step", "Je n’ai pas pu déterminer l’étape suivante"), say("Try again, or ask for one smaller step.", "Réessayez, ou demandez une étape plus petite."))
        case "see", "show": (title, detail) = (say("I can’t see this window well enough", "Je ne vois pas assez bien cette fenêtre"), say("Bring it to the front or make it larger, then try again.", "Mettez-la devant ou agrandissez-la, puis réessayez."))
        case _ where named("look") != nil: (title, detail) = (say("I can’t see \(named("look")!)", "Je ne vois pas \(named("look")!)"), why.hasPrefix("no permission") ? Self.plain(why, of: step, l) : say("Check that its window is open, then try again.", "Vérifiez que sa fenêtre est ouverte, puis réessayez."))
        case _ where named("open") != nil && why.hasSuffix("did not open"): (title, detail) = (say("\(named("open")!) did not open", "\(named("open")!) ne s’est pas ouvert"), say("Open it yourself, then say \u{201C}continue\u{201D}.", "Ouvrez l’app vous-même, puis dites «\u{202F}continue\u{202F}»."))
        default: (title, detail) = (say("I could not do this step: ", "Je n’ai pas pu faire cette étape\u{00A0}: ") + step, Self.plain(why, of: step, l))
        }
    }

    /// The app a step ran into because it is blocked or frozen, from the words the model gets.
    private static func shut(_ why: String, of step: String) -> (app: String, frozen: Bool)? {
        let w = why.hasPrefix(step + ": ") ? String(why.dropFirst(step.count + 2)) : why
        for (tail, frozen) in [(" is blocked, do not try it again", false), (" is frozen, do not try it again", true)] where w.hasSuffix(tail) { return (String(w.dropLast(tail.count)), frozen) }
        return nil
    }

    /// The reason without the parts that were written for the model.
    static func plain(_ why: String, of step: String, _ l: Language) -> String {
        func say(_ en: String, _ fr: String) -> String { l == .fr ? fr : en }
        var w = why.hasPrefix(step + ": ") ? String(why.dropFirst(step.count + 2)) : why
        for tail in [" Look again.", " Il faut regarder à nouveau."] where w.hasSuffix(tail) { w = String(w.dropLast(tail.count)) }
        let t = w.lowercased()
        if t.hasPrefix("not found") { return say("I could not find it. Check its name, then try again.", "Je ne l’ai pas trouvé. Vérifiez son nom, puis réessayez.") }
        if t.hasPrefix("no item e") { return say("It is no longer on the screen.", "Ce n’est plus à l’écran.") }
        if t.hasPrefix("not possible") { return say("I can’t do that here. Do this step yourself, then say \u{201C}continue\u{201D}.", "Je ne peux pas le faire ici. Faites cette étape vous-même, puis dites «\u{202F}continue\u{202F}».") }
        if t.hasPrefix("no permission") { return say("Your Mac has not allowed it. In Settings, under General, press Check next to Permissions.", "Votre Mac ne l’a pas autorisé. Dans Réglages, sous Général, appuyez sur Vérifier à côté d’Autorisations.") }
        return w.isEmpty || w.hasSuffix(".") || w.hasSuffix("?") ? w : w + "."
    }
}

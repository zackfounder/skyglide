import GlideKit
@testable import GlideBrain

/// Made up sentences somebody says while a task runs, and what a person would do with each. Written before the code that reads them.
/// `first` and `fresh` were both known while the rules were written. `blind` was written by another model that never saw the rules, after them.
enum Said {
    enum Want: String, CaseIterable { case add, amend, replace, new, wait, no, go, stop, status, back, drop }
    typealias Line = (Want, Language, String)
    private static func l(_ w: Want, _ l: Language, _ s: [String]) -> [Line] { s.map { (w, l, $0) } }

    static let first: [Line] = l(.amend, .en, [
        "No, the other one", "Actually make it blue", "No, I meant Milan, not Rome", "Wait, make it for two people", "Sorry, on Friday", "Not that one", "Actually, use Safari instead", "Make the title bigger",
        "No no, the second one", "In French please", "Wait no, 5 pm", "Don't send it", "And don't send it yet", "I mean the red folder", "Shorter", "With a picture of a cat instead", "Change it to Tuesday", "Oh wait, call it Budget 2027",
        "No, open it in Chrome", "Without the last sentence", "Actually no, make it green", "Never mind the blue, make it red", "Can you make it a bit shorter?", "That's the wrong Paul, take Paul Martin", "Use the cheaper one"])
        + l(.amend, .fr, ["Non, l'autre", "En fait mets-le en bleu", "Non, plutôt Milan", "Attends, pour deux personnes", "Pas celui-là", "Pardon, vendredi", "Je voulais dire le dossier rouge", "Fais-le plus court", "En anglais s'il te plaît",
        "Ne l'envoie pas", "Et ne l'envoie pas", "Utilise Safari plutôt", "Le deuxième", "Finalement en vert", "Non non, à 17 heures", "Change le titre", "Sans la dernière phrase", "Euh non, celui de Paul Martin", "Tu peux le faire plus grand ?", "Mets plutôt une photo de chat"])
        + l(.add, .en, ["And also buy milk", "Also add my brother", "And then close the window", "Oh and also write the date at the top", "While you're at it, check my calendar", "When you're done, open Notes", "After that, play some music", "Add a line that says thank you",
        "Plus the one from yesterday", "And tell me the price", "One more thing, put my name at the end", "Then save it", "Wait, also add the address", "No, also add two", "Save it on the desktop too", "And send it to Bob", "Open Notes as well"])
        + l(.add, .fr, ["Et ajoute du lait", "Aussi mon frère", "Et puis ferme la fenêtre", "Ah et mets la date en haut", "Tant que tu y es, regarde mon agenda", "Quand tu as fini, ouvre Notes", "Après ça, mets de la musique", "Ajoute une ligne qui dit merci", "Et dis-moi le prix", "Ensuite enregistre-le",
        "Attends, ajoute aussi l'adresse", "Et envoie-le à Bob", "Ouvre Notes aussi", "Encore une chose, mets mon nom à la fin"])
        + l(.wait, .en, ["Wait", "Wait a second", "Hold on", "Hold on a minute please", "Hang on", "Just a moment", "Pause", "No wait", "One second", "Wait wait wait", "Give me a second", "Stop for a second"])
        + l(.wait, .fr, ["Attends", "Attends deux secondes", "Une seconde", "Un instant", "Pause", "Non attends", "Mets-toi en pause", "Attendez", "Attends un peu", "Deux minutes"])
        + l(.go, .en, ["Go on", "Continue", "OK go ahead", "Keep going", "Thanks", "Perfect", "Never mind, go on", "Yes", "No, go on", "Hurry up", "That's right, continue"])
        + l(.go, .fr, ["Continue", "Vas-y", "C'est bon, continue", "Merci", "Reprends", "Parfait", "Tu peux continuer", "Oui", "Non c'est bon, vas-y", "Dépêche-toi"])
        + l(.stop, .en, ["Stop", "Stop it", "Cancel", "Never mind", "Forget it", "Cancel that", "No, stop", "That's enough", "Stop everything", "Leave it", "Actually never mind"])
        + l(.stop, .fr, ["Arrête", "Stop", "Laisse tomber", "Annule", "Oublie", "Non, arrête", "Ça suffit", "Annule tout", "Tant pis", "En fait laisse tomber"])
        + l(.back, .en, ["Go back one step", "Undo that", "Undo the last step", "Take back the last thing", "Go back two steps", "Undo that and press the other one", "No, undo that"])
        + l(.back, .fr, ["Reviens en arrière d'une étape", "Annule la dernière étape", "Reviens une étape en arrière", "Défais ça", "Annule la dernière action et prends l'autre", "Retourne deux étapes en arrière"])
        + l(.drop, .en, ["Never mind the last part", "Forget the last part", "Skip the last bit", "Leave out the last step", "Never mind the last part, just save it"])
        + l(.drop, .fr, ["Oublie la dernière partie", "Laisse tomber la fin", "Pas la dernière partie", "Ignore le dernier point"])
        + l(.replace, .en, ["Forget that, open Spotify", "Stop that and check my mail", "Never mind, play some jazz", "Change of plans, find a train to Lyon", "Cancel that and open YouTube"])
        + l(.replace, .fr, ["Laisse tomber, ouvre Spotify", "Arrête ça et regarde mes mails", "Oublie, mets du jazz", "Changement de plan, trouve un train pour Lyon", "Annule ça et ouvre YouTube"])
        + l(.no, .en, ["No", "That's wrong", "No that's not what I wanted"]) + l(.no, .fr, ["Non", "C'est pas ça", "Non c'est pas ce que je voulais"])
        + l(.status, .en, ["What are you doing?", "How far are you?", "Are you done?"]) + l(.status, .fr, ["Tu en es où ?", "Tu fais quoi ?", "T'as fini ?"])
        + l(.new, .en, ["Open Spotify", "What time is it in Tokyo?", "Find me a flight to Lisbon for next Friday and tell me the cheapest one"]) + l(.new, .fr, ["Ouvre Spotify", "Quelle heure est-il à Tokyo ?", "Cherche un hôtel à Rome"])

    static let fresh: [Line] = l(.amend, .en, ["Nope, the one below", "Sorry I meant Monday", "Hmm no, put it on the left", "Bigger please", "Actually let's do three slides", "Not the PDF, the Word file", "On second thought keep the old title", "For next week instead", "Hold on, it's Sara without an h",
        "Don't close the tab", "Make them all green", "To my mom, not my dad", "Rather in the morning"])
        + l(.amend, .fr, ["Nan, celui d'en dessous", "Excuse-moi, lundi", "Plutôt à gauche", "Plus gros", "En fait on va faire trois pages", "Pas le PDF, le fichier Word", "Finalement garde l'ancien titre", "Attends, c'est Sara sans h", "Ne ferme pas l'onglet", "Mets-les tous en vert", "Au lieu de ça prends le bleu", "C'est pas la bonne photo, prends celle de la plage"])
        + l(.add, .en, ["And put a border around it", "Also, reply to Emma", "Once you're finished, empty the draft", "Oh, and add the total", "Print it as well", "Next, rename the file", "Include the photos from Rome"])
        + l(.add, .fr, ["Et mets une bordure autour", "Réponds aussi à Emma", "Une fois que c'est fini, ouvre le calendrier", "Oh et ajoute le total", "Imprime-le aussi", "Puis renomme le fichier", "En plus il me faut les photos de Rome"])
        + l(.wait, .en, ["Hey, wait a minute", "Hold it", "Wait, let me think"]) + l(.wait, .fr, ["Minute", "Attends, je réfléchis", "Stop deux secondes"])
        + l(.go, .en, ["Alright, carry on", "Looks good", "Okay you can go on now"]) + l(.go, .fr, ["Allez, continue", "Super, merci", "C'est bien, continue comme ça"])
        + l(.stop, .en, ["Please stop", "Forget about it", "Drop it"]) + l(.stop, .fr, ["Arrête tout", "Non laisse", "C'est bon, arrête"])
        + l(.back, .en, ["Go back a step", "Undo the last two steps"]) + l(.back, .fr, ["Annule ce que tu viens de faire", "Reviens d'une étape"])
        + l(.drop, .en, ["Forget the last thing I said", "Drop the last part"]) + l(.drop, .fr, ["Oublie la dernière chose que j'ai dite", "Enlève la dernière partie"])
        + l(.replace, .en, ["Forget it, just open my calendar", "Scrap that, write a poem about the sea"]) + l(.replace, .fr, ["Oublie ça, écris un poème sur la mer", "Stop, ouvre plutôt mon calendrier"])
        + l(.status, .en, ["Where are you at?"]) + l(.status, .fr, ["C'est fini ?"]) + l(.new, .en, ["Show me the weather in Paris"]) + l(.new, .fr, ["Montre-moi la météo à Paris"])

    /// Written and labelled by Claude Sonnet, which was only told what the labels mean. Kept as it came.
    static let blind: [Line] = [
        (.add, .en, "Oh, and can you also book a table for two on Friday?"),
        (.add, .en, "While you're at it, rename those screenshots too."),
        (.add, .en, "Um, one more thing, send me the link when you're done."),
        (.add, .en, "Also throw in a quick summary at the top, yeah?"),
        (.add, .en, "Could you check the weather for Saturday as well?"),
        (.add, .en, "Ooh, and grab the parking info while you're in there."),
        (.add, .en, "After that, can you back up the whole folder?"),
        (.add, .en, "Plus I need a French version of it, on top of this one."),
        (.add, .en, "And, uh, remind me to call the plumber once that's sorted."),
        (.amend, .en, "No no, make it Tuesday, not Thursday."),
        (.amend, .en, "Actually, keep it under two hundred bucks."),
        (.amend, .en, "It's Katherine with a K, by the way."),
        (.amend, .en, "Hmm, use a less formal tone, it sounds super stiff."),
        (.amend, .en, "Put them in the Archive folder instead of the desktop."),
        (.amend, .en, "Only direct flights, please, I can't deal with layovers."),
        (.amend, .en, "The budget's from last year, you want the newer file."),
        (.amend, .en, "Make the headings bigger, like, way bigger."),
        (.amend, .en, "Wait, there'll be five of us, not four."),
        (.amend, .en, "Sort it by date rather than by name."),
        (.amend, .en, "Don't overwrite the original, work on a copy."),
        (.amend, .en, "Yeah so the hotel should be near the station, not the airport."),
        (.replace, .en, "Forget the flights, find me a train instead."),
        (.replace, .en, "Scrap that email, just draft a text to the landlord."),
        (.replace, .en, "Nah, leave the report, I need you to find my tax receipt now."),
        (.replace, .en, "Actually, never mind the hotel search, look up campsites instead."),
        (.wait, .en, "Hang on a sec, someone's at the door."),
        (.wait, .en, "Hold up, lemme think."),
        (.wait, .en, "Uh, pause right there for a minute."),
        (.go, .en, "Yep, looks good, carry on."),
        (.go, .en, "Sure, go for it."),
        (.go, .en, "Mm-hm, that works, keep going."),
        (.stop, .en, "Okay, stop, I don't need it anymore."),
        (.stop, .en, "You know what, just drop the whole thing."),
        (.stop, .en, "Cancel that, we're done here."),
        (.back, .en, "Oops, undo that last move."),
        (.back, .en, "Can you put those last two files back where they were?"),
        (.drop, .en, "Actually, skip the bit about printing it."),
        (.drop, .en, "You can forget that last part, the calendar invite, just do the rest."),
        (.status, .en, "How far along are you?"),
        (.no, .en, "Uh, that's not right."),
        (.add, .fr, "Ah, et tu peux aussi réserver un taxi pour demain matin ?"),
        (.add, .fr, "Tant que t'y es, renomme les photos de vacances."),
        (.add, .fr, "Euh, encore un truc, envoie-moi le lien à la fin."),
        (.add, .fr, "Et ajoute un petit résumé en haut, tant qu'à faire."),
        (.add, .fr, "Tu pourrais regarder la météo de dimanche en plus ?"),
        (.add, .fr, "Après ça, fais une sauvegarde du dossier."),
        (.add, .fr, "Il me faudrait aussi une version en anglais, en plus de celle-là."),
        (.add, .fr, "Oh, pis note que je dois rappeler le garagiste."),
        (.add, .fr, "Profites-en pour vérifier les horaires de la piscine."),
        (.amend, .fr, "Non non, c'est mercredi, pas mardi."),
        (.amend, .fr, "En fait, faut que ça reste sous les cent balles."),
        (.amend, .fr, "Mathys, ça s'écrit avec un y."),
        (.amend, .fr, "Mets un ton plus détendu, là ça fait trop coincé."),
        (.amend, .fr, "Range-les dans Archives plutôt que sur le bureau."),
        (.amend, .fr, "Que des vols directs, hein, les escales j'en peux plus."),
        (.amend, .fr, "C'est pas le bon fichier, prends celui de cette année."),
        (.amend, .fr, "On sera six, finalement, pas quatre."),
        (.amend, .fr, "Classe-les par date au lieu de par nom."),
        (.amend, .fr, "Touche pas à l'original, bosse sur une copie."),
        (.amend, .fr, "L'hôtel, je le veux près de la gare, pas de l'aéroport."),
        (.amend, .fr, "Euh, la police est trop petite, grossis-la un peu."),
        (.replace, .fr, "Laisse tomber l'avion, cherche-moi un train à la place."),
        (.replace, .fr, "Oublie le mail, rédige plutôt un SMS pour le proprio."),
        (.replace, .fr, "Bon, lâche le rapport, retrouve-moi ma facture d'électricité maintenant."),
        (.replace, .fr, "Finalement pas de resto, trouve-moi plutôt un traiteur."),
        (.wait, .fr, "Attends deux secondes, on sonne."),
        (.wait, .fr, "Bouge pas, je réfléchis."),
        (.wait, .fr, "Euh, mets en pause un instant."),
        (.go, .fr, "Ouais, nickel, continue."),
        (.go, .fr, "Vas-y, fonce."),
        (.go, .fr, "Mmh, ça me va, tu peux poursuivre."),
        (.stop, .fr, "C'est bon, arrête tout, j'en ai plus besoin."),
        (.stop, .fr, "Laisse tomber, on arrête là."),
        (.stop, .fr, "Annule, c'est plus la peine."),
        (.back, .fr, "Oups, annule ce que tu viens de faire."),
        (.back, .fr, "Remets les deux derniers fichiers où ils étaient."),
        (.drop, .fr, "En fait, pas besoin de l'imprimer à la fin."),
        (.drop, .fr, "Le dernier truc, l'invitation, oublie, mais fais le reste."),
        (.status, .fr, "T'en es où, là ?"),
        (.no, .fr, "Ah non, c'est pas ça du tout."),
    ]

    /// The same from Claude Opus, for speech without punctuation. It came last.
    static let spoken: [Line] = [
        (.add, .en, "oh and also put the date at the top"),
        (.add, .en, "can you check the bus times too while you're at it"),
        (.add, .en, "um and then send it to my science group when it's done"),
        (.add, .en, "also make a copy of that folder on the usb stick"),
        (.add, .en, "wait also find me a cheap hotel near there"),
        (.add, .en, "and like add a picture of a volcano on page two"),
        (.add, .en, "plus can you look up what time the pool closes"),
        (.add, .en, "oh yeah one more thing rename the photos by month"),
        (.add, .en, "and after that make me a little quiz on it"),
        (.amend, .en, "no make it shorter like half a page"),
        (.amend, .en, "actually it's thursday not tuesday"),
        (.amend, .en, "uh not that folder the one called holidays"),
        (.amend, .en, "can you make it sound less like a robot wrote it"),
        (.amend, .en, "I said fifteen people not fifty"),
        (.amend, .en, "bro that's way too formal it's for my friend"),
        (.amend, .en, "do it in blue instead of red"),
        (.amend, .en, "only look for ones under twenty bucks"),
        (.amend, .en, "wait no the train has to leave after four"),
        (.amend, .en, "it's spelled with a k not a c"),
        (.amend, .en, "put the pictures on the left side not the right"),
        (.amend, .en, "hmm use the newer version of the file not the old one"),
        (.replace, .en, "forget the essay just find me a pasta recipe"),
        (.replace, .en, "nah leave the photos and do my math slides instead"),
        (.replace, .en, "actually scrap that look up movie times for tonight"),
        (.replace, .en, "stop with the hotel thing and write the email to my coach first"),
        (.wait, .en, "hold on a sec my mom's calling me"),
        (.wait, .en, "wait wait don't do anything yet"),
        (.wait, .en, "pause for a minute I gotta check something"),
        (.go, .en, "yeah that's good keep going"),
        (.go, .en, "yep do it"),
        (.go, .en, "okay cool carry on"),
        (.stop, .en, "okay stop I don't need it anymore"),
        (.stop, .en, "never mind just cancel the whole thing"),
        (.stop, .en, "nah forget it we're done"),
        (.back, .en, "undo that last thing you did"),
        (.back, .en, "uh go back to how it was before you changed the title"),
        (.drop, .en, "actually don't bother with the last bit just do the rest"),
        (.drop, .en, "do all that but skip the sending part at the end"),
        (.status, .en, "how much have you got left"),
        (.no, .en, "no that's not right"),
        (.add, .fr, "ah et rajoute aussi une petite conclusion"),
        (.add, .fr, "et tant que t'y es regarde la météo pour samedi"),
        (.add, .fr, "euh et après tu l'envoies à mon groupe d'histoire"),
        (.add, .fr, "mets aussi mon numéro de classe en haut"),
        (.add, .fr, "et cherche-moi aussi un resto pas cher à côté"),
        (.add, .fr, "oh et faut aussi trier les vidéos par date"),
        (.add, .fr, "du coup tu peux aussi me faire une version imprimable"),
        (.add, .fr, "en plus de ça trouve-moi deux images de dauphins"),
        (.add, .fr, "ah ouais et mets un rappel pour demain matin"),
        (.amend, .fr, "non c'est pour dimanche pas samedi"),
        (.amend, .fr, "fais plus court genre dix lignes max"),
        (.amend, .fr, "euh pas ce dossier-là celui qui s'appelle musique"),
        (.amend, .fr, "en fait on sera six pas quatre"),
        (.amend, .fr, "c'est trop sérieux là mets un ton plus cool"),
        (.amend, .fr, "attends non le départ c'est de Lyon pas de Paris"),
        (.amend, .fr, "écris-le en anglais plutôt"),
        (.amend, .fr, "ça prend deux l pas un seul"),
        (.amend, .fr, "mets le titre en vert au lieu du noir"),
        (.amend, .fr, "prends que les trucs à moins de trente euros"),
        (.amend, .fr, "nan mais utilise des mots plus simples c'est pour mon petit frère"),
        (.amend, .fr, "le tableau faut le mettre au début pas à la fin"),
        (.replace, .fr, "laisse tomber l'exposé cherche-moi plutôt un cadeau pour ma sœur"),
        (.replace, .fr, "oublie les billets et corrige ma rédac à la place"),
        (.replace, .fr, "en fait arrête le tri des photos et trouve-moi une recette de crêpes"),
        (.replace, .fr, "nan on s'en fout de l'hôtel fais-moi plutôt mon planning de révisions"),
        (.wait, .fr, "attends deux secondes je reviens"),
        (.wait, .fr, "bouge pas y a quelqu'un à la porte"),
        (.wait, .fr, "euh mets en pause je vérifie un truc"),
        (.go, .fr, "ouais nickel continue"),
        (.go, .fr, "vas-y c'est bon"),
        (.go, .fr, "ok ça me va"),
        (.stop, .fr, "c'est bon arrête tout j'en ai plus besoin"),
        (.stop, .fr, "laisse tomber finalement"),
        (.stop, .fr, "annule tout tant pis"),
        (.back, .fr, "annule ce que tu viens de faire"),
        (.back, .fr, "euh reviens à la version d'avant s'te plaît"),
        (.drop, .fr, "en fait la dernière partie fais-la pas mais garde le reste"),
        (.drop, .fr, "fais tout sauf l'envoi à la fin"),
        (.status, .fr, "t'en es où là"),
        (.no, .fr, "mais non c'est pas ça"),
    ]

    /// The last set, again from Claude Sonnet. No rule was written after it.
    static let last: [Line] = [
        (.add, .en, "while you're in there can you also grab the parking info"),
        (.add, .en, "oh and uh flag anything over two hundred bucks"),
        (.add, .en, "once that's sorted, shoot Priyanka a heads up too"),
        (.add, .en, "I'm gonna want a little summary at the top as well"),
        (.add, .en, "might as well color code the late ones while you're at it"),
        (.add, .en, "tack on a column for who signed off"),
        (.add, .en, "hmm, after this one there's also the Dublin folder to tidy"),
        (.add, .en, "throw a backup copy on the shared drive too yeah"),
        (.add, .en, "and like, stick the confirmation number in my calendar"),
        (.amend, .en, "make it the Thursday not the Tuesday"),
        (.amend, .en, "ugh no it's Halvorsen with an e"),
        (.amend, .en, "a bit less stiff, these are people I have lunch with"),
        (.amend, .en, "aisle seat though, I can't do the middle"),
        (.amend, .en, "hang the dates on the European format for this one"),
        (.amend, .en, "the budget's actually fifteen hundred, not twelve"),
        (.amend, .en, "um can you keep it to one page"),
        (.amend, .en, "sort them by client instead of by date"),
        (.amend, .en, "that's last year's template you've got open"),
        (.amend, .en, "copy the files don't move them"),
        (.amend, .en, "we're flying out of Gatwick, I should've said"),
        (.amend, .en, "kinda want it in bullet points rather than that wall of text"),
        (.replace, .en, "forget the hotel thing, find me a train to Leeds instead"),
        (.replace, .en, "you know what, ditch the memo and draft an apology email"),
        (.replace, .en, "scrap the spreadsheet cleanup I need the invoice from March tracked down now"),
        (.replace, .en, "never mind translating it, just ring up a list of local translators for me"),
        (.wait, .en, "hang fire a sec"),
        (.wait, .en, "ooh hold that thought, my phone's going"),
        (.wait, .en, "gimme two minutes before you touch anything else"),
        (.go, .en, "yep that'll do nicely, carry on"),
        (.go, .en, "sure sure, run with it"),
        (.go, .en, "no notes, keep cracking"),
        (.stop, .en, "you can down tools on this one"),
        (.stop, .en, "honestly let's just leave it there"),
        (.stop, .en, "nah I'm calling it, don't bother anymore"),
        (.back, .en, "ooh put that paragraph back how it was"),
        (.back, .en, "can we rewind the last two moves"),
        (.drop, .en, "actually skip the bit about the car rental"),
        (.drop, .en, "that last thing I asked for, the chart, don't worry about it"),
        (.status, .en, "how much longer are we talking"),
        (.no, .en, "yeah that's not right"),
        (.add, .fr, "tant que tu y es regarde aussi les horaires de la navette"),
        (.add, .fr, "ah et, mets Théophile en copie en plus"),
        (.add, .fr, "faudra aussi me sortir le total par trimestre"),
        (.add, .fr, "après ça j'aurai le dossier photos à te faire ranger aussi"),
        (.add, .fr, "rajoute une petite ligne pour les remerciements"),
        (.add, .fr, "euh pense à noter le code d'accès quelque part au passage"),
        (.add, .fr, "du coup tu peux me caler un rappel pour vendredi en prime"),
        (.add, .fr, "profites-en pour numéroter les pages"),
        (.add, .fr, "je voudrais également une version PDF à côté"),
        (.amend, .fr, "plutôt en fin d'après-midi le créneau"),
        (.amend, .fr, "attends c'est pas Lyon c'est Dijon"),
        (.amend, .fr, "fais-le en vouvoiement, je le connais à peine"),
        (.amend, .fr, "on sera sept et pas cinq"),
        (.amend, .fr, "hmm garde les originaux, travaille sur une copie"),
        (.amend, .fr, "un truc moins pompeux steuplaît"),
        (.amend, .fr, "le montant c'est hors taxes hein"),
        (.amend, .fr, "classe-les par ordre alphabétique plutôt"),
        (.amend, .fr, "t'as pris l'ancienne version du contrat là"),
        (.amend, .fr, "sans escale si possible, j'ai oublié de le préciser"),
        (.amend, .fr, "mets ça en tableau, en paragraphes c'est illisible"),
        (.amend, .fr, "la réunion dure une heure et demie pas une heure"),
        (.replace, .fr, "laisse tomber le resto, trouve-moi un traiteur à la place"),
        (.replace, .fr, "oublie le compte rendu il me faut l'ordre du jour de lundi là tout de suite"),
        (.replace, .fr, "en fait au lieu de réserver la salle envoie juste un lien visio"),
        (.replace, .fr, "bon le tri des mails on s'en fiche, occupe-toi plutôt de ma note de frais"),
        (.wait, .fr, "deux secondes, on m'appelle"),
        (.wait, .fr, "bouge plus, je vérifie un truc"),
        (.wait, .fr, "mets-toi en pause le temps que je relise"),
        (.go, .fr, "nickel, déroule"),
        (.go, .fr, "ouais ça me va très bien comme ça"),
        (.go, .fr, "vas-y fonce"),
        (.stop, .fr, "c'est bon on arrête les frais"),
        (.stop, .fr, "tu peux lâcher l'affaire, j'en ai plus besoin"),
        (.stop, .fr, "allez, on s'en tient là pour ce truc"),
        (.back, .fr, "oula remets le fichier où il était"),
        (.back, .fr, "annule-moi les deux dernières modifs"),
        (.drop, .fr, "pour la dernière partie, le graphique, pas la peine"),
        (.drop, .fr, "finalement zappe l'histoire du taxi à la fin"),
        (.status, .fr, "t'en es à combien là"),
        (.no, .fr, "mouais, c'est pas ça du tout"),
    ]

    static func kind(_ s: Steer) -> Want {
        switch s { case .new: .new; case .add: .add; case .amend: .amend; case .replace: .replace; case .wait: .wait; case .no: .no; case .go: .go; case .stop: .stop; case .status: .status; case .back: .back; case .drop: .drop }
    }
    /// What the code did before: a few fixed words stop or undo, and everything else cuts the task and asks a model with both requests.
    static func before(_ s: String) -> Set<Want> {
        if FollowUp.isDrop(s) { return [.stop] }
        if FollowUp.isUndo(s) { return [.back] }
        return [.amend, .replace, .new]
    }
}

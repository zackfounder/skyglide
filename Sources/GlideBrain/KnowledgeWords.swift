import Foundation

/// How a note and a question are brought to the same words: no accents, no endings, and one word for the same thing in English and French.
enum KnowledgeWords {
    private static func set(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }
    private static let small = set("a an the of to in at on for and or is are was were be been do does did not no my our your i im me we you it its he she they this that these those with from by as so if then than there here un une le la les l de du des d au aux en et ou est sont etait suis ai as mon ma mes notre nos votre vos ton ta tes je j m il elle on nous vous ce cet cette ces c s que qui qu ne n pas plus dans sur pour par chez t se sa son ses leur leurs y don doesn isn re ve ll am has have had avait avoir etre")
    /// Words of a request that say nothing about which note it needs.
    private static let asking = set("what which where when who whom whose how why tell show find look search give get know remember please can could would should will want need much many long say said write written wrote note notes about according quel quelle quels quelles quoi ou quand comment combien pourquoi dis montre trouve cherche donne sais peux veux voudrais faut est-ce note notes ecrit s'il plait again exactly name called appelle s'appelle use using many fois did there all any some every le tout tous toute did go going let lets make made take put")
    private static let pairs = """
    rent loyer | landlord proprietaire proprio | flat apartment appartement appart logement | house maison | neighbour neighbor voisin voisine | key cle clef | invoice bill facture | price cost prix cout tarif | money argent | bank banque | insurance assurance assureur insurer | tax impot | contract contrat | meeting reunion | appointment rendez-vous rdv | doctor medecin docteur gp | dentist dentiste | school ecole | teacher professeur prof | exam examen | homework devoir | class cours lesson | grade mark
    recipe recette | flour farine | sugar sucre | butter beurre | egg oeuf | milk lait | oven four | cake gateau | dinner diner supper | lunch dejeuner | breakfast petit-dejeuner | cheese fromage | bread pain | trip travel voyage journey | flight vol | train | ticket billet | hotel | luggage bagage suitcase valise | passport passeport | holiday vacation vacance | beach plage | car voiture | bike bicycle velo | garage | address adresse | phone telephone tel mobile | email mail courriel
    birthday anniversaire | wedding mariage | gift present cadeau | friend ami amie copain copine | wife femme epouse | husband mari epoux | sister soeur | brother frere | mother mere maman mom mum | father pere papa dad | daughter fille | son fils | child kid enfant children | grandmother grandma mamie | grandfather grandpa papi | dog chien | cat chat | allergy allergic allergique allergie | medicine medicament medication | size taille | shoe chaussure | shirt chemise | color colour couleur | favorite favourite prefere preferee
    work job travail boulot | boss manager patron chef | colleague collegue coworker | team equipe | customer client | company entreprise societe firm | office bureau | project projet | deadline echeance | launch lancement | budget | goal objectif | decision | idea idee | book livre | movie film | song chanson | music musique | game jeu | garden jardin | plant plante | water eau arroser | tomato tomate | potato pomme-de-terre patate | winter hiver | summer ete | spring printemps | autumn fall automne
    monday lundi | tuesday mardi | wednesday mercredi | thursday jeudi | friday vendredi | saturday samedi | sunday dimanche | january janvier | february fevrier | march mars | april avril | may mai | june juin | july juillet | august aout | september septembre | october octobre | november novembre | december decembre | week semaine | month mois monthly mensuel | year an annee | morning matin | evening soir | street rue | city ville town | country pays | language langue | subscription abonnement | screen ecran | charger chargeur | printer imprimante | warranty garantie | repair reparation reparer fix | plumber plombier | boiler chaudiere | wifi wi-fi | network reseau
    rehearsal repetition practice | choir chorale | hedge haie | trim tailler prune | flower fleur | lawn pelouse gazon | roof toit | kitchen cuisine | bathroom salle-de-bain | bedroom chambre | furniture meuble | bed lit | chair chaise | bulb ampoule | battery batterie | tyre tire pneu | fuel petrol essence | museum musee | wine vin | beer biere | chicken poulet | fish poisson | meat viande | vegetable legume | salt sel | garlic ail | onion oignon | soup soupe | hospital hopital | vaccine vaccin vaccination | blood sang | knee genou | tooth dent teeth | glasses lunettes | uncle oncle | aunt tante | nephew neveu | speech discours | report rapport | chapter chapitre | author auteur writer | painting peinture | guitar guitare | violin violon | dance danse | swim natation nager | salary salaire pay | saving epargne economies | debt dette | loan emprunt | refund remboursement | receipt recu | delivery livraison | parcel package colis | weight poids | height hauteur | wood bois | wall mur | neighbourhood quartier | supplier fournisseur | supervisor supervise directeur | allergen avoid eviter
    """
    private static let same: [String: String] = { var d: [String: String] = [:]; for g in pairs.split(whereSeparator: { $0 == "|" || $0 == "\n" }) { let w = g.split(separator: " ").map { stem($0.replacingOccurrences(of: "-", with: "")) }; for x in w.dropFirst() where d[x] == nil { d[x] = w[0] } }; return d }()

    /// Light and the same on both sides, which is all that counts.
    static func stem(_ s: String) -> String {
        var w = s; guard w.count > 3, !w.contains(where: \.isNumber) else { return w }
        func cut(_ e: String, _ least: Int, _ to: String = "") -> Bool { guard w.count >= least, w.hasSuffix(e) else { return false }; w = String(w.dropLast(e.count)) + to; return true }
        if cut("ies", 5, "y") || cut("aux", 6, "al") { return w }
        if w.hasSuffix("s"), !w.hasSuffix("ss") { w.removeLast() }
        if cut("ing", 6) || cut("ee", 6) || cut("ed", 5) || cut("er", 6) || cut("ez", 5) || cut("e", 4) { if w.count > 3, let l = w.last, w.dropLast().last == l, !"aeiouls".contains(l) { w.removeLast() } }
        return w
    }
    static func tokens(_ s: String) -> [String] {
        var f = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        for (a, b) in [("rendez-vous", "rendezvous"), ("rendez vous", "rendezvous"), ("wi-fi", "wifi"), ("wi fi", "wifi"), ("petit-dejeuner", "petitdejeuner"), ("petit dejeuner", "petitdejeuner"), ("salle de bain", "salledebain"), ("pomme de terre", "pommedeterre"), ("pommes de terre", "pommedeterre")] where f.contains(a) { f = f.replacingOccurrences(of: a, with: b) }
        return f.split { !$0.isLetter && !$0.isNumber }.compactMap { p in
            let w = String(p); if small.contains(w) || (w.count == 1 && !w.first!.isNumber) { return nil }
            let t = stem(w); return same[t] ?? t
        }
    }
    private static let askingStems = Set(asking.map(stem))
    /// The words of a request that a note could hold.
    static func wanted(_ s: String) -> [String] { var seen = Set<String>(); return tokens(s).filter { !askingStems.contains($0) && seen.insert($0).inserted } }

    /// Words that fit almost any question. They count, but little.
    static let vague: Set<String> = Set("time day date heure jour place number new nouveau good best like love way thing kind sort start end begin old big small first last next prochain dernier".split(separator: " ").flatMap { tokens(String($0)) })

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    static func fold(_ s: String) -> String { MemoryCommand.fold(MemoryCommand.tidy(s)) }
    private static let personal = rx("\\b(?:my|mine|our|ours|i|i'm|i've|me|we|us|mon|ma|mes|notre|nos|je|j'\\w+|moi|nous|notes?|vault|journal|second brain|deuxieme cerveau)\\b")
    private static let handling = rx("^(?:please |can you |could you |peux tu |tu peux )*(?:open|close|quit|click|press|scroll|play|pause|stop|resume|mute|unmute|minimi[sz]e|maximi[sz]e|switch|go (?:to|back)|next|previous|skip|turn|take a screenshot|screenshot|zoom|undo|redo|copy|paste|select|hide|empty|lock|refresh|reload|type|ouvre|ferme|quitte|clique|appuie|defile|joue|mets|reduis|agrandis|passe|va |reviens|suivant|precedent|baisse|monte|coupe|augmente|diminue|annule|copie|colle|selectionne|masque|vide|verrouille|recharge|actualise|tape)\\b")
    static func isPersonal(_ s: String) -> Bool { has(personal, fold(s)) }
    /// "Open Notes", "scroll down", "play": the notes have nothing to add, so nobody looks.
    static func isPlainHandling(_ s: String) -> Bool { guard s.count < 400 else { return false }; let f = fold(s); return has(handling, f) && !has(personal, f.replacingOccurrences(of: "\\b(?:the )?notes?(?: app)?$", with: "", options: .regularExpression)) }
    private static let form = rx("\\b(?:fill|form|forms|sign up|signup|register|registration|checkout|enrol\\w*|remplis|remplir|remplissez|formulaire|inscri\\w+|champs?|fields?)\\b"), writing = rx("\\b(?:write|draft|reply|respond|email|letter|message|sign|bio|cover letter|ecris|ecrire|redige\\w*|reponds?|repondre|lettre|mail|courriel|signe\\w*)\\b")
    static func isForm(_ s: String) -> Bool { has(form, fold(s)) }
    static func isWriting(_ s: String) -> Bool { has(writing, fold(s)) }
}

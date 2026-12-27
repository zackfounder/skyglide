import XCTest
import GlideKit
@testable import GlideBrain

/// What people say to the Mac all day, and what they say to a designer. The first must never become a design or change one; the second must.
/// The poster that is open in these tests: "Make a poster for my school concert with a big guitar", its date still missing.
final class DesignWordsTests: XCTestCase {
    static let ordinary = """
    set the price in the spreadsheet to 20
    add a line to my essay
    change the date of my dentist appointment to Friday
    change my address on Amazon
    write my name in the form
    Give me the website of the Louvre
    I need the website of my dentist
    I want the Nike website
    Donne-moi le menu du restaurant Chez Paul
    Give me the slides from the meeting
    I need the certificate from my email
    Make my desktop wallpaper a photo of the sea
    Build me a website with Claude Code
    I need a website where I can watch old films
    I want a website that compares flights
    I need a certificate from my doctor
    Create an invitation link for the group
    Make a website blocker for Chrome
    Make sure the logo is in the folder
    Do the slides for Monday have page numbers
    Make the website load faster
    Create a LinkedIn post about my new job
    Build a landing page in React with Cursor
    Make a logo with ChatGPT
    Give me the poster I made yesterday
    I need the flyer Lea sent me
    Give me the logo file from Paul
    I want my business cards delivered on Monday
    call Paul instead
    open Chrome instead
    show me another hotel
    give me another idea for dinner
    make the room warmer
    turn the lights red
    more information about the train
    louder
    I don't like the weather today
    it's in my bag
    in 5 minutes
    at 5 call mum
    Monday meeting at 3 with Lea
    the address is wrong on my order
    change the name of the file to report
    put the date in my calendar
    write a text to Paul
    delete my post
    add a slide to my presentation
    remove the picture from the document
    change the font in my essay to Arial
    fix the text of my cover letter
    replace the word cat with dog in the document
    set the time of my alarm to 7
    move the picture to the photos folder
    add a card to my Trello board
    change the title of the song
    use the card ending in 4242
    make the text in this article bigger
    add the address to my contacts
    keep the place in the queue
    change the line to metro 4
    increase the price of my listing by 5 euros
    write a page about dogs
    add a date to the invoice
    make a table of the prices
    what's the date
    put the price in cell B4
    make it a meeting with Paul at 3
    try another restaurant
    add a name to the guest list
    set the background music to jazz
    Donne-moi le site de la mairie
    Je veux le site de la SNCF
    J'ai besoin du certificat de travail que Paul m'a envoyé
    Donne-moi les diapos de la réunion
    Je veux un site pour regarder des films
    J'ai besoin d'un certificat médical
    Mets une photo de la mer en fond d'écran
    Fais-moi un site avec Claude Code
    Crée un lien d'invitation pour le groupe
    Il me faut le logo que Léa m'a envoyé
    change la date de mon rendez-vous chez le dentiste à vendredi
    mets le prix dans le tableau à 20
    ajoute une ligne à ma rédaction
    change mon adresse sur Amazon
    écris mon nom dans le formulaire
    plus tard
    plus d'infos sur le train
    moins fort
    montre-moi un autre hôtel
    appelle Paul plutôt
    ouvre Chrome à la place
    je n'aime pas la pluie
    c'est à Paul de payer
    dans 5 minutes
    à 8 h réveille-moi
    ajoute la date dans mon agenda
    supprime ma carte bancaire
    change le nom du fichier
    remplace le mot chat par chien dans le document
    mets la lumière en rouge
    écris un texte à Léa
    essaie une autre adresse
    change le titre de la chanson
    corrige le texte de ma lettre
    """
    static let requests = """
    Make a poster for my school concert
    Design a logo for a bakery called Miette
    Make a landing page for my app Plume
    Create a website for my pottery studio
    I need a flyer for our garage sale on Saturday
    I want a logo for my surf school
    Give me a birthday card for Hugo who loves dinosaurs
    I'd like a poster about recycling
    I want to make a poster for the chess club
    Can you design a business card for Lea Martin, architect
    Make an Instagram post for my café
    Draw me a wallpaper of the sea at night
    Create a certificate for the winner of our spelling contest
    Design my wedding invitation
    Make a banner for my shop
    Please create a book cover for a novel called Salt
    Make a slide about volcanoes
    Make a big bold red poster that says No parking
    Let's design a logo for my band
    Make a menu for my restaurant Chez Paul
    Make a website banner for my bakery
    Fais-moi une affiche pour la fête de l'école
    Crée un logo pour ma boulangerie
    J'ai besoin d'une affiche pour un vide-grenier
    Je voudrais un logo moderne pour mon groupe
    Il me faut un flyer pour la brocante
    Je veux créer une affiche pour le tournoi
    Dessine une carte d'anniversaire pour Claude
    Fais une diapo sur les volcans
    Donne-moi une idée de logo pour mon café
    Crée une publication Instagram pour mon café
    Fais un site web pour mon salon de coiffure
    """
    static let changes = """
    make it darker
    make it a bit more playful
    a bit bigger
    darker please
    change the title to Winter Concert
    change the date to Friday
    make the title bigger
    make the guitar smaller
    remove the guitar
    replace the guitar with a piano
    use a different font
    add the price, 5 euros
    the date is 12 June
    12 June at 7 pm in the town hall
    put the date at the bottom
    add a border
    less text
    more contrast
    try another version
    make it square
    use blue instead of green
    change the background to dark blue
    move the title to the left
    I don't like the colours
    add some stars around the title
    change the date of the concert to Friday
    make it darker and add a border
    make the text on the poster bigger
    plus sombre
    rends-la plus sombre
    change le titre
    change le titre en Concert d'hiver
    ajoute la date en bas
    mets un fond bleu
    enlève la guitare
    mets le titre en rouge
    la date est le 12 juin
    essaie une autre police
    moins de texte
    remplace la guitare par un piano
    """
    /// Written after the rules and run on them once before anything was corrected: 0 of 66 caught, 7 of 55 missed.
    static let ordinaryLater = """
    set the title of the spreadsheet to Budget
    add a comment to the pull request
    change my password
    change the wallpaper on my iPad
    put my name on the waiting list
    add butter
    remove the last paragraph
    move the meeting to Friday
    make a call to the school
    draw a line under this conversation
    I want the recipe with fewer calories
    give me the menu of the cafeteria
    I need a menu translator
    do you have a picture of the sea
    get the logo of our school from the website
    create a card in Trello
    make a poster in Photoshop
    show the poster in Finder
    what is the best font for a poster
    use the blue pen
    keep the lights blue
    make the coffee stronger
    make him a better offer
    less noise please
    bigger tip for the waiter
    warmer tomorrow
    the time is up
    the price is too high for me
    the place was great
    it's on the kitchen table
    it's at home
    Friday at 7 dinner with Lea
    12 June remind me of the concert
    add the concert to my diary
    delete the concert from Friday
    write the address on the envelope
    add the date to the file name
    put the image as my profile picture
    send the poster to the printer
    change the time zone to Paris
    change the text size on my phone
    change the colour of my car on the site
    try a different password
    play something more cheerful
    fix the button on the login screen
    crop this photo to a square
    fais une liste de prix
    donne-moi l'adresse du musée
    donne-moi le logo de Nike
    je veux un certificat de naissance
    je voudrais la carte du restaurant
    j'ai besoin d'une carte de bus
    mets de la musique douce
    mets le chauffage plus chaud
    rends le livre à Léa
    c'est à 5 minutes d'ici
    le prix est trop élevé
    la date est passée
    ajoute du lait
    change de sujet
    change la langue de mon téléphone
    fais plus vite
    écris une carte à mamie
    essaie une autre fois
    mets la date sur le contrat
    supprime le texte sélectionné
    """
    static let requestsLater = """
    make a poster for the winter market in Lyon, 5 December
    could you make me a logo for my podcast
    design a flyer about our yoga classes
    I would like an invitation for Mia's birthday party
    create a YouTube thumbnail for my cooking video
    make a business card for my dad, a plumber
    draw an illustration of a fox reading
    I need a banner for the football club
    make me a simple black and white logo for a barber
    create a landing page for a dog walking service
    make an app icon for a weather app
    create an album cover for my band Nightjar
    design a certificate for the best swimmer
    make a slide that explains photosynthesis
    fais-moi un logo pour une école de surf
    crée une carte de visite pour Paul Martin, plombier
    je veux une affiche pour le marché de Noël
    dessine un fond d'écran avec une baleine
    fais une invitation pour l'anniversaire de Mia
    prépare un prospectus pour nos cours de yoga
    crée une page web pour ma pension pour chiens
    j'aimerais une bannière pour le club de foot
    """
    static let changesLater = """
    can you make it lighter
    make the background green
    make the letters thicker
    change the colour of the title to red
    the title should be bigger
    it's too dark
    put the guitar on the right
    make the guitar red
    add the address at the bottom, 5 Mill Street
    the price is 5 euros
    Friday 12 June at 7 pm
    use a red background
    remove the line under the title
    add "Free entry" at the bottom
    make it look more professional
    center the title
    change the font
    make everything a bit bigger
    swap the guitar for a violin
    I don't like the font
    add our school logo
    a different background
    rends le titre plus grand
    mets la guitare à gauche
    change la couleur du fond en vert
    ajoute le prix, 5 euros
    c'est trop sombre
    agrandis le titre
    c'est le 12 juin à 19 h
    enlève la bordure
    mets-la en noir et blanc
    utilise du bleu à la place du vert
    """
    /// A second set, run once after those corrections: 2 of 54 caught, 5 of 36 missed.
    static let ordinaryLast = """
    change the name of my wifi network to Home
    set the date on the camera
    put the title in bold in Word
    make the headline of my email shorter
    change the background of this slide deck in Keynote
    add the date of the exam to my planner
    remove the background noise from the recording
    make the window smaller
    add a photo to the album
    rename the picture to beach
    delete the photos from yesterday
    make a note of the address
    put the photo of Lea on my desktop
    change the price of the tickets on the shop page
    make the font on this website bigger
    use the other card
    less sugar in the recipe
    bigger font in Terminal
    brighter screen
    the name on the invoice is wrong
    the date for the exam is 12 June
    Saturday at 3 with the dentist
    at the library on Friday I have an exam
    I need the logo in the shared drive
    give me a list of logos
    give me a quote for a website
    I want a refund for the poster
    make a backup of my website
    create an account on the website
    build the app and run the tests
    create a new branch called logo
    make a payment for the flyer
    design review at 4 with Paul
    draw the curtains
    generate a password for the website
    prepare the certificate for the server
    make an appointment for the banner printing
    change my business card address with the bank
    donne-moi les horaires de la bibliothèque
    je veux voir le site de la fac
    fais une capture de la page
    fais une recherche sur les logos
    crée un dossier pour les affiches
    crée un compte sur le site
    mets le nom de Paul dans mes contacts
    change l'heure de mon réveil à 7 h
    ajoute une photo dans l'album
    supprime les photos d'hier
    change la police dans Pages
    mets la page en plein écran
    samedi à 15 h chez le dentiste
    plus de lumière dans le salon
    le nom sur la facture est faux
    enlève le son
    """
    static let requestsLast = """
    make a poster for a blood donation day
    design an icon for my notes app
    create a menu for our food truck, tacos and burritos
    I'd like a wallpaper with a mountain lake
    make a Christmas card for my grandparents
    create a banner for my YouTube channel
    make a web page for our village festival
    draw a drawing of two cats
    make a square Instagram post about our summer sale
    make a funny birthday card for Tom
    fais une affiche pour une collecte de sang
    crée un diplôme pour le meilleur grand-père
    fais une carte de Noël pour mes grands-parents
    j'ai besoin d'un logo pour mon food truck
    dessine-moi une illustration d'un renard
    crée une miniature YouTube pour ma vidéo de cuisine
    crée une couverture pour mon livre de recettes
    """
    static let changesLast = """
    make the background darker
    change the heading to Open Air Night
    put the price in red
    make the concert date bigger
    remove the button
    add a red frame around the title
    make the text white
    the title should be in red
    move the guitar to the bottom right corner
    use a more modern font
    tickets are 5 euros
    the place is the town hall
    more space between the lines
    fais le titre plus petit
    mets la date en gras
    change le fond en bleu nuit
    ajoute des étoiles
    le prix est 5 euros
    c'est dans la salle des fêtes
    rends le texte plus lisible
    """
    static func lines(_ s: String) -> [String] { s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private func change(_ s: String) -> Bool { DesignRequest.isChange(s, missing: true, known: Self.poster) }
    /// Asked for in English and in French, as a user of each language would have.
    static let poster = DesignRequest.known(in: "Make a poster for my school concert with a big guitar. Fais une affiche pour le concert de l'école avec une grande guitare")

    func testOrdinaryWordsAreLeftAlone() {
        let all = Self.lines(Self.ordinary + "\n" + Self.ordinaryLater + "\n" + Self.ordinaryLast), start = all.filter { DesignRequest.canStartNow($0) }, open = all.filter { DesignRequest.canStartNow($0) || change($0) }
        print("WORDS ordinary \(all.count): caught with no design open \(start.count), with one open \(open.count)"); start.forEach { print("  START \($0)") }; open.filter { !start.contains($0) }.forEach { print("  CHANGE \($0)") }
        XCTAssertGreaterThanOrEqual(all.count, 80); XCTAssertEqual(open, [])
    }
    func testDesignersWordsAreUnderstood() {
        let a = Self.lines(Self.requests + "\n" + Self.requestsLater + "\n" + Self.requestsLast), b = Self.lines(Self.changes + "\n" + Self.changesLater + "\n" + Self.changesLast), noStart = a.filter { !DesignRequest.canStartNow($0) }, noChange = b.filter { !change($0) }, wrong = b.filter { DesignRequest.canStartNow($0) }
        print("WORDS requests \(a.count): missed \(noStart.count); changes \(b.count): missed \(noChange.count), taken for a new design \(wrong.count)"); (noStart + noChange).forEach { print("  MISSED \($0)") }
        XCTAssertGreaterThanOrEqual(a.count + b.count, 60); XCTAssertEqual(noStart, []); XCTAssertEqual(noChange, []); XCTAssertEqual(wrong, [])
    }
}

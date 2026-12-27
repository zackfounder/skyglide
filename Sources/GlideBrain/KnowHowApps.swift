import Foundation

/// The library. Every line was read on the page named beside it in December 2026; the French menu names come from the French page of the same guide, or from the string tables inside the app itself.
/// What could not be confirmed is left out. Only routes the safety rules let through without a card are named, so `key|cmd+shift+p` of VS Code is here as its menu, and the addresses of Google Maps that need `api=1` are not here at all. Nothing here ends in a message, a payment or a deletion.
/// Steps stand between backticks: a test sends each of them through the real gate.
extension KnowHow {
    private static let apple = "https://support.apple.com/guide/", google = "https://support.google.com/", microsoft = "https://support.microsoft.com/en-us/office/"
    private static let my = "\\s+(?:the\\s+|my\\s+|mon\\s+|ma\\s+|mes\\s+|l['\u{2019}]app(?:lication)?\\s+)?(?:apple\\s+)?"
    /// An app whose name is an ordinary word counts as named only after "in", "open", "dans", "ouvre" and the like.
    private static func the(_ names: String) -> String { "(?:in|into|to|on|with|using|from|open|launch|dans|sur|avec|depuis|ouvre|ouvrir|lance)" + my + "(?:\(names))" }
    /// "With numbers from 1 to 10" and "in pages 3 to 5" are no apps: after a looser word the name needs its capital, and no figure may follow.
    private static func plain(_ names: String) -> String { "(?:(?:in|open|launch|dans|ouvre|ouvrir|lance)" + my + "|(?:into|to|on|with|using|from|sur|avec|depuis)" + my + "(?=(?-i:\\p{Lu})))(?:\(names))(?!\\s+\\d)" }

    static let all: [KnowHow] = mac + work + web

    // MARK: Apple
    private static let mac: [KnowHow] = [
        KnowHow("finder", app: ["com.apple.finder"], [
            "Go to a folder: `key|cmd+shift+g`, set its path in the field, then return. The folder above: `key|cmd+up`. Back: `key|cmd+[`.",
            "Rename the selected item: `key|return` turns its name into a field; set it, then `key|return`.",
            "List view `key|cmd+2`, icons `key|cmd+1`, columns `key|cmd+3`. Size, kind and dates of the selected item: `key|cmd+i`.",
            "Look inside a file without opening it: `{menu|View|Show Preview}{menu|Présentation|Afficher l’aperçu}`. Selected files become one PDF with {Create PDF}{Créer un PDF} at the bottom of that pane.",
        ], from: ["https://support.apple.com/en-us/102650", apple + "mac-help/mchlp1144/mac", apple + "mac-help/mchle9f0a1b2/mac", apple + "mac-help/mchl21ac2368/mac"]),
        KnowHow("notes", app: ["com.apple.notes"], said: plain("notes"), start: "Notes: a new note is `key|cmd+n`.", [
            "A style acts on the paragraph with the cursor or the selected text: `{menu|Format|Title}{menu|Format|Titre}`, `{menu|Format|Heading}{menu|Format|Sous-titre}`, `{menu|Format|Body}{menu|Format|Corps}`, `{menu|Format|Checklist}{menu|Format|Liste de pointage}`, `{menu|Format|Bulleted List}{menu|Format|Liste à puces}`, `{menu|Format|Table}{menu|Format|Tableau}`.",
            "A note goes out as PDF or Markdown under {File, Export To}{Fichier, Exporter vers}.",
        ], from: [apple + "notes/apd46c25187e/mac", apple + "notes/apd1955d3b21/mac", apple + "notes/apd0a136b9cc/mac", apple + "notes/not201900c07/mac"]),
        KnowHow("reminders", app: ["com.apple.reminders"], said: the("reminders|rappels"), start: "Reminders: a new reminder is `key|cmd+n` in the list that is selected, a new list `key|cmd+shift+n`.", [
            "Quickest due date: write it in the title, such as Rent film on Friday at 4 pm, and press the suggested date that appears. Those two steps are all: leave the title as it is. Otherwise, with the reminder selected, `key|cmd+t` is due today and `key|cmd+k` this weekend.",
            "`key|cmd+]` makes the selected reminder a subtask of the one above, `key|cmd+[` undoes that.",
        ], from: [apple + "reminders/remn19b3424c/mac", apple + "reminders/remndc729e28/mac"]),
        KnowHow("calendar", app: ["com.apple.ical"], said: the("(?:apple )?calendar|calendrier"), start: "Calendar: a new event is `key|cmd+n`.", [
            "The plus button in the toolbar takes a new event as one sentence, such as Soccer game on Saturday from 11am-1pm: name, day and times are read from it. Then look at the day and time it made.",
            "`key|cmd+1` day, `key|cmd+2` week, `key|cmd+3` month, `key|cmd+4` year. `key|cmd+right` and `key|cmd+left` go to the next and previous one, `key|cmd+t` to today, `key|cmd+shift+t` to a date you set.",
            "Details of the selected event: `key|cmd+i`. Search: `key|cmd+f`.",
        ], from: [apple + "calendar/ical002/mac", apple + "calendar/icalwr13-events/mac"]),
        KnowHow("mail", app: ["com.apple.mail"], [
            "New message `key|cmd+n`, reply to the open one `key|cmd+r`. Both only open a draft.",
            "Search field: from: Ashley Rico names a sender, and AND, OR, NOT in capitals join words. Top Results come first. Nothing found: press {Search all mailboxes}{Rechercher dans toutes les boîtes aux lettres}, since only the open mailbox was searched.",
            "Attachments of the selected message: `{menu|File|Save Attachments…}{menu|Fichier|Enregistrer les pièces jointes…}`. `key|cmd+l` turns the filter of the list on and off.",
        ], from: [apple + "mail/mlhlb94f262b/mac", apple + "mail/mlhlp1003/mac", apple + "mail/mlhlp1123/mac"]),
        KnowHow("messages", app: ["com.apple.mobilesms", "com.apple.ichat"], [
            "New conversation `key|cmd+n`. Search all of them `key|cmd+f`. Pinned ones: `key|cmd+1` to `key|cmd+9`. The next one down: `key|ctrl+tab`.",
            "Return alone sends what is written, so a line break is `key|shift+return`.",
        ], from: [apple + "messages/ichtc78b3bff/mac"]),
        KnowHow("safari", app: ["com.apple.safari", "com.apple.safaritechnologypreview"], [
            "Tabs: `key|cmd+1` to `key|cmd+8` by place, `key|cmd+9` the last one, `key|ctrl+tab` the next one, `key|cmd+shift+t` opens the last closed one again.",
        ], from: [apple + "safari/cpsh003/mac"]),
        KnowHow("pages", app: ["com.apple.iwork.pages", "com.apple.pages"], said: plain("pages"), start: "Pages: `key|cmd+n` shows the templates to choose from.", [
            "PDF, Word or EPUB: `{menu|File|Export To|PDF…}{menu|Fichier|Exporter vers|PDF…}` with the format as last name. Then Save, the name without its ending, the place, and Export: two windows, not one.",
            "The start and the end of the text: `key|cmd+up`, `key|cmd+down`.",
        ], from: [apple + "pages/tanc0ffef022/mac", apple + "pages/tance1161f26/mac"]),
        KnowHow("numbers", app: ["com.apple.iwork.numbers", "com.apple.numbers"], said: plain("numbers"), start: "Numbers: `key|cmd+n` shows the templates to choose from.", [
            "Excel, CSV or PDF: `{menu|File|Export To|Excel…}{menu|Fichier|Exporter vers|Excel…}` with the format as last name. Then Save, the name without its ending, the place, and Export: two windows, not one.",
            "Sort: hover| the letter of the column, press the arrow beside it, then {Sort Ascending}{Trier en ordre croissant} or the one below. Cells merged across rows hide these choices.",
            "New sheet `key|cmd+shift+n`. Sheets by place: `key|cmd+1` to `key|cmd+7`.",
        ], from: [apple + "numbers/tana45192591/mac", apple + "numbers/tan3b922d4ad/mac", apple + "numbers/tanb46cee2b1/mac"]),
        KnowHow("keynote", app: ["com.apple.iwork.keynote", "com.apple.keynote"], said: the("keynote"), start: "Keynote: `key|cmd+n` shows the themes to choose from.", [
            "PDF, PowerPoint or images: `{menu|File|Export To|PowerPoint…}{menu|Fichier|Exporter vers|PowerPoint…}` with the format as last name. Then Save, the name without its ending, the place, and Export: two windows, not one.",
            "New slides appear below the slide selected at the left. First and last slide: `key|home`, `key|end`. Next and previous: `key|pagedown`, `key|pageup`.",
        ], from: [apple + "keynote/tanfde4a3e6d/mac", apple + "keynote/tana0d19882a/mac", apple + "keynote/tan7223571d/mac"]),
        KnowHow("preview", app: ["com.apple.preview"], [
            "Preview saves changes by itself: `{menu|File|Duplicate}{menu|Fichier|Dupliquer}` first when the original has to stay as it is.",
            "Another file type: `{menu|File|Export…}{menu|Fichier|Exporter…}`, then Format: HEIC, JPEG, PDF, PNG or TIFF.",
            "Size of a picture: `{menu|Tools|Adjust Size…}{menu|Outils|Ajuster la taille…}`. With {Scale proportionally}{Échelle proportionnelle} on, set only the width or the height.",
            "Pages of a PDF: `{menu|View|Thumbnails}{menu|Présentation|Vignettes}` shows them, drag| puts them in order or into another PDF, and `{menu|Edit|Insert|Page from File…}{menu|Édition|Insérer|Page de fichier…}` adds some.",
        ], from: [apple + "preview/prvw43696/mac", apple + "preview/prvw1012/mac", apple + "preview/prvw2015/mac", apple + "preview/prvw11793/mac"]),
        KnowHow("photos", app: ["com.apple.photos"], [
            "Find photos: `key|cmd+f`. Years, months, all photos: `key|cmd+1`, `key|cmd+2`, `key|cmd+3`. Leave an open photo or album: `key|cmd+up`.",
            "With a photo selected: `key|cmd+r` turns it to the left, `key|cmd+i` shows its information. New album `key|cmd+n`.",
            "Export lies under {File, Export}{Fichier, Exporter}, and its name holds the number of selected photos: {Export 3 Photos}{Exporter 3 photos}. Then Export, the place, and Export again.",
        ], from: [apple + "photos/pht9b4411b24/mac", apple + "photos/pht6e157c5f/mac"]),
        KnowHow("music", app: ["com.apple.music"], [
            "Search `key|cmd+f`. Play or pause `key|space`. Show the song that is playing in its list `key|cmd+l`.",
            "New playlist `key|cmd+n`, or `key|cmd+shift+n` from the selected songs. In Playing Next the queue is what comes after this song.",
        ], from: [apple + "music/mus1019/mac", apple + "music/musd5d051981/mac", apple + "music/musb1e6d1c76/mac"]),
        KnowHow("settings", app: ["com.apple.systempreferences", "com.apple.systemsettings"], [
            "pane|NAME goes straight to a pane, quicker than the list at the left, which has to be scrolled.",
            "Settings of one app, such as Safari or Mail, are not here: open that app, then `key|cmd+,`.",
        ], from: [apple + "mac-help/mh15217/mac", "https://support.apple.com/en-us/102650"]),
        KnowHow("terminal", app: ["com.apple.terminal"], [
            "New window `key|cmd+n`, new tab `key|cmd+t`, find in the text `key|cmd+f`. `key|cmd+up` and `key|cmd+down` jump from mark to mark in a long output, quicker than scrolling.",
        ], from: [apple + "terminal/trmlshtcts/mac"]),
        KnowHow("shortcuts", app: ["com.apple.shortcuts"], [
            "The run button of a shortcut shows only while the pointer is on it: hover| the shortcut first, look again, then press it.",
        ], from: [apple + "shortcuts-mac/apd5ba077760/mac"]),
        KnowHow("textedit", app: ["com.apple.textedit"], [
            "Plain text or rich text: `{menu|Format|Make Plain Text}{menu|Format|Convertir au format Texte}`, `{menu|Format|Make Rich Text}{menu|Format|Convertir au format RTF}`. Plain text drops all styles.",
            "Name, place and file format are chosen the first time you save, `key|cmd+s`.",
        ], from: [apple + "textedit/txtee6663a0e/mac"]),
        KnowHow("calculator", app: ["com.apple.calculator"], [
            "Basic `key|cmd+1`, scientific `key|cmd+2`, programmer `key|cmd+3`.",
            "Units and currencies: `{menu|View|Convert}{menu|Présentation|Convertir}`, in the basic or scientific one only, then the unit beside each field.",
        ], from: [apple + "calculator/calce87b2f66/mac", apple + "calculator/calc2bbb5464/mac"]),
        KnowHow("maps", app: ["com.apple.maps"], [
            "Directions `key|cmd+r`, where the Mac is now `key|cmd+l`.",
            "Under Directions, Options sets what to avoid (tolls, motorways, stairs) and Time and Options, for car and transit only, when to leave or arrive. The steps show only after you press the button beside a route.",
        ], from: [apple + "maps/mps36380d1ed/mac", apple + "maps/mps4d8a6bd2f/mac"]),
    ]

    // MARK: Apps of other makers, on the Mac or in the browser
    private static let work: [KnowHow] = [
        KnowHow("vscode", app: ["com.microsoft.vscode"], [
            "The rows of the Explorer at the left open folders and files with a press, without typing. For a file you cannot place: `menu|Go|Go to File…`. Any command: `menu|View|Command Palette…`. Words in the whole folder: `menu|Edit|Find in Files`. A line: `menu|Go|Go to Line/Column…`. Each opens a field: set it, end your reply, then press the row that fits.",
        ], from: ["https://code.visualstudio.com/docs/getstarted/userinterface", "https://code.visualstudio.com/docs/editing/codebasics", "https://github.com/microsoft/vscode"]),
        KnowHow("xcode", app: ["com.apple.dt.xcode"], [
            "Words in the whole project: `menu|Find|Find in Project…` opens the Find navigator at the left; a row there opens the file at that line.",
            "The run and stop buttons and the progress of a task are in the toolbar at the top.",
        ], from: ["https://developer.apple.com/documentation/xcode/finding-and-replacing-content-in-a-project", "https://developer.apple.com/documentation/xcode/configuring-the-xcode-project-window"]),
        KnowHow("slack", app: ["com.tinyspeck.slackmacgap"], site: ["app.slack.com/"], [
            "Go to a person or channel: `key|cmd+k`, set the name in the field, end your reply, then press the row that fits.",
            "New message, in the Mac app only: `key|cmd+n`. Words in this conversation only: `key|cmd+f`. Next unread one: `key|opt+shift+down`. A line break in a message is `key|shift+return`.",
            "Search takes from:@NAME, in:#CHANNEL, and before: or after: with a date.",
        ], from: ["https://slack.com/help/articles/201374536-Slack-keyboard-shortcuts", "https://slack.com/help/articles/202528808-Search-in-Slack"]),
        KnowHow("discord", app: ["com.hnc.discord"], site: ["discord.com/channels"], [
            "Go to a person, channel or server: `key|cmd+k`, set the name in the field, end your reply, then press the row that fits. Before the name, @ finds only people, # text channels, ! voice channels, * servers.",
        ], from: ["https://support.discord.com/hc/en-us/articles/115000070311-Quick-Switcher"]),
        KnowHow("notion", app: ["notion.id"], site: ["www.notion.so/", "notion.so/", "app.notion.com/"], [
            "Go to a page: `key|cmd+k`, set the name in the field, end your reply, then press the row that fits. Words in quotes are searched exactly. Back `key|cmd+[`. New page, in the Mac app only: `key|cmd+n`.",
            "In a page, / at the start of an empty block lists the kinds of block: /todo, /h1, /table, /bullet.",
        ], from: ["https://www.notion.com/help/keyboard-shortcuts", "https://www.notion.com/help/search"]),
        KnowHow("figma", app: ["com.figma.desktop"], site: ["www.figma.com/design", "www.figma.com/file"], [
            "Any action by name: `key|cmd+k` opens the actions menu; set the word in its field and press the row that fits.",
            "Export: select the layer or frame, then Export toward the bottom of the right side bar, its plus, the format, and the Export button. With view access only it is under Properties.",
        ], from: ["https://help.figma.com/hc/en-us/articles/23570416033943", "https://help.figma.com/hc/en-us/articles/360040028114"]),
        KnowHow("canva", app: ["com.canva.canvadesktop"], site: ["www.canva.com/"], [
            "Get a design as a file: Share, then Download, the file type, then Download. PDF Standard is for screens, PDF Print for printers. A design of several pages asks which ones.",
        ], from: ["https://www.canva.com/help/download-or-purchase/", "https://www.canva.com/help/download-file-types/"]),
        KnowHow("spotify", app: ["com.spotify.client"], [
            "Search everything `key|cmd+k`. Play or pause `key|space`. Find inside the open playlist or album `key|cmd+f`.",
        ], from: ["https://support.spotify.com/us/article/keyboard-shortcuts/"]),
        KnowHow("zoom", app: ["us.zoom.xos"], [
            "In a meeting: the list of people `key|cmd+u`, the window to invite others `key|cmd+i`. Microphone, camera and chat: press their buttons, no shortcut.",
        ], from: ["https://support.zoom.com/hc/en/article?id=zm_kb&sysparm_article=KB0067050"]),
        KnowHow("excel", app: ["com.microsoft.excel"], said: the("excel"), start: "Excel: a new workbook is `key|cmd+n`.", [
            "Format of the selected cells: `key|cmd+1`. Selected cells into a table with filters: `key|cmd+t`. Fill the first cell to the right: `key|cmd+r`. Find: `key|cmd+f`.",
            "The next and previous sheet: `key|opt+right`, `key|opt+left`.",
        ], from: [microsoft + "keyboard-shortcuts-in-excel-1798d9d5-842a-42b8-9c99-9b7213f0040f"]),
        KnowHow("word", app: ["com.microsoft.word"], said: plain("(?:microsoft )?word"), start: "Word: a new document is `key|cmd+n`.", [
            "PDF: `{menu|File|Save As…}{menu|Fichier|Enregistrer sous…}`, then File Format at the bottom of the window, then PDF.",
            "The start and the end of the document: `key|cmd+home`, `key|cmd+end`. Find `key|cmd+f`. Selected text: `key|cmd+b` bold, `key|cmd+k` link.",
        ], from: [microsoft + "keyboard-shortcuts-in-word-95ef89dd-7142-4b50-afb2-f762f663ceb2", microsoft + "save-or-convert-to-pdf-or-xps-in-office-desktop-apps-d85416c5-7d77-4fd6-a216-6f4bf7c7c110"]),
        KnowHow("powerpoint", app: ["com.microsoft.powerpoint"], said: the("power ?point"), start: "PowerPoint: a new presentation is `key|cmd+n`.", [
            "New slide after this one: `key|cmd+shift+n`. The show from the first slide: From Beginning on the Slide Show tab.",
            "PDF: `{menu|File|Save As…}{menu|Fichier|Enregistrer sous…}`, then File Format at the bottom of the window, then PDF.",
        ], from: [microsoft + "use-keyboard-shortcuts-to-create-powerpoint-presentations-ebb3d20e-dcd4-444f-a38e-bb5c5ed180f4", microsoft + "start-the-presentation-and-see-your-notes-in-presenter-view-4de90e28-487e-435c-9401-eb49a3801257", microsoft + "save-or-convert-to-pdf-or-xps-in-office-desktop-apps-d85416c5-7d77-4fd6-a216-6f4bf7c7c110"]),
    ]

    // MARK: Sites, then the browsers themselves, which count only when no site above fits
    private static let web: [KnowHow] = [
        KnowHow("docs", site: ["docs.google.com/document"], said: "google docs?", start: "Google Docs: `url|https://docs.new` opens a new empty document at once.", [
            "Its menus are on the page, not in the Mac's menu bar: File at the top left holds Download as PDF or Word and Make a copy (in French Fichier, Télécharger, Créer une copie). Every change is saved by itself; a new name for the file counts once `key|tab` leaves its field.",
        ], from: [google + "a/users/answer/9308871", google + "docs/answer/49114", google + "docs/answer/49115", google + "docs/answer/179738"]),
        KnowHow("sheets", site: ["docs.google.com/spreadsheets"], said: "google sheets?", start: "Google Sheets: `url|https://sheets.new` opens a new empty spreadsheet at once.", [
            "Its menus are on the page, not in the Mac's menu bar: File at the top left holds Download in other file types and Make a copy (in French Fichier, Télécharger, Créer une copie). Every change is saved by itself; a new name for the file counts once `key|tab` leaves its field.",
            "The next and previous sheet: `key|opt+down`, `key|opt+up`. Fill the first cell to the right: `key|cmd+r`.",
        ], from: [google + "a/users/answer/9308871", google + "docs/answer/49114", google + "docs/answer/181110"]),
        KnowHow("slides", site: ["docs.google.com/presentation"], said: "google slides?", start: "Google Slides: `url|https://slides.new` opens a new empty presentation at once.", [
            "Its menus are on the page, not in the Mac's menu bar: File at the top left holds Download as PowerPoint or PDF and Make a copy (in French Fichier, Télécharger, Créer une copie). Every change is saved by itself; a new name for the file counts once `key|tab` leaves its field.",
        ], from: [google + "a/users/answer/9308871", google + "docs/answer/49114"]),
        KnowHow("gmail", site: ["mail.google.com/"], said: "gmail|google mail", start: "Gmail's search box takes from:NAME, to:NAME, subject:WORD, has:attachment, filename:pdf, is:unread, newer_than:7d, older_than:1y, after:2026/01/31, all in one line.", [
            "It leaves out spam and trash; in:anywhere searches these too. The rows are whole conversations: open one to see which message fits.",
        ], from: [google + "mail/answer/7190", google + "mail/answer/6593"]),
        KnowHow("drive", site: ["drive.google.com/"], said: "google drive", start: "Google Drive's search box takes type:document, type:spreadsheet, owner:ADDRESS, title:WORD, before:2026-01-31, after:2026-01-01, all in one line.", [
            "Put a file there: New at the top left, then File upload (in French Nouveau, Importer un fichier).",
        ], from: [google + "drive/answer/2375114", google + "drive/answer/2424368"]),
        KnowHow("google-calendar", site: ["calendar.google.com/"], said: "google calendar|google agenda", start: "Google Calendar: `url|https://cal.new` opens the form of a new event at once.", [], from: ["https://workspaceupdates.googleblog.com/2019/10/google-dot-new.html"]),
        KnowHow("google-maps", site: ["www.google.com/maps", "maps.google.com/"], [
            "A time counts for one way of travel only: see which of Driving, Transit, Walking and Cycle is chosen above the two places, and press the right one before you read it (in French Itinéraire en voiture, Transports en commun, À pied).",
        ], from: [google + "maps/answer/144339"]),
        KnowHow("youtube", site: ["www.youtube.com/", "youtube.com/"], [
            "What is said in a video, as text: open the description, then press Show transcript (in French Afficher la transcription). Quicker than watching; it exists only for videos with captions.",
            "Speed: hover| the video, press Settings on the player, then Speed.",
        ], from: [google + "youtube/answer/15930243", google + "youtube/answer/7509567"]),
        KnowHow("github", site: ["github.com/"], said: "git ?hub", start: "GitHub fills a form from its address, + for a space: `url|https://github.com/OWNER/REPO/issues/new?title=TITLE` for an issue, `url|https://github.com/new?name=NAME` for a repository. Put only words of the request in it and set the rest, such as Private, on the page. Nothing is created until the button of the form is pressed.", [
            "The search field above a list of issues takes state:open, is:issue, assignee:NAME, author:NAME, label:NAME, all in one line.",
        ], from: ["https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/creating-an-issue", "https://docs.github.com/en/repositories/creating-and-managing-repositories/creating-a-new-repository", "https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/filtering-and-searching-issues-and-pull-requests"]),
        KnowHow("chrome", app: ["com.google.chrome", "com.google.chrome.", "org.chromium.chromium", "com.microsoft.edgemac", "com.microsoft.edgemac.", "com.brave.browser", "com.vivaldi.vivaldi"], [
            "Tabs: `key|cmd+1` to `key|cmd+8` by place, `key|cmd+9` the last one, `key|cmd+shift+t` opens the last closed one again.",
        ], from: [google + "chrome/answer/157179", "https://support.microsoft.com/en-us/microsoft-edge/keyboard-shortcuts-in-microsoft-edge-50d3edab-30d9-c7e4-21ce-37fe2713cfad"]),
    ]
}

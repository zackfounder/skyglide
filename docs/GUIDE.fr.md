# Skyglide, petit guide

Skyglide fait des choses sur votre Mac quand vous le demandez, à la voix ou par écrit. Il vit dans la barre des menus. C'est une app indépendante qui utilise Claude, une IA d'Anthropic. Il peut se tromper, alors regardez ce qu'il a fait.

## Ce qu'il faut

- Un Mac avec une puce Apple (M1 ou plus récente) et macOS 14 ou plus récent
- Claude Code, un programme gratuit d'Anthropic : https://code.claude.com/docs/en/setup
- Une clé API d'Anthropic, créée dans la Claude Console : https://platform.claude.com. Il y faut du crédit. Un abonnement Claude, comme Pro ou Max, ne marche pas dans Skyglide même. Pour utiliser votre abonnement, choisissez « Depuis Claude, sans clé » sur la première page et demandez dans vos conversations avec Claude. Les conditions d'Anthropic s'appliquent à votre compte, y compris pour savoir qui peut en avoir un

## Installer

1. Ouvrez l'image disque et glissez Skyglide dans Applications.
2. Ouvrez Skyglide depuis Applications. Une fenêtre montre ce qui manque encore, une étape à la fois.
3. Installez Claude Code s'il n'est pas là, puis revenez. Skyglide le trouve tout seul. Sinon, appuyez sur « Choisir le fichier ».
4. Collez votre clé API et appuyez sur « Garder ». Elle va dans le trousseau de votre Mac.
5. Lisez ce que cela coûte. « D'accord, connecter » fait le premier appel payant, une courte question. Rien n'est payé avant.
6. Autorisez Accessibilité, Micro et Reconnaissance vocale. L'enregistrement de l'écran est facultatif. macOS peut aussi demander la surveillance de l'entrée, pour la touche pour parler.

## Ce que cela coûte

Anthropic facture à votre compte ce que vous utilisez, en dollars américains. Skyglide lui-même ne prend pas d'argent et ne fixe pas de limite. Fixez une limite par mois dans la Claude Console : https://platform.claude.com/spending/spend-limits

Dans notre test de 32 petites tâches, le 26 décembre 2026, une tâche coûtait 0,0071 $ en moyenne. Les pages avec graphiques et les longues tâches coûtent plus. Skyglide fait aussi de petits appels payants tout seul : à l'ouverture, pour rester prêt, pendant que vous parlez et pour vérifier les étapes à risque. Réglages, Confidentialité montre une estimation du jour. Le montant réel est dans la Claude Console.

## L'utiliser

| Pour | Faites ceci |
|---|---|
| Parler | Tenez la touche Option droite, parlez, relâchez |
| Écrire | Appuyez sur Contrôle, Option et Espace |
| Parler sans la touche | Activez « Écouter Hey Skyglide » dans le menu, puis dites « Hey Skyglide » et la demande |
| Tout arrêter | Appuyez deux fois sur Échap |
| Annuler la dernière action | Skyglide dans la barre des menus, puis Annuler |
| Lui faire connaître vos notes | Réglages, Connaissances, puis « Ajouter des fichiers », ou déposez-y un dossier |

Essayez : « Ouvre Notes », « De quoi parle le dernier mail », « Explique comment marche un moteur d'avion », « Fais une affiche pour un tournoi d'échecs samedi », « Résous x au carré plus 3x égale 10 ».

## Lui faire connaître vos notes

Dans Réglages, Connaissances :

- Notes : appuyez sur « Ajouter des fichiers », ou déposez un dossier sur la page. Les dossiers d'Obsidian ou d'un export Notion, le texte, les PDF, Word et CSV conviennent. Ou dites « ajoute un dossier à ce que tu sais ».
- Depuis votre Claude : sur claude.ai, ouvrez les réglages, Confidentialité, puis exportez vos données. Ouvrez le lien reçu par mail dans les 24 heures, puis ajoutez le ZIP. La mémoire s'exporte à part, dans les réglages, Votre Claude. Vous pouvez aussi copier son texte et appuyer sur « Coller du texte ».
- Sur moi : appuyez sur « Sur moi » et remplissez seulement ce que vous voulez qu'il sache.

Demandez ensuite « Que sais-tu sur moi ? », « Quelle note dit ça ? » ou « Oublie ça ».

## Quand quelque chose ne va pas

| Ce que vous voyez | Que faire |
|---|---|
| Claude Code n'est pas sur ce Mac | Installez-le depuis la page d'Anthropic, puis appuyez sur « Vérifier » |
| Cette copie de Claude Code n'est pas signée par Anthropic | Retirez-la et installez-le depuis la page d'Anthropic. Skyglide ne donne pas votre clé à d'autres programmes |
| Anthropic a refusé cette clé API | Vérifiez la clé dans la Claude Console, ou créez-en une autre |
| Votre compte Anthropic n'a plus de crédit | Ajoutez du crédit dans la Claude Console, page Billing |
| Je n'arrive pas à joindre Claude | Vérifiez votre connexion internet |
| Il ne vous entend pas | Barre des menus, « Vérifier les autorisations » |

## Vie privée

Voir le fichier sur la vie privée. En bref : votre voix reste sur votre Mac, et le texte de la fenêtre utilisée, parfois avec une image d'elle, va à Anthropic par votre propre compte.

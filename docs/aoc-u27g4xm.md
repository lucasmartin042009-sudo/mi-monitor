# AOC U27G4XM — bilan DDC (7 déc. 2026)

Mini LED 27″ 4K 160 Hz (1080p 320 Hz), 1 152 zones, DisplayHDR 1000, ~109 % DCI-P3. Branché en **HDMI** sur le
MacBook Pro M3 Pro : le DDC passe (MCCS 2.2, chaîne de capacités lue en ~1,2 s).

## Comportement mesuré (`ddctool`)

- **Une seule écriture suffit** (le Mi Monitor en exige deux).
- Pas de silence après luminosité / son. Après un **préréglage couleur** ou un **mode jeu** (0xDC) : une luminosité
  envoyée à 60 ms est perdue, reçue à 200 ms → 0,25 s. Après un **changement d'espace couleur** : lectures
  incohérentes ~300 ms → 1 s.
- **Contraste et gains R V B** : écritures ignorées dans les modes testés (verrouillés par l'écran).
- **Veille 0xD6** : bloquée par prudence (non testée ; sur le Mi Monitor elle coupe la charge et le DDC).

## Codes fabricant identifiés

Méthode : relever les 256 codes (`ddctool dump`) et les codes étendus (`ddctool xget`), changer UN réglage dans le
menu de l'écran, relever à nouveau, comparer ; puis vérifier l'écriture (`ddctool xset`).

| Réglage du menu | Code | Valeurs |
|---|---|---|
| Espace couleur | étendu `E2 A0 20` | 0 natif, 2 sRGB, 4 DCI-P3 (d'après le manuel AOC) |
| Overdrive | étendu `F8 E1 51` | 0 Normal, 1 Fast, 2 Faster, 3 Fastest (4 Extreme grisé) |
| Mode jeu | standard `DC` | 0 Standard, 0x0B–0x10 (6 modes jeu, noms à confirmer) |
| Gradation locale | — | aucun code ne bouge : menu de l'écran uniquement |
| Mode HDR de l'écran | — | pas de code ; il bascule sur une banque de réglages séparée (luminosité, préréglage, gains) |

`E2 A0 06` et `F8 E1 12` répondent mais n'ont suivi aucun des réglages testés. Le code `68` suit la langue du menu.

**Gradation locale (2ᵉ recherche, 7 déc.)** : balayage des 512 sous-codes `E2 A0 xx` et `F8 E1 xx`
(`ddctool xdump`) avant / après passage de « Désactivée » à « Moyen ». Les sous-codes non annoncés renvoient des
valeurs parasites qui changent d'une lecture à l'autre : le balayage n'isole aucun code fiable, et les sous-codes
plausibles (`E2A045` 0–3, `F8E159` 0–4…) n'ont pas bougé. Constat utile : **activer la gradation locale repasse
l'écran en gamut natif** (elle est incompatible avec le mode sRGB), et chaque gamut a sa propre banque de réglages
(luminosité, préréglage, gains). Pas d'écriture à l'aveugle dans les sous-codes inconnus (risque de réglage bloqué).
**Gradation locale (3ᵉ recherche, 7 déc.)** : app fermée, 3 lectures complètes par état (256 codes VCP standard + `E2 A0 xx` + `F8 E1 xx`, les deux seules familles étendues annoncées). Les 554 codes répondent et sont **parfaitement stables** d'une lecture à l'autre (le bruit des recherches précédentes venait de l'app qui lisait en même temps). Entre « Désactivée » et « Faible » : **aucune différence**. La gradation locale n'est pas lisible en DDC ; une commande en écriture seule n'est pas exclue, mais elle n'est pas cherchée à l'aveugle.
⚠️ Ne pas balayer pendant que l'app interroge l'écran : les réponses se mélangent (l'app passe « ne répond pas »).

## HDR de macOS

macOS n'a pas d'API publique pour « Plage dynamique élevée » : l'app utilise les fonctions privées de SkyLight
`SLSDisplaySupportsHDRMode`, `SLSDisplayIsHDRModeEnabled`, `SLSDisplaySetHDRModeEnabled` (cf. `DisplayHDR.swift`).

- En **HDMI**, le HDR est refusé à **160 Hz** (bande passante en 10 bits) et accepté à **144**, 120 et 60 Hz.
  Activer le HDR descend donc à 144 Hz ; le couper remet la fréquence d'avant (ou la plus haute, 160 Hz).
- Activé, macOS annonce une marge EDR de ~12,6 (≈ 1 000 nits). L'écran bascule seul sur sa banque HDR
  (luminosité relue à 100) : la luminosité d'un profil HDR n'a donc pas d'effet et n'entre pas dans le profil actif.
- Pièges constatés : juste après un changement de fréquence, l'activation peut échouer (→ nouvelles tentatives) ;
  un changement de mode par `CGDisplaySetDisplayMode` seul est annulé à la fin du processus (→ configuration
  `.permanently`) ; les réglages DDC envoyés pendant la resynchronisation sont perdus (→ envoi ordonné, relecture,
  renvoi).

## Fréquence et Dual Mode

- Le Mac pilote la 4K jusqu'à **160 Hz** en HDMI ; réglage choisi : **144 Hz par défaut** (le HDR s'y active
  sans changer de fréquence, donc sans clignotement).
- **Dual Mode** (menu de l'écran) : l'écran annonce alors 1920 × 1080 jusqu'à **320 Hz** (60 / 120 / 240 / 320).
  Aucun code DDC ne change (seules les fréquences de balayage AC / AE) : il ne se pilote que depuis l'écran.
  Le HDR reste disponible en 1080p 320 Hz.
- L'app propose un sélecteur « Fréquence » (rangée « Image ») avec les fréquences du mode en cours ; changement
  permanent (`CGCompleteDisplayConfiguration(.permanently)`).

## Profil de couleur macOS

L'EDID de l'AOC annonce les primaires **sRGB** : macOS lui attribue « sRGB IEC61966-2.1 ». C'est exact en mode
sRGB de l'écran (ΔE moyen 0,80 selon Tom's Hardware), mais en gamut natif (~109 % P3) les couleurs gérées sont
sursaturées. D'où le profil « Retouche » : espace couleur sRGB, overdrive Normal, luminosité 34 (~120 nits).

## Manuel AOC (français, aoc.com) — points utiles

- Pas de réglage de plage RGB / niveau du noir dans le menu.
- Deux réglages HDR distincts dans « Image » : **« Mode HDR »** (affiché en SDR : *simulation* HDR) et **« HDR »**
  (affiché seulement quand l'écran reçoit du HDR : Désactivé / DisplayHDR / HDR Image / HDR Film / HDR Jeu).
  Laissé sur « Désactivé » pendant que le Mac envoie du HDR, l'image est délavée, noirs gris.
- Gradation locale : Désactivée / Faible / Moyen / Fort. Espace couleur sRGB ou DCI-P3 : contraste, gamma et
  mode HDR verrouillés.
- Touche de raccourci utilisateur du joystick : « Double résol. » (Dual Mode) par défaut.

## Codes DDC étendus (F8 E1 xx)

Lecture par la requête étendue (opcode 01, code sur 3 octets) : réponse courant / max.

- **F8 E1 52 = « Mode HDR » du menu** (mesuré le 7 déc. 2026). En SDR, max 3 : 0 Désactivé, 1 HDR Image
  (simulation HDR du menu, relu 1), 2 HDR Film, 3 HDR Jeu. Écriture 0 par l'écriture étendue (opcode 03) :
  le menu a affiché Désactivé. Quand macOS envoie du HDR, l'item devient « HDR » (autre banque, max 4) :
  0 Désactivé, 1 DisplayHDR, 2 HDR Image, 3 HDR Film, 4 HDR Jeu (vu sur le Q27G41XMN2, **non vérifié sur
  l'U27G4XM**). Le max lu n'est pas fiable pour deviner la banque (une fois relu 7, courant 1, de façon transitoire,
  puis revenu à 3 / 0 en SDR) : l'app choisit les libellés selon l'état HDR de macOS, n'utilise le max que comme
  borne d'écriture, et relit ~1 s après chaque bascule HDR. D'autres outils attendent ≥ 120 ms entre deux accès au bus et ~600 ms avant de relire le mode
  HDR ; certaines écritures sont perdues (→ relecture et un renvoi).

Codes issus de sources publiques (github.com/Efimother/aoc-monitor-profiles, ManishModak/aocctl,
leoheiz/AOC-GMenu-Linux, Glitchr/aoc-q27g41xmn2-hdr), **non vérifiés sur l'U27G4XM** :

| Code | Réglage | Remarque |
|---|---|---|
| F8 E1 11 | Eco Mode | non vérifié sur l'U27G4XM |
| F8 E1 12 | Gamma | non vérifié sur l'U27G4XM (annoncé dans les capacités : 00–04) |
| F8 E1 13 | DCR (contraste dynamique) | non vérifié sur l'U27G4XM |
| F8 E1 57 | Game Color | **Vérifié le 7 déc. sur l'U27G4XM** : 0–20, lu 10 (max 20, 10 = neutre) ; mode HDR du menu Désactivé : écrire 15 affiche 15 dans le menu ; mode HDR actif : le registre accepte 15 mais le menu reste à 10 (verrou confirmé). Verrouillé aussi en sRGB / DCI-P3 (manuel). |
| F8 E1 58 | Shadow Control | non vérifié sur l'U27G4XM |
| F8 E1 59 | Low Blue | non vérifié sur l'U27G4XM |
| F8 E1 5B | Compteur d'images | non vérifié sur l'U27G4XM |

# Boutons: comportement

Ce que fait le module Boutons (`Sources/CanifKit/Buttons`): ce qui déclenche une liaison, et ce que
chaque action envoie. Relevé en envoyant des boutons de souris et des touches au niveau du système,
et en écoutant tout ce qui en sort.

## Liaisons

- Stockées dans `buttonBindings` (tableau JSON): `id`, `triggerEvent` (`type` clavier ou souris,
  `code`, `modifiers`, `deviceFilter` facultatif), `systemShortcutName`, `isEnabled`, `createdAt`
  (secondes depuis 2001), `openTarget` facultatif.
- Action: le nom d'une action de la liste, un raccourci enregistré (`custom::<touche>:<drapeaux>`
  ou `custom::mouse:<bouton>:<drapeaux>`), `openTarget`, ou vide (aucune action).
- Bouton de souris: `code` est le numéro du bouton (2 molette, 3 précédent, 4 suivant…).

## Ce qui se déclenche

- Une liaison désactivée, ou sans action, laisse passer l'appui tel quel.
- Un déclencheur répond si toutes ses touches de modification sont tenues; d'autres peuvent l'être
  en plus. Sans touche de modification, il répond toujours.
- Deux liaisons sur le même bouton: celle qui demande des touches passe avant celle qui n'en
  demande pas.
- Les glissements (bouton tenu pendant que la souris bouge) passent toujours; seuls l'appui et le
  relâchement sont pris.

## Raccourci enregistré

- Touche: appui envoyé à l'appui du bouton, relâchement au relâchement, avec exactement les
  touches de modification du raccourci (celles qu'on tient ne s'ajoutent pas). L'appui et le
  relâchement d'origine ne passent pas.
- Bouton de souris: pareil, à la position du pointeur.
- Une touche du clavier liée se comporte comme un bouton. Si elle se répète (touche tenue), le
  raccourci est relâché puis renvoyé à chaque répétition.

## Actions de la liste

- Raccourcis clavier (Édition, Navigation, Touches de fonction…): l'appui et le relâchement du
  raccourci partent ensemble, à l'appui du bouton; le relâchement du bouton ne fait rien. L'appui
  porte les touches de modification du raccourci; le relâchement, celles que le système tient à ce
  moment. Mesurés: Échap, ⌘C, ⌘V, ⌘X, ⌘Z, ⇧⌘Z, ⌘A, ⌘F, ⌘B, ⌘I, ⌘U, Précédent ⌘←, Suivant ⌘→,
  onglet précédent ⇧⌘←, onglet suivant ⇧⌘→, onglet de gauche ⌥⌘←, onglet de droite ⌥⌘→.
  Aussi: app suivante ⌘⇥ et précédente ⇧⌘⇥, ⌘M, ⌘H, ⌥⌘H, fenêtre suivante ⌘`, ⌘W, ⌥⌘W, ⌘Q,
  et pour le Finder ⌘N, ⌘⌫, ⇧⌘⌫, ⌘D, ⌘I, ⇧⌘N, ⇧⌘G, ⌘1 à ⌘4; Emoji et symboles ⌃⌘Espace (mesurés
  avec l'outil de mesure devant: sans menu, il ne fait rien de ces raccourcis).
- Jamais déclenchés en mesure (raccourcis de macOS): verrouiller ⌃⌘Q, fermer la session ⇧⌘Q,
  forcer à quitter ⌥⌘⎋, la fenêtre d'extinction. Pas encore mesurés (ils changent l'écran):
  touches de fonction, Spotlight, espaces, captures.
- Les raccourcis que Réglages Système laisse choisir (espaces, Spotlight, captures, fenêtre
  suivante) suivent le choix de l'utilisateur dans `com.apple.symbolichotkeys`.
- Boutons de souris (gauche, droit, milieu, précédent, suivant): tenus tant que le bouton l'est,
  à la position du pointeur à chaque envoi; un clic à la fois (pas de compte de double-clic).
  Les glissements du bouton d'origine passent tels quels.
- Touches de modification (⇧, ⌥, ⌃, ⌘, fn): tenues tant que le bouton l'est (un changement de
  touche de modification à l'appui, un autre au relâchement).
- Rôles de défilement (accélération, bascule, blocage): le rôle est tenu tant que le bouton l'est.
  L'appui d'origine ne passe pas. Au relâchement:
  - si le bouton n'a servi à rien (ni molette, ni glissement), son clic est rejoué (appui puis
    relâchement, à la position du pointeur), même après un long appui;
  - après un glissement: rien (les glissements passent);
  - après la molette: le relâchement d'origine passe.
  Un cran de molette alors que le bouton est déjà relâché (relâchement perdu) termine le rôle.
  Sur une touche du clavier: le rôle est tenu, la touche ne passe pas, rien n'est rejoué.
- Touche du clavier qui se répète: chaque répétition termine l'action puis la relance, quelle
  qu'elle soit (raccourci enregistré, touche de modification, raccourci de la liste, bouton de
  souris, « Ouvrir… » qui repart à chaque fois).
- Touche du clavier liée à une action d'un coup (raccourci de la liste, « Ouvrir… »): son
  relâchement passe. Pour un bouton de souris, ou une action tenue, il ne passe pas.

## « Ouvrir… »

- Lancé une fois, à l'appui (et de nouveau à chaque répétition d'une touche). L'appui d'origine
  ne passe pas.
- Script: lancé depuis `/`, avec l'environnement de canif. Arguments séparés par les espaces;
  les guillemets doubles regroupent, la barre oblique inverse garde le caractère suivant tel quel
  (`a\ b` → `a b`, `"c\"d"` → `c"d`), les guillemets simples restent des caractères, et `""`
  ne donne pas d'argument vide.
- App: ouverte avec ses arguments (même découpage).

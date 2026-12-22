# Souris Logitech (HID++) dans canif

Écrit pour canif à partir du protocole HID++ 2.0 de Logitech (documentation publique).

## Ce qui est lu et changé sur la souris
- Liens: l'interface fournisseur d'une souris en Bluetooth (page 0xFF43) ou d'un récepteur USB
  (page 0xFF00), ouverte sans exclusivité. Il faut la permission Surveillance des entrées.
- Une souris directe répond au numéro 0xFF. Un récepteur répond en HID++ 1.0: canif active ses
  avis de connexion (registre 0x00), lui demande de signaler les souris déjà là (registre 0x02) et
  sonde les emplacements 1 à 6. L'avis 0x41 dit qu'une souris arrive ou s'en va.
- Au démarrage: version du protocole, nom (0x0005), liste des contrôles (0x1B04, fonction 1) et
  leur état de détournement (fonction 2).
- Détournement temporaire (0x1B04, fonction 3) des seuls contrôles voulus: ceux des liaisons
  actives et des touches de défilement (globales et par app, module Défilement en marche). Pendant
  un enregistrement, tous les contrôles détournables. Les deux boutons principaux jamais.
- Une seule mise à jour des détournements à la fois; ce qui est voulu est relu après chaque
  réponse. Un échec est réessayé (3 fois, à 1 s d'écart); une souris qui ne répond pas au
  démarrage aussi (2 fois).
- canif note les contrôles qu'il détourne (`logitech.diverted`). Au démarrage, un détournement
  temporaire noté vient d'un canif arrêté net: il est rendu ou repris. Un détournement non noté, un
  détournement permanent ou une nouvelle fonction est le réglage d'une autre app: canif n'y touche
  pas tant qu'aucune liaison ne le demande.
- Les identifiants logiciels de canif tournent de 0x09 à 0x0E: une réponse en retard n'est jamais
  prise pour la suivante, et une réponse avec un autre identifiant vient d'une autre app.
- Récepteur: le registre 0x00 est lu, puis les avis de connexion y sont ajoutés (les réglages des
  autres apps restent).
- Les appuis arrivent par l'événement 0 de 0x1B04 (liste des contrôles appuyés): canif en tire
  appuis et relâchements.
- La souris se reconnecte (événement de 0x1D4B, avis 0x41, réveil du Mac): canif refait ses
  détournements. À l'arrêt du module ou de canif (y compris par kill ou Ctrl-C), tous les
  contrôles sont rendus, même ceux dont le détournement n'a pas eu de réponse, et un bouton tenu
  est relâché.
- Le module Logitech tourne avec le module Boutons: sans lui, une touche de défilement sur un
  bouton Logitech ne fait rien.

## Codes des liaisons (`buttonBindings`)
- Gestes 0x00C3 → 1000, molette 0x00C4 → 1001, geste virtuel 0x00D7 → 1002, gauche 0x0050 → 1003,
  droite 0x0051 → 1004, milieu 0x0052 → 1005, précédent 0x0053 → 1006, suivant 0x0056 → 1007.
- Les autres: 2000 + CID (Emoji de la POP Mouse: 0x0108 → 2264).
- Équivalents standard: milieu → bouton 2, précédent → 3, suivant → 4.

## Un appui
1. Le moteur des boutons d'abord (liaison, ou enregistrement en cours). Une action « Logitech »
   s'exécute sur la souris qui a reçu l'appui.
2. Sinon, une touche de défilement de l'app sous le pointeur.
3. Sinon, un contrôle qui a un équivalent standard redevient ce clic, à la position actuelle du
   pointeur.
Le relâchement va toujours là où est allé l'appui.

## Actions Logitech (d'après le protocole)
- SmartShift (0x2111, sinon 0x2110): roue libre ↔ crans.
- Sensibilité (0x2201): valeur suivante ou précédente de la liste de la souris, en revenant au
  début; une plage donne les paliers usuels qu'elle contient.
- Appareil 1 à 3 (0x1814): sans attendre de réponse.
- Molette fine et sens de la molette (0x2121, bits 0x02 et 0x04). Molette du pouce (0x2150).
- Vitesse du pointeur (0x2205): 50, 75, 100, 125, 150 %.
- Un court message dans l'île dit le nouvel état. Une souris sans la fonction: « … n'a pas … ».

## Avis de la page Boutons
- Autre app: un détournement permanent ou une nouvelle fonction, ou une autre app qui détourne un
  contrôle que canif n'a pas.
- Bouton disputé: une autre app retire le détournement de canif 3 fois en 10 s; canif cesse de
  le reprendre jusqu'au prochain changement de liaisons (de n'importe quel bouton). Message dans l'île.
- L'avis « autre app » disparaît quand l'autre app rend le bouton.
- Bouton standard disponible: milieu, précédent, suivant (le bouton propose de passer la liaison).
- Bluetooth sans équivalent standard: avis, et un message dans l'île à la création de la liaison.

# Défilement: comportement

Ce que fait le module Défilement (`Sources/CanifKit/Scroll`). Les valeurs ont été mesurées sur un écran à
120 Hz: un outil envoie des crans de molette sur une fenêtre d'essai et note chaque événement qui en
ressort (instant, déplacement, phases).

## Ce qui est pris
- Un cran de molette (événement non continu). Le défilement continu (trackpad, Magic Mouse) passe tel quel.
- L'app visée a ses réglages propres si elle est dans la liste; en mode liste autorisée, une app absente
  de la liste reçoit les crans tels quels (ni lissage ni inversion).

## Orientation
1. Touche de bascule tenue: le cran vertical devient horizontal, et l'inverse. L'échange se fait à la
   sortie: relâchée en plein mouvement, le reste part sur l'axe d'origine (et tenue en cours de route,
   le reste change d'axe). Le choix des réglages d'axe (lissage, inversion) suit l'axe échangé.
   Le cran échangé qui passe sans lissage garde ses lignes; Quartz en recalcule les points (8 par ligne).
2. Inversion: par axe (inversion générale et inversion de l'axe).
3. Touche de blocage tenue: pas de lissage; le cran passe, inversé s'il le faut.
4. Axe non lissé (lissage coupé, ou coupé pour cet axe): le cran passe pour cet axe, inversé s'il le faut;
   l'autre axe est lissé à part.

## Distance d'un cran
`distance = max(pas, |delta en points du cran|) × vitesse`, fois 5 si la touche d'accélération est tenue.
Le delta en lignes et le delta « fixe » ne comptent pas (vérifié en les faisant mentir un à un). Un cran
de souris ordinaire vaut 10 points; une molette tournée vite en donne plus.

## Lissage (par axe)
À chaque image de l'écran:
- chaque cran ajoute sa distance à une cible;
- une première position rattrape la part `f` de son écart à la cible;
- une seconde position rattrape 23 % de son écart à la première;
- l'avance de la seconde position est envoyée, tronquée au pixel, si elle atteint la zone morte
  (réglage caché, 1 par défaut). Sinon rien n'est envoyé, et cette part est perdue.

Les crans s'additionnent: une rafale n'a pas d'accélération propre (vérifié de 1 à 40 crans, de 25 à
200 ms d'écart). Un cran dans l'autre sens ramène la cible à la première position: ce qu'elle n'avait
pas encore rattrapé est perdu, l'élan déjà pris s'amortit. `f` dépend de la durée réglée:

| Durée | 1 | 1,5 | 2 | 2,5 | 3 | 3,5 | 4 | 4,35 | 4,5 | 5 |
|---|---|---|---|---|---|---|---|---|---|---|
| f | 0,561 | 0,461 | 0,380 | 0,307 | 0,240 | 0,180 | 0,123 | 0,084 | 0,070 | 0,019 |

(table complète au quart de point dans `ScrollAnimator.durationTable`; chaque valeur suit la mesure
image par image).

## Événements envoyés
- Une image toutes les 8,3 ms à 120 Hz, régulière à ±1 ms (envoyée depuis un fil à part). Le premier
  mouvement part deux images après l'événement de début du contact.
- Copie du cran d'origine, orientée, rendue continue, avec le déplacement en points.
- Contact: du premier cran jusqu'à 0,18 s après le dernier. Élan: ensuite, jusqu'à 0,315 s après le
  dernier mouvement. Un cran pendant l'élan ouvre un nouveau contact sans perdre ce qui reste à parcourir.
- Sans trackpad simulé: un événement sans déplacement marque le début du contact et sa fin (deux à la
  suite quand un cran interrompt l'élan); phases à zéro.
- Trackpad simulé: phases de défilement (début, suite, fin), puis phases d'élan (début, suite, fin), et
  gestes de trackpad (début, mise à jour à chaque image du contact, fin). Même déplacement.
- Uniformiser: pas de temps réel ramené à 60 Hz, part tronquée gardée pour l'image suivante; une image
  sans pixel envoie quand même un événement. Rendu proche de la mesure, pas identique (expérimental).

## Touches
- Accélération ×5 et blocage: valent au moment du cran (un cran déjà lancé n'est pas changé). La
  bascule vaut à chaque image (voir Orientation).
- Une liaison de bouton « défilement » tient le rôle comme la touche.
- La Recopie de l'iPhone reçoit toujours le trackpad simulé.

## Cible
L'app visée est celle de la fenêtre sous le pointeur, même derrière une autre app et quel que soit le
niveau de la fenêtre (une fenêtre au niveau de l'économiseur d'écran compte). Le Dock, la barre des
menus, le centre de contrôle et l'île de canif ne sont jamais visés.
Chaque image part à la position actuelle du pointeur: à l'ancienne position, macOS y ramènerait le
curseur, qui resterait figé pendant le défilement.

## Limites connues
- Durée 5 ou zone morte 0: l'élan s'arrête 0,315 s après le dernier pixel, comme aux autres durées; le
  cran suivant parcourt alors un peu moins.
- Uniformiser: approché (voir plus haut), expérimental.

## Réglages enregistrés
Mêmes clés qu'avant (`smooth`, `step`, `applications`...). Une fois des réglages enregistrés, un
interrupteur absent vaut « non ».

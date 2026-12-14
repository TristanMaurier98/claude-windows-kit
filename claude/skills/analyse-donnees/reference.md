# Référence : formules et règles de lecture

## Cartes de contrôle

| Carte | Quand | Limites |
|---|---|---|
| I-MR | une mesure par période | I : X̄ ± 2,66 × MR̄ ; MR : LSC = 3,267 × MR̄ |
| X̄-R | sous-groupes de taille n (2 à 10) | X̄ : X̿ ± A2 × R̄ ; R : D3 × R̄, D4 × R̄ |
| p | proportion de défectueux, taille variable | p̄ ± 3 √(p̄(1−p̄)/n) |
| c / u | nombre de défauts | c̄ ± 3 √c̄ |

Constantes (n = 2…6) : A2 = 1,880 / 1,023 / 0,729 / 0,577 / 0,483 ; D3 = 0 (n ≤ 6) ;
D4 = 3,267 / 2,574 / 2,282 / 2,114 / 2,004 ; d2 = 1,128 / 1,693 / 2,059 / 2,326 / 2,534.

Règles de Western Electric (signal de cause spéciale) : 1 point hors limites ; 2 sur 3 au-delà
de 2σ du même côté ; 4 sur 5 au-delà de 1σ ; 8 points consécutifs du même côté de la moyenne ;
6 points en tendance. Les limites de contrôle ne sont **pas** les tolérances.

## Capabilité

- σ court terme (intra) = MR̄ / 1,128 (ou R̄ / d2) ; σ long terme = écart-type global.
- Cp = (LSS − LSI) / 6σ_intra ; Cpk = min(LSS − μ, μ − LSI) / 3σ_intra.
- Pp, Ppk : mêmes formules avec σ global.
- Préalables : processus stable (carte), données à peu près normales (sinon le dire, ou
  transformer), au moins 30 valeurs (idéalement 100).
- Lecture : Cpk < 1 non capable ; 1 à 1,33 limite ; ≥ 1,33 capable ; ≥ 1,67 exigence auto.
  Cp ≫ Cpk : processus décentré, recentrer avant de réduire la variabilité.

## TRS / OEE

- Temps requis → (− arrêts) temps de fonctionnement → (− écarts de cadence) temps net →
  (− non-qualité) temps utile.
- Disponibilité = temps de fonctionnement / temps requis.
- Performance = (pièces produites × temps de cycle théorique) / temps de fonctionnement.
- Qualité = pièces bonnes / pièces produites.
- TRS = D × P × Q = pièces bonnes × temps de cycle théorique / temps requis.
- TRG utilise le temps d'ouverture, TRE le temps total. Préciser lequel.
- 6 grandes pertes : pannes, changements de série/réglages, micro-arrêts, sous-vitesse,
  rebuts au démarrage, rebuts en production.

## VSM chiffrée

- Takt = temps d'ouverture disponible / demande client sur la période.
- Par étape : temps de cycle (TC), temps de changement, disponibilité, nombre d'opérateurs,
  stock en amont. Délai d'un stock = quantité / demande journalière.
- Lead time = somme des délais de stock + somme des TC ; ratio de valeur ajoutée = Σ TC / lead time.
- Goulot = l'étape au TC le plus long rapporté à sa capacité ; comparer chaque TC au takt.

## Causes racines

- Ishikawa 6M : main-d'œuvre, méthode, matière, machine, milieu, mesure.
- 5 pourquoi : s'arrêter sur une cause actionnable sous notre contrôle, vérifiée par les faits.
- Vérifier une cause par les données : comparer les groupes (boîtes, test de Mann-Whitney ou
  t), corrélation (nuage de points), stratification par équipe/machine/produit.
- Pareto : catégorie « autres » < 10 % ; sinon re-découper.

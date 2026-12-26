# DemosVote — Audit et sécurisation d’un vote électronique

DemosVote est un projet Solidity/Foundry consacré à l’audit et à la sécurisation d’un système de vote électronique décentralisé.

Le projet suit quatre étapes :

1. auditer un contrat volontairement vulnérable ;
2. démontrer les failles avec un contrat d’attaque et des tests ;
3. proposer une version sécurisée ;
4. vérifier que les attaques échouent après correction.

> `DemosVote_vulnerable.sol` est fourni pour l’audit et ne doit jamais être déployé sur un réseau principal.

## Structure du projet

```text
.
├── foundry.toml
├── RAPPORT.md
├── src/
│   ├── DemosVote_vulnerable.sol
│   ├── DemosVote_Attaquant.sol
│   └── DemosVote_Securise.sol
└── test/
    ├── Attaques.t.sol
    └── Securise.t.sol
```

| Fichier | Rôle |
|---|---|
| `foundry.toml` | Configuration de Foundry et de Solidity 0.8.20 |
| `src/DemosVote_vulnerable.sol` | Contrat de départ contenant les failles |
| `src/DemosVote_Attaquant.sol` | Contrat qui exploite les fonctions vulnérables |
| `src/DemosVote_Securise.sol` | Contrat corrigé |
| `test/Attaques.t.sol` | 15 tests qui prouvent les vulnérabilités |
| `test/Securise.t.sol` | 22 tests de résistance et de fonctionnement légitime |
| `RAPPORT.md` | Audit, scénarios, corrections et résultats |

## Prérequis

- Foundry, avec `forge` disponible dans le terminal ;
- Solidity 0.8.20, installé automatiquement par Foundry lors de la compilation ;
- Git.

Sous Windows, utilisez Git Bash ou WSL pour installer Foundry. Les dépendances de test sont installées localement dans `lib/` et ne sont pas versionnées.

## Installation

```bash
git clone https://github.com/sadok77/DemosVote.git
cd DemosVote
forge install foundry-rs/forge-std --no-commit
```

## Compiler et tester

```bash
forge build
forge test -vv
```

Résultat attendu :

```text
37 tests passed
0 failed
```

Les tests sont organisés ainsi :

- `Attaques.t.sol` : 15 tests montrant que les failles sont exploitables ;
- `Securise.t.sol` : 22 tests montrant que les attaques sont bloquées et que le cycle légitime fonctionne.

## Fonctionnement du contrat vulnérable

Le contrat initial permet de :

- créer un scrutin ;
- inscrire des électeurs ;
- voter une fois ;
- consulter les résultats ;
- clôturer ou prolonger le scrutin.

Ses principaux problèmes sont l’absence de contrôle d’accès, le reset incomplet entre deux scrutins, la modification libre des dates, l’exposition du choix de l’électeur et la gestion incorrecte des égalités.

## Failles principales

| ID | Faille | Impact |
|---|---|---|
| F1 | Création ouverte à tous | Un tiers peut remplacer le scrutin |
| F2 | Reset incomplet | Des résultats et états persistent entre scrutins |
| F3 | Clôture non protégée | Un tiers peut arrêter le vote immédiatement |
| F4 | Durée manipulable | Le vote peut être prolongé ou raccourci librement |
| F5 | Administrateur modifiable par tous | Prise de contrôle du contrat |
| F6 | Annulation non protégée | Un tiers peut annuler le scrutin |
| F7 | Inscription ouverte | Création d’électeurs fantômes |
| F8 | Réinscription dangereuse | Possibilité de voter deux fois |
| F9 | Désinscription après vote | Le vote reste compté sans électeur associé |
| F10 | Vote en clair | Le choix de l’électeur est lisible publiquement |
| F11 | Entrées non validées | Scrutins invalides ou boucles non bornées |
| F12 | Égalité masquée | L’option 0 peut être déclarée gagnante à tort |

## Version sécurisée

`DemosVote_Securise.sol` corrige ces problèmes avec :

- le modifier `seulementAdmin` pour les fonctions sensibles ;
- une limite de 2 à 10 options ;
- une question et une durée obligatoires ;
- une durée maximale de 30 jours ;
- un identifiant `scrutinId` pour isoler les données de chaque scrutin ;
- une clôture après la période de révélation ;
- une protection contre la désinscription après engagement ;
- un événement explicite pour les égalités ;
- le mécanisme commit-reveal.

### Commit-reveal

Pendant la phase de vote, l’électeur publie seulement une empreinte :

```text
keccak256(adresse de l’électeur, index de l’option, secret)
```

Après la fin du vote, il révèle l’option et le secret. Le contrat recalcule l’empreinte et compte le vote uniquement si elle correspond.

Ce mécanisme cache le choix pendant le vote, mais l’électeur doit revenir révéler son vote pour qu’il soit comptabilisé.

## Répartition de l’équipe

| Membre | Responsabilités |
|---|---|
| Sadok | Contrat sécurisé, organisation Foundry et validation finale |
| Mohamed | Contrat d’attaque et tests d’exploitation |
| Hiba | Tests de résistance et rapport final |

Avant chaque modification importante, travaillez sur une branche dédiée puis synchronisez-vous avec `main` :

```bash
git pull origin main
git checkout -b nom-de-la-branche
```

Avant un push :

```bash
forge build
forge test -vv
git status
```

## Limites du projet

- L’administrateur reste une autorité centralisée pour gérer les électeurs.
- Une adresse Ethereum ne prouve pas l’identité réelle d’une personne.
- Le commit-reveal nécessite une révélation après la phase de vote.
- Les contrats ont été testés localement avec Foundry, mais pas déployés sur un réseau public ni audités par un tiers.

## Licence

Le code Solidity utilise la licence MIT indiquée dans les fichiers source.

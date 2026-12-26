# Audit et securisation de DemosVote

Projet : Audit et securisation d'un systeme de vote electronique (module Securite Blockchain et Contrats Intelligents).
Contrats : `src/DemosVote_vulnerable.sol` (fourni), `src/DemosVote_Attaquant.sol`, `src/DemosVote_Securise.sol`.
Tests : `test/Attaques.t.sol` (15 tests, etape 2) et `test/Securise.t.sol` (22 tests, etapes 3 et 4). Execution : `forge test` (37 tests reussis).

---

## Etape 1 : Audit manuel

| N° | Emplacement | Categorie | Severite | OWASP | Description courte |
|---|---|---|---|---|---|
| F1 | `creerScrutin` | Controle d'acces | Critique | SC01 | Tout le monde peut redefinir le scrutin en cours |
| F2 | `creerScrutin` | Logique metier | Elevee | SC03 | Reset incomplet : `totalVotes` et `aVote` persistent, anciens resultats lisibles |
| F3 | `cloturerScrutin` | Controle d'acces | Elevee | SC01 | Cloture a tout moment, par n'importe qui ; pas de cloture automatique |
| F4 | `prolongerVote` | Controle d'acces | Critique | SC01 | Date de fin modifiable sans limite, sans evenement |
| F5 | `modifierAdministrateur` | Controle d'acces | Critique | SC01 | Prise de controle du role administrateur |
| F6 | `annulerScrutin` | Controle d'acces | Elevee | SC01 | Annulation silencieuse par n'importe qui |
| F7 | `inscrireElecteur` | Controle d'acces | Critique | SC01 | Inscription d'electeurs fantomes (Sybil) |
| F8 | `inscrireElecteur` | Integrite des donnees | Critique | SC03 | Reinscription remet `aVote` a false : double vote |
| F9 | `desinscrireElecteur` | Controle d'acces / integrite | Critique | SC01 | Desinscription apres vote, le vote reste compte |
| F10 | `electeurs`, `voter` | Autre : confidentialite | Elevee | Hors Top 10 | Choix de chaque electeur lisible par tous |
| F11 | `creerScrutin`, `cloturerScrutin` | Logique metier (validation, DoS) | Moyenne | SC04 / SC10 | Options vides ou non bornees, duree nulle |
| F12 | `cloturerScrutin` | Logique metier | Mineure | SC03 | Egalite masquee ; sans vote, l'option 0 est declaree gagnante |

Verifications sans faille retenue : pas d'appel externe (pas de reentrance), pas d'oracle, pas de depassement arithmetique (Solidity 0.8.20 verifie les calculs).

---

## Etape 2 : Contrat d'attaque et comportement du contrat vulnerable

Contrat d'attaque : `src/DemosVote_Attaquant.sol`. Chaque faille a une fonction d'attaque et un test dans `test/Attaques.t.sol`.

| Faille | Objectif de l'attaquant | Conditions prealables | Comportement observe (test) |
|---|---|---|---|
| F1 | Remplacer la question et les options d'un scrutin en cours | Aucune | Transaction reussie, la question est remplacee (`test_F1`) |
| F2 | Verifier le residu d'un reset | Un scrutin avec des votes | `totalVotes` reste a 1 apres le reset, `obtenirResultat(2)` vaut encore 1 dans un scrutin a 2 options, l'electeur ayant vote est bloque (`test_F2`) |
| F3 | Stopper le vote avant la date limite | Aucune | `estActif` passe a false, le vote suivant echoue avec « Le scrutin n'est pas actif » (`test_F3`) |
| F4 | Prolonger sans fin, ou fermer immediatement | Aucune | Avec 100 000 h, un vote est accepte 30 jours apres la date initiale. Avec 0 h, « Vote ferme » une seconde plus tard (`test_F4`) |
| F5 | Devenir administrateur | Aucune | `administrateur` pointe vers le contrat attaquant (`test_F5`) |
| F6 | Annuler le scrutin | Aucune | `estActif` passe a false, aucun evenement, le vote deja exprime reste compte (`test_F6`) |
| F7 | Voter avec des comptes fantomes | Aucune | L'adresse est inscrite par un tiers et vote sans restriction (`test_F7`) |
| F8 | Voter deux fois | Electeur deja ayant vote | Apres reinscription, deux votes comptes pour une personne : `totalVotes` = 2 (`test_F8`) |
| F9 | Supprimer un electeur sans effacer son vote | Electeur ayant vote | Le vote reste dans `resultats` ; apres reinscription, l'electeur vote a nouveau (`test_F9`) |
| F10 | Lire les choix | Aucune | `electeurs(alice)` renvoie `voteChoisi = 1` sans transaction (`test_F10`) |
| F11 | Bloquer la cloture ou fermer le scrutin | Aucune | Scrutin sans option : cloture en echec (revert). Duree 0 : vote ferme (`test_F11`) |
| F12 | Verifier la declaration d'egalite | Deux votes d'un vote par option | L'evenement `ResultatFinal("Oui", 1)` est emis sans signaler l'egalite (`test_F12`) |

Pendant les attaques, le contrat ne revert pas : chaque transaction malveillante reussit. Le systeme reste donc coherent au sens technique, mais ses resultats ne sont plus fiables (double vote, electeurs fantomes, duree modifiable).

---

## Etape 3 : Correction des failles

Version securisee : `src/DemosVote_Securise.sol`. Les fonctions metier sont conservees : creation de scrutin, inscription, vote unique, resultats publics, cloture a la date limite, prolongation, annulation, transparence. Le changement principal est le passage du vote en commit-reveal (voir la section Limites).

| Faille n° | Categorie | Probleme identifie | Correction apportee | Pourquoi cette solution elimine la faille |
|---|---|---|---|---|
| F1 | Controle d'acces | `creerScrutin` ouvert a tous | Modifier `seulementAdmin` ; refus si un scrutin non termine existe | Seul l'administrateur cree, et il ne peut pas remplacer un scrutin en cours |
| F2 | Logique metier | Reset incomplet, `aVote` et `totalVotes` persistants | Etat indexe par `scrutinId` (`engagements`, `aRevele`, `resultats`, `totalVotes`) | Chaque scrutin a son propre espace de stockage ; rien ne peut fuiter d'un scrutin a l'autre |
| F3 | Controle d'acces | Cloture anticipee, pas de cloture automatique | `cloturerScrutin` exige la fin de la fenetre de revelation ; un seul appel | Le resultat ne peut etre publie qu'apres la fin du vote ; aucune cloture avancee |
| F4 | Controle d'acces | Date modifiable par tous, sans borne | `prolongerVote` reserve a l'admin, avant la fin seulement, vers l'avant, dans la limite de 30 jours | Aucune cloture anticipee, aucune prolongation illimitee, la date ne recule jamais |
| F5 | Controle d'acces | Role admin jamais verifie | Modifier `seulementAdmin` sur `modifierAdministrateur`, adresse nulle refusee, evenement emis | Seul l'administrateur actuel peut transmettre le role, et le changement est trace |
| F6 | Controle d'acces | Annulation sans controle ni trace | `annulerScrutin` reserve a l'admin, evenement `ScrutinAnnule`, refus si deja finalise | Annulation controlee et tracee ; le vote ne peut plus etre engage ni revele |
| F7 | Controle d'acces | Inscription par n'importe qui | `inscrireElecteur` reserve a l'admin | Liste d'electeurs controlee par l'autorite ; une adresse ne peut pas s'inscrire seule |
| F8 | Integrite | Reinscription remettant `aVote` a false | La reinscription ne touche pas aux engagements ; un vote engage n'est jamais efface | Un electeur ne peut engager qu'un vote par scrutin, quelles que soient les inscriptions |
| F9 | Controle d'acces / integrite | Desinscription apres vote | `desinscrireElecteur` refuse si l'electeur a engage un vote dans le scrutin | Aucun vote compte ne peut perdre son electeur |
| F10 | Confidentialite | Choix public dans `electeurs` et evenement | Commit-reveal : empreinte `keccak256(compte, option, sel)` pendant le vote, choix revele ensuite | Le choix n'est ni stocke ni affiche pendant le vote ; il ne peut etre verifie qu'avec le bon sel |
| F11 | Validation / DoS | Options et duree non validees, boucle non bornee | 2 a 10 options non vides, question non vide, duree entre 1 h et 30 jours | Les boucles sont bornees par `MAX_OPTIONS` ; les entrees invalides sont refusees |
| F12 | Logique metier | Egalite et absence de vote non signalees | Evenement `Egalite` si aucun vote ou si plusieurs options sont en tete | Aucun gagnant arbitraire n'est publie |

---

## Etape 4 : Tests de resistance

Les attaques de l'etape 2 sont rejouees sur la version securisee via le meme contrat attaquant (`test/Securise.t.sol`). Les fonctions d'attaque qui n'ont pas de sens dans le nouveau protocole (vote direct) sont remplacees par les tests du commit-reveal.

| Attaque | Avant correction (contrat vulnerable) | Apres correction (contrat securise) | Test |
|---|---|---|---|
| F1 | Transaction reussie, question remplacee | Revert « Reserve a l'administrateur » | `test_F1_attaqueBloquee` |
| F2 | Reset incomplet, electeur bloque, residu lisible | Revert « Scrutin precedent encore en cours » ; nouveau scrutin propre | `test_F2_pasDeRemplacementEnCours`, `test_F2_nouveauScrutinSansResidu` |
| F3 | Cloture avant la date limite reussie | Revert « Scrutin encore ouvert » | `test_F3_clotureAnticipeeBloquee` |
| F4 | Date modifiable sans limite | Revert pour l'attaquant ; « Duree maximale depassee » au-dela de 30 jours | `test_F4_attaqueBloquee`, `test_F4_dureeMaximaleRespectee` |
| F5 | Admin pris par l'attaquant | Revert ; l'admin reste le deployeur | `test_F5_attaqueBloquee` |
| F6 | Scrutin annule silencieusement | Revert ; aucune annulation possible par un tiers | `test_F6_attaqueBloquee` |
| F7 | Electeur fantome inscrit | Revert ; l'adresse n'est pas inscrite | `test_F7_attaqueBloquee` |
| F8 | Double vote par reinscription | Revert ; une reinscription par l'admin ne permet pas un second vote (« A deja vote ») | `test_F8_attaqueBloquee`, `test_F8_reinscriptionAdminNeDonnePasUnSecondVote` |
| F9 | Vote conserve apres desinscription, nouveau vote possible | Revert « Electeur a deja engage un vote » | `test_F9_attaqueBloquee`, `test_F9_desinscriptionApresVoteRefusee` |
| F10 | Choix lisible par tous | Seule l'empreinte est visible ; le resultat reste a zero avant revelation ; fausse revelation rejetee | `test_F10_choixSecretPendantLeVote`, `test_F10_revelationFausseRejetee` |
| F11 | Options vides, duree nulle acceptees | Revert « Nombre d'options invalide », « Duree invalide », « Question vide » | `test_F11_entreesInvalidesRefusees` |
| F12 | Egalite masquee | Evenement `Egalite` emis | `test_F12_egaliteSignalee` |

Fonctionnalites legitimes verifiees : cycle complet (engagement, revelation, cloture, `ResultatFinal`), prolongation avant la fin, refus d'un vote hors delai, refus d'un non-inscrit, un seul vote par electeur, scrutin ferme a la date prevue, revelation seulement dans la fenetre prevue et une seule fois.

Resultats : les 37 tests passent (`forge test`). Les 15 tests de l'etape 2 prouvent les failles ; les 22 tests de l'etape 4 prouvent les corrections.

---

## Limites et conflits de specification

1. **Secret du vote et transparence.** Les specifications demandent a la fois des resultats publics pendant le scrutin et une transparence verifiable. Un vote en clair dans une transaction est toujours visible, meme sans mapping public ; le seul moyen d'empecher la lecture pendant le vote est le commit-reveal. Consequence : les totaux ne sont visibles qu'apres revelation, pas en temps reel. Une fois revele, le choix de chaque electeur reste public (evenement `VoteRevele`), ce qui est la transparence demandee. Le secret ne vaut que pendant la phase d'engagement.
2. **Le commit-reveal exige que l'electeur revienne reveler son vote.** Un electeur qui ne revele pas voit son vote non compte. Ce choix est documente et ne peut pas etre evite sans changer le modele.
3. **Confiance dans l'administrateur.** La version securisee reste centralisee : l'administrateur peut inscrire ou desinscrire les electeurs non engages. C'est voulu par la specification, mais a mentionner comme risque residuel.
4. **Identite des electeurs.** Une adresse Ethereum ne prouve pas l'identite d'une personne. La protection contre les electeurs fantomes repose sur la liste controlee par l'administrateur, pas sur le contrat lui-meme.
5. **Changements d'interface.** `voter` est remplace par `engagerVote` puis `reveler`, et les evenements sont renommes. Le comportement metier reste identique, mais les integrations doivent etre adaptees.
6. **Non deploye.** Les contrats n'ont ete testes qu'avec Foundry en local, jamais sur un reseau de test public ni audites par un tiers.

---

## Reproduire les resultats

```
forge build
forge test -vv
```

Version du compilateur : Solidity 0.8.20. Les numeros de ligne de l'etape 1 sont approximatifs et doivent etre verifies sur votre copie du fichier fourni.

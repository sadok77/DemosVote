// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

// Version securisee de DemosVote.
// Fonctionnalites conservees : creation de scrutin, inscription, vote unique,
// resultats publics, cloture a la date limite, prolongation, annulation, transparence.
// Changement assume : le vote passe en commit-reveal (voir RAPPORT.md, conflit secret/transparence).
contract DemosVoteSecurise {
    // ---------- Constantes de securite ----------
    uint public constant MAX_OPTIONS = 10;          // borne la boucle (F11)
    uint public constant DUREE_MAX = 30 days;       // borne la duree totale (F4, F11)
    uint public constant DELAI_REVELATION = 24 hours; // fenetre de revelation apres la cloture du vote

    // ---------- Structures ----------
    struct Scrutin {
        string question;
        string[] options;
        uint dateDebut;
        uint dateFin;
        address createur;
        bool annule;
        bool finalise;
    }

    // ---------- Etat ----------
    address public administrateur;
    Scrutin public scrutin;                 // le getter omet le tableau options
    uint public scrutinId;                  // 0 = aucun scrutin ; chaque creation incremente l'identifiant

    mapping(address => bool) public estInscrit;
    // Etat par scrutin : pas de reset possible d'un scrutin a l'autre (F2, F8)
    mapping(uint => mapping(address => bytes32)) public engagements; // empreinte du vote (commit)
    mapping(uint => mapping(address => bool)) public aRevele;
    mapping(uint => mapping(uint => uint)) private resultats;        // votes reveles par option
    mapping(uint => uint) public totalVotes;                         // votes reveles par scrutin

    // ---------- Evenements ----------
    event ScrutinCree(uint indexed id, string question, uint dateDebut, uint dateFin);
    event ScrutinProlonge(uint indexed id, uint ancienneFin, uint nouvelleFin);
    event ScrutinAnnule(uint indexed id);
    event ElecteurInscrit(address indexed compte);
    event ElecteurDesinscrit(address indexed compte);
    event VoteEngage(uint indexed id, address indexed compte);
    event VoteRevele(uint indexed id, address indexed compte, uint indexOption);
    event ResultatFinal(uint indexed id, string gagnant, uint nombreVotes);
    event Egalite(uint indexed id, uint nombreVotes);
    event AdministrateurModifie(address indexed ancien, address indexed nouveau);

    // ---------- Acces ----------
    modifier seulementAdmin() {
        require(msg.sender == administrateur, "Reserve a l'administrateur"); // F1, F5, F6, F7
        _;
    }

    constructor() {
        administrateur = msg.sender;
    }

    // ==============================================
    //  CREATION ET GESTION DU SCRUTIN
    // ==============================================
    function creerScrutin(
        string memory question,
        string[] memory options,
        uint dureeHeures
    ) public seulementAdmin {
        // F2 : impossible de remplacer un scrutin encore en cours
        require(scrutinId == 0 || scrutin.finalise || scrutin.annule, "Scrutin precedent encore en cours");
        require(bytes(question).length > 0, "Question vide");                  // F11
        require(options.length >= 2 && options.length <= MAX_OPTIONS, "Nombre d'options invalide"); // F11
        for (uint i = 0; i < options.length; i++) {
            require(bytes(options[i]).length > 0, "Option vide");              // F11
        }
        require(dureeHeures > 0 && dureeHeures * 1 hours <= DUREE_MAX, "Duree invalide"); // F11

        scrutinId += 1;
        delete scrutin;
        scrutin.question = question;
        scrutin.options = options;
        scrutin.dateDebut = block.timestamp;
        scrutin.dateFin = block.timestamp + dureeHeures * 1 hours;
        scrutin.createur = msg.sender;

        emit ScrutinCree(scrutinId, question, scrutin.dateDebut, scrutin.dateFin);
    }

    // Cloture publique, mais seulement une fois la fenetre de revelation ecoulee (F3).
    // Personne ne peut fermer le vote plus tot, et le resultat ne peut etre publie qu'une seule fois.
    function cloturerScrutin() public {
        require(scrutinId != 0, "Aucun scrutin");
        require(!scrutin.finalise, "Deja finalise");
        require(
            scrutin.annule || block.timestamp > scrutin.dateFin + DELAI_REVELATION,
            "Scrutin encore ouvert"
        );
        scrutin.finalise = true;
        if (scrutin.annule) {
            return;
        }

        uint maxVotes = 0;
        uint indexGagnant = 0;
        uint nbMax = 0;
        for (uint i = 0; i < scrutin.options.length; i++) {
            uint v = resultats[scrutinId][i];
            if (v > maxVotes) {
                maxVotes = v;
                indexGagnant = i;
                nbMax = 1;
            } else if (v == maxVotes) {
                nbMax += 1;
            }
        }

        // F12 : aucune egalite ni aucun vote n'est masque par un choix arbitraire
        if (maxVotes == 0 || nbMax > 1) {
            emit Egalite(scrutinId, maxVotes);
        } else {
            emit ResultatFinal(scrutinId, scrutin.options[indexGagnant], maxVotes);
        }
    }

    // F4 : seul l'administrateur peut prolonger, uniquement avant la fin, et seulement vers l'avant
    function prolongerVote(uint nouvellesHeures) public seulementAdmin {
        require(scrutinId != 0, "Aucun scrutin");
        require(!scrutin.finalise && !scrutin.annule, "Scrutin termine");
        require(block.timestamp <= scrutin.dateFin, "Vote deja ferme");
        require(nouvellesHeures > 0, "Extension nulle");

        uint nouvelleFin = scrutin.dateFin + nouvellesHeures * 1 hours;
        require(nouvelleFin - scrutin.dateDebut <= DUREE_MAX, "Duree maximale depassee");

        uint ancienneFin = scrutin.dateFin;
        scrutin.dateFin = nouvelleFin;
        emit ScrutinProlonge(scrutinId, ancienneFin, nouvelleFin);
    }

    // F6 : annulation reservee a l'administrateur, tracee par un evenement
    function annulerScrutin() public seulementAdmin {
        require(scrutinId != 0 && !scrutin.annule && !scrutin.finalise, "Annulation impossible");
        scrutin.annule = true;
        emit ScrutinAnnule(scrutinId);
    }

    // F5 : changement d'administrateur reserve a l'administrateur actuel
    function modifierAdministrateur(address nouveauAdmin) public seulementAdmin {
        require(nouveauAdmin != address(0), "Adresse nulle");
        emit AdministrateurModifie(administrateur, nouveauAdmin);
        administrateur = nouveauAdmin;
    }

    // ==============================================
    //  INSCRIPTION DES ELECTEURS
    // ==============================================
    // F7 : seul l'administrateur inscrit
    // F8 : reinscrire ne reinitialise jamais un vote deja compte (etat par scrutin)
    function inscrireElecteur(address compte) public seulementAdmin {
        require(compte != address(0), "Adresse nulle");
        estInscrit[compte] = true;
        emit ElecteurInscrit(compte);
    }

    // F9 : impossible de desinscrire un electeur qui a deja engage ou revele son vote
    function desinscrireElecteur(address compte) public seulementAdmin {
        require(engagements[scrutinId][compte] == bytes32(0), "Electeur a deja engage un vote");
        estInscrit[compte] = false;
        emit ElecteurDesinscrit(compte);
    }

    // ==============================================
    //  VOTE : PHASE 1 (ENGAGEMENT) ET PHASE 2 (REVELATION)
    // ==============================================
    // Empreinte a calculer hors chaine : calculerEmpreinte(msg.sender, option, sel)
    function calculerEmpreinte(address compte, uint indexOption, bytes32 sel) public pure returns (bytes32) {
        return keccak256(abi.encode(compte, indexOption, sel));
    }

    // Phase 1 : pendant [dateDebut, dateFin], l'electeur publie seulement une empreinte (F10)
    function engagerVote(bytes32 empreinte) public {
        require(scrutinId != 0, "Aucun scrutin");
        require(!scrutin.annule, "Scrutin annule");
        require(block.timestamp >= scrutin.dateDebut, "Vote pas encore ouvert");
        require(block.timestamp <= scrutin.dateFin, "Vote ferme");                // date limite respectee
        require(estInscrit[msg.sender], "Non inscrit");
        require(engagements[scrutinId][msg.sender] == bytes32(0), "A deja vote");  // un seul vote
        require(empreinte != bytes32(0), "Empreinte invalide");

        engagements[scrutinId][msg.sender] = empreinte;
        emit VoteEngage(scrutinId, msg.sender);
    }

    // Phase 2 : pendant (dateFin, dateFin + DELAI_REVELATION], l'electeur revele son choix.
    // Le vote n'est compte qu'ici, et seulement si l'empreinte correspond exactement.
    function reveler(uint indexOption, bytes32 sel) public {
        require(scrutinId != 0, "Aucun scrutin");
        require(!scrutin.annule, "Scrutin annule");
        require(block.timestamp > scrutin.dateFin, "Revelation pas encore ouverte");
        require(block.timestamp <= scrutin.dateFin + DELAI_REVELATION, "Revelation terminee");

        bytes32 engagement = engagements[scrutinId][msg.sender];
        require(engagement != bytes32(0), "Aucun engagement");
        require(!aRevele[scrutinId][msg.sender], "A deja revele");
        require(indexOption < scrutin.options.length, "Option invalide");
        require(calculerEmpreinte(msg.sender, indexOption, sel) == engagement, "Empreinte incorrecte");

        aRevele[scrutinId][msg.sender] = true;
        resultats[scrutinId][indexOption] += 1;
        totalVotes[scrutinId] += 1;
        emit VoteRevele(scrutinId, msg.sender, indexOption);
    }

    // ==============================================
    //  CONSULTATION
    // ==============================================
    // Les tallies ne sont visibles qu'apres revelation : un vote non revele n'influence rien
    function obtenirResultat(uint indexOption) public view returns (uint) {
        require(scrutinId != 0 && indexOption < scrutin.options.length, "Option invalide");
        return resultats[scrutinId][indexOption];
    }

    function obtenirQuestion() public view returns (string memory) {
        return scrutin.question;
    }

    function obtenirOptions() public view returns (string[] memory) {
        return scrutin.options;
    }
}

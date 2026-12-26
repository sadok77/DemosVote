// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import {Test} from "forge-std/Test.sol";
import {DemosVoteSecurise} from "../src/DemosVote_Securise.sol";
import {DemosVoteAttaquant} from "../src/DemosVote_Attaquant.sol";

// Etape 4 : les attaques de l'etape 2 sont rejouees contre la version securisee,
// puis les tests verifient que les fonctions legitimes restent operationnelles.
contract SecuriseTest is Test {
    event ResultatFinal(uint indexed id, string gagnant, uint nombreVotes);
    event Egalite(uint indexed id, uint nombreVotes);

    DemosVoteSecurise vote;
    DemosVoteAttaquant attaquant;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address fantome = makeAddr("fantome");

    string constant REFUS_ADMIN = "Reserve a l'administrateur";

    function setUp() public {
        vote = new DemosVoteSecurise(); // administrateur = ce contrat de test
        attaquant = new DemosVoteAttaquant(address(vote));
    }

    function _deuxOptions() internal pure returns (string[] memory o) {
        o = new string[](2);
        o[0] = "Oui";
        o[1] = "Non";
    }

    function _troisOptions() internal pure returns (string[] memory o) {
        o = new string[](3);
        o[0] = "A";
        o[1] = "B";
        o[2] = "C";
    }

    function _engager(address compte, uint option, bytes32 sel) internal {
        bytes32 e = vote.calculerEmpreinte(compte, option, sel);
        vm.prank(compte);
        vote.engagerVote(e);
    }

    function _reveler(address compte, uint option, bytes32 sel) internal {
        vm.prank(compte);
        vote.reveler(option, sel);
    }

    // ---------- Fonctionnalites legitimes ----------

    function test_legitime_cycleComplet() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        vote.inscrireElecteur(bob);
        _engager(alice, 0, bytes32(uint(1)));
        _engager(bob, 0, bytes32(uint(2)));
        assertEq(vote.obtenirResultat(0), 0); // rien n'est compte avant la revelation

        vm.warp(block.timestamp + 24 hours + 1);
        _reveler(alice, 0, bytes32(uint(1)));
        _reveler(bob, 0, bytes32(uint(2)));
        assertEq(vote.obtenirResultat(0), 2);
        assertEq(vote.totalVotes(1), 2);

        vm.warp(block.timestamp + 24 hours);
        vm.expectEmit(true, false, false, true);
        emit ResultatFinal(1, "Oui", 2);
        vote.cloturerScrutin();
        (, , , , , bool finalise) = vote.scrutin();
        assertTrue(finalise);
    }

    function test_legitime_prolongationAvantFin() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        uint t0 = block.timestamp;
        vote.prolongerVote(2);
        (, , uint fin, , , ) = vote.scrutin();
        assertEq(fin, t0 + 26 hours);
    }

    // ---------- Etape 4 : attaques rejouees ----------

    // F1 : l'attaquant ne peut plus redefinir le scrutin
    function test_F1_attaqueBloquee() public {
        vote.creerScrutin("Officielle", _deuxOptions(), 24);
        vm.expectRevert(bytes(REFUS_ADMIN));
        attaquant.f1_redefinirScrutin("Piratee", _troisOptions(), 1);
        assertEq(vote.obtenirQuestion(), "Officielle");
    }

    // F2 : pas de nouveau scrutin tant que le precedent n'est pas termine
    function test_F2_pasDeRemplacementEnCours() public {
        vote.creerScrutin("Q1", _deuxOptions(), 24);
        vm.expectRevert("Scrutin precedent encore en cours");
        vote.creerScrutin("Q2", _deuxOptions(), 24);
    }

    // F2 : une fois le scrutin termine, le nouveau scrutin part de zero
    function test_F2_nouveauScrutinSansResidu() public {
        vote.creerScrutin("Q1", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        _engager(alice, 0, bytes32(uint(7)));
        vm.warp(block.timestamp + 24 hours + 1);
        _reveler(alice, 0, bytes32(uint(7)));
        vm.warp(block.timestamp + 24 hours);
        vote.cloturerScrutin();

        vote.creerScrutin("Q2", _troisOptions(), 24);
        assertEq(vote.obtenirResultat(0), 0);
        assertEq(vote.totalVotes(2), 0);
        _engager(alice, 2, bytes32(uint(8))); // alice peut voter a nouveau
    }

    // F3 : cloture anticipee impossible
    function test_F3_clotureAnticipeeBloquee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vm.expectRevert("Scrutin encore ouvert");
        attaquant.f3_cloturer();
        (, , , , , bool finalise) = vote.scrutin();
        assertFalse(finalise);
    }

    // F4 : l'attaquant ne peut pas modifier la date, l'admin ne peut pas depasser la duree maximale
    function test_F4_attaqueBloquee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vm.expectRevert(bytes(REFUS_ADMIN));
        attaquant.f4_modifierDuree(100000);
    }

    function test_F4_dureeMaximaleRespectee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vm.expectRevert("Duree maximale depassee");
        vote.prolongerVote(30 * 24); // 24h + 720h > 30 jours
    }

    // F5 : prise de controle refusee
    function test_F5_attaqueBloquee() public {
        vm.expectRevert(bytes(REFUS_ADMIN));
        attaquant.f5_prendreAdministration();
        assertEq(vote.administrateur(), address(this));
    }

    // F6 : annulation refusee
    function test_F6_attaqueBloquee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vm.expectRevert(bytes(REFUS_ADMIN));
        attaquant.f6_annuler();
    }

    // F7 : inscription d'un fantome refusee
    function test_F7_attaqueBloquee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vm.expectRevert(bytes(REFUS_ADMIN));
        attaquant.f7_inscrireFantome(fantome);
        assertFalse(vote.estInscrit(fantome));
    }

    // F8 : reinscription par l'attaquant refusee, et reinscription par l'admin ne permet pas un second vote
    function test_F8_attaqueBloquee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        _engager(alice, 0, bytes32(uint(3)));
        vm.expectRevert(bytes(REFUS_ADMIN));
        attaquant.f8_reinscrire(alice);
    }

    function test_F8_reinscriptionAdminNeDonnePasUnSecondVote() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        _engager(alice, 0, bytes32(uint(3)));
        vote.inscrireElecteur(alice); // reinscription par l'admin
        vm.prank(alice);
        vm.expectRevert("A deja vote");
        vote.engagerVote(bytes32(uint(9)));
    }

    // F9 : desinscription par l'attaquant refusee, et desinscription apres engagement refusee
    function test_F9_attaqueBloquee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        _engager(alice, 0, bytes32(uint(4)));
        vm.expectRevert(bytes(REFUS_ADMIN));
        attaquant.f9_desinscrire(alice);
    }

    function test_F9_desinscriptionApresVoteRefusee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        _engager(alice, 0, bytes32(uint(4)));
        vm.expectRevert("Electeur a deja engage un vote");
        vote.desinscrireElecteur(alice);
        assertTrue(vote.estInscrit(alice));
    }

    // F10 : pendant le vote, seule une empreinte est publique, le resultat reste cache
    function test_F10_choixSecretPendantLeVote() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        bytes32 sel = bytes32(uint(5));
        _engager(alice, 1, sel);
        assertEq(vote.obtenirResultat(1), 0);
        assertEq(vote.engagements(1, alice), vote.calculerEmpreinte(alice, 1, sel));
    }

    // F10 : une revelation avec un autre choix ou un autre sel est rejetee
    function test_F10_revelationFausseRejetee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        _engager(alice, 1, bytes32(uint(5)));
        vm.warp(block.timestamp + 24 hours + 1);
        vm.prank(alice);
        vm.expectRevert("Empreinte incorrecte");
        vote.reveler(0, bytes32(uint(5)));
        vm.prank(alice);
        vm.expectRevert("Empreinte incorrecte");
        vote.reveler(1, bytes32(uint(6)));
    }

    // F10 : pas de revelation pendant la phase d'engagement, ni deux fois
    function test_F10_revelationDansLOrdre() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        _engager(alice, 1, bytes32(uint(5)));
        vm.prank(alice);
        vm.expectRevert("Revelation pas encore ouverte");
        vote.reveler(1, bytes32(uint(5)));

        vm.warp(block.timestamp + 24 hours + 1);
        _reveler(alice, 1, bytes32(uint(5)));
        vm.prank(alice);
        vm.expectRevert("A deja revele");
        vote.reveler(1, bytes32(uint(5)));
    }

    // F11 : entrees invalides refusees
    function test_F11_entreesInvalidesRefusees() public {
        string[] memory vide = new string[](0);
        vm.expectRevert("Nombre d'options invalide");
        vote.creerScrutin("Q", vide, 24);

        string[] memory une = new string[](1);
        une[0] = "Seule";
        vm.expectRevert("Nombre d'options invalide");
        vote.creerScrutin("Q", une, 24);

        string[] memory trop = new string[](11);
        for (uint i = 0; i < 11; i++) {
            trop[i] = "x";
        }
        vm.expectRevert("Nombre d'options invalide");
        vote.creerScrutin("Q", trop, 24);

        vm.expectRevert("Duree invalide");
        vote.creerScrutin("Q", _deuxOptions(), 0);

        vm.expectRevert("Question vide");
        vote.creerScrutin("", _deuxOptions(), 24);
    }

    // F12 : une egalite est signalee explicitement, sans gagnant arbitraire
    function test_F12_egaliteSignalee() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        vote.inscrireElecteur(bob);
        _engager(alice, 0, bytes32(uint(1)));
        _engager(bob, 1, bytes32(uint(2)));
        vm.warp(block.timestamp + 24 hours + 1);
        _reveler(alice, 0, bytes32(uint(1)));
        _reveler(bob, 1, bytes32(uint(2)));
        vm.warp(block.timestamp + 24 hours);
        vm.expectEmit(true, false, false, true);
        emit Egalite(1, 1);
        vote.cloturerScrutin();
    }

    // Un vote ne peut pas etre engage apres la date limite
    function test_horsDelai_engagementRefuse() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        vote.inscrireElecteur(alice);
        bytes32 e = vote.calculerEmpreinte(alice, 0, bytes32(uint(1)));
        vm.warp(block.timestamp + 24 hours + 1);
        vm.prank(alice);
        vm.expectRevert("Vote ferme");
        vote.engagerVote(e);
    }

    // Un non-inscrit ne peut pas voter
    function test_nonInscrit_refuse() public {
        vote.creerScrutin("Q", _deuxOptions(), 24);
        bytes32 e = vote.calculerEmpreinte(fantome, 0, bytes32(uint(1)));
        vm.prank(fantome);
        vm.expectRevert("Non inscrit");
        vote.engagerVote(e);
    }
}

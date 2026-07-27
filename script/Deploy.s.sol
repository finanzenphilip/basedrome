// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {BasedromeToken} from "../src/ve/BasedromeToken.sol";
import {VotingEscrow} from "../src/ve/VotingEscrow.sol";
import {Voter} from "../src/ve/Voter.sol";
import {Minter} from "../src/ve/Minter.sol";

/// @title Deploy
/// @notice Rollt das ve(3,3)-System aus. NUR FUER TESTNETZE.
///
/// @dev Reihenfolge ist nicht beliebig:
///      1. Token          (Deployer ist zunaechst Minter, um die Startmenge zu praegen)
///      2. VotingEscrow   (braucht den Token)
///      3. Voter          (braucht Escrow, Token, NFPM)
///      4. Escrow.setVoter / Voter.setMinter  (einmalige Verdrahtung)
///      5. Startmenge praegen, SOLANGE der Deployer noch Minter ist
///      6. Minter         (braucht alle drei)
///      7. Token.setMinter -> ab hier kann nur noch der Minter praegen
contract Deploy is Script {
    /// @notice Wochen-Startemission
    uint256 constant INITIAL_WEEKLY = 10_000_000e18;
    /// @notice Startmenge fuer die Bootstrap-Phase
    uint256 constant GENESIS_SUPPLY = 50_000_000e18;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);

        // Auf Base Sepolia gibt es keinen Aerodrome-NFPM. Fuer den Testnet-Lauf
        // wird die Adresse per ENV gesetzt, sonst bleibt sie leer und Gauges
        // koennen erst spaeter angelegt werden.
        address nfpm = vm.envOr("NFPM_ADDRESS", address(0));

        console2.log("Deployer :", deployer);
        console2.log("ChainId  :", block.chainid);
        console2.log("NFPM     :", nfpm);

        vm.startBroadcast(pk);

        BasedromeToken token = new BasedromeToken();
        VotingEscrow ve = new VotingEscrow(address(token));
        Voter voter = new Voter(address(ve), address(token), nfpm);

        ve.setVoter(address(voter));

        // Startmenge praegen, solange der Deployer noch Mint-Rechte hat.
        token.mint(deployer, GENESIS_SUPPLY);

        Minter minter = new Minter(address(token), address(ve), address(voter), INITIAL_WEEKLY);
        voter.setMinter(address(minter));
        token.setMinter(address(minter)); // ab hier ist die Rolle eingefroren

        vm.stopBroadcast();

        console2.log("");
        console2.log("=== Deployment ===");
        console2.log("BasedromeToken :", address(token));
        console2.log("VotingEscrow   :", address(ve));
        console2.log("Voter          :", address(voter));
        console2.log("Minter         :", address(minter));

        _writeDeployment(address(token), address(ve), address(voter), address(minter));
    }

    function _writeDeployment(address token, address ve, address voter, address minter) internal {
        string memory json = string.concat(
            "{\n",
            '  "chainId": ',
            vm.toString(block.chainid),
            ",\n",
            '  "BasedromeToken": "',
            vm.toString(token),
            '",\n',
            '  "VotingEscrow": "',
            vm.toString(ve),
            '",\n',
            '  "Voter": "',
            vm.toString(voter),
            '",\n',
            '  "Minter": "',
            vm.toString(minter),
            '"\n',
            "}\n"
        );
        vm.writeFile(string.concat("./deployments/", vm.toString(block.chainid), ".json"), json);
    }
}

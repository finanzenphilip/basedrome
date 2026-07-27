// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {BasedromeToken} from "../src/ve/BasedromeToken.sol";
import {VotingEscrow} from "../src/ve/VotingEscrow.sol";
import {Voter} from "../src/ve/Voter.sol";
import {Minter} from "../src/ve/Minter.sol";
import {CLGauge} from "../src/ve/CLGauge.sol";
import {Bribe} from "../src/ve/Bribe.sol";
import {MockV3Pool, MockNFPM} from "./mocks/MockUniV3.sol";

contract MockUSDC is ERC20 {
    constructor() ERC20("USD Coin", "USDC") {}

    function mint(address to, uint256 a) external {
        _mint(to, a);
    }
}

contract BasedromeTest is Test {
    uint256 constant WEEK = 7 days;
    uint256 constant MAXTIME = 4 * 365 days;

    BasedromeToken bsdr;
    VotingEscrow ve;
    Voter voter;
    Minter minter;
    MockNFPM nfpm;
    MockUSDC usdc;

    MockV3Pool poolA;
    MockV3Pool poolB;
    CLGauge gaugeA;
    CLGauge gaugeB;
    Bribe bribeA;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address protocolTeam = makeAddr("protocolTeam");

    function setUp() public {
        vm.warp(1_800_000_000); // fester Startzeitpunkt, damit Epochen deterministisch sind

        bsdr = new BasedromeToken();
        ve = new VotingEscrow(address(bsdr));
        nfpm = new MockNFPM();
        usdc = new MockUSDC();
        voter = new Voter(address(ve), address(bsdr), address(nfpm));

        ve.setVoter(address(voter));

        // Startverteilung praegen, solange der Deployer noch Minter ist.
        bsdr.mint(alice, 1_000_000e18);
        bsdr.mint(bob, 1_000_000e18);

        minter = new Minter(address(bsdr), address(ve), address(voter), 10_000_000e18);
        voter.setMinter(address(minter));
        bsdr.setMinter(address(minter));

        poolA = new MockV3Pool(address(usdc), address(bsdr), 500);
        poolB = new MockV3Pool(address(usdc), address(bsdr), 3000);
        gaugeA = CLGauge(voter.createGauge(address(poolA)));
        gaugeB = CLGauge(voter.createGauge(address(poolB)));
        bribeA = Bribe(voter.bribes(address(gaugeA)));
    }

    // -----------------------------------------------------------------
    // VotingEscrow
    // -----------------------------------------------------------------

    function test_LockGivesVotingPowerProportionalToDuration() public {
        vm.startPrank(alice);
        bsdr.approve(address(ve), type(uint256).max);
        uint256 fourYear = ve.createLock(100_000e18, MAXTIME);
        uint256 oneYear = ve.createLock(100_000e18, 365 days);
        vm.stopPrank();

        uint256 powerLong = ve.balanceOfNFT(fourYear);
        uint256 powerShort = ve.balanceOfNFT(oneYear);

        console2.log("4-Jahres-Lock Stimmkraft:", powerLong / 1e18);
        console2.log("1-Jahres-Lock Stimmkraft:", powerShort / 1e18);

        // Gleicher Einsatz, vierfache Dauer, ungefaehr vierfache Stimmkraft.
        assertApproxEqRel(powerLong, powerShort * 4, 0.01e18, "4x Dauer sollte ~4x Stimmkraft geben");
        assertGt(powerLong, powerShort);
    }

    function test_VotingPowerDecaysToZero() public {
        vm.startPrank(alice);
        bsdr.approve(address(ve), type(uint256).max);
        uint256 id = ve.createLock(100_000e18, MAXTIME);
        vm.stopPrank();

        uint256 start = ve.balanceOfNFT(id);
        vm.warp(block.timestamp + 2 * 365 days);
        uint256 half = ve.balanceOfNFT(id);
        vm.warp(block.timestamp + 2 * 365 days + WEEK);
        uint256 end = ve.balanceOfNFT(id);

        assertApproxEqRel(half, start / 2, 0.02e18, "nach halber Laufzeit ~halbe Stimmkraft");
        assertEq(end, 0, "nach Ablauf keine Stimmkraft");
    }

    function test_TotalSupplyTracksDecayAndExpiry() public {
        vm.startPrank(alice);
        bsdr.approve(address(ve), type(uint256).max);
        ve.createLock(100_000e18, MAXTIME);
        vm.stopPrank();

        vm.startPrank(bob);
        bsdr.approve(address(ve), type(uint256).max);
        ve.createLock(100_000e18, 4 * WEEK);
        vm.stopPrank();

        uint256 before = ve.totalSupply();
        assertGt(before, 0);

        // Bobs kurzer Lock laeuft aus, seine Steigung muss aus dem Aggregat fallen.
        vm.warp(block.timestamp + 5 * WEEK);
        uint256 after_ = ve.totalSupply();

        assertLt(after_, before, "Gesamtstimmkraft muss verfallen");
        assertGt(after_, 0, "Alices 4-Jahres-Lock lebt noch");
    }

    function test_CannotWithdrawBeforeExpiry() public {
        vm.startPrank(alice);
        bsdr.approve(address(ve), type(uint256).max);
        uint256 id = ve.createLock(100_000e18, MAXTIME);
        vm.expectRevert(VotingEscrow.LockNotExpired.selector);
        ve.withdraw(id);
        vm.stopPrank();
    }

    function test_WithdrawAfterExpiryReturnsPrincipal() public {
        vm.startPrank(alice);
        bsdr.approve(address(ve), type(uint256).max);
        uint256 id = ve.createLock(100_000e18, 4 * WEEK);
        uint256 balBefore = bsdr.balanceOf(alice);

        vm.warp(block.timestamp + 5 * WEEK);
        ve.withdraw(id);
        vm.stopPrank();

        assertEq(bsdr.balanceOf(alice), balBefore + 100_000e18);
    }

    // -----------------------------------------------------------------
    // Voting
    // -----------------------------------------------------------------

    function test_VoteSplitsPowerAcrossGauges() public {
        uint256 id = _lock(alice, 100_000e18, MAXTIME);

        address[] memory gs = new address[](2);
        uint256[] memory ws = new uint256[](2);
        gs[0] = address(gaugeA);
        gs[1] = address(gaugeB);
        ws[0] = 75;
        ws[1] = 25;

        vm.prank(alice);
        voter.vote(id, gs, ws);

        uint256 wA = voter.weights(address(gaugeA));
        uint256 wB = voter.weights(address(gaugeB));

        console2.log("Gauge A Stimmen:", wA / 1e18);
        console2.log("Gauge B Stimmen:", wB / 1e18);

        assertApproxEqRel(wA, wB * 3, 0.01e18, "75/25 Split");
        assertEq(voter.totalWeight(), wA + wB);
    }

    function test_CannotVoteTwiceInSameEpoch() public {
        uint256 id = _lock(alice, 100_000e18, MAXTIME);
        (address[] memory gs, uint256[] memory ws) = _single(address(gaugeA));

        vm.prank(alice);
        voter.vote(id, gs, ws);

        vm.prank(alice);
        vm.expectRevert(Voter.AlreadyVotedThisEpoch.selector);
        voter.vote(id, gs, ws);
    }

    function test_CannotTransferWhileVoted() public {
        uint256 id = _lock(alice, 100_000e18, MAXTIME);
        (address[] memory gs, uint256[] memory ws) = _single(address(gaugeA));

        vm.prank(alice);
        voter.vote(id, gs, ws);

        vm.prank(alice);
        vm.expectRevert(VotingEscrow.AttachedToVote.selector);
        ve.transferFrom(alice, bob, id);

        // Nach reset geht der Transfer.
        vm.prank(alice);
        voter.reset(id);
        vm.prank(alice);
        ve.transferFrom(alice, bob, id);
        assertEq(ve.ownerOf(id), bob);
    }

    // -----------------------------------------------------------------
    // Emissionen: der volle Zyklus
    // -----------------------------------------------------------------

    function test_FullEpochCycle_VotesSteerEmissions() public {
        uint256 aliceId = _lock(alice, 300_000e18, MAXTIME);
        uint256 bobId = _lock(bob, 100_000e18, MAXTIME);

        // Alice stimmt fuer A, Bob fuer B. Verhaeltnis der Stimmkraft 3:1.
        (address[] memory gA, uint256[] memory wA) = _single(address(gaugeA));
        (address[] memory gB, uint256[] memory wB) = _single(address(gaugeB));
        vm.prank(alice);
        voter.vote(aliceId, gA, wA);
        vm.prank(bob);
        voter.vote(bobId, gB, wB);

        // Epoche weiterdrehen, Minter praegt.
        vm.warp(block.timestamp + WEEK + 1);
        minter.updatePeriod();

        voter.distribute(address(gaugeA));
        voter.distribute(address(gaugeB));

        uint256 emiA = bsdr.balanceOf(address(gaugeA));
        uint256 emiB = bsdr.balanceOf(address(gaugeB));

        console2.log("Emissionen Gauge A:", emiA / 1e18);
        console2.log("Emissionen Gauge B:", emiB / 1e18);

        assertGt(emiA, 0, "Gauge A muss Emissionen bekommen");
        assertApproxEqRel(emiA, emiB * 3, 0.01e18, "3:1 Stimmen ergibt 3:1 Emissionen");
    }

    function test_WeeklyEmissionDecays() public {
        uint256 first = minter.weekly();
        vm.warp(block.timestamp + WEEK + 1);
        minter.updatePeriod();
        uint256 second = minter.weekly();

        console2.log("Woche 1:", first / 1e18);
        console2.log("Woche 2:", second / 1e18);

        assertEq(second, (first * 9900) / 10000, "minus 1 Prozent pro Woche");
    }

    // -----------------------------------------------------------------
    // CLGauge: der eigentliche Kern
    // -----------------------------------------------------------------

    function test_OnlyInRangeLiquidityEarnsEmissions() public {
        // Pool steht bei Tick 0.
        poolA.setTick(0);

        // Alice: Position umspannt den aktuellen Preis  -> in range
        uint256 inRangeId = nfpm.mintPosition(alice, address(usdc), address(bsdr), 500, -600, 600, 1_000e18);
        // Bob: Position liegt weit oberhalb              -> out of range
        uint256 outOfRangeId = nfpm.mintPosition(bob, address(usdc), address(bsdr), 500, 6000, 12000, 1_000e18);

        vm.prank(alice);
        nfpm.setApprovalForAll(address(gaugeA), true);
        vm.prank(alice);
        gaugeA.deposit(inRangeId);

        vm.prank(bob);
        nfpm.setApprovalForAll(address(gaugeA), true);
        vm.prank(bob);
        gaugeA.deposit(outOfRangeId);

        assertTrue(gaugeA.isInRange(inRangeId), "Alice in range");
        assertFalse(gaugeA.isInRange(outOfRangeId), "Bob out of range");
        assertEq(gaugeA.activeLiquidity(), 1_000e18, "nur Alices Liquiditaet zaehlt");

        _fundGauge(gaugeA, 70_000e18);
        vm.warp(block.timestamp + 3 days);

        uint256 aliceEarned = gaugeA.earned(inRangeId);
        uint256 bobEarned = gaugeA.earned(outOfRangeId);

        console2.log("Alice (in range) verdient:", aliceEarned / 1e18);
        console2.log("Bob (out of range) verdient:", bobEarned / 1e18);

        assertGt(aliceEarned, 0, "in-range LP muss verdienen");
        assertEq(bobEarned, 0, "out-of-range LP darf nichts bekommen");
    }

    function test_PositionStopsEarningWhenPriceLeavesRange() public {
        poolA.setTick(0);
        uint256 id = nfpm.mintPosition(alice, address(usdc), address(bsdr), 500, -600, 600, 1_000e18);

        vm.startPrank(alice);
        nfpm.setApprovalForAll(address(gaugeA), true);
        gaugeA.deposit(id);
        vm.stopPrank();

        _fundGauge(gaugeA, 70_000e18);

        vm.warp(block.timestamp + 1 days);
        uint256 afterDay1 = gaugeA.earned(id);
        assertGt(afterDay1, 0);

        // Preis laeuft aus der Spanne heraus, jemand ruft poke().
        poolA.setTick(5000);
        gaugeA.poke(id);
        assertEq(gaugeA.activeLiquidity(), 0, "keine aktive Liquiditaet mehr");

        vm.warp(block.timestamp + 1 days);
        uint256 afterDay2 = gaugeA.earned(id);

        console2.log("Nach Tag 1 (in range):", afterDay1 / 1e18);
        console2.log("Nach Tag 2 (out of range):", afterDay2 / 1e18);

        assertEq(afterDay2, afterDay1, "out of range darf nichts mehr dazukommen");
    }

    function test_ClaimPaysOutAndWithdrawReturnsNft() public {
        poolA.setTick(0);
        uint256 id = nfpm.mintPosition(alice, address(usdc), address(bsdr), 500, -600, 600, 1_000e18);

        vm.startPrank(alice);
        nfpm.setApprovalForAll(address(gaugeA), true);
        gaugeA.deposit(id);
        vm.stopPrank();

        _fundGauge(gaugeA, 70_000e18);
        vm.warp(block.timestamp + 3 days);

        uint256 before = bsdr.balanceOf(alice);
        vm.prank(alice);
        gaugeA.claim(id);
        assertGt(bsdr.balanceOf(alice), before, "Auszahlung angekommen");

        vm.prank(alice);
        gaugeA.withdraw(id);
        assertEq(nfpm.ownerOf(id), alice, "NFT zurueck bei Alice");
        assertEq(gaugeA.activeLiquidity(), 0);
    }

    // -----------------------------------------------------------------
    // Bribes
    // -----------------------------------------------------------------

    function test_BribesGoToVotersProRata() public {
        uint256 aliceId = _lock(alice, 300_000e18, MAXTIME);
        uint256 bobId = _lock(bob, 100_000e18, MAXTIME);

        // Ein Protokoll will Liquiditaet in Pool A und legt 10.000 USDC hin.
        usdc.mint(protocolTeam, 10_000e6);
        vm.startPrank(protocolTeam);
        usdc.approve(address(bribeA), type(uint256).max);
        bribeA.notifyRewardAmount(address(usdc), 10_000e6);
        vm.stopPrank();

        (address[] memory gs, uint256[] memory ws) = _single(address(gaugeA));
        vm.prank(alice);
        voter.vote(aliceId, gs, ws);
        vm.prank(bob);
        voter.vote(bobId, gs, ws);

        uint256 epoch = bribeA.epochStart();
        vm.warp(block.timestamp + WEEK + 1);

        vm.prank(alice);
        uint256 aliceGot = bribeA.claim(epoch, aliceId, address(usdc));
        vm.prank(bob);
        uint256 bobGot = bribeA.claim(epoch, bobId, address(usdc));

        console2.log("Alice Bribe (USDC):", aliceGot / 1e6);
        console2.log("Bob Bribe (USDC):", bobGot / 1e6);

        assertApproxEqRel(aliceGot, bobGot * 3, 0.01e18, "3:1 Stimmen ergibt 3:1 Bribes");
        assertApproxEqAbs(aliceGot + bobGot, 10_000e6, 10, "Topf vollstaendig verteilt");
    }

    function test_CannotClaimBribeTwice() public {
        uint256 id = _lock(alice, 100_000e18, MAXTIME);

        usdc.mint(protocolTeam, 1_000e6);
        vm.startPrank(protocolTeam);
        usdc.approve(address(bribeA), type(uint256).max);
        bribeA.notifyRewardAmount(address(usdc), 1_000e6);
        vm.stopPrank();

        (address[] memory gs, uint256[] memory ws) = _single(address(gaugeA));
        vm.prank(alice);
        voter.vote(id, gs, ws);

        uint256 epoch = bribeA.epochStart();
        vm.warp(block.timestamp + WEEK + 1);

        vm.prank(alice);
        bribeA.claim(epoch, id, address(usdc));
        vm.prank(alice);
        vm.expectRevert(Bribe.AlreadyClaimed.selector);
        bribeA.claim(epoch, id, address(usdc));
    }

    // -----------------------------------------------------------------
    // Helfer
    // -----------------------------------------------------------------

    function _lock(address who, uint256 amount, uint256 duration) internal returns (uint256 id) {
        vm.startPrank(who);
        bsdr.approve(address(ve), type(uint256).max);
        id = ve.createLock(amount, duration);
        vm.stopPrank();
    }

    function _single(address gauge) internal pure returns (address[] memory gs, uint256[] memory ws) {
        gs = new address[](1);
        ws = new uint256[](1);
        gs[0] = gauge;
        ws[0] = 100;
    }

    /// @dev Schiebt Emissionen direkt in einen Gauge, ohne den Minter-Umweg.
    function _fundGauge(CLGauge gauge, uint256 amount) internal {
        vm.prank(address(minter));
        bsdr.mint(address(voter), amount);
        vm.startPrank(address(voter));
        bsdr.approve(address(gauge), amount);
        gauge.notifyRewardAmount(amount);
        vm.stopPrank();
    }
}

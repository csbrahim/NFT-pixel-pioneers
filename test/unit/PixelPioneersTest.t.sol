// SPDX-License-Identifier: MIT

pragma solidity ^0.8.20;

import {Test, console} from "forge-std/Test.sol";
import {stdStorage, StdStorage} from "forge-std/StdStorage.sol";
import {PixelPioneers} from "../../src/PixelPioneers.sol";
import {DeployPixelPioneers} from "../../script/DeployPixelPioneers.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {IERC2981} from "openzeppelin-contracts/contracts/interfaces/IERC2981.sol";
import {IERC721} from "openzeppelin-contracts/contracts/token/ERC721/IERC721.sol";

//──────────────────────────────────────────────────────────────
//  Helper contract: rejects all ETH (forces withdraw to fail)
//──────────────────────────────────────────────────────────────
contract RejectETH {
    // no receive() or fallback()
}

//══════════════════════════════════════════════════════════════
//  PixelPioneersTest  —  unit + fuzz + invariant
//══════════════════════════════════════════════════════════════
contract PixelPioneersTest is Test {
    using stdStorage for StdStorage;

    // ── Contracts ──────────────────────────────────────────────
    PixelPioneers public nft;
    HelperConfig public helperConfig;

    // ── Config values ──────────────────────────────────────────
    string public baseURI;
    string public notRevealedURI;
    uint256 public mintPrice;
    address public royaltyReceiver;
    uint96 public royaltyFeeBps;
    address public owner;

    // ── Test users ─────────────────────────────────────────────
    address public wlUser1 = makeAddr("wlUser1");
    address public wlUser2 = makeAddr("wlUser2");
    address public wlUser3 = makeAddr("wlUser3");
    address public wlUser4 = makeAddr("wlUser4");
    address public regularUser = makeAddr("regularUser");

    // ── Constants ──────────────────────────────────────────────
    uint256 public constant STARTING_USER_BALANCE = 10 ether;

    // ── Merkle tree ────────────────────────────────────────────
    bytes32 public merkleRoot;
    bytes32[] public proofUser1;

    //══════════════════════════════════════════════════════════
    //  SETUP
    //══════════════════════════════════════════════════════════
    function setUp() public {
        DeployPixelPioneers deployer = new DeployPixelPioneers();
        (nft, helperConfig) = deployer.run();

        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();
        baseURI = config.baseURI;
        notRevealedURI = config.notRevealedURI;
        mintPrice = config.mintPrice;
        royaltyReceiver = config.royaltyReceiver;
        royaltyFeeBps = config.royaltyFeeBps;
        owner = nft.owner();

        // Fund users
        vm.deal(wlUser1, STARTING_USER_BALANCE);
        vm.deal(wlUser2, STARTING_USER_BALANCE);
        vm.deal(wlUser3, STARTING_USER_BALANCE);
        vm.deal(wlUser4, STARTING_USER_BALANCE);
        vm.deal(regularUser, STARTING_USER_BALANCE);

        // Build a 4-leaf Merkle tree (double-hash: matches contract)
        // leaf = keccak256(bytes.concat(keccak256(abi.encode(address))))
        bytes32 leaf1 = _getLeaf(wlUser1);
        bytes32 leaf2 = _getLeaf(wlUser2);
        bytes32 leaf3 = _getLeaf(wlUser3);
        bytes32 leaf4 = _getLeaf(wlUser4);

        bytes32 branch1 = _hashPair(leaf1, leaf2);
        bytes32 branch2 = _hashPair(leaf3, leaf4);
        merkleRoot = _hashPair(branch1, branch2);

        // Proof for wlUser1: [leaf2, branch2]
        proofUser1.push(leaf2);
        proofUser1.push(branch2);

        vm.prank(owner);
        nft.setMerkleRoot(merkleRoot);
    }

    //══════════════════════════════════════════════════════════
    //  MERKLE TREE HELPERS
    //══════════════════════════════════════════════════════════
    function _getLeaf(address account) internal pure returns (bytes32) {
        return keccak256(bytes.concat(keccak256(abi.encode(account))));
    }

    function _hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a < b ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }

    //══════════════════════════════════════════════════════════
    //  CONSTRUCTOR / INITIAL STATE
    //══════════════════════════════════════════════════════════

    function test_TokenCounterStartsAtOne() public view {
        // s_tokenCounter starts at 1; first token ID will be 1
        assertEq(nft.getTokenCounter(), 1);
    }

    function test_TotalSupplyStartsAtZero() public view {
        assertEq(nft.totalSupply(), 0);
    }

    function test_MintPriceIsSetCorrectly() public view {
        assertEq(nft.i_mintPrice(), mintPrice);
    }

    //══════════════════════════════════════════════════════════
    //  PRESALE TESTS
    //══════════════════════════════════════════════════════════

    function test_PresaleMintRevertsIfInactive() public {
        vm.prank(wlUser1);
        vm.expectRevert(PixelPioneers.PixelPioneers__PresaleNotActive.selector);
        nft.whitelistMint{value: mintPrice}(proofUser1);
    }

    function test_PresaleMintRevertsForNonWhitelistedUser() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__InvalidMerkleProof.selector);
        nft.whitelistMint{value: mintPrice}(proofUser1);
    }

    function test_PresaleMintSuccessForWhitelistedUser() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        vm.prank(wlUser1);
        nft.whitelistMint{value: mintPrice}(proofUser1);

        assertEq(nft.balanceOf(wlUser1), 1);
        // First token ID is 1 (counter starts at 1)
        assertEq(nft.ownerOf(1), wlUser1);
        assertTrue(nft.hasMintedPresale(wlUser1));
    }

    function test_PresaleMintRevertsIfAlreadyMinted() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        vm.startPrank(wlUser1);
        nft.whitelistMint{value: mintPrice}(proofUser1);

        vm.expectRevert(PixelPioneers.PixelPioneers__AlreadyMintedPresale.selector);
        nft.whitelistMint{value: mintPrice}(proofUser1);
        vm.stopPrank();
    }

    function test_PresaleMintRevertsIfInsufficientPayment() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        vm.prank(wlUser1);
        vm.expectRevert(PixelPioneers.PixelPioneers__InsufficientPayment.selector);
        nft.whitelistMint{value: mintPrice - 1}(proofUser1);
    }

    function test_PresaleMintRefundsOverpayment() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        uint256 overpay = 0.05 ether;
        uint256 balanceBefore = wlUser1.balance;

        vm.prank(wlUser1);
        nft.whitelistMint{value: mintPrice + overpay}(proofUser1);

        // Should only have spent mintPrice
        assertEq(wlUser1.balance, balanceBefore - mintPrice);
    }

    function test_WhitelistMintRevertsWhenMaxSupplyReached() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        // Warp counter past MAX_SUPPLY (counter is 1-based; "> MAX_SUPPLY" triggers)
        stdstore.target(address(nft)).sig("getTokenCounter()").checked_write(nft.MAX_SUPPLY() + 1);

        vm.prank(wlUser1);
        vm.expectRevert(PixelPioneers.PixelPioneers__MaxSupplyReached.selector);
        nft.whitelistMint{value: mintPrice}(proofUser1);
    }

    //══════════════════════════════════════════════════════════
    //  PUBLIC SALE TESTS
    //══════════════════════════════════════════════════════════

    function test_PublicMintRevertsIfInactive() public {
        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__PublicSaleNotActive.selector);
        nft.publicMint{value: mintPrice}();
    }

    function test_PublicMintSuccessWhenActive() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();

        assertEq(nft.balanceOf(regularUser), 1);
        assertEq(nft.ownerOf(1), regularUser);
    }

    function test_PublicMintRevertsIfInsufficientPayment() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__InsufficientPayment.selector);
        nft.publicMint{value: mintPrice - 1}();
    }

    function test_PublicMintRefundsOverpayment() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 overpay = 0.1 ether;
        uint256 balanceBefore = regularUser.balance;

        vm.prank(regularUser);
        nft.publicMint{value: mintPrice + overpay}();

        assertEq(regularUser.balance, balanceBefore - mintPrice);
    }

    function test_PublicMintRevertsAfterPerWalletLimitReached() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 cap = nft.MAX_PUBLIC_MINT_PER_WALLET();

        vm.startPrank(regularUser);
        for (uint256 i = 0; i < cap; i++) {
            nft.publicMint{value: mintPrice}();
        }

        vm.expectRevert(PixelPioneers.PixelPioneers__PublicMintLimitExceeded.selector);
        nft.publicMint{value: mintPrice}();
        vm.stopPrank();
    }

    function test_PublicMintCountTrackedCorrectly() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.startPrank(regularUser);
        nft.publicMint{value: mintPrice}();
        nft.publicMint{value: mintPrice}();
        vm.stopPrank();

        assertEq(nft.getPublicMintCount(regularUser), 2);
    }

    function test_MintRevertsWhenMaxSupplyReached() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        // Counter is 1-based: set to MAX_SUPPLY + 1 to trigger ">"  check
        stdstore.target(address(nft)).sig("getTokenCounter()").checked_write(nft.MAX_SUPPLY() + 1);

        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__MaxSupplyReached.selector);
        nft.publicMint{value: mintPrice}();
    }

    //══════════════════════════════════════════════════════════
    //  BATCH MINT TESTS
    //══════════════════════════════════════════════════════════

    function test_BatchMintSuccessForValidAmount() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 amount = 3;
        vm.prank(regularUser);
        nft.batchMint{value: mintPrice * amount}(amount);

        assertEq(nft.balanceOf(regularUser), amount);
        assertEq(nft.getPublicMintCount(regularUser), amount);
        assertEq(nft.totalSupply(), amount);
    }

    function test_BatchMintRevertsForZeroAmount() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__InvalidBatchAmount.selector);
        nft.batchMint{value: 0}(0);
    }

    function test_BatchMintRevertsIfExceedsPerWalletCap() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 cap = nft.MAX_PUBLIC_MINT_PER_WALLET();

        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__InvalidBatchAmount.selector);
        nft.batchMint{value: mintPrice * (cap + 1)}(cap + 1);
    }

    function test_BatchMintRevertsIfWouldExceedWalletCapCombined() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 cap = nft.MAX_PUBLIC_MINT_PER_WALLET();

        vm.startPrank(regularUser);
        nft.batchMint{value: mintPrice * (cap - 1)}(cap - 1);

        vm.expectRevert(PixelPioneers.PixelPioneers__PublicMintLimitExceeded.selector);
        nft.batchMint{value: mintPrice * 2}(2);
        vm.stopPrank();
    }

    function test_BatchMintRefundsOverpayment() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 amount = 2;
        uint256 totalCost = mintPrice * amount;
        uint256 overpay = 0.5 ether;
        uint256 balanceBefore = regularUser.balance;

        vm.prank(regularUser);
        nft.batchMint{value: totalCost + overpay}(amount);

        assertEq(regularUser.balance, balanceBefore - totalCost);
    }

    //══════════════════════════════════════════════════════════
    //  PAUSABLE TESTS
    //══════════════════════════════════════════════════════════

    function test_NonOwnerCannotPause() public {
        vm.prank(regularUser);
        vm.expectRevert();
        nft.pause();
    }

    function test_OwnerCanPauseAndUnpause() public {
        vm.prank(owner);
        nft.pause();
        assertTrue(nft.paused());

        vm.prank(owner);
        nft.unpause();
        assertFalse(nft.paused());
    }

    function test_PublicMintRevertsWhenPaused() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);
        vm.prank(owner);
        nft.pause();

        vm.prank(regularUser);
        vm.expectRevert();
        nft.publicMint{value: mintPrice}();
    }

    function test_WhitelistMintRevertsWhenPaused() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);
        vm.prank(owner);
        nft.pause();

        vm.prank(wlUser1);
        vm.expectRevert();
        nft.whitelistMint{value: mintPrice}(proofUser1);
    }

    function test_BatchMintRevertsWhenPaused() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);
        vm.prank(owner);
        nft.pause();

        vm.prank(regularUser);
        vm.expectRevert();
        nft.batchMint{value: mintPrice}(1);
    }

    //══════════════════════════════════════════════════════════
    //  WITHDRAW TESTS
    //══════════════════════════════════════════════════════════

    function test_OwnerCanWithdrawFunds() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();

        uint256 ownerBalanceBefore = owner.balance;

        vm.prank(owner);
        nft.withdraw();

        assertEq(address(nft).balance, 0);
        assertEq(owner.balance, ownerBalanceBefore + mintPrice);
    }

    function test_NonOwnerCannotWithdraw() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();

        vm.prank(regularUser);
        vm.expectRevert();
        nft.withdraw();
    }

    //══════════════════════════════════════════════════════════
    //  REVEAL & URI TESTS
    //══════════════════════════════════════════════════════════

    function test_TokenURIBeforeRevealReturnsNotRevealedURI() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();

        assertEq(nft.tokenURI(1), notRevealedURI);
    }

    function test_TokenURIAfterRevealReturnsCorrectURI() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();

        vm.prank(owner);
        nft.setRevealed(true);

        // First token ID is 1
        string memory expectedURI = string.concat(baseURI, "1.json");
        assertEq(nft.tokenURI(1), expectedURI);
    }

    function test_TokenURIRevertsForNonExistentToken() public {
        vm.expectRevert(PixelPioneers.PixelPioneers__TokenDoesNotExist.selector);
        nft.tokenURI(999);
    }

    //══════════════════════════════════════════════════════════
    //  TOTAL SUPPLY TESTS
    //══════════════════════════════════════════════════════════

    function test_TotalSupplyIncreasesAfterMint() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();

        assertEq(nft.totalSupply(), 1);
    }

    function test_TotalSupplyReflectsBatchMint() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        nft.batchMint{value: mintPrice * 3}(3);

        assertEq(nft.totalSupply(), 3);
    }

    //══════════════════════════════════════════════════════════
    //  ROYALTY TESTS
    //══════════════════════════════════════════════════════════

    function test_RoyaltyInfoIsCorrect() public view {
        uint256 salePrice = 1 ether;
        uint256 expectedRoyalty = (salePrice * royaltyFeeBps) / 10000;

        (address receiver, uint256 royaltyAmount) = nft.royaltyInfo(0, salePrice);

        assertEq(receiver, royaltyReceiver);
        assertEq(royaltyAmount, expectedRoyalty);
    }

    function test_SupportsExpectedInterfaces() public view {
        assertTrue(nft.supportsInterface(type(IERC721).interfaceId));
        assertTrue(nft.supportsInterface(type(IERC2981).interfaceId));
    }

    //══════════════════════════════════════════════════════════
    //  OWNER / ACCESS CONTROL TESTS
    //══════════════════════════════════════════════════════════

    function test_NonOwnerCannotSetSaleStates() public {
        vm.prank(regularUser);
        vm.expectRevert();
        nft.setSaleStates(true, true);
    }

    function test_NonOwnerCannotSetMerkleRoot() public {
        vm.prank(regularUser);
        vm.expectRevert();
        nft.setMerkleRoot(bytes32(0));
    }

    function test_NonOwnerCannotSetRevealed() public {
        vm.prank(regularUser);
        vm.expectRevert();
        nft.setRevealed(true);
    }

    function test_NonOwnerCannotSetBaseURI() public {
        vm.prank(regularUser);
        vm.expectRevert();
        nft.setBaseURI("ipfs://hacked/");
    }

    function test_NonOwnerCannotSetNotRevealedURI() public {
        vm.prank(regularUser);
        vm.expectRevert();
        nft.setNotRevealedURI("ipfs://hacked/");
    }

    function test_NonOwnerCannotSetDefaultRoyalty() public {
        vm.prank(regularUser);
        vm.expectRevert();
        nft.setDefaultRoyalty(regularUser, 1000);
    }

    function test_OwnerCanSetBaseURI() public {
        string memory newURI = "ipfs://QmNewHash/";
        vm.prank(owner);
        nft.setBaseURI(newURI);

        vm.prank(owner);
        nft.setSaleStates(false, true);
        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();
        vm.prank(owner);
        nft.setRevealed(true);

        assertEq(nft.tokenURI(1), string.concat(newURI, "1.json"));
    }

    function test_OwnerCanSetNotRevealedURI() public {
        string memory newHiddenURI = "ipfs://QmNewHidden/hidden.json";
        vm.prank(owner);
        nft.setNotRevealedURI(newHiddenURI);

        vm.prank(owner);
        nft.setSaleStates(false, true);
        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();

        assertEq(nft.tokenURI(1), newHiddenURI);
    }

    function test_OwnerCanSetDefaultRoyalty() public {
        address newReceiver = makeAddr("newRoyaltyReceiver");
        uint96 newFee = 250; // 2.5%

        vm.prank(owner);
        nft.setDefaultRoyalty(newReceiver, newFee);

        uint256 salePrice = 1 ether;
        (address receiver, uint256 amount) = nft.royaltyInfo(0, salePrice);

        assertEq(receiver, newReceiver);
        assertEq(amount, (salePrice * newFee) / 10000);
    }

    function test_OwnerCanSetMerkleRoot() public {
        bytes32 newRoot = keccak256("new root");
        vm.prank(owner);
        nft.setMerkleRoot(newRoot);
        assertEq(nft.getMerkleRoot(), newRoot);
    }

    function test_HasMintedPresaleDefaultsToFalse() public view {
        assertFalse(nft.hasMintedPresale(regularUser));
    }

    //══════════════════════════════════════════════════════════
    //  FUZZ TESTS
    //══════════════════════════════════════════════════════════

    /// @dev Any payment below mintPrice must revert; anything at or above must succeed
    ///      (and refund the difference).
    function testFuzz_PublicMintPaymentBoundary(uint256 payment) public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        // Cap payment to avoid deal() overflow
        payment = bound(payment, 0, 100 ether);
        vm.deal(regularUser, payment);

        if (payment < mintPrice) {
            vm.prank(regularUser);
            vm.expectRevert(PixelPioneers.PixelPioneers__InsufficientPayment.selector);
            nft.publicMint{value: payment}();
        } else {
            uint256 balanceBefore = regularUser.balance;
            vm.prank(regularUser);
            nft.publicMint{value: payment}();

            // Exactly mintPrice spent — overpayment refunded
            assertEq(regularUser.balance, balanceBefore - mintPrice);
            assertEq(nft.balanceOf(regularUser), 1);
        }
    }

    /// @dev Batch amount at boundary: 0 and > cap must revert; 1..cap must succeed.
    function testFuzz_BatchMintAmountBoundary(uint256 amount) public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 cap = nft.MAX_PUBLIC_MINT_PER_WALLET();
        amount = bound(amount, 0, cap + 5);

        uint256 payment = mintPrice * (amount > cap ? amount : amount == 0 ? 1 : amount);
        vm.deal(regularUser, payment + 1 ether);

        if (amount == 0 || amount > cap) {
            vm.prank(regularUser);
            vm.expectRevert();
            nft.batchMint{value: payment}(amount);
        } else {
            vm.prank(regularUser);
            nft.batchMint{value: payment}(amount);
            assertEq(nft.balanceOf(regularUser), amount);
        }
    }

    /// @dev Per-wallet cap is enforced across multiple individual mints.
    function testFuzz_PerWalletCapEnforced(uint256 extraMints) public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 cap = nft.MAX_PUBLIC_MINT_PER_WALLET();
        extraMints = bound(extraMints, 1, 20);

        vm.deal(regularUser, mintPrice * (cap + extraMints));
        vm.startPrank(regularUser);

        for (uint256 i = 0; i < cap; i++) {
            nft.publicMint{value: mintPrice}();
        }

        // Every additional mint must revert
        for (uint256 i = 0; i < extraMints; i++) {
            vm.expectRevert(PixelPioneers.PixelPioneers__PublicMintLimitExceeded.selector);
            nft.publicMint{value: mintPrice}();
        }
        vm.stopPrank();

        assertEq(nft.balanceOf(regularUser), cap);
    }

    /// @dev totalSupply() always equals getTokenCounter() - 1 (because counter starts at 1).
    function testFuzz_TotalSupplyMatchesCounter(uint256 mintsCount) public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        uint256 cap = nft.MAX_PUBLIC_MINT_PER_WALLET();
        mintsCount = bound(mintsCount, 0, cap);

        vm.deal(regularUser, mintPrice * mintsCount);
        vm.startPrank(regularUser);
        for (uint256 i = 0; i < mintsCount; i++) {
            nft.publicMint{value: mintPrice}();
        }
        vm.stopPrank();

        assertEq(nft.totalSupply(), mintsCount);
        assertEq(nft.getTokenCounter(), mintsCount + 1);
    }
}

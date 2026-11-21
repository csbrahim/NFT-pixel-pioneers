// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {stdStorage, StdStorage} from "forge-std/StdStorage.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";
import {Pausable} from "openzeppelin-contracts/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {IERC721Receiver} from "openzeppelin-contracts/contracts/token/ERC721/IERC721Receiver.sol";
import {PixelPioneers} from "../../src/PixelPioneers.sol";
import {DeployPixelPioneers} from "../../script/DeployPixelPioneers.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";

//──────────────────────────────────────────────────────────────
//  Helper contracts
//──────────────────────────────────────────────────────────────

/// @dev Rejects all ETH (no receive/fallback).
contract RejectETH {}

/// @dev Tries to re-enter publicMint from onERC721Received.
contract ReentrantMinter is IERC721Receiver {
    PixelPioneers public nft;
    uint256 public price;

    constructor(PixelPioneers _nft, uint256 _price) {
        nft = _nft;
        price = _price;
    }

    function attack() external payable {
        nft.publicMint{value: price}();
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        nft.publicMint{value: price}(); // re-entry
        return IERC721Receiver.onERC721Received.selector;
    }

    receive() external payable {}
}

/// @dev Accepts NFTs but cannot receive ETH refunds.
contract NoRefundMinter is IERC721Receiver {
    function mint(PixelPioneers nft) external payable {
        nft.publicMint{value: msg.value}();
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

/// @dev Contract without onERC721Received.
contract NoReceiverMinter {
    function mint(PixelPioneers nft) external payable {
        nft.publicMint{value: msg.value}();
    }
}

contract PixelPioneersHardeningTest is Test {
    using stdStorage for StdStorage;

    // Events redeclared for vm.expectEmit
    event MetadataFrozen();
    event BatchMetadataUpdate(uint256 _fromTokenId, uint256 _toTokenId);
    event RevealStateUpdated(bool isRevealed);

    PixelPioneers public nft;
    HelperConfig public helperConfig;
    address public owner;
    uint256 public mintPrice;

    address public wlUser1 = makeAddr("wlUser1");
    address public wlUser2 = makeAddr("wlUser2");
    address public wlUser3 = makeAddr("wlUser3");
    address public wlUser4 = makeAddr("wlUser4");
    address public regularUser = makeAddr("regularUser");

    bytes32 public merkleRoot;
    bytes32 public leaf1;
    bytes32 public leaf2;
    bytes32 public branch1;
    bytes32 public branch2;

    function setUp() public {
        DeployPixelPioneers deployer = new DeployPixelPioneers();
        (nft, helperConfig) = deployer.run();

        mintPrice = helperConfig.getConfig().mintPrice;
        owner = nft.owner();

        address[5] memory users = [wlUser1, wlUser2, wlUser3, wlUser4, regularUser];
        for (uint256 i = 0; i < users.length; i++) {
            vm.deal(users[i], 10 ether);
        }

        leaf1 = _leaf(wlUser1);
        leaf2 = _leaf(wlUser2);
        branch1 = _pair(leaf1, leaf2);
        branch2 = _pair(_leaf(wlUser3), _leaf(wlUser4));
        merkleRoot = _pair(branch1, branch2);

        vm.prank(owner);
        nft.setMerkleRoot(merkleRoot);
    }

    // ── helpers ───────────────────────────────────────────────
    function _leaf(address a) internal pure returns (bytes32) {
        return keccak256(bytes.concat(keccak256(abi.encode(a))));
    }

    function _pair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a < b ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }

    function _openPublic() internal {
        vm.prank(owner);
        nft.setSaleStates(false, true);
    }

    function _setCounter(uint256 value) internal {
        stdstore.target(address(nft)).sig("getTokenCounter()").checked_write(value);
    }

    // ══════════════════════════════════════════════════════════
    //  N-1: FREEZE METADATA
    // ══════════════════════════════════════════════════════════
    function test_FreezeRevertsIfNotRevealed() public {
        vm.prank(owner);
        vm.expectRevert(PixelPioneers.PixelPioneers__NotRevealedYet.selector);
        nft.freezeMetadata();
    }

    function test_FreezeSucceedsAfterRevealAndEmits() public {
        vm.startPrank(owner);
        nft.setRevealed(true);

        vm.expectEmit(address(nft));
        emit MetadataFrozen();
        nft.freezeMetadata();
        vm.stopPrank();

        assertTrue(nft.s_metadataFrozen());
    }

    function test_SettersRevertAfterFreeze() public {
        vm.startPrank(owner);
        nft.setRevealed(true);
        nft.freezeMetadata();

        vm.expectRevert(PixelPioneers.PixelPioneers__MetadataFrozen.selector);
        nft.setBaseURI("ipfs://x/");
        vm.expectRevert(PixelPioneers.PixelPioneers__MetadataFrozen.selector);
        nft.setNotRevealedURI("ipfs://y");
        vm.expectRevert(PixelPioneers.PixelPioneers__MetadataFrozen.selector);
        nft.setRevealed(false);
        vm.expectRevert(PixelPioneers.PixelPioneers__MetadataFrozen.selector);
        nft.freezeMetadata();
        vm.stopPrank();
    }

    function test_NonOwnerCannotFreeze() public {
        vm.prank(regularUser);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, regularUser));
        nft.freezeMetadata();
    }

    function test_OtherOwnerFunctionsStillWorkAfterFreeze() public {
        vm.startPrank(owner);
        nft.setRevealed(true);
        nft.freezeMetadata();
        nft.pause();
        nft.unpause();
        nft.setSaleStates(true, true);
        vm.stopPrank();
        assertTrue(nft.s_publicSaleActive());
    }

    // ══════════════════════════════════════════════════════════
    //  N-2: TWO-STEP OWNERSHIP + WITHDRAW (replaces old test)
    // ══════════════════════════════════════════════════════════
    function test_TwoStepOwnershipTransfer() public {
        address newOwner = makeAddr("newOwner");

        vm.prank(owner);
        nft.transferOwnership(newOwner);
        assertEq(nft.owner(), owner); // still old owner
        assertEq(nft.pendingOwner(), newOwner);

        vm.prank(newOwner);
        nft.acceptOwnership();
        assertEq(nft.owner(), newOwner);
    }

    function test_NonPendingOwnerCannotAccept() public {
        address newOwner = makeAddr("newOwner");
        vm.prank(owner);
        nft.transferOwnership(newOwner);

        vm.prank(regularUser);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, regularUser));
        nft.acceptOwnership();
    }

    function test_WithdrawRevertsIfOwnerRejectsETH() public {
        _openPublic();
        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();

        RejectETH rejector = new RejectETH();
        vm.prank(owner);
        nft.transferOwnership(address(rejector));
        vm.prank(address(rejector));
        nft.acceptOwnership();

        vm.prank(address(rejector));
        vm.expectRevert(PixelPioneers.PixelPioneers__WithdrawFailed.selector);
        nft.withdraw();
    }

    // ══════════════════════════════════════════════════════════
    //  N-5: RENOUNCE DISABLED
    // ══════════════════════════════════════════════════════════
    function test_RenounceOwnershipReverts() public {
        vm.prank(owner);
        vm.expectRevert(PixelPioneers.PixelPioneers__RenounceDisabled.selector);
        nft.renounceOwnership();
        assertEq(nft.owner(), owner);
    }

    // ══════════════════════════════════════════════════════════
    //  N-4 / L-1: ROYALTY CAP
    // ══════════════════════════════════════════════════════════
    function test_SetRoyaltyAboveCapReverts() public {
        vm.prank(owner);
        vm.expectRevert(PixelPioneers.PixelPioneers__RoyaltyTooHigh.selector);
        nft.setDefaultRoyalty(owner, 1001);
    }

    function test_SetRoyaltyAtCapSucceeds() public {
        vm.prank(owner);
        nft.setDefaultRoyalty(owner, 1000);
        (, uint256 amount) = nft.royaltyInfo(1, 1 ether);
        assertEq(amount, 0.1 ether);
    }

    function test_ConstructorRoyaltyAboveCapReverts() public {
        vm.expectRevert(PixelPioneers.PixelPioneers__RoyaltyTooHigh.selector);
        new PixelPioneers("ipfs://a/", "ipfs://b", 0.01 ether, owner, 9000);
    }

    // ══════════════════════════════════════════════════════════
    //  N-7: ERC-4906
    // ══════════════════════════════════════════════════════════
    function test_SupportsERC4906() public view {
        assertTrue(nft.supportsInterface(0x49064906));
    }

    function test_SetBaseURIEmitsBatchMetadataUpdate() public {
        vm.expectEmit(address(nft));
        emit BatchMetadataUpdate(1, nft.MAX_SUPPLY());
        vm.prank(owner);
        nft.setBaseURI("ipfs://new/");
    }

    function test_SetRevealedEmitsBothEvents() public {
        vm.expectEmit(address(nft));
        emit RevealStateUpdated(true);
        vm.expectEmit(address(nft));
        emit BatchMetadataUpdate(1, nft.MAX_SUPPLY());
        vm.prank(owner);
        nft.setRevealed(true);
    }

    // ══════════════════════════════════════════════════════════
    //  REENTRANCY / REFUND / RECEIVER
    // ══════════════════════════════════════════════════════════
    function test_ReentrancyViaOnERC721ReceivedReverts() public {
        _openPublic();
        ReentrantMinter attacker = new ReentrantMinter(nft, mintPrice);
        vm.deal(address(attacker), 1 ether);

        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        attacker.attack{value: mintPrice}();
    }

    function test_RefundFailedReverts() public {
        _openPublic();
        NoRefundMinter m = new NoRefundMinter();
        vm.deal(address(m), 1 ether);

        vm.expectRevert(PixelPioneers.PixelPioneers__RefundFailed.selector);
        m.mint{value: mintPrice + 1}(nft);
    }

    function test_MintToContractWithoutReceiverReverts() public {
        _openPublic();
        NoReceiverMinter m = new NoReceiverMinter();
        vm.deal(address(m), 1 ether);

        vm.expectRevert(abi.encodeWithSelector(bytes4(keccak256("ERC721InvalidReceiver(address)")), address(m)));
        m.mint{value: mintPrice}(nft);
    }

    // ══════════════════════════════════════════════════════════
    //  SUPPLY BOUNDARY (off-by-one)
    // ══════════════════════════════════════════════════════════
    function test_LastTokenMintableThenSoldOut() public {
        _openPublic();
        _setCounter(nft.MAX_SUPPLY());

        vm.prank(regularUser);
        nft.publicMint{value: mintPrice}();
        assertEq(nft.ownerOf(nft.MAX_SUPPLY()), regularUser);
        assertEq(nft.totalSupply(), nft.MAX_SUPPLY());

        vm.prank(wlUser2);
        vm.expectRevert(PixelPioneers.PixelPioneers__MaxSupplyReached.selector);
        nft.publicMint{value: mintPrice}();
    }

    function test_BatchMintCannotCrossMaxSupply() public {
        _openPublic();
        _setCounter(nft.MAX_SUPPLY() - 1);

        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__MaxSupplyReached.selector);
        nft.batchMint{value: mintPrice * 3}(3); // 999..1001 invalid

        vm.prank(regularUser);
        nft.batchMint{value: mintPrice * 2}(2); // 999..1000 valid
        assertEq(nft.totalSupply(), nft.MAX_SUPPLY());
    }

    function test_PresaleLastTokenThenSoldOut() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);
        _setCounter(nft.MAX_SUPPLY());

        bytes32[] memory proof1 = new bytes32[](2);
        proof1[0] = leaf2;
        proof1[1] = branch2;
        vm.prank(wlUser1);
        nft.whitelistMint{value: mintPrice}(proof1);
        assertEq(nft.ownerOf(nft.MAX_SUPPLY()), wlUser1);

        bytes32[] memory proof2 = new bytes32[](2);
        proof2[0] = leaf1;
        proof2[1] = branch2;
        vm.prank(wlUser2);
        vm.expectRevert(PixelPioneers.PixelPioneers__MaxSupplyReached.selector);
        nft.whitelistMint{value: mintPrice}(proof2);
    }

    // ══════════════════════════════════════════════════════════
    //  PRESALE: other users, wrong proof, root change
    // ══════════════════════════════════════════════════════════
    function test_PresaleWorksForSecondWhitelistedUser() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        bytes32[] memory proof2 = new bytes32[](2);
        proof2[0] = leaf1;
        proof2[1] = branch2;
        vm.prank(wlUser2);
        nft.whitelistMint{value: mintPrice}(proof2);
        assertEq(nft.balanceOf(wlUser2), 1);
    }

    function test_PresaleRejectsAnotherUsersProof() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        // wlUser1's proof used by wlUser2
        bytes32[] memory proof1 = new bytes32[](2);
        proof1[0] = leaf2;
        proof1[1] = branch2;
        vm.prank(wlUser2);
        vm.expectRevert(PixelPioneers.PixelPioneers__InvalidMerkleProof.selector);
        nft.whitelistMint{value: mintPrice}(proof1);
    }

    function test_ChangingRootDoesNotAllowSecondPresaleMint() public {
        vm.prank(owner);
        nft.setSaleStates(true, false);

        bytes32[] memory proof1 = new bytes32[](2);
        proof1[0] = leaf2;
        proof1[1] = branch2;
        vm.startPrank(wlUser1);
        nft.whitelistMint{value: mintPrice}(proof1);
        vm.stopPrank();

        vm.prank(owner);
        nft.setMerkleRoot(merkleRoot); // same root again

        vm.prank(wlUser1);
        vm.expectRevert(PixelPioneers.PixelPioneers__AlreadyMintedPresale.selector);
        nft.whitelistMint{value: mintPrice}(proof1);
    }

    function test_BothSalesActive_WhitelistedUserCanMintSix() public {
        // Documents current behavior: 1 presale + 5 public = 6 per whitelisted wallet.
        vm.prank(owner);
        nft.setSaleStates(true, true);

        bytes32[] memory proof1 = new bytes32[](2);
        proof1[0] = leaf2;
        proof1[1] = branch2;

        vm.startPrank(wlUser1);
        nft.whitelistMint{value: mintPrice}(proof1);
        nft.batchMint{value: mintPrice * 5}(5);
        vm.stopPrank();

        assertEq(nft.balanceOf(wlUser1), 6);
    }

    // ══════════════════════════════════════════════════════════
    //  ACCESS CONTROL / PAUSE WITH EXACT SELECTORS (T-4)
    // ══════════════════════════════════════════════════════════
    function test_NonOwnerPauseRevertsWithSelector() public {
        vm.prank(regularUser);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, regularUser));
        nft.pause();
    }

    function test_PublicMintWhenPausedRevertsWithSelector() public {
        _openPublic();
        vm.prank(owner);
        nft.pause();

        vm.prank(regularUser);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        nft.publicMint{value: mintPrice}();
    }

    function test_BatchMintWhenPausedRevertsWithSelector() public {
        _openPublic();
        vm.prank(owner);
        nft.pause();

        vm.prank(regularUser);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        nft.batchMint{value: mintPrice}(1);
    }

    function test_NonOwnerWithdrawRevertsWithSelector() public {
        vm.prank(regularUser);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, regularUser));
        nft.withdraw();
    }

    // ══════════════════════════════════════════════════════════
    //  FUZZ
    // ══════════════════════════════════════════════════════════
    function testFuzz_BatchAmountBoundary(uint256 amount) public {
        _openPublic();
        uint256 cap = nft.MAX_PUBLIC_MINT_PER_WALLET();
        amount = bound(amount, 0, cap + 5);
        uint256 payment = mintPrice * (cap + 5);
        vm.deal(regularUser, payment + 1 ether);

        vm.prank(regularUser);
        if (amount == 0 || amount > cap) {
            vm.expectRevert(PixelPioneers.PixelPioneers__InvalidBatchAmount.selector);
            nft.batchMint{value: payment}(amount);
        } else {
            nft.batchMint{value: payment}(amount);
            assertEq(nft.balanceOf(regularUser), amount);
            // overpayment fully refunded: contract keeps exactly amount * price
            assertEq(address(nft).balance, mintPrice * amount);
        }
    }

    function testFuzz_RoyaltyCap(uint96 fee) public {
        uint96 cap = nft.MAX_ROYALTY_BPS();

        if (fee > cap) {
            vm.prank(owner);
            vm.expectRevert(PixelPioneers.PixelPioneers__RoyaltyTooHigh.selector);
            nft.setDefaultRoyalty(owner, fee);
        } else {
            vm.prank(owner);
            nft.setDefaultRoyalty(owner, fee);
            (, uint256 amount) = nft.royaltyInfo(1, 10_000);
            assertEq(amount, fee);
        }
    }

    // ══════════════════════════════════════════════════════════
    //  HELPERCONFIG / DEPLOY GUARDS (M-2, L-2)
    // ══════════════════════════════════════════════════════════
    function test_UnsupportedChainReverts() public {
        vm.chainId(8453); // Base
        vm.expectRevert(abi.encodeWithSelector(HelperConfig.HelperConfig__UnsupportedChain.selector, 8453));
        new HelperConfig();
    }

    function test_AnvilChainStillWorks() public {
        vm.chainId(31337);
        HelperConfig cfg = new HelperConfig();
        assertEq(cfg.getConfig().royaltyReceiver, cfg.ANVIL_DEFAULT_ACCOUNT());
    }

    function test_MainnetDeployRevertsWhileConfigHasPlaceholders() public {
        vm.chainId(1);
        DeployPixelPioneers deployer = new DeployPixelPioneers();
        vm.expectRevert(DeployPixelPioneers.DeployPixelPioneers__RoyaltyReceiverNotSet.selector);
        deployer.run();
    }
}

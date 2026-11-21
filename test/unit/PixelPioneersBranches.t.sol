// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IERC721Receiver} from "openzeppelin-contracts/contracts/token/ERC721/IERC721Receiver.sol";
import {PixelPioneers} from "../../src/PixelPioneers.sol";
import {DeployPixelPioneers} from "../../script/DeployPixelPioneers.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";

/// @dev Whitelisted contract that accepts NFTs but rejects ETH refunds.
contract WlNoRefundMinter is IERC721Receiver {
    function mint(PixelPioneers nft) external payable {
        bytes32[] memory proof = new bytes32[](0);
        nft.whitelistMint{value: msg.value}(proof);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

/// @dev Accepts NFTs but rejects ETH refunds (batch path).
contract BatchNoRefundMinter is IERC721Receiver {
    function mint(PixelPioneers nft, uint256 amount) external payable {
        nft.batchMint{value: msg.value}(amount);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract PixelPioneersBranchesTest is Test {
    PixelPioneers public nft;
    address public owner;
    uint256 public mintPrice;
    address public regularUser = makeAddr("regularUser");

    function setUp() public {
        DeployPixelPioneers deployer = new DeployPixelPioneers();
        HelperConfig helperConfig;
        (nft, helperConfig) = deployer.run();
        mintPrice = helperConfig.getConfig().mintPrice;
        owner = nft.owner();
        vm.deal(regularUser, 10 ether);
    }

    function test_BatchMintRevertsIfPublicSaleInactive() public {
        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__PublicSaleNotActive.selector);
        nft.batchMint{value: mintPrice}(1);
    }

    function test_BatchMintRevertsIfInsufficientPayment() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        vm.prank(regularUser);
        vm.expectRevert(PixelPioneers.PixelPioneers__InsufficientPayment.selector);
        nft.batchMint{value: mintPrice * 2 - 1}(2);
    }

    function test_WhitelistMintRefundFailedReverts() public {
        WlNoRefundMinter m = new WlNoRefundMinter();
        bytes32 root = keccak256(bytes.concat(keccak256(abi.encode(address(m)))));

        vm.startPrank(owner);
        nft.setMerkleRoot(root); // single-leaf tree: empty proof is valid
        nft.setSaleStates(true, false);
        vm.stopPrank();

        vm.deal(address(m), 1 ether);
        vm.expectRevert(PixelPioneers.PixelPioneers__RefundFailed.selector);
        m.mint{value: mintPrice + 1}(nft);
    }

    function test_BatchMintRefundFailedReverts() public {
        vm.prank(owner);
        nft.setSaleStates(false, true);

        BatchNoRefundMinter m = new BatchNoRefundMinter();
        vm.deal(address(m), 1 ether);
        vm.expectRevert(PixelPioneers.PixelPioneers__RefundFailed.selector);
        m.mint{value: mintPrice * 2 + 1}(nft, 2);
    }
}

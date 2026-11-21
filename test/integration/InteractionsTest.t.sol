// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console} from "forge-std/Test.sol";
import {PixelPioneers} from "../../src/PixelPioneers.sol";
import {DeployPixelPioneers} from "../../script/DeployPixelPioneers.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {EnablePublicSale, MintNFT, RevealCollection} from "../../script/Interactions.s.sol";

contract InteractionsTest is Test {
    PixelPioneers public nft;
    HelperConfig public helperConfig;

    // Forge's canonical default sender for vm.startBroadcast() in tests.
    // Defined in forge-std/src/Base.sol as DEFAULT_SENDER.

    function setUp() public {
        DeployPixelPioneers deployer = new DeployPixelPioneers();
        (nft, helperConfig) = deployer.run();
    }

    function test_FullUserJourney_MintThenReveal() public {
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();

        // Step 1: Owner enables public sale via script
        EnablePublicSale enableScript = new EnablePublicSale();
        enableScript.enablePublicSale(address(nft));
        assertTrue(nft.s_publicSaleActive());

        // Step 2: User mints via script (DEFAULT_SENDER executes the broadcast)
        MintNFT mintScript = new MintNFT();
        mintScript.mintNFT(address(nft));

        // Token IDs start at 1
        assertEq(nft.balanceOf(DEFAULT_SENDER), 1);
        assertEq(nft.ownerOf(1), DEFAULT_SENDER);

        // Step 3: Pre-reveal — placeholder URI
        assertEq(nft.tokenURI(1), config.notRevealedURI);

        // Step 4: Owner triggers reveal via script
        RevealCollection revealScript = new RevealCollection();
        revealScript.revealCollection(address(nft));
        assertTrue(nft.s_revealed());

        // Step 5: Post-reveal — real IPFS URI
        string memory expectedURI = string.concat(config.baseURI, "1.json");
        assertEq(nft.tokenURI(1), expectedURI);
    }

    function test_MintNFTScriptExecutesSuccessfully() public {
        EnablePublicSale enableScript = new EnablePublicSale();
        enableScript.enablePublicSale(address(nft));

        MintNFT mintScript = new MintNFT();
        mintScript.mintNFT(address(nft));

        // DEFAULT_SENDER (broadcast executor) owns token 1
        assertEq(nft.balanceOf(DEFAULT_SENDER), 1);
    }

    function test_TotalSupplyUpdatesAfterScriptMint() public {
        EnablePublicSale enableScript = new EnablePublicSale();
        enableScript.enablePublicSale(address(nft));

        assertEq(nft.totalSupply(), 0);

        MintNFT mintScript = new MintNFT();
        mintScript.mintNFT(address(nft));

        assertEq(nft.totalSupply(), 1);
    }
}

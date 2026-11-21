// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {PixelPioneers} from "../src/PixelPioneers.sol";
import {HelperConfig} from "./HelperConfig.s.sol";

contract DeployPixelPioneers is Script {
    error DeployPixelPioneers__RoyaltyReceiverNotSet();
    error DeployPixelPioneers__PlaceholderURI();

    function run() external returns (PixelPioneers, HelperConfig) {
        HelperConfig helperConfig = new HelperConfig();
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();

        // Safety guards: block mainnet deployment with unset receiver or placeholder metadata
        if (block.chainid == 1) {
            if (config.royaltyReceiver == address(0)) revert DeployPixelPioneers__RoyaltyReceiverNotSet();
            if (vm.contains(config.baseURI, "REPLACE") || vm.contains(config.notRevealedURI, "REPLACE")) {
                revert DeployPixelPioneers__PlaceholderURI();
            }
        }

        vm.startBroadcast();

        PixelPioneers nft = new PixelPioneers(
            config.baseURI, config.notRevealedURI, config.mintPrice, config.royaltyReceiver, config.royaltyFeeBps
        );

        vm.stopBroadcast();

        console.log("PixelPioneers deployed at:", address(nft));
        return (nft, helperConfig);
    }
}

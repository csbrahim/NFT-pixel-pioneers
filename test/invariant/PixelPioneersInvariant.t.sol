// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {stdStorage, StdStorage} from "forge-std/StdStorage.sol";
import {PixelPioneers} from "../../src/PixelPioneers.sol";
import {DeployPixelPioneers} from "../../script/DeployPixelPioneers.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";

//──────────────────────────────────────────────────────────────
//  Handler: the only contract Foundry fuzzes.
//  Calls are NOT pre-filtered: the contract itself must reject
//  invalid ones (try/catch), so the invariants test real logic.
//──────────────────────────────────────────────────────────────
contract PixelPioneersHandler is Test {
    using stdStorage for StdStorage;

    PixelPioneers public nft;
    uint256 public mintPrice;
    address public contractOwner;

    address[] public actors;
    uint256 public constant NUM_ACTORS = 2;

    // Supply when the handler starts (collection is nearly sold out so the cap really binds)
    uint256 public initialSupply;

    // Ghost variables
    uint256 public ghost_minted;
    uint256 public ghost_withdrawn;
    mapping(address => uint256) public ghost_mintedBy;

    constructor(PixelPioneers _nft, uint256 _mintPrice) {
        nft = _nft;
        mintPrice = _mintPrice;
        contractOwner = _nft.owner();

        // makeAddr avoids precompile addresses (0x1..0x9)
        for (uint256 i = 0; i < NUM_ACTORS; i++) {
            address actor = makeAddr(string.concat("actor", vm.toString(i)));
            actors.push(actor);
            vm.deal(actor, 1000 ether);
        }

        // Start 6 tokens before sold out: 2 actors x cap 5 = 10 > 6, so MAX_SUPPLY is reachable
        uint256 startCounter = _nft.MAX_SUPPLY() - 5;
        stdstore.target(address(_nft)).sig("getTokenCounter()").checked_write(startCounter);
        initialSupply = _nft.totalSupply();

        vm.prank(contractOwner);
        _nft.setSaleStates(false, true);
    }

    function publicMint(uint256 actorSeed, uint256 extra) external {
        address actor = actors[actorSeed % NUM_ACTORS];
        extra = bound(extra, 0, 1 ether); // overpayment must always be refunded

        vm.prank(actor);
        try nft.publicMint{value: mintPrice + extra}() {
            ghost_minted++;
            ghost_mintedBy[actor]++;
        } catch {}
    }

    function batchMint(uint256 actorSeed, uint256 amount, uint256 extra) external {
        address actor = actors[actorSeed % NUM_ACTORS];
        amount = bound(amount, 1, 5);
        extra = bound(extra, 0, 1 ether);

        vm.prank(actor);
        try nft.batchMint{value: mintPrice * amount + extra}(amount) {
            ghost_minted += amount;
            ghost_mintedBy[actor] += amount;
        } catch {}
    }

    function withdraw() external {
        uint256 bal = address(nft).balance;
        vm.prank(contractOwner);
        nft.withdraw(); // must never revert: owner is an EOA
        ghost_withdrawn += bal;
    }

    function actorAt(uint256 i) external view returns (address) {
        return actors[i];
    }
}

//══════════════════════════════════════════════════════════════
//  Invariants
//══════════════════════════════════════════════════════════════
contract PixelPioneersInvariantTest is StdInvariant, Test {
    PixelPioneers public nft;
    HelperConfig public helperConfig;
    PixelPioneersHandler public handler;

    function setUp() public {
        DeployPixelPioneers deployer = new DeployPixelPioneers();
        (nft, helperConfig) = deployer.run();

        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();
        handler = new PixelPioneersHandler(nft, config.mintPrice);

        targetContract(address(handler));
    }

    /// Supply never exceeds MAX_SUPPLY (the cap really binds: we start 6 tokens from sold out).
    function invariant_SupplyNeverExceedsMax() public view {
        assertLe(nft.totalSupply(), nft.MAX_SUPPLY());
    }

    /// totalSupply moves only through successful mints.
    function invariant_SupplyMatchesGhost() public view {
        assertEq(nft.totalSupply(), handler.initialSupply() + handler.ghost_minted());
    }

    /// ETH accounting: every wei is either still in the contract or withdrawn;
    /// overpayments are always refunded, so total = minted * price.
    function invariant_EthAccounting() public view {
        assertEq(address(nft).balance + handler.ghost_withdrawn(), handler.ghost_minted() * handler.mintPrice());
    }

    /// NFT balances of all actors add up to what was minted.
    function invariant_ActorBalancesMatchMinted() public view {
        uint256 sum;
        for (uint256 i = 0; i < handler.NUM_ACTORS(); i++) {
            sum += nft.balanceOf(handler.actorAt(i));
        }
        assertEq(sum, handler.ghost_minted());
    }

    /// Per-wallet public cap always holds, and the contract's counter matches the ghost.
    function invariant_PerWalletCapAndCounter() public view {
        uint256 cap = nft.MAX_PUBLIC_MINT_PER_WALLET();
        for (uint256 i = 0; i < handler.NUM_ACTORS(); i++) {
            address actor = handler.actorAt(i);
            assertLe(nft.getPublicMintCount(actor), cap);
            assertEq(nft.getPublicMintCount(actor), handler.ghost_mintedBy(actor));
        }
    }
}

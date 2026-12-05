# Security Self-Review: Pixel Pioneers

> **This is a self-review, not a professional audit.** It documents what was reviewed, what was found, and what was fixed or left open. It does not replace an independent audit. Do not deploy this contract to mainnet with real funds before one.

## 1. Scope

| Area               | Files                                                                                        |
| ------------------ | -------------------------------------------------------------------------------------------- |
| Smart contract     | `src/PixelPioneers.sol`                                                                      |
| Deployment scripts | `script/DeployPixelPioneers.s.sol`, `script/HelperConfig.s.sol`, `script/Interactions.s.sol` |
| Tests              | `test/unit`, `test/integration`, `test/invariant`                                            |
| Build tooling      | `Makefile`, `foundry.toml`                                                                   |
| Frontend           | `pixel-pioneers-frontend/src` (mint page, Merkle utils, contract config)                     |

**Environment:** Solidity 0.8.35, EVM `prague`, OpenZeppelin Contracts v5.7.0, Foundry. Deployed on Sepolia at `0xcfc63742ce0940ca31330fd39F0f2080F1B80b7A`.

**Method:** manual code review, unit / fuzz / invariant / adversarial tests, `forge coverage`, `forge lint`, and a clean-clone build (`make install && forge build && forge test`).

**Not done:** static analysis tools (Slither, Aderyn), formal verification, a mainnet-fork test, and an independent third-party review.

## 2. Severity levels

| Level    | Meaning                                                                  |
| -------- | ------------------------------------------------------------------------ |
| Critical | Direct loss of funds or full loss of control                             |
| High     | Serious loss or permanent breakage in realistic conditions               |
| Medium   | Loss or breakage under specific conditions, or a significant trust issue |
| Low      | Minor risk, best-practice gap                                            |
| Info     | Observation, no direct risk                                              |

## 3. Summary

**No Critical or High severity issue was found in the smart contract.** The mint logic (checks-effects-interactions, reentrancy guard, supply and per-wallet caps, refunds, Merkle verification) held up under review and testing. The most important findings concerned centralization, deployment configuration, and the frontend.

| ID   | Title                                                                   | Severity | Status                          |
| ---- | ----------------------------------------------------------------------- | -------- | ------------------------------- |
| M-1  | Metadata can be changed after reveal                                    | Medium   | Fixed                           |
| M-2  | `HelperConfig` falls back to the Anvil config on any chain              | Medium   | Fixed                           |
| M-3  | Single-step ownership and renounce enabled                              | Medium   | Fixed                           |
| N-1  | `freezeMetadata()` could permanently freeze the collection while hidden | High     | Fixed                           |
| F-1  | Frontend shows "Mint Successful" for reverted transactions              | High     | Fixed                           |
| F-2  | Anvil addresses in the whitelist                                        | Medium   | Fixed                           |
| F-3  | Frontend does not compare its whitelist with the on-chain Merkle root   | Medium   | Fixed                           |
| F-4  | No network check before sending transactions                            | Medium   | Fixed                           |
| MK-1 | Private key exposed in Makefile commands                                | High     | Fixed                           |
| T-1  | Invariant tests were vacuous                                            | Medium   | Fixed                           |
| L-1  | Royalty was uncapped                                                    | Low      | Fixed                           |
| L-2  | Mainnet deploy guard incomplete (placeholder URIs)                      | Low      | Fixed                           |
| L-3  | Floating pragma `^0.8.20`                                               | Low      | **Open**                        |
| L-4  | No ERC-4906 metadata update events                                      | Low      | Fixed                           |
| L-5  | Hardcoded `MINT_PRICE` in `Interactions.s.sol`                          | Low      | **Open**                        |
| T-10 | `DevOpsTools` reads `broadcast/` and accepts failed deployments         | Low      | **Open** (not used for Sepolia) |
| F-8  | Public RPC endpoint in the frontend                                     | Low      | **Open**                        |

## 4. Findings

### Medium

**M-1: Metadata can be changed after reveal.** `setBaseURI`, `setNotRevealedURI` and `setRevealed(false)` stayed callable forever, so the owner could swap the images of tokens already sold.
_Fix:_ `freezeMetadata()` locks all metadata setters permanently, protected by the `whenMetadataMutable` modifier.

**M-2: `HelperConfig` falls back to the Anvil config on any chain.** Any chain other than Mainnet or Sepolia (for example Base or Arbitrum) used the Anvil configuration, whose royalty receiver is the well-known Anvil account `0xf39F…2266`. Its private key is public, so royalties would be stolen by bots.
_Fix:_ explicit `31337` branch, any other chain reverts with `HelperConfig__UnsupportedChain`. Covered by `test_UnsupportedChainReverts`.

**M-3: Single-step ownership and renounce enabled.** A wrong `transferOwnership` address would lose the contract. `renounceOwnership` would lock `withdraw`, reveal and sale controls forever, with ETH stuck in the contract.
_Fix:_ `Ownable2Step`, and `renounceOwnership` reverts with `PixelPioneers__RenounceDisabled`.

**F-2: Anvil addresses in the whitelist.** The frontend whitelist contained default Anvil accounts. On mainnet, bots holding those public keys could take presale mints.
_Fix:_ removed. The list now contains only real wallets.

**F-3: Frontend does not compare its whitelist with the on-chain root.** The UI showed "Whitelisted" from a local list while the contract verifies against its own Merkle root, so users could sign transactions that revert.
_Fix:_ the page reads `getMerkleRoot()` and disables the presale button when the roots differ or the root is unset.

**F-4: No network check.** Mint buttons stayed enabled on the wrong network.
_Fix:_ every read and write is pinned to `chainId: sepolia.id`, a "Switch to Sepolia" banner appears, and buttons are disabled on the wrong network.

**T-1: Invariant tests were vacuous.** Two invariants were tautologies (`balance >= 0`, `counter == supply + 1`), and the handler pre-filtered every call, so the contract never saw an invalid one.
_Fix:_ a handler with ghost variables and `try/catch`, starting 6 tokens before sold out so the supply cap is reached. Invariants now cover supply, ETH accounting (`balance + withdrawn == minted × price`), balance sums and the per-wallet cap.

### High

**N-1: `freezeMetadata()` could freeze the collection in the hidden state.** The first version of the freeze allowed freezing before reveal, which would have locked every token as "unrevealed" forever.
_Fix:_ `freezeMetadata()` reverts with `PixelPioneers__NotRevealedYet` unless the collection is revealed, and emits `MetadataFrozen`.

**F-1: "Mint Successful" for reverted transactions.** `useWaitForTransactionReceipt` reports success when a receipt exists, even if its status is `reverted`.
_Fix:_ success is shown only when `receipt.status === "success"`; reverted transactions show an error with an Etherscan link.

**MK-1: Private key exposed in Makefile commands.** `cast-*` targets passed `--private-key` on the command line, visible in terminal output, shell history and process lists.
_Fix:_ all Sepolia targets use an encrypted Foundry keystore (`--account deployer`). The only key left in the Makefile is the public Anvil test key.

### Low

| ID   | Detail                                                                                                                                                                                                        | Status   |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------- |
| L-1  | Royalty was uncapped. Now `MAX_ROYALTY_BPS = 1000` (10%), enforced in the constructor and the setter.                                                                                                         | Fixed    |
| L-2  | Mainnet deploy guard now also rejects placeholder `baseURI` / `notRevealedURI`.                                                                                                                               | Fixed    |
| L-3  | `pragma solidity ^0.8.20;` is floating. Pin the exact compiler version before any mainnet deployment.                                                                                                         | **Open** |
| L-4  | ERC-4906 `BatchMetadataUpdate` is emitted on metadata changes, and `supportsInterface(0x49064906)` is advertised.                                                                                             | Fixed    |
| L-5  | `Interactions.s.sol` hardcodes `MINT_PRICE = 0.01 ether`; it would revert if the price changes. Read `i_mintPrice()` instead.                                                                                 | **Open** |
| T-10 | `DevOpsTools.get_most_recent_deployment` reads the local `broadcast/` folder and can return a failed deployment. The Makefile only uses these scripts on Anvil; Sepolia uses `cast` with an explicit address. | **Open** |
| F-8  | The frontend uses a public RPC with rate limits. Use a provider with a domain-restricted key for production.                                                                                                  | **Open** |

## 5. Informational notes

- A whitelisted wallet can mint 1 presale token plus up to 5 public tokens (6 total) if both sales are enabled at once. Documented and tested (`test_BothSalesActive_WhitelistedUserCanMintSix`).
- `i_mintPrice` is immutable and `MAX_SUPPLY` is a constant: neither can change after deployment.
- ERC-2981 royalties are advisory; marketplaces can ignore them.
- `tokenURI` reverts with a custom error instead of OpenZeppelin's `ERC721NonexistentToken`.
- `setBaseURI` does not validate the value; the URI must end with `/`.
- The contract is not `ERC721Enumerable`; the frontend discovers owned tokens by reading `ownerOf` for `1..totalSupply` (fine for 300 tokens).
- `batchMint` emits `BatchMinted` and `publicMint` emits `NFTMinted`; indexers must listen to both.
- `forge lint` reports `reentrancy-events` on `whitelistMint`. This is a false positive: the function is `nonReentrant`, state is updated first, and the event is emitted before `_safeMint`.
- **Centralization:** a single EOA owns the contract. It can pause, change sale state, set the Merkle root, and withdraw all funds. On mainnet the owner should be a multisig (for example a Safe).

## 6. Test evidence

- 99 tests passing (unit, fuzz, integration, invariant).
- 100% line, statement, branch and function coverage on `src/PixelPioneers.sol` (110/110 lines, 129/129 statements, 27/27 branches, 23/23 functions).
- Adversarial cases: reentrancy through `onERC721Received`, refund to a contract that rejects ETH, mint to a contract without a receiver, last-token and batch-across-`MAX_SUPPLY` boundaries, wrong Merkle proof, mainnet deployment blocked with placeholders.
- A clean clone builds and passes all tests with the dependency versions pinned in the `Makefile`.

## 7. Recommendations before mainnet

1. Commission an independent audit.
2. Run Slither and Aderyn and triage the results.
3. Pin the compiler version (L-3) and fix L-5.
4. Use a Safe multisig as owner and consider `Ownable2Step` handover procedures.
5. Test on a mainnet or L2 fork, and check gas on the target chain.
6. Pin metadata on at least two IPFS providers before calling `freezeMetadata()`.
7. Replace the public RPC in the frontend (F-8).

## 8. Disclaimer

This document reflects a good-faith review at a point in time. Absence of findings is not a guarantee of absence of bugs. The code is provided as is, for demonstration purposes, on a test network.

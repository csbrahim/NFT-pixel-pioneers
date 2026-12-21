# Pixel Pioneers — ERC-721 NFT Drop

A complete NFT drop built end to end: a security-focused Solidity contract, a Foundry test suite with fuzz and invariant tests, and a Next.js mint site wired to the live testnet deployment.

![Solidity](https://img.shields.io/badge/Solidity-0.8.35-363636?logo=solidity)
![Foundry](https://img.shields.io/badge/Built%20with-Foundry-orange)
![Network](https://img.shields.io/badge/Network-Sepolia%20testnet-blue)
![License](https://img.shields.io/badge/License-MIT-green)

|                |                                                                                                                                                         |
| -------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Live demo**  | https://nft-pixel-pioneers.vercel.app/ (Sepolia testnet, needs a wallet with Sepolia ETH)                                                               |
| **Contract**   | [`0xcfc63742ce0940ca31330fd39F0f2080F1B80b7A`](https://sepolia.etherscan.io/address/0xcfc63742ce0940ca31330fd39F0f2080F1B80b7A) (verified on Etherscan) |
| **Collection** | 300 tokens, mint price 0.01 ETH, 5% royalties                                                                                                           |

![Pixel Pioneers mint page](docs/screenshot-mint.png)

> **Status:** testnet demo. The contract has been self-reviewed and heavily tested but has **not** been professionally audited. Do not deploy it to mainnet with real funds without an independent audit.

---

## Features

**Smart contract (`src/PixelPioneers.sol`)**

- **Merkle-proof presale**: one mint per whitelisted address, double-hashed leaves.
- **Public sale** with a per-wallet cap (5) and a **batch mint** (up to 5 per transaction).
- **Overpayment refunds**: users are charged exactly the mint price.
- **Delayed reveal** with hidden metadata, then a one-way `freezeMetadata()` that is only possible _after_ reveal (the collection can never be frozen in the hidden state).
- **ERC-2981 royalties**, hard-capped at 10%.
- **ERC-4906** metadata update events, so marketplaces refresh after reveal.
- **Ownable2Step** ownership transfer, `renounceOwnership()` disabled.
- **Pausable** minting and **ReentrancyGuard** on every state-changing payable function.
- Checks-effects-interactions ordering, custom errors, immutable mint price.

**Frontend (`pixel-pioneers-frontend/`)**

- Wallet connection with RainbowKit, contract reads and writes with wagmi + viem.
- Reads the on-chain Merkle root and compares it with the site's whitelist: the presale button is disabled when they differ.
- Network guard: every call is pinned to Sepolia, with a one-click "Switch to Sepolia".
- "Mint Successful" is shown only when the transaction receipt says `success`; reverted transactions show a clear error with an Etherscan link.
- Human-readable decoding of the contract's custom errors.
- **My Pioneers** gallery: lists the connected wallet's tokens and loads images from IPFS with gateway fallback.

---

## Architecture

```mermaid
flowchart LR
    U[User wallet] --> W[Next.js app<br/>wagmi + viem + RainbowKit]
    W -->|read / write| C[PixelPioneers.sol<br/>Sepolia]
    C -->|tokenURI| M[Metadata JSON<br/>IPFS]
    M --> I[Images<br/>IPFS]
    W -->|fetch metadata| M
```

```
.
├── src/                      # PixelPioneers.sol
├── script/                   # Deploy, HelperConfig (per-chain config), Interactions
├── test/
│   ├── unit/                 # unit, fuzz and hardening tests
│   ├── integration/          # scripts end to end (mint, reveal)
│   └── invariant/            # handler-based invariant tests
├── pixel-pioneers-frontend/  # Next.js app
│   ├── src/app/page.tsx
│   ├── src/components/MyPioneers.tsx
│   ├── src/config/contract.ts   # address + ABI
│   ├── src/utils/merkle.ts      # whitelist + Merkle tree
│   └── scripts/generate-metadata.mjs
├── Makefile
└── foundry.toml
```

---

## Testing

**99 tests, all passing. 100% line, statement, branch and function coverage on `src/PixelPioneers.sol`.**

| Metric     | Result         |
| ---------- | -------------- |
| Lines      | 100% (110/110) |
| Statements | 100% (129/129) |
| Branches   | 100% (27/27)   |
| Functions  | 100% (23/23)   |

![Test results](docs/screenshot-tests.png)

What is covered:

- **Unit tests**: every mint path, every custom error, access control with exact revert selectors, pause, withdraw, royalties, reveal and freeze, two-step ownership.
- **Fuzz tests**: payment boundaries, batch amounts, per-wallet cap, royalty cap.
- **Invariant tests** (handler with ghost variables, no pre-filtered calls, collection started 6 tokens before sold out so the supply cap is actually reached):
  - supply never exceeds `MAX_SUPPLY` and matches the number of successful mints
  - ETH accounting: `contract balance + withdrawn == minted × mintPrice` (overpayments always refunded)
  - NFT balances add up to the minted total
  - per-wallet cap always holds
- **Adversarial tests**: reentrancy through `onERC721Received`, refund to a contract that rejects ETH, mint to a contract without a receiver, off-by-one on the last token and on batch minting across `MAX_SUPPLY`.
- **Config tests**: unsupported chains revert, mainnet deployment is blocked while placeholders are present.

```bash
forge test
forge coverage --no-match-coverage "(script|test|lib)" --report summary
```

---

## Security design

The full self-review report (findings, severity, what was fixed and what is still open) is in [AUDIT.md](AUDIT.md).

- Merkle leaves are `keccak256(bytes.concat(keccak256(abi.encode(address))))` (double hash) to avoid second-preimage issues; the frontend encodes leaves the same way.
- `nonReentrant` on all mint functions and on `withdraw`; state is updated before `_safeMint` and before refunds.
- `HelperConfig` reverts on unknown chains (no silent fallback to a local config with a publicly known key).
- `DeployPixelPioneers` refuses to deploy on mainnet with an unset royalty receiver or placeholder metadata URIs.
- Deployment uses an encrypted Foundry keystore (`--account`), never a private key in `.env`.

### Known limitations

- ERC-2981 royalties are advisory: marketplaces can ignore them.
- The owner is a single EOA. On mainnet it should be a multisig (for example a Safe).
- A whitelisted wallet can mint 1 presale token plus up to 5 public tokens if both sales are enabled at the same time.
- Mint price and max supply are fixed at deploy time.
- Metadata availability depends on the IPFS pinning service.

---

## Getting started

### Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation)
- Node.js 20+ and npm
- A Sepolia RPC URL and an Etherscan API key (only for deploying)

### Smart contract

```bash
git clone https://github.com/csbrahim/NFT-pixel-pioneers.git
cd NFT-pixel-pioneers
make install        # installs forge-std, OpenZeppelin, foundry-devops
forge build
forge test
```

Local deployment on Anvil:

```bash
make anvil          # terminal 1
make deploy         # terminal 2
```

### Deploy to Sepolia

Create a `.env` in the repository root (never commit it):

```
SEPOLIA_RPC_URL=...
ETHERSCAN_API_KEY=...
```

Import your deployer key into an encrypted keystore once:

```bash
cast wallet import deployer --interactive
```

Deploy and verify:

```bash
make deploy-sepolia
```

Put the new address in `SEPOLIA_CONTRACT` (top of the `Makefile`), then configure the sale from the owner wallet:

```bash
make cast-set-root ROOT=0x...   # Merkle root of the whitelist (see Frontend section)
make cast-presale               # open presale
make cast-public                # open public sale
make cast-reveal                # reveal the collection
make cast-supply                # read totalSupply
```

Once the metadata is verified, the owner can lock it permanently (one-way, only possible after reveal):

```bash
cast send <CONTRACT> "freezeMetadata()" --rpc-url $SEPOLIA_RPC_URL --account deployer
```

### Metadata

The 300 images live on IPFS: the local `images/` and `metadata/` folders are git-ignored to keep the repository small. To rebuild the metadata, put your images in `images/` (numbered `1.png` … `300.png`, plus `hidden.png`).

1. Upload the `images/` folder to IPFS (for example with Pinata) to get the images CID.
2. Generate the JSON files:
   ```bash
   node pixel-pioneers-frontend/scripts/generate-metadata.mjs ./images <IMAGES_CID> ./metadata
   ```
3. Upload the `metadata/` folder and put its CID in `script/HelperConfig.s.sol`:
   ```solidity
   baseURI: "ipfs://<METADATA_CID>/",
   notRevealedURI: "ipfs://<METADATA_CID>/hidden.json",
   ```

### Frontend

```bash
cd pixel-pioneers-frontend
npm install
```

Create `.env.local`:

```
NEXT_PUBLIC_CONTRACT_ADDRESS=0x...
NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID=...
```

```bash
npm run dev      # http://localhost:3000
npm run build
```

The whitelist lives in `src/utils/merkle.ts`. After changing it, the owner must call `setMerkleRoot` with the new root, otherwise the site disables the presale button.

The frontend is built with Next.js 16, which supports Chrome, Edge and Firefox 111+ and Safari 16.4+. Older devices (for example phones stuck on iOS 15, like the iPhone 7) may show a blank page. On iOS every browser uses the system engine, so switching browsers does not help there.

---

## Tech stack

Solidity 0.8.35 · Foundry (forge, cast, anvil) · OpenZeppelin Contracts v5 · Next.js · React · TypeScript · Tailwind CSS · wagmi · viem · RainbowKit · merkletreejs · IPFS (Pinata) · Vercel

---

## License

MIT

---

Built by Brahim ([@csbrahim](https://github.com/csbrahim)). Open to freelance smart contract development, testing and frontend work.

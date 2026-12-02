// Contract address: set NEXT_PUBLIC_CONTRACT_ADDRESS in .env.local and in Vercel
// (Project → Settings → Environment Variables), then redeploy the frontend.
// The fallback is the last Sepolia deployment — update it after redeploying the contract.
export const PIXEL_PIONEERS_ADDRESS = (process.env.NEXT_PUBLIC_CONTRACT_ADDRESS ??
  "0xcfc63742ce0940ca31330fd39F0f2080F1B80b7A") as `0x${string}`;

// ─── ABI ──────────────────────────────────────────────────────────────────────
// Keep in sync with src/PixelPioneers.sol (regenerate from out/PixelPioneers.sol/PixelPioneers.json
// after every contract change).
export const PIXEL_PIONEERS_ABI = [
  // ── Mint functions ───────────────────────────────────────────────────────────
  { type: "function", name: "publicMint", inputs: [], outputs: [], stateMutability: "payable" },
  {
    type: "function",
    name: "whitelistMint",
    inputs: [{ name: "proof", type: "bytes32[]" }],
    outputs: [],
    stateMutability: "payable",
  },
  {
    type: "function",
    name: "batchMint",
    inputs: [{ name: "amount", type: "uint256" }],
    outputs: [],
    stateMutability: "payable",
  },

  // ── Supply & price ───────────────────────────────────────────────────────────
  { type: "function", name: "totalSupply", inputs: [], outputs: [{ name: "", type: "uint256" }], stateMutability: "view" },
  { type: "function", name: "getTokenCounter", inputs: [], outputs: [{ name: "", type: "uint256" }], stateMutability: "view" },
  { type: "function", name: "MAX_SUPPLY", inputs: [], outputs: [{ name: "", type: "uint256" }], stateMutability: "view" },
  {
    type: "function",
    name: "MAX_PUBLIC_MINT_PER_WALLET",
    inputs: [],
    outputs: [{ name: "", type: "uint256" }],
    stateMutability: "view",
  },
  { type: "function", name: "MAX_ROYALTY_BPS", inputs: [], outputs: [{ name: "", type: "uint96" }], stateMutability: "view" },
  { type: "function", name: "i_mintPrice", inputs: [], outputs: [{ name: "", type: "uint256" }], stateMutability: "view" },

  // ── Sale, reveal & freeze state ──────────────────────────────────────────────
  { type: "function", name: "s_publicSaleActive", inputs: [], outputs: [{ name: "", type: "bool" }], stateMutability: "view" },
  { type: "function", name: "s_presaleActive", inputs: [], outputs: [{ name: "", type: "bool" }], stateMutability: "view" },
  { type: "function", name: "s_revealed", inputs: [], outputs: [{ name: "", type: "bool" }], stateMutability: "view" },
  { type: "function", name: "s_metadataFrozen", inputs: [], outputs: [{ name: "", type: "bool" }], stateMutability: "view" },
  { type: "function", name: "paused", inputs: [], outputs: [{ name: "", type: "bool" }], stateMutability: "view" },

  // ── Merkle ───────────────────────────────────────────────────────────────────
  { type: "function", name: "getMerkleRoot", inputs: [], outputs: [{ name: "", type: "bytes32" }], stateMutability: "view" },

  // ── Per-wallet state ─────────────────────────────────────────────────────────
  {
    type: "function",
    name: "hasMintedPresale",
    inputs: [{ name: "minter", type: "address" }],
    outputs: [{ name: "", type: "bool" }],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "getPublicMintCount",
    inputs: [{ name: "minter", type: "address" }],
    outputs: [{ name: "", type: "uint256" }],
    stateMutability: "view",
  },

  // ── ERC-721 views ────────────────────────────────────────────────────────────
  {
    type: "function",
    name: "tokenURI",
    inputs: [{ name: "tokenId", type: "uint256" }],
    outputs: [{ name: "", type: "string" }],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "balanceOf",
    inputs: [{ name: "owner", type: "address" }],
    outputs: [{ name: "", type: "uint256" }],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "ownerOf",
    inputs: [{ name: "tokenId", type: "uint256" }],
    outputs: [{ name: "", type: "address" }],
    stateMutability: "view",
  },

  // ── Ownership (Ownable2Step) ─────────────────────────────────────────────────
  { type: "function", name: "owner", inputs: [], outputs: [{ name: "", type: "address" }], stateMutability: "view" },
  { type: "function", name: "pendingOwner", inputs: [], outputs: [{ name: "", type: "address" }], stateMutability: "view" },
  {
    type: "function",
    name: "transferOwnership",
    inputs: [{ name: "newOwner", type: "address" }],
    outputs: [],
    stateMutability: "nonpayable",
  },
  { type: "function", name: "acceptOwnership", inputs: [], outputs: [], stateMutability: "nonpayable" },

  // ── Owner actions (for an admin UI) ──────────────────────────────────────────
  { type: "function", name: "freezeMetadata", inputs: [], outputs: [], stateMutability: "nonpayable" },

  // ── Royalties ────────────────────────────────────────────────────────────────
  {
    type: "function",
    name: "royaltyInfo",
    inputs: [
      { name: "tokenId", type: "uint256" },
      { name: "salePrice", type: "uint256" },
    ],
    outputs: [
      { name: "receiver", type: "address" },
      { name: "royaltyAmount", type: "uint256" },
    ],
    stateMutability: "view",
  },

  // ── Events ───────────────────────────────────────────────────────────────────
  {
    type: "event",
    name: "NFTMinted",
    inputs: [
      { name: "minter", type: "address", indexed: true },
      { name: "tokenId", type: "uint256", indexed: true },
    ],
  },
  {
    type: "event",
    name: "BatchMinted",
    inputs: [
      { name: "minter", type: "address", indexed: true },
      { name: "startTokenId", type: "uint256", indexed: false },
      { name: "amount", type: "uint256", indexed: false },
    ],
  },
  {
    type: "event",
    name: "SaleStateUpdated",
    inputs: [
      { name: "presaleActive", type: "bool", indexed: false },
      { name: "publicSaleActive", type: "bool", indexed: false },
    ],
  },
  { type: "event", name: "RevealStateUpdated", inputs: [{ name: "isRevealed", type: "bool", indexed: false }] },
  { type: "event", name: "MerkleRootUpdated", inputs: [{ name: "newMerkleRoot", type: "bytes32", indexed: false }] },
  { type: "event", name: "MetadataFrozen", inputs: [] },
  { type: "event", name: "MetadataUpdate", inputs: [{ name: "_tokenId", type: "uint256", indexed: false }] },
  {
    type: "event",
    name: "BatchMetadataUpdate",
    inputs: [
      { name: "_fromTokenId", type: "uint256", indexed: false },
      { name: "_toTokenId", type: "uint256", indexed: false },
    ],
  },

  // ── Custom errors — required for viem to decode revert reasons ───────────────
  { type: "error", name: "PixelPioneers__MaxSupplyReached", inputs: [] },
  { type: "error", name: "PixelPioneers__InsufficientPayment", inputs: [] },
  { type: "error", name: "PixelPioneers__PresaleNotActive", inputs: [] },
  { type: "error", name: "PixelPioneers__PublicSaleNotActive", inputs: [] },
  { type: "error", name: "PixelPioneers__InvalidMerkleProof", inputs: [] },
  { type: "error", name: "PixelPioneers__AlreadyMintedPresale", inputs: [] },
  { type: "error", name: "PixelPioneers__WithdrawFailed", inputs: [] },
  { type: "error", name: "PixelPioneers__TokenDoesNotExist", inputs: [] },
  { type: "error", name: "PixelPioneers__PublicMintLimitExceeded", inputs: [] },
  { type: "error", name: "PixelPioneers__InvalidBatchAmount", inputs: [] },
  { type: "error", name: "PixelPioneers__RefundFailed", inputs: [] },
  { type: "error", name: "PixelPioneers__MetadataFrozen", inputs: [] },
  { type: "error", name: "PixelPioneers__NotRevealedYet", inputs: [] },
  { type: "error", name: "PixelPioneers__RoyaltyTooHigh", inputs: [] },
  { type: "error", name: "PixelPioneers__RenounceDisabled", inputs: [] },
  // OpenZeppelin errors surfaced through the contract
  { type: "error", name: "EnforcedPause", inputs: [] },
  { type: "error", name: "ExpectedPause", inputs: [] },
  { type: "error", name: "ReentrancyGuardReentrantCall", inputs: [] },
  { type: "error", name: "OwnableUnauthorizedAccount", inputs: [{ name: "account", type: "address" }] },
  { type: "error", name: "OwnableInvalidOwner", inputs: [{ name: "owner", type: "address" }] },
  { type: "error", name: "ERC721InvalidReceiver", inputs: [{ name: "receiver", type: "address" }] },
] as const;
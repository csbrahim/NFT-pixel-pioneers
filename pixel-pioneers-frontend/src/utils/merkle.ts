import { MerkleTree } from "merkletreejs";
import { keccak256, encodePacked, encodeAbiParameters, getAddress } from "viem";

// ─────────────────────────────────────────────────────────────────────────────
//  Whitelist
//  • Real wallets of your testers / community only. NEVER use Anvil/Hardhat
//    default accounts: their private keys are public.
//  • Any change here changes the Merkle root: the owner must call
//    setMerkleRoot(getMerkleRoot()) on the contract afterwards.
// ─────────────────────────────────────────────────────────────────────────────
export const WHITELIST_ADDRESSES: string[] = [
  "0xadeBd71604AC927D0ca67BDd99a3f9127192aeC9", // deployer wallet (Sepolia)
  // "0x...", // tester 2
  // "0x...", // tester 3
];

export const ZERO_ROOT =
  "0x0000000000000000000000000000000000000000000000000000000000000000" as const;

// ─────────────────────────────────────────────────────────────────────────────
//  Leaf encoding — MUST match the contract exactly:
//    keccak256(bytes.concat(keccak256(abi.encode(address))))
//  encodeAbiParameters replicates abi.encode (32-byte padded). Do NOT use
//  encodePacked for the address.
// ─────────────────────────────────────────────────────────────────────────────
function addressToLeaf(address: string): Buffer {
  const inner = keccak256(
    encodeAbiParameters([{ type: "address" }], [address as `0x${string}`])
  );
  const outer = keccak256(encodePacked(["bytes32"], [inner]));
  return Buffer.from(outer.slice(2), "hex");
}

function hashFn(data: Buffer): Buffer {
  const hex = keccak256(`0x${data.toString("hex")}` as `0x${string}`);
  return Buffer.from(hex.slice(2), "hex");
}

// ─────────────────────────────────────────────────────────────────────────────
//  Built ONCE (lazily, so SSR never builds it), then reused on every render.
//  sortPairs: true matches OpenZeppelin's MerkleProof.
// ─────────────────────────────────────────────────────────────────────────────
const CHECKSUMMED = WHITELIST_ADDRESSES.map((a) => getAddress(a));
const WHITELIST_SET = new Set(CHECKSUMMED);

let cachedTree: MerkleTree | null = null;
function getTree(): MerkleTree {
  if (!cachedTree) {
    cachedTree = new MerkleTree(CHECKSUMMED.map(addressToLeaf), hashFn, {
      sortPairs: true,
    });
  }
  return cachedTree;
}

export function getMerkleRoot(): `0x${string}` {
  if (CHECKSUMMED.length === 0) return ZERO_ROOT;
  return `0x${getTree().getRoot().toString("hex")}`;
}

export function isAddressWhitelisted(userAddress: string | undefined): boolean {
  if (!userAddress) return false;
  try {
    return WHITELIST_SET.has(getAddress(userAddress));
  } catch {
    return false;
  }
}

export function getMerkleProof(userAddress: string | undefined): `0x${string}`[] {
  if (!userAddress || !isAddressWhitelisted(userAddress)) return [];
  try {
    const leaf = addressToLeaf(getAddress(userAddress));
    return getTree().getHexProof(leaf) as `0x${string}`[];
  } catch {
    return [];
  }
}
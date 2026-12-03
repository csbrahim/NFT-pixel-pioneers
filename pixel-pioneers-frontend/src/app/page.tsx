"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import {
  useAccount,
  useReadContract,
  useReadContracts,
  useWriteContract,
  useWaitForTransactionReceipt,
  useSwitchChain,
} from "wagmi";
import { sepolia } from "wagmi/chains";
import { PIXEL_PIONEERS_ADDRESS, PIXEL_PIONEERS_ABI } from "@/config/contract";
import {
  getMerkleProof,
  getMerkleRoot,
  isAddressWhitelisted,
  ZERO_ROOT,
} from "@/utils/merkle";
import { BaseError, ContractFunctionRevertedError, formatEther } from "viem";
import {
  ShieldCheck,
  ShieldAlert,
  ShieldOff,
  Sparkles,
  Layers,
  Award,
  Loader2,
  CheckCircle2,
  XCircle,
  Info,
  AlertTriangle,
} from "lucide-react";
import { useState, useEffect, useMemo, useCallback } from "react";
import { MyPioneers } from "@/components/MyPioneers";

// ─── Shared contract ref ──────────────────────────────────────────────────────
const CONTRACT = {
  address: PIXEL_PIONEERS_ADDRESS,
  abi: PIXEL_PIONEERS_ABI,
} as const;

const EXPLORER = sepolia.blockExplorers.default.url;

// ─── Human-readable revert decoder ───────────────────────────────────────────
const ERROR_MESSAGES: Record<string, string> = {
  PixelPioneers__MaxSupplyReached: "All tokens have been minted. Collection is sold out.",
  PixelPioneers__InsufficientPayment: "Insufficient ETH sent. Please send at least the mint price.",
  PixelPioneers__PresaleNotActive: "The presale is not currently active.",
  PixelPioneers__PublicSaleNotActive: "The public sale is not currently active.",
  PixelPioneers__InvalidMerkleProof:
    "Your address is not in the whitelist the contract knows about (the on-chain Merkle root may be outdated).",
  PixelPioneers__AlreadyMintedPresale: "You have already claimed your presale mint.",
  PixelPioneers__PublicMintLimitExceeded: "You have reached the maximum mints allowed per wallet.",
  PixelPioneers__InvalidBatchAmount: "Invalid batch amount. Must be between 1 and 5.",
  PixelPioneers__RefundFailed: "Overpayment refund failed. Your wallet must be able to receive ETH.",
  PixelPioneers__WithdrawFailed: "Withdrawal failed.",
  PixelPioneers__TokenDoesNotExist: "Token does not exist.",
  EnforcedPause: "Contract is paused. Minting is suspended.",
  ReentrancyGuardReentrantCall: "Reentrant call detected.",
  ERC721InvalidReceiver: "This wallet contract cannot receive NFTs.",
  UserRejectedRequest: "Transaction rejected in wallet.",
};

function decodeRevertMessage(error: Error): string {
  if (error instanceof BaseError) {
    const revert = error.walk((e) => e instanceof ContractFunctionRevertedError);
    if (revert instanceof ContractFunctionRevertedError) {
      const name = revert.data?.errorName;
      if (name && ERROR_MESSAGES[name]) return ERROR_MESSAGES[name];
      if (name) return `Contract error: ${name}`;
    }
  }
  const msg = error.message;
  if (/user rejected|user denied/i.test(msg)) return ERROR_MESSAGES.UserRejectedRequest;
  for (const [name, friendly] of Object.entries(ERROR_MESSAGES)) {
    if (msg.includes(name)) return friendly;
  }
  const short = error instanceof BaseError ? error.shortMessage : msg;
  return short.slice(0, 200);
}

// ─── StatusBadge helper ───────────────────────────────────────────────────────
function StatusBadge({ active, label }: { active: boolean | undefined; label: string }) {
  if (active === undefined)
    return (
      <span className="inline-flex items-center gap-1 text-gray-500 text-xs">
        <Loader2 size={12} className="animate-spin" /> {label}
      </span>
    );
  return active ? (
    <span className="inline-flex items-center gap-1 text-green-400 text-xs font-semibold">
      <CheckCircle2 size={12} /> {label} Active
    </span>
  ) : (
    <span className="inline-flex items-center gap-1 text-gray-500 text-xs">
      <XCircle size={12} /> {label} Inactive
    </span>
  );
}

// ─── Page ─────────────────────────────────────────────────────────────────────
export default function Home() {
  const { isConnected, address, chain } = useAccount();
  const { switchChain } = useSwitchChain();
  const [batchAmount, setBatchAmount] = useState(1);

  const wrongNetwork = isConnected && chain?.id !== sepolia.id;

  // ── On-chain reads (batched) ─────────────────────────────────────────────────
  const {
    data: globalReads,
    isLoading: isGlobalLoading,
    isError: isGlobalError,
    refetch: refetchGlobal,
  } = useReadContracts({
    contracts: [
      { ...CONTRACT, chainId: sepolia.id, functionName: "totalSupply" }, // [0]
      { ...CONTRACT, chainId: sepolia.id, functionName: "MAX_SUPPLY" }, // [1]
      { ...CONTRACT, chainId: sepolia.id, functionName: "i_mintPrice" }, // [2]
      { ...CONTRACT, chainId: sepolia.id, functionName: "s_publicSaleActive" }, // [3]
      { ...CONTRACT, chainId: sepolia.id, functionName: "s_presaleActive" }, // [4]
      { ...CONTRACT, chainId: sepolia.id, functionName: "paused" }, // [5]
      { ...CONTRACT, chainId: sepolia.id, functionName: "MAX_PUBLIC_MINT_PER_WALLET" }, // [6]
      { ...CONTRACT, chainId: sepolia.id, functionName: "s_revealed" }, // [7]
      { ...CONTRACT, chainId: sepolia.id, functionName: "getMerkleRoot" }, // [8]
      { ...CONTRACT, chainId: sepolia.id, functionName: "royaltyInfo", args: [1n, 10000n] }, // [9]
    ],
  });

  // Per-wallet reads — only when address is connected
  const { data: hasMintedPresaleData, refetch: refetchPresaleStatus } = useReadContract({
    ...CONTRACT,
    chainId: sepolia.id,
    functionName: "hasMintedPresale",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  const { data: publicMintCountData, refetch: refetchPublicCount } = useReadContract({
    ...CONTRACT,
    chainId: sepolia.id,
    functionName: "getPublicMintCount",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  // ── Parse reads ───────────────────────────────────────────────────────────────
  const readFailed =
    isGlobalError || (globalReads?.some((r) => r.status === "failure") ?? false);

  const totalSupply =
    globalReads?.[0]?.result !== undefined ? Number(globalReads[0].result as bigint) : undefined;
  const maxSupply =
    globalReads?.[1]?.result !== undefined ? Number(globalReads[1].result as bigint) : undefined;
  const mintPrice =
    globalReads?.[2]?.result !== undefined ? (globalReads[2].result as bigint) : undefined;
  const isPublicSaleActive = globalReads?.[3]?.result as boolean | undefined;
  const isPresaleActive = globalReads?.[4]?.result as boolean | undefined;
  const isPaused = globalReads?.[5]?.result as boolean | undefined;
  const maxPerWallet =
    globalReads?.[6]?.result !== undefined ? Number(globalReads[6].result as bigint) : 5;
  const isRevealed = globalReads?.[7]?.result as boolean | undefined;
  const onchainRoot = globalReads?.[8]?.result as `0x${string}` | undefined;
  const royaltyResult = globalReads?.[9]?.result as readonly [`0x${string}`, bigint] | undefined;
  // royaltyInfo(1, 10000) returns the fee in basis points directly
  const royaltyPercent = royaltyResult ? Number(royaltyResult[1]) / 100 : undefined;

  const hasMintedPresale = hasMintedPresaleData as boolean | undefined;
  const publicMintCount =
    publicMintCountData !== undefined ? Number(publicMintCountData as bigint) : 0;

  const progressPercent =
    totalSupply !== undefined && maxSupply !== undefined
      ? Math.min((totalSupply / maxSupply) * 100, 100)
      : 0;

  // ── Merkle ────────────────────────────────────────────────────────────────────
  // The tree is built once (module-level cache in utils/merkle.ts). The local list
  // only tells us whether we can produce a proof; the CONTRACT is the real judge.
  const localRoot = useMemo(() => getMerkleRoot(), []);
  const isWhitelisted = isAddressWhitelisted(address);
  const proof = useMemo(() => getMerkleProof(address), [address]);

  const rootNotSet = onchainRoot !== undefined && onchainRoot === ZERO_ROOT;
  const rootMismatch =
    onchainRoot !== undefined && onchainRoot.toLowerCase() !== localRoot.toLowerCase();

  // ── Write hooks ───────────────────────────────────────────────────────────────
  const {
    writeContract,
    data: txHash,
    isPending: isSigning,
    error: writeError,
    reset: resetWrite,
  } = useWriteContract();

  const {
    data: receipt,
    isLoading: isConfirming,
    isSuccess: isMined,
  } = useWaitForTransactionReceipt({ hash: txHash });

  // A mined transaction can still have reverted: check the receipt status.
  const isConfirmed = isMined && receipt?.status === "success";
  const isReverted = isMined && receipt?.status === "reverted";

  // Declared BEFORE the effect that uses it (react-hooks/immutability).
  const refetchAll = useCallback(() => {
    refetchGlobal();
    refetchPresaleStatus();
    refetchPublicCount();
  }, [refetchGlobal, refetchPresaleStatus, refetchPublicCount]);

  useEffect(() => {
    if (isMined) refetchAll();
  }, [isMined, refetchAll]);

  // ── Derived state ─────────────────────────────────────────────────────────────
  const txInProgress = isSigning || isConfirming;
  const contractPaused = isPaused === true;
  const publicSaleOpen = isPublicSaleActive === true && !contractPaused;
  const presaleOpen = isPresaleActive === true && !contractPaused;
  const isSoldOut =
    totalSupply !== undefined && maxSupply !== undefined && totalSupply >= maxSupply;
  const walletAtPublicCap = publicMintCount >= maxPerWallet;
  const remainingPublicMints = Math.max(0, maxPerWallet - publicMintCount);
  const showBatchPanel = publicSaleOpen && !walletAtPublicCap && !isSoldOut;

  // Always-valid batch amount: integer, >= 1, <= remaining mints for this wallet
  const safeAmount = Math.min(
    Math.max(1, Math.floor(batchAmount) || 1),
    Math.max(1, remainingPublicMints)
  );

  // Everything that must block a mint button
  const blocked = txInProgress || wrongNetwork || !mintPrice;

  const errorMessage = writeError ? decodeRevertMessage(writeError) : null;

  // ── Mint handlers (always pinned to Sepolia) ──────────────────────────────────
  function handleMintPublic() {
    if (!mintPrice) return;
    resetWrite();
    writeContract({
      ...CONTRACT,
      chainId: sepolia.id,
      functionName: "publicMint",
      value: mintPrice,
    });
  }

  function handleMintWhitelist() {
    if (!mintPrice) return;
    resetWrite();
    writeContract({
      ...CONTRACT,
      chainId: sepolia.id,
      functionName: "whitelistMint",
      args: [proof],
      value: mintPrice,
    });
  }

  function handleBatchMint() {
    if (!mintPrice) return;
    resetWrite();
    writeContract({
      ...CONTRACT,
      chainId: sepolia.id,
      functionName: "batchMint",
      args: [BigInt(safeAmount)],
      value: mintPrice * BigInt(safeAmount),
    });
  }

  // ─────────────────────────────────────────────────────────────────────────────
  return (
    <main className="min-h-screen bg-black text-white p-6 md:p-12">
      {/* ── Header ── */}
      <nav className="flex justify-between items-center mb-12 border-b border-gray-800 pb-6 max-w-5xl mx-auto">
        <div className="flex items-center gap-3">
          <Sparkles className="text-yellow-400" size={28} />
          <h1 className="text-2xl md:text-3xl font-black tracking-tight">PIXEL PIONEERS</h1>
        </div>
        <ConnectButton />
      </nav>

      {/* ── Global banners ── */}
      <div className="max-w-5xl mx-auto space-y-3 mb-8">
        {wrongNetwork && (
          <div className="flex items-center justify-between gap-3 bg-red-950/40 border border-red-500/40 text-red-300 py-3 px-4 rounded-xl text-sm">
            <span className="flex items-center gap-2">
              <AlertTriangle size={16} /> Wrong network. Minting works on Sepolia only.
            </span>
            <button
              onClick={() => switchChain({ chainId: sepolia.id })}
              className="px-3 py-1.5 bg-red-500/20 hover:bg-red-500/30 border border-red-500/50 rounded-lg font-semibold"
            >
              Switch to Sepolia
            </button>
          </div>
        )}
        {readFailed && !isGlobalLoading && (
          <div className="flex items-center gap-2 bg-red-950/40 border border-red-500/40 text-red-300 py-3 px-4 rounded-xl text-sm">
            <AlertTriangle size={16} /> Could not read the contract on Sepolia. Check the contract
            address and your network connection, then reload.
          </div>
        )}
      </div>

      <div className="max-w-5xl mx-auto grid grid-cols-1 md:grid-cols-2 gap-12 items-start">
        {/* ── NFT Preview Card ── */}
        <div className="bg-gray-900 border border-gray-800 p-8 rounded-3xl text-center shadow-2xl">
          <div className="aspect-square bg-gradient-to-br from-indigo-900 via-purple-900 to-pink-900 rounded-2xl mb-6 flex flex-col items-center justify-center border border-purple-500/30 p-6">
            <Layers size={64} className="text-purple-400 mb-4 animate-bounce" />
            <h3 className="text-xl font-bold">
              {isRevealed ? "Pixel Pioneer" : "Unrevealed Pioneer"}
            </h3>
            <p className="text-xs text-gray-400 mt-2">
              {isRevealed ? "Collection revealed on-chain ✓" : "Delayed reveal active on-chain"}
            </p>
          </div>

          {/* Sale State Indicators */}
          <div className="flex flex-col gap-2 mb-4">
            {isGlobalLoading ? (
              <div className="flex items-center justify-center gap-2 text-gray-500 text-xs">
                <Loader2 size={14} className="animate-spin" /> Loading contract state…
              </div>
            ) : (
              <>
                {contractPaused && (
                  <div className="flex items-center justify-center gap-2 bg-red-950/40 border border-red-500/40 text-red-300 py-2 px-3 rounded-xl text-xs font-semibold">
                    <XCircle size={14} /> Contract Paused — minting suspended
                  </div>
                )}
                {isSoldOut && !contractPaused && (
                  <div className="flex items-center justify-center gap-2 bg-yellow-950/40 border border-yellow-500/40 text-yellow-300 py-2 px-3 rounded-xl text-xs font-semibold">
                    🎉 Sold Out — {maxSupply} / {maxSupply} minted
                  </div>
                )}
                <div className="flex justify-center gap-4">
                  <StatusBadge active={isPresaleActive} label="Presale" />
                  <StatusBadge active={isPublicSaleActive} label="Public Sale" />
                </div>
              </>
            )}
          </div>

          {/* EIP-2981 Royalty Badge (value read from the contract) */}
          <div className="flex items-center justify-center gap-2 bg-gray-800/60 py-2.5 px-4 rounded-full text-xs text-gray-300 border border-gray-700">
            <Award size={14} className="text-yellow-400" />
            <span>
              EIP-2981 Royalties:{" "}
              {royaltyPercent !== undefined ? `${royaltyPercent}% Creator Fee` : "loading…"}
            </span>
          </div>
        </div>

        {/* ── Mint Console ── */}
        <div className="space-y-6">
          <div>
            <h2 className="text-4xl font-extrabold mb-2">Claim Your Pioneer</h2>
            <p className="text-gray-400">Official ERC-721 Whitelist &amp; Public Drop</p>
          </div>

          {/* Progress Bar */}
          <div className="bg-gray-900 border border-gray-800 p-4 rounded-2xl space-y-2">
            <div className="flex justify-between text-sm font-semibold">
              <span className="text-gray-400">Total Minted</span>
              {isGlobalLoading ? (
                <span className="text-gray-500 flex items-center gap-1">
                  <Loader2 size={12} className="animate-spin" /> Loading…
                </span>
              ) : (
                <span className="text-purple-400">
                  {totalSupply ?? "—"} / {maxSupply ?? "—"}
                </span>
              )}
            </div>
            <div className="w-full bg-gray-800 h-3 rounded-full overflow-hidden">
              <div
                className="bg-gradient-to-r from-purple-500 to-pink-500 h-full transition-all duration-500"
                style={{ width: `${Math.max(progressPercent, 2)}%` }}
              />
            </div>
          </div>

          {/* Mint Price */}
          {mintPrice !== undefined && (
            <div className="flex items-center gap-2 text-sm text-gray-400">
              <Info size={14} />
              Mint price: <span className="text-white font-bold">{formatEther(mintPrice)} ETH</span>
              {isConnected && (
                <span className="text-gray-500 ml-auto">
                  Public mints remaining: {remainingPublicMints}/{maxPerWallet}
                </span>
              )}
            </div>
          )}

          {/* Whitelist Status */}
          {isConnected && (
            <div
              className={`p-4 rounded-2xl border flex items-start gap-3 text-sm ${
                contractPaused
                  ? "bg-red-950/30 border-red-500/30 text-red-300"
                  : isWhitelisted && !rootMismatch
                  ? "bg-green-950/40 border-green-500/40 text-green-300"
                  : "bg-yellow-950/40 border-yellow-500/40 text-yellow-300"
              }`}
            >
              {contractPaused ? (
                <>
                  <ShieldOff size={20} className="text-red-400 flex-shrink-0 mt-0.5" />
                  <div>
                    <span className="font-bold">Paused.</span> The owner has suspended minting.
                  </div>
                </>
              ) : isWhitelisted && rootNotSet ? (
                <>
                  <ShieldAlert size={20} className="text-yellow-400 flex-shrink-0 mt-0.5" />
                  <div>
                    <span className="font-bold">Presale not ready.</span> Your address is on the
                    list, but the owner has not published the whitelist on-chain yet.
                  </div>
                </>
              ) : isWhitelisted && rootMismatch ? (
                <>
                  <ShieldAlert size={20} className="text-yellow-400 flex-shrink-0 mt-0.5" />
                  <div>
                    <span className="font-bold">Whitelist out of date.</span> The on-chain
                    whitelist differs from this site&apos;s list, so presale minting is disabled.
                    Public mint still works when the sale is open.
                  </div>
                </>
              ) : isWhitelisted ? (
                <>
                  <ShieldCheck size={20} className="text-green-400 flex-shrink-0 mt-0.5" />
                  <div>
                    <span className="font-bold">Whitelisted!</span> The on-chain whitelist matches
                    this site&apos;s list.
                    {hasMintedPresale && (
                      <p className="text-green-400/70 text-xs mt-1">
                        ✓ You have already claimed your presale mint.
                      </p>
                    )}
                  </div>
                </>
              ) : (
                <>
                  <ShieldAlert size={20} className="text-yellow-400 flex-shrink-0 mt-0.5" />
                  <div>
                    <span className="font-bold">Public Mode.</span> Your address is not in the
                    presale whitelist.
                  </div>
                </>
              )}
            </div>
          )}

          {/* Action Buttons */}
          {!isConnected ? (
            <div className="p-4 bg-gray-900 border border-gray-800 rounded-2xl text-center text-gray-400">
              Connect wallet to mint
            </div>
          ) : (
            <div className="space-y-3">
              {/* ── Presale Mint ── */}
              {isWhitelisted && !hasMintedPresale && (
                <button
                  onClick={handleMintWhitelist}
                  disabled={
                    blocked || !presaleOpen || isSoldOut || rootMismatch || rootNotSet
                  }
                  className="w-full py-4 bg-gradient-to-r from-green-500 to-emerald-600 hover:from-green-400 hover:to-emerald-500 text-white font-black rounded-2xl transition-all active:scale-95 disabled:opacity-40 disabled:cursor-not-allowed flex items-center justify-center gap-2"
                >
                  {txInProgress ? <Loader2 size={18} className="animate-spin" /> : null}
                  {isSigning
                    ? "Confirm in wallet…"
                    : isConfirming
                    ? "Confirming…"
                    : wrongNetwork
                    ? "Switch to Sepolia"
                    : isSoldOut
                    ? "Sold Out"
                    : rootNotSet || rootMismatch
                    ? "Whitelist not ready"
                    : !presaleOpen
                    ? "Presale Not Active"
                    : mintPrice !== undefined
                    ? `PRESALE MINT (${formatEther(mintPrice)} ETH)`
                    : "PRESALE MINT"}
                </button>
              )}

              {isWhitelisted && hasMintedPresale && (
                <div className="w-full py-3 bg-gray-800/60 border border-gray-700 text-gray-400 font-semibold rounded-2xl text-center text-sm">
                  ✓ Presale already claimed
                </div>
              )}

              {/* ── Public Mint ── */}
              <button
                onClick={handleMintPublic}
                disabled={blocked || !publicSaleOpen || walletAtPublicCap || isSoldOut}
                className="w-full py-4 bg-gradient-to-r from-purple-600 to-pink-600 hover:from-purple-500 hover:to-pink-500 text-white font-black rounded-2xl transition-all active:scale-95 disabled:opacity-40 disabled:cursor-not-allowed flex items-center justify-center gap-2"
              >
                {txInProgress ? <Loader2 size={18} className="animate-spin" /> : null}
                {isSigning
                  ? "Confirm in wallet…"
                  : isConfirming
                  ? "Confirming…"
                  : wrongNetwork
                  ? "Switch to Sepolia"
                  : isSoldOut
                  ? "Sold Out"
                  : walletAtPublicCap
                  ? `Wallet cap reached (${maxPerWallet})`
                  : !publicSaleOpen
                  ? "Public Sale Not Active"
                  : mintPrice !== undefined
                  ? `PUBLIC MINT (${formatEther(mintPrice)} ETH)`
                  : "PUBLIC MINT"}
              </button>

              {/* ── Batch Mint ── */}
              {showBatchPanel && (
                <div className="bg-gray-900 border border-gray-800 rounded-2xl p-4 space-y-3">
                  <p className="text-xs text-gray-400 font-semibold uppercase tracking-wider">
                    Batch Mint (up to {remainingPublicMints} more)
                  </p>
                  <div className="flex items-center gap-3">
                    <input
                      type="number"
                      min={1}
                      max={remainingPublicMints}
                      step={1}
                      value={safeAmount}
                      onChange={(e) => {
                        const n = Math.floor(Number(e.target.value));
                        setBatchAmount(Number.isFinite(n) ? n : 1);
                      }}
                      className="w-20 bg-gray-800 border border-gray-700 text-white rounded-xl px-3 py-2 text-center text-sm focus:outline-none focus:border-purple-500"
                    />
                    <button
                      onClick={handleBatchMint}
                      disabled={blocked}
                      className="flex-1 py-3 bg-gradient-to-r from-indigo-600 to-purple-600 hover:from-indigo-500 hover:to-purple-500 text-white font-bold rounded-xl transition-all active:scale-95 disabled:opacity-40 disabled:cursor-not-allowed text-sm flex items-center justify-center gap-2"
                    >
                      {txInProgress ? <Loader2 size={14} className="animate-spin" /> : null}
                      {wrongNetwork
                        ? "Switch to Sepolia"
                        : mintPrice !== undefined
                        ? `Mint ${safeAmount} × ${formatEther(mintPrice)} ETH`
                        : `Mint ${safeAmount}`}
                    </button>
                  </div>
                </div>
              )}
            </div>
          )}

          {/* ── Error (wallet / simulation) ── */}
          {writeError && (
            <div className="p-4 bg-red-900/40 border border-red-500/50 text-red-300 rounded-xl text-xs space-y-1">
              <p className="font-bold flex items-center gap-1">
                <XCircle size={14} /> Transaction failed
              </p>
              <p className="opacity-80 break-words">{errorMessage}</p>
            </div>
          )}

          {/* ── Reverted on-chain ── */}
          {isReverted && txHash && (
            <div className="p-4 bg-red-900/40 border border-red-500/50 text-red-300 rounded-xl text-sm space-y-2">
              <p className="font-bold flex items-center gap-1">
                <XCircle size={16} /> Transaction reverted on-chain
              </p>
              <p className="text-xs opacity-80">
                Nothing was minted. Gas was spent but your mint payment was not taken.
              </p>
              <a
                href={`${EXPLORER}/tx/${txHash}`}
                target="_blank"
                rel="noopener noreferrer"
                className="underline font-bold hover:text-red-200 block"
              >
                View on Sepolia Etherscan →
              </a>
            </div>
          )}

          {/* ── Success (only when the receipt says success) ── */}
          {isConfirmed && txHash && (
            <div className="p-4 bg-green-900/40 border border-green-500/50 text-green-300 rounded-xl text-sm space-y-2">
              <p className="font-bold flex items-center gap-1">
                <CheckCircle2 size={16} /> 🎉 Mint Successful!
              </p>
              <a
                href={`${EXPLORER}/tx/${txHash}`}
                target="_blank"
                rel="noopener noreferrer"
                className="underline font-bold hover:text-green-200 block"
              >
                View on Sepolia Etherscan →
              </a>
              <p className="text-xs text-green-400/70">
                NFTs may appear as unrevealed in MetaMask until the creator triggers on-chain
                reveal.
              </p>
            </div>
          )}
        </div>
      </div>

      {/* ── Wallet gallery ── */}
      <MyPioneers totalSupply={totalSupply} isRevealed={isRevealed} />
    </main>
  );
}
"use client";

import { useEffect, useMemo, useState } from "react";
import { useAccount, useReadContracts } from "wagmi";
import { sepolia } from "wagmi/chains";
import { ImageOff, Loader2 } from "lucide-react";
import { PIXEL_PIONEERS_ADDRESS, PIXEL_PIONEERS_ABI } from "@/config/contract";

// ─── Config ──────────────────────────────────────────────────────────────────
const CONTRACT = {
  address: PIXEL_PIONEERS_ADDRESS,
  abi: PIXEL_PIONEERS_ABI,
  chainId: sepolia.id,
} as const;

// Public IPFS gateways, tried in order (a gateway can be slow or rate-limited).
const GATEWAYS = [
  "https://ipfs.io/ipfs/",
  "https://dweb.link/ipfs/",
  "https://gateway.pinata.cloud/ipfs/",
];

const PAGE_SIZE = 12;

type Meta = { name?: string; image?: string; error?: boolean };

// ─── Helpers ─────────────────────────────────────────────────────────────────
function ipfsPath(uri: string): string {
  return uri.replace(/^ipfs:\/\//, "").replace(/^ipfs\//, "");
}

function toHttp(uri: string, gatewayIndex: number): string {
  if (uri.startsWith("http://") || uri.startsWith("https://")) return uri;
  return GATEWAYS[Math.min(gatewayIndex, GATEWAYS.length - 1)] + ipfsPath(uri);
}

async function fetchMetadata(uri: string, signal: AbortSignal): Promise<Meta> {
  const urls =
    uri.startsWith("http://") || uri.startsWith("https://")
      ? [uri]
      : GATEWAYS.map((g) => g + ipfsPath(uri));

  for (const url of urls) {
    try {
      const res = await fetch(url, { signal });
      if (res.ok) {
        const json = await res.json();
        return {
          name: typeof json.name === "string" ? json.name : undefined,
          image: typeof json.image === "string" ? json.image : undefined,
        };
      }
    } catch {
      if (signal.aborted) throw new DOMException("Aborted", "AbortError");
      // try next gateway
    }
  }
  return { error: true };
}

// ─── Card ────────────────────────────────────────────────────────────────────
function PioneerCard({ id, meta }: { id: bigint; meta: Meta | undefined }) {
  const [gatewayIndex, setGatewayIndex] = useState(0);
  const [imageFailed, setImageFailed] = useState(false);

  const loading = meta === undefined;
  const title = meta?.name ?? `Pioneer #${id.toString()}`;

  return (
    <div className="bg-gray-900 border border-gray-800 rounded-2xl overflow-hidden">
      <div className="aspect-square bg-gray-800 flex items-center justify-center">
        {loading ? (
          <Loader2 size={24} className="animate-spin text-gray-500" />
        ) : meta?.image && !imageFailed ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={toHttp(meta.image, gatewayIndex)}
            alt={title}
            className="w-full h-full object-cover"
            loading="lazy"
            onError={() => {
              if (gatewayIndex < GATEWAYS.length - 1) setGatewayIndex(gatewayIndex + 1);
              else setImageFailed(true);
            }}
          />
        ) : (
          <div className="flex flex-col items-center gap-2 text-gray-500 text-xs">
            <ImageOff size={24} />
            Image unavailable
          </div>
        )}
      </div>
      <div className="p-3 flex items-center justify-between gap-2">
        <span className="text-sm font-bold truncate">{title}</span>
        <span className="text-xs text-purple-400 font-semibold">#{id.toString()}</span>
      </div>
    </div>
  );
}

// ─── Section ─────────────────────────────────────────────────────────────────
export function MyPioneers({
  totalSupply,
  isRevealed,
}: {
  totalSupply: number | undefined;
  isRevealed: boolean | undefined;
}) {
  const { address, isConnected } = useAccount();
  const [visible, setVisible] = useState(PAGE_SIZE);
  const [metaByUri, setMetaByUri] = useState<Record<string, Meta>>({});

  // 1. Token IDs are 1..totalSupply (the contract is not enumerable): read every owner.
  const ids = useMemo(
    () => Array.from({ length: totalSupply ?? 0 }, (_, i) => BigInt(i + 1)),
    [totalSupply]
  );

  const {
    data: owners,
    isLoading: ownersLoading,
    isError: ownersError,
  } = useReadContracts({
    contracts: ids.map(
      (id) => ({ ...CONTRACT, functionName: "ownerOf", args: [id] }) as const
    ),
    query: { enabled: !!address && ids.length > 0 },
  });

  // 2. Keep the IDs owned by the connected wallet (newest first).
  const ownedIds = useMemo(() => {
    if (!address || !owners) return [];
    return ids
      .filter((_, i) => {
        const r = owners[i];
        return (
          r?.status === "success" &&
          String(r.result).toLowerCase() === address.toLowerCase()
        );
      })
      .reverse();
  }, [ids, owners, address]);

  // 3. tokenURI of the tokens we are going to display.
  const shownIds = useMemo(() => ownedIds.slice(0, visible), [ownedIds, visible]);

  const { data: uris, refetch: refetchUris } = useReadContracts({
    contracts: shownIds.map(
      (id) => ({ ...CONTRACT, functionName: "tokenURI", args: [id] }) as const
    ),
    query: { enabled: shownIds.length > 0 },
  });

  const items = useMemo(
    () =>
      shownIds.map((id, i) => ({
        id,
        uri: uris?.[i]?.status === "success" ? (uris[i].result as string) : undefined,
      })),
    [shownIds, uris]
  );

  // tokenURI changes when the owner reveals the collection: re-read it.
  useEffect(() => {
    if (isRevealed !== undefined && shownIds.length > 0) refetchUris();
  }, [isRevealed, shownIds.length, refetchUris]);

  // 4. Fetch the JSON metadata from IPFS (with gateway fallback).
  useEffect(() => {
    const controller = new AbortController();
    const uriList = Array.from(
      new Set(items.map((i) => i.uri).filter((u): u is string => !!u))
    );

    uriList.forEach(async (uri) => {
      try {
        const meta = await fetchMetadata(uri, controller.signal);
        setMetaByUri((prev) => ({ ...prev, [uri]: meta }));
      } catch {
        // aborted: ignore
      }
    });

    return () => controller.abort();
  }, [items]);

  // ─── Render ────────────────────────────────────────────────────────────────
  return (
    <section className="max-w-5xl mx-auto mt-16 space-y-6">
      <div className="flex items-end justify-between border-b border-gray-800 pb-3">
        <h2 className="text-2xl md:text-3xl font-extrabold">My Pioneers</h2>
        {isConnected && !ownersLoading && (
          <span className="text-sm text-gray-400">{ownedIds.length} owned</span>
        )}
      </div>

      {!isConnected ? (
        <p className="text-gray-500 text-sm">Connect your wallet to see your Pioneers.</p>
      ) : ownersError ? (
        <p className="text-red-300 text-sm">Could not read your tokens from the contract.</p>
      ) : ownersLoading ? (
        <div className="flex items-center gap-2 text-gray-500 text-sm">
          <Loader2 size={16} className="animate-spin" /> Loading your Pioneers…
        </div>
      ) : ownedIds.length === 0 ? (
        <p className="text-gray-500 text-sm">
          You don&apos;t own any Pioneer yet. Mint one above!
        </p>
      ) : (
        <>
          {isRevealed === false && (
            <p className="text-xs text-yellow-300/80">
              The collection is not revealed yet: every token shows the placeholder.
            </p>
          )}
          <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 gap-4">
            {items.map(({ id, uri }) => (
              <PioneerCard key={id.toString()} id={id} meta={uri ? metaByUri[uri] : undefined} />
            ))}
          </div>
          {ownedIds.length > visible && (
            <button
              onClick={() => setVisible((v) => v + PAGE_SIZE)}
              className="px-4 py-2 bg-gray-900 hover:bg-gray-800 border border-gray-700 rounded-xl text-sm font-semibold"
            >
              Show more ({ownedIds.length - visible} left)
            </button>
          )}
        </>
      )}
    </section>
  );
}
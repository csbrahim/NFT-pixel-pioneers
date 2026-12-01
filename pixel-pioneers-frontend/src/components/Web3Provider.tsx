"use client";

import React, { ReactNode, useState, useSyncExternalStore } from "react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { WagmiProvider, http } from "wagmi";
import { sepolia } from "wagmi/chains";
import {
  RainbowKitProvider,
  getDefaultConfig,
  darkTheme,
} from "@rainbow-me/rainbowkit";
import "@rainbow-me/rainbowkit/styles.css";

// WalletConnect project ID — set NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID in .env.local.
// Falls back to a placeholder so the dev server still starts; WalletConnect
// connections will not work until a real ID is provided.
const projectId =
  process.env.NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID ?? "YOUR_WALLETCONNECT_PROJECT_ID";

if (
  process.env.NODE_ENV !== "production" &&
  projectId === "YOUR_WALLETCONNECT_PROJECT_ID"
) {
  console.warn(
    "[Web3Provider] NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID is not set. " +
      "Add it to .env.local — WalletConnect modal will not work until you do."
  );
}

const config = getDefaultConfig({
  appName: "Pixel Pioneers",
  projectId,
  chains: [sepolia],
  transports: {
    [sepolia.id]: http("https://ethereum-sepolia-rpc.publicnode.com"),
  },
  ssr: true,
});

// Prevents SSR/CSR hydration mismatch for wallet UI
const emptySubscribe = () => () => {};
function useIsMounted() {
  return useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false
  );
}

export function Web3Provider({ children }: { children: ReactNode }) {
  const [queryClient] = useState(() => new QueryClient());
  const mounted = useIsMounted();

  return (
    <WagmiProvider config={config}>
      <QueryClientProvider client={queryClient}>
        <RainbowKitProvider theme={darkTheme()}>
          {mounted ? children : <div className="min-h-screen bg-black" />}
        </RainbowKitProvider>
      </QueryClientProvider>
    </WagmiProvider>
  );
}

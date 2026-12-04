import { useEffect, useState } from "react";
import { d, chain, isLocal, type Wallet } from "./chain.ts";
import { Citizens } from "./Citizens.tsx";
import { Court } from "./Court.tsx";
import { Feed } from "./Feed.tsx";
import { nameOf } from "./format.ts";
import { Gazette } from "./Gazette.tsx";
import { Laws } from "./Laws.tsx";
import { SwapCard } from "./SwapCard.tsx";
import { useRepublic } from "./useRepublic.ts";

const PAGES = { swap: "Swap", gazette: "Gazette", court: "Court", citizens: "Citizens" } as const;
type Page = keyof typeof PAGES;
const currentPage = (): Page => {
  const hash = location.hash.slice(1);
  return hash in PAGES ? (hash as Page) : "swap";
};

export function App() {
  const { world, error, refresh } = useRepublic();
  const [wallet, setWallet] = useState<Wallet>();
  const [page, setPage] = useState(currentPage);

  useEffect(() => {
    const update = () => setPage(currentPage());
    addEventListener("hashchange", update);
    return () => removeEventListener("hashchange", update);
  }, []);

  return (
    <>
      <nav>
        <a className="brand" href="#swap">
          <img src={`${import.meta.env.BASE_URL}seal.svg`} alt="" width="28" height="28" />
          <span>Swap Authority</span>
        </a>
        <div className="tabs">
          {(Object.keys(PAGES) as Page[]).map((p) => (
            <a key={p} href={`#${p}`} aria-current={p === page ? "page" : undefined}>
              {PAGES[p]}
            </a>
          ))}
        </div>
        <span className="network">
          {wallet && world ? nameOf(world, wallet.account.address) : isLocal ? "Local chain" : chain.name}
        </span>
      </nav>

      {!d ? (
        <main className="page">
          <h1>The State has not been founded</h1>
          <p className="lede">
            Run <code>npm run local</code>, then reload this page.
          </p>
        </main>
      ) : !world ? (
        <main className="page">
          <p className="lede">{error ? "The chain does not answer. Is it running?" : "Please wait to be called…"}</p>
        </main>
      ) : (
        <main>
          {error && <p className="banner">The chain stopped answering. This page shows the last known state.</p>}
          {/* Kept mounted, so a half-filled form survives a look at the Gazette */}
          <div className="desk" hidden={page !== "swap"}>
            <section className="column" aria-label="Queue">
              <h2>Queue</h2>
              <Feed world={world} />
            </section>
            <SwapCard world={world} wallet={wallet} onWallet={setWallet} refresh={refresh} />
            <section className="column" aria-label="Laws in force">
              <h2>In force</h2>
              <Laws world={world} />
            </section>
          </div>
          {page === "gazette" && <Gazette world={world} />}
          {page === "court" && <Court world={world} />}
          {page === "citizens" && <Citizens world={world} me={wallet?.account.address} />}
        </main>
      )}
      <footer>A satire. Not affiliated with any State or with Uniswap Labs. Test tokens only.</footer>
    </>
  );
}

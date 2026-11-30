import { StrictMode, useEffect, useState } from "react";
import { createRoot } from "react-dom/client";
import "./index.css";
import App from "./App";
import { GameShell } from "./game/GameShell";

function Root() {
  const [hash, setHash] = useState(location.hash);
  useEffect(() => {
    const on = () => setHash(location.hash);
    addEventListener("hashchange", on);
    return () => removeEventListener("hashchange", on);
  }, []);
  if (hash !== "#play" && hash !== "#tutorial") return <App />;
  return (
    <div className="h-[100dvh] w-full max-w-[430px] mx-auto border-x border-border">
      <GameShell key={hash} initial={hash === "#tutorial" ? "tutorial" : "welcome"} onOpenReplay={() => (location.hash = "")} />
    </div>
  );
}

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <Root />
  </StrictMode>
);

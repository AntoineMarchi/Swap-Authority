/** The rubber stamp. The small one marks the feed, the large one lands on the form. */
export function Stamp({ ok, label, large }: { ok: boolean; label?: string; large?: boolean }) {
  return (
    <span className={`stamp ${ok ? "stamp-ok" : "stamp-no"} ${large ? "stamp-large" : ""}`}>
      {label ?? (ok ? "Approved" : "Denied")}
    </span>
  );
}

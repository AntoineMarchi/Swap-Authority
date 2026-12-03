export function log(who: string, what: string) {
  console.log(`${new Date().toTimeString().slice(0, 8)}  ${who.padEnd(12)} ${what}`);
}

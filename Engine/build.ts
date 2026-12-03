import * as path from "node:path";
import { compileCodingAgent } from "../upstream/oh-my-pi/packages/coding-agent/scripts/compile-binary";

const repoRoot = path.resolve(import.meta.dir, "../upstream/oh-my-pi");
const outfile = path.resolve(import.meta.dir, "../.build/engine/omp-engine");
await compileCodingAgent({
  repoRoot,
  entrypoint: path.join(repoRoot, "packages/coding-agent/src/desktop/main.ts"),
  outfile,
  native: { platform: process.platform, arch: process.arch },
  minifyIdentifiers: true,
  skipBuiltinCodesign: true,
});

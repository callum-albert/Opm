import * as fs from "node:fs/promises";
import { isRecord } from "@oh-my-pi/pi-utils";
import { readLines } from "@oh-my-pi/pi-utils/stream";
import { discoverAuthStorage } from "../sdk";

/** Read credentials from a private pipe, never from command arguments or logs. */
export async function storeDesktopAPIKey(): Promise<void> {
    const directory = process.env.PI_CODING_AGENT_DIR;
    if (!directory) throw new Error("Missing application credential directory");
    await fs.mkdir(directory, { recursive: true, mode: 0o700 });
    for await (const bytes of readLines(Bun.stdin.stream())) {
        const payload: unknown = JSON.parse(new TextDecoder().decode(bytes));
        if (!isRecord(payload) || typeof payload.provider !== "string" || typeof payload.key !== "string" ||
            !/^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,100}$/.test(payload.provider) || !payload.key.trim()) {
            throw new Error("Invalid provider or empty API key");
        }
        const auth = await discoverAuthStorage(directory);
        try {
            await auth.credentials.set(payload.provider, { type: "api_key", key: payload.key.trim() });
        } finally {
            auth.close();
        }
        process.stdout.write(JSON.stringify({ type: "credential_saved", success: true }) + "\n");
        return;
    }
    throw new Error("No credential received");
}

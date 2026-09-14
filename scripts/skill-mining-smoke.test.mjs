import test from "node:test";
import assert from "node:assert/strict";

import { formatRewardSignalLog } from "./skill-mining-smoke.mjs";

test("formatRewardSignalLog returns raw JSON-RPC log fields for node-side indexing", () => {
  const log = formatRewardSignalLog({
    address: "0x111122223333444455556666777788889999aaaa",
    blockNumber: 123,
    transactionHash: "0xabc",
    index: 2,
    topics: ["0xtopic0", "0xtask", "0xagent"],
    data: "0xdata",
  });

  assert.deepEqual(log, {
    address: "0x111122223333444455556666777788889999aaaa",
    blockNumber: 123,
    transactionHash: "0xabc",
    logIndex: 2,
    topics: ["0xtopic0", "0xtask", "0xagent"],
    data: "0xdata",
  });
});
